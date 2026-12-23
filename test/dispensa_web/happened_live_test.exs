defmodule DispensaWeb.HappenedLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Discovery, Extras, FakeAi, Kitchen, Kitchens, Repo}
  alias DispensaWeb.Display
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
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
    say(view, "")
    refute has_element?(view, "[id^=capito]")
    assert Kitchen.load(:home) == before
  end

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

  test "yesterday is a day like today", %{conn: conn, today: today} do
    ready()
    view = conn |> open() |> say("un gelato")
    view |> element("button[phx-value-day=yesterday]") |> render_click()
    view |> element("button[phx-value-slot=extra]") |> render_click()
    {:ok, _, _} = add(view, conn)
    assert [%{"slot" => nil}] = Extras.on(body(), Date.add(today, -1))
    assert Extras.on(body(), today) == []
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

  test "an estimate is asked only with a tap and sends only the words", %{conn: conn} do
    ready()

    answer =
      FakeAi.answer(%{
        "name" => "Zurkaburka",
        "amount" => "una porzione",
        "grams" => 300,
        "kcal" => 420,
        "protein" => 14,
        "carbs" => 60,
        "fat" => 12
      })

    FakeAi.simulate(answer)
    view = conn |> open() |> say("zurkaburka di mia zia Teresa")
    refute_received {:request, _, _, _, _}
    view |> element("button[phx-click=estimate]") |> render_click()
    render_async(view, 5_000)
    assert_received {:request, _, _, _, payload}
    text = inspect(payload, limit: :infinity, printable_limit: :infinity)
    refute text =~ "Esselunga"
    refute text =~ "79"
    assert has_element?(view, "[id^=capito]", "420") or has_element?(view, "[data-toast=error]")
  end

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

  test "the address can carry the sentence, the day and the meal", %{conn: conn, today: today} do
    ready()
    day = Date.add(today, -2)
    view = open(conn, "?testo=una+piadina&giorno=#{day}&pasto=lunch")
    assert has_element?(view, "[id^=capito]", "iadina")
    assert has_element?(view, "button[phx-value-slot=lunch][aria-pressed=true]")
    {:ok, _, _} = add(view, conn)
    assert [%{"slot" => "lunch"}] = Extras.on(body(), day)
  end
end
