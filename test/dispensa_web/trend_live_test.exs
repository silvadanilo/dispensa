defmodule DispensaWeb.TrendLiveTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Kitchen, Kitchens, Planner}
  @endpoint DispensaWeb.Endpoint

  setup do: Kitchens.isolated_live()

  defp body(scope), do: Kitchen.load(scope).body

  defp ready(scope, change \\ & &1),
    do: Kitchens.ready(scope, &(&1 |> Kitchens.with_menu() |> change.()))

  defp open(conn) do
    {:ok, view, _} = live(conn, "/andamento")
    view
  end

  # A weight every other day, moving by `weekly` kg a week.
  defp weigh(body, today, weekly, days \\ 28) do
    progress =
      for i <- 0..(days - 1)//2, into: %{} do
        {Date.to_iso8601(Date.add(today, -i)),
         %{"weight" => Float.round(79.6 - weekly * i / 7, 1)}}
      end

    Map.put(body, "progress", progress)
  end

  # Four weeks of meals, all logged as eaten.
  defp diary(body, today) do
    body = body |> Kitchens.with_menu(Date.add(today, -21)) |> Kitchens.with_menu(today)

    for i <- 1..27, date = Date.add(today, -i), slot <- Kitchen.slots(), reduce: body do
      body ->
        key = Kitchen.key({Date.day_of_week(date) - 1, slot})
        put_in(body, ["weeks", Kitchen.week_id(date), "meals", key, "done"], true)
    end
  end

  defp eaten(body, today) do
    foods = Dispensa.Discovery.current().foods
    recipes = Map.merge(Kitchen.catalog("recipes"), body["recipes"])

    for slot <- Kitchen.slots(), reduce: 0 do
      sum ->
        meal = Kitchens.meal(body, Date.add(today, -1), slot)
        sum + Planner.totals(foods, Kitchen.items(meal, recipes)).kcal
    end
  end

  test "the plan works without a scale and says what the dishes bring", %{
    scope: scope,
    conn: conn
  } do
    ready(scope)
    view = open(conn)
    assert has_element?(view, "h1", "Come sta andando")
    refute has_element?(view, "#peso")
    assert has_element?(view, "section[aria-label=Medie]", "Nei piatti dei prossimi giorni")
    assert has_element?(view, "section[aria-label=Medie] .stat", "di proteine su 145")
    assert has_element?(view, ".plan-now", "Per perdere peso piano, deciso nella consulenza")
    assert has_element?(view, ".plan-now", "vitamina B12")
    assert render(view) =~ "mi servono sei misure"
  end

  test "a weight is checked, saved for today and can be taken back", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    view = open(conn)
    iso = Date.to_iso8601(today)

    for bad <- ["", "abc", "12", "900"] do
      view |> form("#peso-form", weight: bad) |> render_submit()
      assert has_element?(view, "[data-toast=error]")
      assert (body(scope)["progress"] || %{}) == %{}
    end

    view |> element("button[phx-click=feelings]") |> render_click()
    view |> form("#peso-form", weight: "78,1", hunger: "high") |> render_submit()
    assert %{"weight" => 78.1, "hunger" => "high"} = body(scope)["progress"][iso]
    view |> element("button[phx-click=undo]") |> render_click()
    assert (body(scope)["progress"] || %{}) == %{}

    view |> form("#peso-form", weight: "78,1") |> render_submit()
    assert has_element?(view, "h1", "Raccolgo le prime misure")
    # A slip is removed from the list, the rest of the day stays.
    view |> element("button[phx-click=forget][phx-value-day='#{iso}']") |> render_click()
    refute body(scope)["progress"][iso]["weight"]
  end

  test "the chart shows the readings and the line underneath", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope, &weigh(&1, today, -0.4))
    view = open(conn)
    assert has_element?(view, "h1", "Cali piano, nella direzione giusta")
    assert has_element?(view, "header", "0,4 kg in meno a settimana")
    html = view |> render() |> LazyHTML.from_document()
    assert html |> LazyHTML.query("#peso circle.reading") |> Enum.count() == 14
    assert [points] = html |> LazyHTML.query("#peso") |> LazyHTML.attribute("data-points")
    assert length(Jason.decode!(points)) == 14
  end

  test "one correction at a time, within the limits, only with a yes", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    # The person eats what the menus say and the weight does not move.
    ready(scope, &(&1 |> diary(today) |> weigh(today, 0)))
    before = body(scope)
    view = open(conn)
    assert has_element?(view, "h1", "Il peso è fermo")

    if has_element?(view, "section[aria-label='Una proposta']") do
      view |> element("button[phx-click=proposal][phx-value-answer=no]") |> render_click()
      refute has_element?(view, "section[aria-label='Una proposta']")
      assert body(scope)["plan"]["kcal"] == before["plan"]["kcal"]
      # Refused: it stays quiet for two weeks.
      refute conn |> open() |> has_element?("section[aria-label='Una proposta']")
      view |> element("button[phx-click=undo]") |> render_click()
      view = open(conn)
      view |> element("button[phx-click=proposal][phx-value-answer=yes]") |> render_click()
      after_ = body(scope)
      assert abs(after_["plan"]["kcal"] - before["plan"]["kcal"]) in 50..150
      assert after_["targets"]["kcal"] == after_["plan"]["kcal"]
      assert after_["plan"]["protein"] == before["plan"]["protein"]
      # This week is already bought: its dishes stay.
      week = Kitchen.week_id(today)
      assert Kitchen.meals(after_, week) == Kitchen.meals(before, week)

      # The same weeks do not ask for a second step.
      for view <- [view, open(conn)] do
        refute has_element?(view, "section[aria-label='Una proposta']")
        assert render(view) =~ "L’ho appena corretto"
        render_click(view, "proposal", %{"answer" => "yes"})
        assert body(scope)["plan"] == after_["plan"]
      end
    else
      flunk("expected a correction, eaten #{round(eaten(before, today))} kcal a day")
    end
  end

  test "values agreed with a professional are never corrected here", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    agreed = &put_in(&1, ["plan", "source"], "concordato")
    ready(scope, &(&1 |> diary(today) |> weigh(today, 0) |> agreed.()))
    before = body(scope)
    view = open(conn)
    refute has_element?(view, "section[aria-label='Una proposta']")
    assert has_element?(view, "h2", "Il piano resta com’è")
    assert has_element?(view, ".plan-now", "concordato il")
    render_click(view, "proposal", %{"answer" => "yes"})
    assert body(scope)["plan"] == before["plan"]
    assert {:error, message} = Dispensa.Plan.adjust(before, 2600, today)
    assert message =~ "concordati"
  end

  test "no correction when the consultation found a caution", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope, &(&1 |> diary(today) |> weigh(today, 0)))
    before = body(scope)
    earlier = open(conn)
    assert has_element?(earlier, "section[aria-label='Una proposta']")
    talk = Dispensa.Consultation.load(scope)
    {:ok, _} = Dispensa.Consultation.save(talk, Map.put(talk.body, "caution", true))
    view = open(conn)
    refute has_element?(view, "section[aria-label='Una proposta']")
    assert render(view) =~ "con un medico o un professionista"

    # The same holds for a page that was already open with its proposal.
    earlier |> element("button[phx-click=proposal][phx-value-answer=yes]") |> render_click()
    refute has_element?(earlier, "section[aria-label='Una proposta']")
    assert body(scope) == before
  end

  test "the same four weeks lead to one energy, not to a step after another", %{
    scope: scope,
    today: today
  } do
    # Losing more than agreed: the plan has to go up, and to stop there.
    ready(scope, &(&1 |> diary(today) |> weigh(today, -0.55)))
    start = body(scope)
    foods = Dispensa.Discovery.current().foods
    recipes = Map.merge(Kitchen.catalog("recipes"), start["recipes"])
    earlier = Date.to_iso8601(Date.add(today, -14))
    gap = &(&1["plan"]["maintenance"] - &1["plan"]["kcal"])

    {last, steps} =
      Enum.reduce_while(1..10, {start, 0}, fn _, {kitchen, steps} ->
        kitchen = put_in(kitchen, ["plan", "decided_on"], earlier)

        case Dispensa.Balance.proposal(kitchen, foods, recipes, today) do
          {:change, %{delta: delta, kcal: kcal}} ->
            assert delta > 0
            {:ok, next} = Dispensa.Plan.adjust(kitchen, kcal, today)
            {:cont, {next, steps + 1}}

          {:steady, %{used: used}} ->
            assert_in_delta kitchen["plan"]["kcal"], used - gap.(start), 55
            {:halt, {kitchen, steps}}
        end
      end)

    assert steps in 1..3
    assert gap.(last) == gap.(start)
  end

  test "dishes that come back are listed and can be voted", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope, &diary(&1, today))
    view = open(conn)
    assert has_element?(view, "section[aria-label=Medie]", "Ultimi 7 giorni")
    assert has_element?(view, "section[aria-label='I tuoi piatti'] .times", "27 volte")

    [id | _] =
      view
      |> render()
      |> LazyHTML.from_document()
      |> LazyHTML.query("section[aria-label='I tuoi piatti'] .row")
      |> LazyHTML.attribute("phx-value-id")

    view
    |> element("section[aria-label='I tuoi piatti'] [phx-value-id='#{id}']")
    |> render_click()

    view |> element("#piatto .votes button[phx-value-vote='5']") |> render_click()
    assert body(scope)["recipe_ratings"][id] == 5
    assert has_element?(view, "[phx-value-id='#{id}']", "Preferito")
  end
end
