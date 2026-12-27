defmodule DispensaWeb.HappenedLiveTest do
  use ExUnit.Case, async: true, group: :owner_ai
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Discovery, Extras, FakeAi, Kitchen, Kitchens, Repo}
  alias DispensaWeb.Display
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup context do
    owner = Sandbox.start_owner!(Repo, shared: false)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    if context[:curated_catalog], do: Kitchens.curated_catalog()
    %{conn: Kitchens.sign_in(), today: Display.today_in_rome()}
  end

  defp body, do: Kitchen.load(:home).body

  defp ready(change \\ & &1),
    do: Kitchens.ready(:home, &(&1 |> Kitchens.with_menu() |> change.()))

  defp open(conn, query \\ "") do
    {:ok, view, _} = live(conn, "/registra" <> query)
    view
  end

  defp say(view, text) do
    view |> form("#frase", text: text) |> render_change()
    view
  end

  defp add(view, conn) do
    view |> element("button[phx-click=add]") |> render_click() |> follow_redirect(conn)
  end

  @ask "button[name=ask][value=meal]"
  @dinner "button[phx-value-slot=dinner][aria-pressed=true]"
  @extra "button[phx-value-slot=extra][aria-pressed=true]"
  @snack %{
    "name" => "Crostini",
    "serving" => "20 g",
    "kcal" => 80,
    "protein" => 2,
    "carbs" => 13,
    "fat" => 2,
    "low" => 60,
    "high" => 95
  }

  @jpeg Base.decode64!(
          "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgFBgcGBQgHBgcJCAgJDBMMDAsLDBgREg4THBgdHRsYGxofIywlHyEqIRobJjQnKi4vMTIxHiU2OjYwOiwwMTD/wAALCAABAAEBAREA/8QAFAABAAAAAAAAAAAAAAAAAAAACP/EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AP7//2Q=="
        )

  defp plate(view, content) do
    view |> element("[phx-click=open-photo]") |> render_click()

    view
    |> file_input("#meal-photo", :photo, [
      %{name: "piatto.jpg", type: "image/jpeg", content: content}
    ])
    |> render_upload("piatto.jpg")
  end

  defp send_plate(view) do
    view |> form("#meal-photo") |> put_submitter("button[name=consent]") |> render_submit()
    render_async(view, 3000)
  end

  @tag :curated_catalog
  test "browser dictation is independent of AI and uploads need a separate decision", %{
    conn: conn
  } do
    ready()
    view = open(conn)
    assert has_element?(view, "#composer[phx-hook=Voice] [data-dictate]")
    refute has_element?(view, "[data-record]")
    refute has_element?(view, "[phx-click=open-photo]")
  end

  @tag :curated_catalog
  test "photo needs consent, then a separate confirmation for the chosen day and portion", %{
    conn: conn,
    today: today
  } do
    ready()
    before = body()
    FakeAi.simulate(FakeAi.answer(%{"foods" => [@snack]}))
    view = open(conn)
    plate(view, @jpeg)
    render_submit(view, "send-photo", %{})
    refute_received {:request, _, _, _, _}
    send_plate(view)
    assert_receive {:request, _, _, _, _}
    assert has_element?(view, "[role=status]", "80 kcal")
    assert has_element?(view, "[role=status]", "13 g di carboidrati")
    assert body() == before
    view |> element("#capito-0 button[phx-value-dir=up]") |> render_click()
    assert has_element?(view, "[role=status]", "20 g di carboidrati")
    day = Date.add(today, -3)
    view |> form("#photo-date", date: Date.to_iso8601(day)) |> render_change()
    view |> element("button[phx-value-slot=extra]") |> render_click()
    {:ok, _, _} = add(view, conn)

    assert [%{"source" => "stima AI", "kcal" => 120, "protein" => 3.0, "fat" => 3.0}] =
             Extras.on(body(), day)

    assert body()["stock"] == before["stock"]
    refute_received {:request, _, _, _, _}
  end

  @tag :curated_catalog
  test "discarding a photo restores the previous date and cannot reuse its upload", %{
    conn: conn,
    today: today
  } do
    ready()
    before = body()
    FakeAi.simulate(FakeAi.answer(%{"foods" => [@snack]}))
    view = open(conn)
    plate(view, @jpeg)
    view |> element("[phx-click=close-photo]") |> render_click()
    refute_received {:request, _, _, _, _}
    plate(view, @jpeg)
    send_plate(view)
    assert_receive {:request, _, _, _, _}
    render_submit(view, "send-photo", %{"consent" => "yes"})
    view |> form("#photo-date", date: Date.to_iso8601(Date.add(today, -5))) |> render_change()
    view |> element("[phx-click=close-photo]") |> render_click()
    say(view, "pizza")
    assert has_element?(view, "button[phx-value-day=today][aria-pressed=true]")
    refute_received {:request, _, _, _, _}
    assert body() == before
  end

  @tag :curated_catalog
  test "an invalid photo leaves the manual path available without spending", %{conn: conn} do
    ready()
    FakeAi.simulate(FakeAi.answer(%{}))
    view = open(conn)
    plate(view, "invalid")
    assert send_plate(view) =~ "JPEG"
    view |> element("[phx-click=close-photo]") |> render_click()
    say(view, "pizza")
    assert has_element?(view, "#capito-0", "Pizza")
    refute_received {:request, _, _, _, _}
  end

  defp ask(view, text) do
    view |> form("#frase", text: text) |> put_submitter(@ask) |> render_submit()
  end

  defp preview(view, mode),
    do: view |> element("button[phx-value-mode=#{mode}]") |> render_click()

  @tag :curated_catalog
  test "nothing is saved while the sentence is being written", %{conn: conn} do
    ready()
    before = Kitchen.load(:home)
    view = open(conn)
    assert has_element?(view, "button[phx-click=example]", "Pizza e una birra")
    refute has_element?(view, "button[phx-click=add]")
    say(view, "pizza e una birra")
    assert has_element?(view, "#capito-0", "Pizza")
    assert has_element?(view, "#capito-1", "Birra")
    assert has_element?(view, "#capito-0", "kcal")
    refute has_element?(view, @ask)
    say(view, "")
    refute has_element?(view, "[id^=capito]")
    assert Kitchen.load(:home) == before
  end

  @tag :curated_catalog
  test "food outside the menu counts in the day, in more or instead of a meal", %{
    conn: conn,
    today: today
  } do
    ready()
    view = conn |> open() |> say("pizza e una birra")
    view |> element("button[phx-value-slot=dinner]") |> render_click()
    assert render(view) =~ "resta tra le proposte"
    view |> element("#capito-1 button[phx-value-dir=up]") |> render_click()
    {:ok, view, _} = add(view, conn)

    assert [%{"name" => "Pizza margherita", "slot" => "dinner"} = pizza, beer] =
             Extras.on(body(), today)

    # One beer and a half: an estimate, with the range that goes with it.
    assert %{"name" => "Birra", "source" => "stima", "low" => low, "high" => high} = beer
    assert pizza["kcal"] > 500 and beer["kcal"] in low..high and beer["kcal"] > 150
    assert Kitchens.meal(body(), today, "dinner")["done"]
    assert body()["stock"] == %{}

    # The message and the way back follow to the next page.
    view |> element("button[phx-click=undo]") |> render_click()
    assert Extras.on(body(), today) == []
    refute Kitchens.meal(body(), today, "dinner")["done"]
  end

  @tag :curated_catalog
  test "pizza and toppings are independently editable", %{conn: conn, today: today} do
    ready()
    view = conn |> open() |> say("a cena mangerò una pizza abbondante con dei broccoli unti")
    assert has_element?(view, @dinner)
    assert has_element?(view, "#capito-0", "Pizza margherita")
    assert has_element?(view, "#capito-1", "Verdure condite")
    assert has_element?(view, "[role=status]", "970 kcal")
    view |> element("#capito-1 button[phx-click=remove-food]") |> render_click()
    assert has_element?(view, "[role=status]", "850 kcal")
    view |> element("button[phx-click=undo-remove]") |> render_click()
    {:ok, _, _} = add(view, conn)

    assert [%{"slot" => "dinner", "kcal" => 850}, %{"slot" => "dinner", "kcal" => 120}] =
             Extras.on(body(), today)

    assert body()["stock"] == %{}
  end

  @tag :curated_catalog
  test "an unresolved topping is visible before saving", %{conn: conn} do
    ready()
    view = conn |> open() |> say("a cena una pizza con zurkaburka")
    assert has_element?(view, "#capito-0", "Pizza")
    assert has_element?(view, "#capito-1", "zurkaburka")
    assert has_element?(view, "[role=status]", "resteranno fuori dal diario")
    say(view, "a cena una pizza con funghi")
    refute has_element?(view, "[role=status]", "resteranno fuori dal diario")
  end

  test "inspect the pack, remove a duplicate and log only the remaining snack", %{
    conn: conn,
    today: today
  } do
    id = "off-8003180000138"
    ready(&put_in(&1, ["stock", id], 1000))

    view =
      conn |> open() |> say("A merenda una confezione intera di 8003180000138 e 8003180000138")

    assert has_element?(view, "button[phx-value-slot=snack][aria-pressed=true]")
    view |> element("#capito-0 button[phx-click=details]") |> render_click()
    assert has_element?(view, ".app > #food-details", "Confezione da 500 ml")
    assert has_element?(view, "#food-details", "Per 100 ml")
    assert has_element?(view, "#food-details", "8003180000138")
    view |> element("#food-details .close") |> render_click()
    view |> element("#capito-0 button[phx-value-dir=down]") |> render_click()
    view |> element("#capito-1 button[phx-click=remove-food]") |> render_click()
    refute has_element?(view, "#capito-1")
    assert has_element?(view, "#capito-0", "250 ml")
    assert body()["stock"][id] == 1000
    {:ok, _, _} = add(view, conn)
    assert [%{"slot" => "snack", "qty" => 250, "food" => ^id}] = Extras.on(body(), today)
    assert body()["stock"][id] == 750
    assert Kitchens.meal(body(), today, "snack")["done"]
    assert conn |> open() |> say("A merenda un gelato") |> has_element?(@extra)
  end

  @tag :curated_catalog
  test "a removed estimate can be restored and editing the sentence resets removals", %{
    conn: conn
  } do
    ready()
    view = conn |> open() |> say("A merenda un gelato")
    view |> element("button[phx-click=details]") |> render_click()
    assert has_element?(view, "#food-details", "Stima")
    view |> element("#food-details .close") |> render_click()
    view |> element("button[phx-value-slot=extra]") |> render_click()
    view |> element("button[phx-click=remove-food]") |> render_click()
    refute has_element?(view, "button[phx-click=add]")
    view |> element("button[phx-click=undo-remove]") |> render_click()
    assert has_element?(view, @extra)
    view |> element("button[phx-click=remove-food]") |> render_click()
    say(view, "A merenda un gelato e una pizza")
    assert has_element?(view, "#capito-0", "Gelato")
    refute has_element?(view, "button[phx-click=undo-remove]")
  end

  @tag :curated_catalog
  test "yesterday is a day like today", %{conn: conn, today: today} do
    ready()
    view = conn |> open() |> say("un gelato")
    view |> element("button[phx-value-day=yesterday]") |> render_click()
    view |> element("button[phx-value-slot=extra]") |> render_click()
    {:ok, _, _} = add(view, conn)
    assert [%{"slot" => nil}] = Extras.on(body(), Date.add(today, -1))
    assert Extras.on(body(), today) == []
  end

  test "an avocado purchase needs the weight of the pulp", %{conn: conn} do
    ready()
    view = conn |> open() |> say("comprato due avocado Hass Esselunga")
    assert has_element?(view, "#capito-0", "grammi di polpa")
    refute has_element?(view, "button[phx-click=add]")
    render_click(view, "add")
    assert body()["stock"] == %{}
    say(view, "comprato 175 g di polpa di avocado Hass Esselunga")
    assert has_element?(view, "#capito-0", "175 g di polpa")
    {:ok, _, _} = add(view, conn)
    assert body()["stock"] == %{"off-2017360001682" => 175}
  end

  test "stock, list and weight go each to its place", %{conn: conn, today: today} do
    pack = Discovery.current().foods["tempeh"]["pack"]

    for {text, path, check} <- [
          {"finito il lievito", "/casa", &(&1["stock"]["lievito"] == 0)},
          {"comprato 2 tempeh", "/casa", &(&1["stock"]["tempeh"] == 2 * pack)},
          {"comprato due confezioni di tempeh", "/casa", &(&1["stock"]["tempeh"] == 2 * pack)},
          {"manca la carta forno", "/spesa", &match?([%{"name" => "Carta forno"}], &1["list"])},
          {"peso 78,1", "/andamento", &(&1["progress"][Date.to_iso8601(today)]["weight"] == 78.1)}
        ] do
      doc = Kitchen.load(:home)
      if doc.version > 0, do: Kitchen.save(doc, Kitchen.load(:home).body)
      ready(&Map.put(&1, "stock", %{"lievito" => 60}))
      view = conn |> open() |> say(text)

      assert {:error, {:live_redirect, %{to: ^path}}} =
               view |> element("button[phx-click=add]") |> render_click()

      assert check.(body()), text
    end
  end

  @tag :curated_catalog
  test "a meal out frees the plan and the shopping of that meal", %{conn: conn, today: today} do
    ready()
    view = conn |> open() |> say("domani a cena mangio fuori")
    assert has_element?(view, "#capito-0", "Mangi fuori, cena di domani")
    {:ok, _, _} = add(view, conn)
    tomorrow = Date.add(today, 1)
    refute Kitchens.meal(body(), tomorrow, "dinner")
    day = Date.day_of_week(tomorrow) - 1
    assert Kitchen.meal_mode(body(), Kitchen.week_id(tomorrow), {day, "dinner"}) == "out"
    # Only that evening, not every such weekday.
    assert Kitchen.weekly_modes(body())[{day, "dinner"}] != "out"
  end

  test "an unknown food is explained by hand, or left out", %{conn: conn, today: today} do
    ready()
    view = conn |> open() |> say("zurkaburka")
    assert has_element?(view, "#capito-0", "Non la conosco")
    refute has_element?(view, "button[phx-click=add]")
    # Without a key there is nobody to ask, and the page does not offer it.
    refute has_element?(view, "button[phx-click=estimate]")
    view |> element("button[phx-click=by-hand]") |> render_click()
    view |> form("#a-mano", name: "Zurkaburka", kcal: "boh") |> render_submit()
    assert has_element?(view, "[data-toast=error]")
    view |> form("#a-mano", name: "Zurkaburka", kcal: "350", protein: "12") |> render_submit()
    view |> element("button[phx-value-slot=extra]") |> render_click()
    {:ok, _, _} = add(view, conn)

    assert [%{"name" => "Zurkaburka", "kcal" => 350, "protein" => 12}] =
             Extras.on(body(), today)
  end

  @tag :curated_catalog
  test "the single-food button still sends only the selected words", %{conn: conn} do
    ready()
    FakeAi.simulate(FakeAi.answer(@snack))
    view = conn |> open() |> say("zurkaburka")
    refute has_element?(view, @ask)
    assert has_element?(view, "button[phx-click=estimate]", "Chiedi una stima all’AI")
    say(view, "a cena una pizza e zurkaburka")
    assert has_element?(view, @ask)
    assert has_element?(view, "button[phx-click=estimate]", "Stima solo questa voce")
    refute_received {:request, _, _, _, _}
    view |> element("button[phx-click=estimate]") |> render_click()
    render_async(view, 5_000)
    assert_received {:request, _, _, _, payload}
    assert [%{"content" => [%{"text" => "zurkaburka"}]}] = Jason.decode!(payload)["input"]
    assert has_element?(view, "#capito-0", "Pizza")
    assert has_element?(view, "#capito-1", "80 kcal")
    assert has_element?(view, @dinner)
  end

  @tag :curated_catalog
  test "the whole sentence replaces the local preview only on request, with no double counting",
       %{
         conn: conn,
         today: today
       } do
    ready(&put_in(&1, ["stock"], %{"riso" => 200, "tempeh" => 150, "hummus" => 100}))
    before = Kitchen.load(:home)

    spread = %{
      @snack
      | "name" => "Crema di ceci",
        "serving" => "8 g",
        "kcal" => 20,
        "protein" => 1,
        "carbs" => 2,
        "fat" => 1,
        "low" => 12,
        "high" => 28
    }

    FakeAi.simulate(FakeAi.answer(%{"foods" => [@snack, spread]}))
    view = open(conn)
    refute has_element?(view, @ask)

    text =
      "A cena fuori, un aperitivo con del pane tostato (due crostini molto piccoli) e un assaggio di hummus alle erbe (solo la punta di un cucchiaino)."

    say(view, text)
    assert has_element?(view, @dinner)
    assert has_element?(view, @ask, "Chiedi una stima all’AI")
    assert has_element?(view, "#estimate-info", "OpenAI l’intera frase")
    assert has_element?(view, "#capito-1", "Pane")
    refute has_element?(view, "button[phx-click=estimate]")
    refute_received {:request, _, _, _, _}
    ask(view, text)
    render_async(view, 5_000)
    assert_received {:request, _, _, _, payload}
    request = Jason.decode!(payload)
    assert request["store"] == false
    assert request["max_output_tokens"] == 400
    assert request["text"]["format"]["strict"]

    assert request["input"] == [
             %{"role" => "user", "content" => [%{"type" => "input_text", "text" => text}]}
           ]

    assert has_element?(view, @dinner)
    assert has_element?(view, "#capito-0", "Crostini, 20 g")
    assert has_element?(view, "#capito-1", "Crema di ceci, 8 g")
    refute has_element?(view, "#capito-2")
    assert has_element?(view, ".meal-estimate", "100 kcal")
    assert has_element?(view, ".meal-estimate", "Al posto della cena")
    view |> element("#capito-0 button[phx-value-dir=down]") |> render_click()
    assert has_element?(view, ".meal-estimate", "60 kcal")
    view |> element("#capito-1 button[phx-click=remove-food]") |> render_click()
    assert has_element?(view, ".meal-estimate", "40 kcal")
    preview(view, "local")
    assert has_element?(view, "#capito-1", "Pane")
    preview(view, "ai")
    refute has_element?(view, "#capito-1")
    view |> element("button[phx-click=undo-remove]") |> render_click()
    assert has_element?(view, ".meal-estimate", "60 kcal")
    assert has_element?(view, "#capito-0", "40 kcal")
    assert has_element?(view, "#capito-0", "Crostini, 10 g")
    assert Kitchen.load(:home) == before
    refute_received {:request, _, _, _, _}
    {:ok, result, _} = add(view, conn)
    assert has_element?(result, "details summary", "Porzioni stimate dall’AI")
    assert has_element?(result, "details li", "Crostini, 10 g")
    refute Jason.encode!(body()) =~ text

    assert [
             %{"kcal" => 40, "low" => 30, "slot" => "dinner", "source" => "stima AI"},
             %{"kcal" => 20, "slot" => "dinner", "source" => "stima AI"}
           ] = Extras.on(body(), today)

    assert body()["stock"] == before.body["stock"]
    assert Extras.free?(Kitchens.meal(body(), today, "dinner"))
    refute Kitchens.meal(body(), today, "snack")["done"]
    result |> element("button[phx-click=undo]") |> render_click()
    assert body() == before.body
  end

  @tag :curated_catalog
  test "Enter confirms only the visible preview and never requests AI", %{
    conn: conn,
    today: today
  } do
    ready()
    FakeAi.simulate(FakeAi.answer(%{"foods" => [@snack]}))
    view = conn |> open() |> say("una pizza")
    form(view, "#frase", text: "una mela") |> render_submit()
    assert has_element?(view, "#capito-0", "Mela")
    assert Extras.on(body(), today) == []

    {:ok, _, _} =
      form(view, "#frase", text: "una mela") |> render_submit() |> follow_redirect(conn)

    assert [%{"name" => "Mela", "source" => "stima"}] = Extras.on(body(), today)
    refute_received {:request, _, _, _, _}
  end

  @tag :curated_catalog
  test "no meal request for empty text, shopping, weight, mixed commands or without a key", %{
    conn: conn
  } do
    ready()
    view = conn |> open() |> say("una mela")
    FakeAi.simulate(FakeAi.answer(%{"foods" => [@snack]}))
    render_submit(view, "submit", %{"text" => "una mela", "ask" => "meal"})
    refute_received {:request, _, _, _, _}
    view = open(conn)

    for text <- [
          "",
          "peso 73",
          "comprato riso",
          "manca il pane",
          "una mela e finito il tofu",
          "una pizza, peso 80",
          "domani a cena mangio fuori"
        ] do
      say(view, text)
      refute has_element?(view, @ask), text
      render_submit(view, "submit", %{"text" => text, "ask" => "meal"})
    end

    refute_received {:request, _, _, _, _}
  end

  @tag :curated_catalog
  test "submitting includes recent edits, manual day and extra win, local and AI stay separate",
       %{
         conn: conn,
         today: today
       } do
    ready()
    FakeAi.simulate(FakeAi.answer(%{"foods" => [@snack]}))
    view = conn |> open() |> say("a cena una pizza")
    view |> element("button[phx-value-day=yesterday]") |> render_click()
    view |> element("button[phx-value-slot=extra]") |> render_click()
    text = "a cena una pizza e zurkaburka"
    ask(view, text)
    render_async(view, 5_000)
    assert_received {:request, _, _, _, payload}
    assert [%{"content" => [%{"text" => ^text}]}] = Jason.decode!(payload)["input"]
    assert has_element?(view, @extra)
    assert has_element?(view, "button[phx-value-day=yesterday][aria-pressed=true]")
    assert has_element?(view, "#capito-0", "Crostini")
    refute has_element?(view, "#capito-1")

    preview(view, "local")
    assert has_element?(view, "#capito-0", "Pizza")
    assert has_element?(view, "#capito-1", "Non la conosco")
    assert has_element?(view, @extra)
    {:ok, _, _} = add(view, conn)
    assert [%{"source" => "stima", "slot" => nil}] = Extras.on(body(), Date.add(today, -1))
    assert Extras.on(body(), today) == []
    refute_received {:request, _, _, _, _}
  end

  @tag :curated_catalog
  test "late estimates cannot change a different sentence, and a double tap is not billed twice",
       %{conn: conn} do
    ready()
    before = Kitchen.load(:home)
    test = self()

    FakeAi.simulate(fn _ ->
      send(test, {:working, self()})

      receive do
        :release -> FakeAi.answer(%{"foods" => [@snack]})
      after
        5000 -> :timeout
      end
    end)

    text = "un panino"
    view = conn |> open() |> say(text)
    ask(view, text)
    assert_receive {:working, worker}, 3000
    assert has_element?(view, @ask <> "[disabled]")
    assert has_element?(view, "button[phx-click=add][disabled]")
    render_submit(view, "submit", %{"text" => text, "ask" => "meal"})
    render_click(view, "add")
    say(view, "una mela")
    send(worker, :release)
    render_async(view, 5_000)
    assert_received {:request, _, _, _, _}
    refute_received {:request, _, _, _, _}
    assert has_element?(view, "#capito-0", "Mela")
    refute has_element?(view, "button[phx-value-mode=ai]")
    assert Kitchen.load(:home) == before
  end

  @tag :curated_catalog
  test "a completed estimate belongs only to the exact sentence, up to the last character", %{
    conn: conn
  } do
    ready()
    FakeAi.simulate(FakeAi.answer(%{"foods" => [@snack]}))
    line = String.pad_trailing("Una fetta di pane", 296) <> "e tè"
    view = conn |> open() |> say(line)
    ask(view, line)
    render_async(view, 5_000)
    assert_received {:request, _, _, _, payload}
    assert [%{"content" => [%{"text" => ^line}]}] = Jason.decode!(payload)["input"]
    assert has_element?(view, "button[phx-value-mode=ai][aria-pressed=true]")
    render_submit(view, "submit", %{"text" => line, "ask" => "meal"})
    refute_received {:request, _, _, _, _}
    say(view, "una mela")
    assert has_element?(view, @ask)
    assert has_element?(view, "#capito-0", "Mela")
    refute has_element?(view, "button[phx-value-mode=ai]")
  end

  @tag :curated_catalog
  test "a refused, empty or partly invalid estimate keeps all the local rows usable", %{
    conn: conn
  } do
    ready()
    before = Kitchen.load(:home)
    text = "una pizza e una birra"

    for reply <- [
          {:ok, 429, ""},
          FakeAi.answer(%{"foods" => []}),
          FakeAi.answer(%{"foods" => List.duplicate(@snack, 7)}),
          FakeAi.answer(%{"foods" => [@snack, %{@snack | "serving" => nil}]}),
          FakeAi.answer(%{"foods" => [%{@snack | "low" => 120}]}),
          FakeAi.answer(%{"foods" => [%{@snack | "protein" => 200}]})
        ] do
      FakeAi.simulate(reply)
      view = conn |> open() |> say(text)
      ask(view, text)
      render_async(view, 5_000)
      assert has_element?(view, "[data-toast=error]")
      assert has_element?(view, "#capito-0", "Pizza")
      assert has_element?(view, "#capito-1", "Birra")
      assert has_element?(view, "button[phx-click=add]:not([disabled])")
      assert has_element?(view, @ask <> ":not([disabled])")
    end

    assert Kitchen.load(:home) == before
  end

  @tag :curated_catalog
  test "a stale save cannot replace a dinner already logged on another device", %{
    conn: conn,
    today: today
  } do
    ready()
    FakeAi.simulate(FakeAi.answer(%{"foods" => [@snack]}))
    text = "a cena una piadina"
    view = conn |> open() |> say(text)
    view |> element("button[phx-value-slot=dinner]") |> render_click()
    ask(view, text)
    render_async(view, 5_000)
    assert has_element?(view, @dinner)
    doc = Kitchen.load(:home)
    week = Kitchen.week_id(today)
    dinner = Kitchen.key({Date.day_of_week(today) - 1, "dinner"})
    other_body = put_in(doc.body, ["weeks", week, "meals", dinner, "done"], true)
    {:ok, other} = Kitchen.save(doc, other_body)
    view |> element("button[phx-click=add]") |> render_click()
    assert render(view) =~ "altro dispositivo"
    refute has_element?(view, "button[phx-value-slot=dinner]")
    assert has_element?(view, @extra)
    assert Kitchen.load(:home) == other
    {:ok, result, _} = add(view, conn)
    assert has_element?(result, ".row small", "Stima AI")
    assert [%{"slot" => nil, "source" => "stima AI"}] = Extras.on(body(), today)
    assert Kitchens.meal(body(), today, "dinner") == Kitchens.meal(other_body, today, "dinner")
    assert_received {:request, _, _, _, _}
    refute_received {:request, _, _, _, _}
  end

  @tag :curated_catalog
  test "a sentence is not saved over a change made elsewhere", %{conn: conn, today: today} do
    ready()
    view = conn |> open() |> say("un gelato")
    view |> element("button[phx-value-slot=extra]") |> render_click()
    doc = Kitchen.load(:home)
    {:ok, other} = Kitchen.save(doc, put_in(doc.body, ["stock", "riso"], 100))
    view |> element("button[phx-click=add]") |> render_click()
    assert render(view) =~ "altro dispositivo"
    assert Kitchen.load(:home) == other
    # The sentence is still there: a second tap is enough.
    {:ok, _, _} = add(view, conn)
    assert [_] = Extras.on(body(), today)
    assert body()["stock"]["riso"] == 100
  end

  @tag :curated_catalog
  test "the address can carry the sentence, the day and the meal", %{conn: conn, today: today} do
    ready()
    day = Date.add(today, -2)
    view = open(conn, "?testo=una+piadina&giorno=#{day}&pasto=lunch")
    assert has_element?(view, "[id^=capito]", "iadina")
    assert has_element?(view, "button[phx-value-slot=lunch][aria-pressed=true]")
    {:ok, _, _} = add(view, conn)
    assert [%{"slot" => "lunch"}] = Extras.on(body(), day)
  end

  defp scan(view, code) do
    view |> element("#capito-0 button[phx-click=scan]") |> render_click()
    view |> form("#codice", code: code) |> render_submit()
  end

  defp answer(view, result) do
    [job] = Repo.all(Oban.Job)
    assert job.args["code"] == "80417927"
    topic = job.args["topic"]
    Phoenix.PubSub.broadcast(Dispensa.PubSub, topic, {:preview, topic, result})
    render(view)
  end

  test "a packaged food missing from the catalogue is found by its barcode and logged", %{
    conn: conn,
    today: today
  } do
    ready()
    view = open(conn)
    say(view, "2 focaccelle")
    assert has_element?(view, "#capito-0", "Focaccia")
    assert scan(view, "80417928") =~ "Controlla le cifre"
    view |> form("#codice", code: "80417927") |> render_submit()

    draft =
      Dispensa.Barcode.draft(
        %{
          "product_name" => "Focaccelle",
          "brands" => "Marca di prova",
          "quantity" => "33 g",
          "ingredients_text_it" => "farina di grano tenero, emulsionanti",
          "ingredients_analysis_tags" => ["en:vegan-status-unknown"],
          "nutriments" => %{
            "energy-kcal_100g" => 346,
            "proteins_100g" => 7.5,
            "carbohydrates_100g" => 40.6,
            "fat_100g" => 16.2,
            "salt_100g" => 2.025
          }
        },
        "80417927"
      )

    answer(view, {:ok, draft})
    assert has_element?(view, "#trovato", "Origine incerta")
    assert has_element?(view, "#trovato input[name=qty][value='66']")
    # Looking it up saves nothing.
    assert body()["foods"] in [nil, %{}]

    view |> form("#trovato") |> render_submit()
    assert has_element?(view, "#capito-0", "Focaccelle")
    assert has_element?(view, "#capito-0", "228 kcal")

    assert [{id, %{"barcode" => "80417927", "manual_only" => true, "salt" => 2.025}}] =
             Map.to_list(body()["foods"])

    add(view, conn)
    assert [%{"food" => ^id, "qty" => 66}] = Extras.on(body(), today)

    # From now on its name is enough, and the code opens it without a lookup.
    view = open(conn)
    say(view, "una focaccella")
    say(view, "focaccelle")
    assert has_element?(view, "#capito-0", "114 kcal")
    say(view, "80417927")
    assert has_element?(view, "#capito-0", "Focaccelle")
  end

  test "a failed or incomplete lookup leaves the other ways open", %{conn: conn} do
    ready()
    view = open(conn)
    say(view, "80417927")
    assert has_element?(view, "#capito-0 button[phx-click=by-hand]")
    scan(view, "80417927")
    assert has_element?(view, "#codice button[disabled]")
    assert answer(view, {:error, "Prodotto assente su Open Food Facts."}) =~ "Prodotto assente"
    refute has_element?(view, "#trovato")
    assert has_element?(view, "#codice button:not([disabled])", "Cerca")

    # A late answer to an old sentence changes nothing.
    say(view, "pizza")
    refute answer(view, {:ok, %{"name" => "Altro"}}) =~ "Altro prodotto"
    refute has_element?(view, "#trovato")
  end

  test "a code already in the catalogue needs no lookup", %{conn: conn} do
    ready()
    view = open(conn)
    say(view, "seitan sconosciutissimo")
    scan(view, "8001300610816")
    assert Repo.all(Oban.Job) == []
    assert has_element?(view, "#capito-0", "Tofu")
  end

  test "a purchase with no weight on the pack asks for the grams", %{conn: conn} do
    ready()
    view = open(conn)
    say(view, "comprato 2 zurkaburka")
    scan(view, "4056489255963")
    assert has_element?(view, "#capito-0", "quantità in grammi, poi ridammi il codice")
    refute has_element?(view, "button[phx-click=add]")

    say(view, "comprato 300 g di zurkaburka")
    scan(view, "4056489255963")
    {:ok, _, _} = add(view, conn)
    assert body()["stock"] == %{"ld-olive-verdi" => 300}
  end

  @tag :curated_catalog
  test "a food that was not eaten, and half a meal, are said as they are", %{conn: conn} do
    ready()
    view = open(conn)

    html = view |> say("non ho mangiato il pane") |> render()
    assert html =~ "«non ho mangiato il pane»"
    assert html =~ "non serve segnarlo"
    refute html =~ "Aggiungi</button>"

    assert view |> say("ho mangiato metà del pranzo") |> render() =~ "Mangiato in parte (50%)"
  end
end
