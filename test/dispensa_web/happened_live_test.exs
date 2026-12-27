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

  # Sentence | expected diary entries in order (name prefixes). An empty
  # expectation must leave the diary untouched. Every example uses fresh stock.
  @sentences """
  A colazione un caffè senza zucchero|Caffè
  A colazione un caffè non zuccherato|Caffè
  A colazione un caffè con due cucchiaini di zucchero|Caffè,Zucchero
  A colazione un tè senza zucchero e due biscotti|Tè,Biscotti
  A merenda uno yogurt con 40 g di avena|Yogurt,Avena
  A merenda uno yogurt con 40g d’avena|Yogurt,Avena
  A merenda 40 g di avena con uno yogurt|Avena,Yogurt
  A merenda uno yogurt con avena 40 g e 10 g di noci|Yogurt,Avena,Noci
  A merenda uno yogurt con 0,04 kg di avena|Yogurt,Avena
  A merenda uno yogurt con 40 grammi di avena|Yogurt,Avena
  A pranzo 100 g di tofu con 200 g di zucchine|Tofu,Verdure
  A pranzo 200 g di zucchine con 100 g di tofu|Verdure,Tofu
  A pranzo 100g tofu + 200g zucchine|Tofu,Verdure
  A pranzo 100 g di tofu e 200 g di zucchine|Tofu,Verdure
  A pranzo tofu 100 g, zucchine 200 g|Tofu,Verdure
  A pranzo 100 g di tofu con 200 g di zucchine e 10 g di olio|Tofu,Verdure,Olio
  A pranzo 100 g di tofu con 200 g di zucchine e 10 ml di olio|Tofu,Verdure,Olio
  A pranzo riso con 80 g di tofu e 50 g di broccoli|Riso,Tofu,Verdure
  A pranzo riso con 80 g di tofu, 50 g di broccoli|Riso,Tofu,Verdure
  A pranzo riso con 80 g di tofu con 50 g di broccoli|Riso,Tofu,Verdure
  A cena una pizza con broccoli|Pizza,Verdure
  A cena una pizza coi broccoli|Pizza,Verdure
  A cena una pizza con broccoli e funghi|Pizza,Verdure,Verdure
  A cena una pizza con broccoli e 50 g di funghi|Pizza,Verdure,Verdure
  A cena una pizza con pomodoro e mozzarella|Pizza
  A cena una pizza con mozzarella e pomodoro|Pizza
  A cena una pizza con pomodoro e mozzarella extra|Pizza,Mozzarella
  A cena una pizza con doppia mozzarella|Pizza,Mozzarella
  A cena una pizza con 50 g di mozzarella|Pizza,Mozzarella
  A cena una pizza margherita con 50 g di mozzarella|Pizza,Mozzarella
  A cena una pizza ai quattro formaggi|Pizza ai quattro
  A cena una pizza ai 4 formaggi|Pizza ai quattro
  A cena due pizze ai quattro formaggi|Pizza ai quattro
  A cena mezza pizza ai quattro formaggi|Pizza ai quattro
  A cena mezza pizza con 100 g di funghi|Pizza,Verdure
  A cena una pizza senza mozzarella con funghi|Pizza vegana,Verdure
  A cena una pizza con funghi senza mozzarella|Pizza vegana,Verdure
  A cena una pizza con funghi ma senza mozzarella|Pizza vegana,Verdure
  A cena una pizza con funghi e senza mozzarella|Pizza vegana,Verdure
  A cena una pizza senza mozzarella e senza funghi|Pizza vegana
  A cena una pizza senza funghi e olive|Pizza
  A cena una pizza senza funghi né olive|Pizza
  A cena una pizza ma non le patatine|Pizza
  A cena una pizza e non le patatine|Pizza
  A cena una pizza ma non le patatine né la birra|Pizza
  A cena non ho mangiato la pizza ma ho mangiato un panino|Panino
  A cena non ho mangiato la pizza, ho mangiato un panino|Panino
  A cena non ho mangiato la pizza e ho bevuto un tè|Tè
  A cena niente pizza, solo una birra|Birra
  A cena ho mangiato tutto tranne la pizza|
  A pranzo pasta al pesto con 100 g di broccoli|Pasta al pesto,Verdure
  A pranzo 100 g di pasta al pesto con 50 g di broccoli|Pasta al pesto,Verdure
  A pranzo pasta con 100 g di pomodoro|Pasta cotta,Pomodoro
  A pranzo pasta con 150 g di ceci|Pasta cotta,Legumi
  A pranzo riso con 200 g di lenticchie|Riso,Legumi
  A pranzo pasta con 20 g di pesto|Pasta cotta,Pesto
  A pranzo pasta al pomodoro con 10 g di olio|Pasta al pomodoro,Olio
  A pranzo pasta al pomodoro con 10 g di olio extra|Pasta al pomodoro,Olio
  A pranzo pasta con pomodoro e basilico|Pasta al pomodoro
  A pranzo pasta con basilico e pomodoro|Pasta al pomodoro
  A merenda un frullato con fragole e banana|Frullato
  A merenda un frullato con banana e fragole e mirtilli|Frullato
  A merenda un frullato con 100 g di fragole e 100 g di banana|Fragole,Banana
  A merenda un frullato di banana e fragole|Frullato
  A cena pizza con zurkaburka|Pizza
  A cena pizza con broccoli e zurkaburka|Pizza,Verdure
  A cena pizza con broccoli zurkaburka|Pizza,Verdure
  A cena una pizza e una birra da 33 cl|Pizza,Birra
  Ieri a cena una pizza e oggi a pranzo un panino|separate
  A colazione un caffè e a merenda una mela|separate
  A pranzo un panino e a cena una pizza|separate
  A cena una pizza e a pranzo un panino|separate
  A merenda una confezione intera di 8003180000138|Bevanda
  A merenda mezza confezione di 8003180000138|Bevanda
  A merenda 250 ml di 8003180000138 con 30 g di avena|Bevanda,Avena
  A merenda 250 ml di 8003180000138 e 30 g di avena|Bevanda,Avena
  A merenda 250 ml di 8003180000138, 30 g di avena|Bevanda,Avena
  A merenda 30 g di avena con 250 ml di 8003180000138|Avena,Bevanda
  A merenda non ho bevuto 8003180000138|
  A merenda ho bevuto un tè ma non 8003180000138|Tè
  """

  for example <- String.split(@sentences, "\n", trim: true) do
    [sentence, names] = String.split(example, "|")

    test "meal entry: #{sentence}", %{conn: conn, today: today} do
      id = "off-8003180000138"
      ready(&put_in(&1, ["stock", id], 1000))
      before = body()
      view = conn |> open() |> say(unquote(sentence))
      assert body() == before

      verify_meal(view, conn, today, before, unquote(names))
    end
  end

  defp verify_meal(view, conn, today, before, names) do
    case names do
      "separate" ->
        assert has_element?(view, "[role=alert]", "un pasto alla volta")
        refute has_element?(view, "button[phx-click=add]")
        render_click(view, "add")
        assert body() == before

      "" ->
        refute has_element?(view, "button[phx-click=add]")

      _ ->
        id = "off-8003180000138"
        {:ok, result, _} = add(view, conn)
        entries = Extras.on(body(), today)
        expected = String.split(names, ",")
        assert length(entries) == length(expected)

        for {entry, prefix} <- Enum.zip(entries, expected) do
          assert String.starts_with?(entry["name"], prefix)
        end

        if length(entries) == 2 and "Bevanda" in expected do
          assert body()["stock"][id] == 750
          assert Enum.sort(Enum.map(entries, & &1["amount"])) == ["250 ml", "30 g"]
        end

        result |> element("button[phx-click=undo]") |> render_click()
        assert body() == before
    end
  end

  test "unusual doses are flagged and the hint follows edits", %{conn: conn} do
    ready()
    view = conn |> open() |> say("7500 ml di 8003180000138")
    assert has_element?(view, "[role=alert]", "Quantità insolita")
    say(view, "250 ml di 8003180000138")
    refute has_element?(view, "[role=alert]", "Quantità insolita")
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
    assert has_element?(view, "[role=status]", "898 kcal")
    assert has_element?(view, "[phx-click=add]", "Salva per dopo")
    click(view, "[phx-value-state=now]")
    view |> element("#capito-1 button[phx-click=remove-food]") |> render_click()
    assert has_element?(view, "[role=status]", "850 kcal")
    view |> element("button[phx-click=undo-remove]") |> render_click()
    {:ok, _, _} = add(view, conn)

    assert [%{"slot" => "dinner", "kcal" => 850}, %{"slot" => "dinner", "kcal" => 48}] =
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
  test "a removed estimate can be restored and survives appending another food", %{
    conn: conn
  } do
    ready()
    view = conn |> open() |> say("A merenda un gelato")
    view |> element("button[phx-click=details]") |> render_click()
    assert has_element?(view, "#food-details", "Stima")
    view |> element("#food-details .close") |> render_click()
    refute has_element?(view, "#food-details")
    view |> element("button[phx-value-slot=extra]") |> render_click()
    view |> element("button[phx-click=remove-food]") |> render_click()
    refute has_element?(view, "button[phx-click=add]")
    view |> element("button[phx-click=undo-remove]") |> render_click()
    assert has_element?(view, @extra)
    view |> element("button[phx-click=remove-food]") |> render_click()
    say(view, "A merenda un gelato e una pizza")
    refute has_element?(view, "#capito-0")
    assert has_element?(view, "#capito-1", "Pizza")
    view |> element("button[phx-click=undo-remove]") |> render_click()
    assert has_element?(view, "#capito-0", "Gelato")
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
    assert has_element?(view, "#capito-0 .food-info", "Crostini")
    assert has_element?(view, "#capito-0 .edit-dose", "20 g")
    assert has_element?(view, "#capito-1 .food-info", "Crema di ceci")
    assert has_element?(view, "#capito-1 .edit-dose", "8 g")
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
    assert has_element?(view, "#capito-0 .food-info", "Crostini")
    assert has_element?(view, "#capito-0 .edit-dose", "10 g")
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

  defp click(view, selector), do: view |> element(selector) |> render_click()

  defp choose(view, query, key) do
    view |> form("#meal-search", query: query) |> render_change()
    click(view, ~s|#meal-picker [phx-value-key="#{key}"]|)
  end

  @tag :curated_catalog
  test "change, add and reorder without losing manual portions or logging the original", %{
    conn: conn,
    today: today
  } do
    ready()
    view = conn |> open() |> say("a cena pizza e birra")
    click(view, "#capito-0 [phx-click=details]")
    assert has_element?(view, "#food-details", "pomodoro, mozzarella")
    click(view, "#food-details [phx-click=pick]")
    choose(view, "marinara", "common:Pizza marinara")
    click(view, "#capito-1 [phx-click=portion]")
    view |> form("#meal-dose", qty: "250", unit: "ml") |> render_change()
    assert has_element?(view, "#meal-dose [role=status]", "106 kcal")
    view |> form("#meal-dose", qty: "250", unit: "ml") |> render_submit()
    click(view, ".meal-add [phx-click=pick]")
    choose(view, "banana", "common:Banana")
    say(view, "a cena pizza e mela e birra")
    assert has_element?(view, "#capito-0", "Pizza marinara")
    assert has_element?(view, "#capito-2", "250 ml")
    assert has_element?(view, "#meal-impact", "Giornata con il menù")
    assert has_element?(view, ".meal-confirm", "Sostituisci cena")
    assert Extras.on(body(), today) == []
    {:ok, _, _} = add(view, conn)

    assert [
             %{"name" => "Pizza marinara"},
             %{"name" => "Mela"},
             %{"name" => "Birra", "kcal" => 106},
             %{"name" => "Banana"}
           ] = Extras.on(body(), today)
  end

  test "start from an empty sentence, find an exact barcode and change a package", %{
    conn: conn,
    today: today
  } do
    id = "off-8003180000138"
    ready(&put_in(&1, ["stock", id], 1000))
    view = open(conn)
    click(view, "#composer [phx-click=pick]")
    view |> form("#meal-search", query: "zxxyyzz") |> render_change()
    assert has_element?(view, "#meal-picker", "Nessun alimento trovato")
    choose(view, "8003180000138", "product:" <> id)
    click(view, "[phx-click=portion]")
    view |> form("#meal-dose", qty: "0", unit: "ml") |> render_submit()
    assert has_element?(view, "#meal-dose [role=alert]")
    click(view, "[phx-value-unit=pack][phx-value-qty='0.5']")
    assert has_element?(view, "#meal-stock", "1000 → 750 ml")
    click(view, "[phx-click=stock-all]")
    assert has_element?(view, "#meal-stock", "1000 → 1000 ml")
    assert body()["stock"][id] == 1000
    {:ok, _, _} = add(view, conn)
    assert [%{"qty" => 250, "food" => ^id} = entry] = Extras.on(body(), today)
    refute entry["used"]
    assert body()["stock"][id] == 1000
  end

  test "stock projections use the remaining quantity and opt outs survive undo", %{
    conn: conn,
    today: today
  } do
    id = "off-8003180000138"
    ready(&put_in(&1, ["stock", id], 400))
    view = conn |> open() |> say("300 ml di 8003180000138 e 250 ml di 8003180000138")
    assert has_element?(view, "#meal-stock", "400 → 100 ml")
    assert has_element?(view, "#meal-stock", "100 → 0 ml")
    click(view, "[phx-click=stock-row][phx-value-row='0']")
    assert has_element?(view, "#meal-stock", "400 → 150 ml")
    {:ok, result, _} = add(view, conn)
    assert [%{"qty" => 300} = first, %{"used" => 250}] = Extras.on(body(), today)
    refute first["used"]
    assert body()["stock"][id] == 150
    click(result, "[phx-click=undo]")
    assert body()["stock"][id] == 400
  end

  test "the picker resolves an unknown, respects eating out and a custom day", %{
    conn: conn,
    today: today
  } do
    id = "off-8003180000138"
    ready(&put_in(&1, ["stock", id], 1000))
    view = conn |> open() |> say("a cena fuori, zurkaburka")
    click(view, "#capito-1 [phx-click=pick]")
    choose(view, "8003180000138", "product:" <> id)
    refute has_element?(view, "#meal-stock")
    day = Date.add(today, -4)
    view |> form("#meal-date", date: Date.to_iso8601(day)) |> render_change()
    {:ok, _, _} = add(view, conn)
    assert [%{"source" => "scheda"}] = Extras.on(body(), day)
    assert body()["stock"][id] == 1000
  end

  @tag :curated_catalog
  test "balancing is a separate, dismissible preview and a single undoable save", %{
    conn: conn,
    today: today
  } do
    ready()
    before = body()
    view = conn |> open() |> say("due pizze")
    click(view, "[phx-value-slot=extra]")
    click(view, "[phx-click=balance]")
    render_async(view, 30_000)
    assert body() == before

    assert has_element?(view, "#meal-balance")
    click(view, "#meal-balance .close")
    refute has_element?(view, "#meal-balance")
    assert body() == before
    click(view, "[phx-click=balance]")
    render_async(view, 30_000)
    {:ok, result, _} = click(view, "[phx-click=confirm-balance]") |> follow_redirect(conn)
    assert [_] = Extras.on(body(), today)
    click(result, "button[phx-click=undo]")
    assert body() == before
  end
end
