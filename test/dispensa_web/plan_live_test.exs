defmodule DispensaWeb.PlanLiveTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Consultation, Kitchen, Kitchens, Plan}
  @endpoint DispensaWeb.Endpoint

  setup do: Kitchens.isolated_live()

  defp body(scope), do: Kitchen.load(scope).body

  defp open(conn, query \\ "") do
    {:ok, view, _} = live(conn, "/piano" <> query)
    view
  end

  defp fields(changes \\ %{}),
    do:
      Kitchens.fields()
      |> Map.merge(changes)
      |> Map.new(fn {key, value} -> {key, to_string(value)} end)

  @agreed %{
    "agreed" => "yes",
    "kcal" => "2000",
    "protein" => "100",
    "carbs" => "250",
    "fat" => "66"
  }

  test "vegetable exclusions survive the manual preview", %{scope: scope, conn: conn} do
    view = open(conn)

    view
    |> form("#piano-form", Map.put(fields(), "excluded_greens", ["frozen"]))
    |> render_submit()

    assert render(view) =~ "Verdure escluse"
    assert body(scope)["plan"] == nil
    view |> element("button[phx-click=accept]") |> render_click()
    assert body(scope)["plan"]["excluded_greens"] == ["frozen"]
  end

  test "a plan by hand starts from a cautious estimate and is shown before it counts", %{
    scope: scope,
    conn: conn
  } do
    view = open(conn)
    assert has_element?(view, "h1", "Il tuo piano, a mano")
    view |> form("#piano-form", fields()) |> render_submit()
    assert has_element?(view, "h1", "Ecco il piano")
    assert body(scope)["plan"] == nil
    view |> element("button[phx-click=back-to-form]") |> render_click()
    # What was typed is still there.
    assert has_element?(view, "#piano-form input[name=age][value='38']")
    view |> form("#piano-form", fields()) |> render_submit()

    assert {:error, {:live_redirect, %{to: "/settimana?piano=nuovo"}}} =
             view |> element("button[phx-click=accept]") |> render_click()

    {:ok, limits} = Plan.limits(Kitchens.fields())
    assert body(scope)["plan"]["kcal"] == limits["punto_di_partenza"]["kcal"]
    assert body(scope)["plan"]["source"] == "manuale"
    # No model was asked and no conversation was opened.
    refute Consultation.load(scope).body["consent_on"]
  end

  test "people outside the estimate are sent to a professional, not given a number", %{
    scope: scope,
    conn: conn
  } do
    for changes <- [%{"age" => 17}, %{"age" => 65}, %{"age" => "18,9"}, %{"weight" => 48}] do
      view = open(conn)
      view |> form("#piano-form", fields(changes)) |> render_submit()
      refute has_element?(view, "h1", "Ecco il piano")
      assert has_element?(view, "[data-toast=error]")
      render_click(view, "accept")
      assert body(scope)["plan"] == nil
    end
  end

  defp caution(scope) do
    talk = Consultation.load(scope)
    {:ok, _} = Consultation.save(talk, Map.put(talk.body, "caution", true))
  end

  test "after a caution only the values agreed with a professional are left", %{
    scope: scope,
    conn: conn
  } do
    caution(scope)

    for query <- ["", "?modifica=mano", "?modifica=concordati"] do
      view = open(conn, query)
      assert has_element?(view, "h1", "Valori concordati")
      assert has_element?(view, ".caution", "medico o un professionista")
      refute has_element?(view, "a[href='/piano?modifica=mano']")
      render_click(view, "draft-plan", fields())
      refute has_element?(view, "h1", "Ecco il piano")
    end

    view = open(conn)
    view |> form("#piano-form", @agreed) |> render_submit()
    view |> element("button[phx-click=accept]") |> render_click()
    assert body(scope)["plan"]["source"] == "concordato"

    view = open(conn)
    assert has_element?(view, "h1", "Il piano")
    refute has_element?(view, "a[href='/piano?modifica=mano']")
  end

  test "an estimate on the screen is worth nothing after a caution", %{scope: scope, conn: conn} do
    view = open(conn)
    view |> form("#piano-form", fields()) |> render_submit()
    assert has_element?(view, "h1", "Ecco il piano")
    caution(scope)
    view |> element("button[phx-click=accept]") |> render_click()
    assert body(scope)["plan"] == nil
    assert has_element?(view, "h1", "Valori concordati")
    render_click(view, "accept")
    assert body(scope)["plan"] == nil
  end

  test "values agreed elsewhere are used as they are, when they add up", %{
    scope: scope,
    conn: conn
  } do
    view = open(conn, "?modifica=concordati")

    for {changes, message} <- [
          {%{"fat" => "10"}, "non tornano"},
          {%{"carbs" => ""}, "quattro valori"},
          {%{"kcal" => "100"}, "quattro valori"}
        ] do
      render_submit(view, "draft-plan", Map.merge(@agreed, changes))
      assert has_element?(view, "[data-toast=error]", message)
    end

    render_submit(view, "draft-plan", Map.delete(@agreed, "agreed"))
    assert has_element?(view, "[data-toast=error]", "Conferma")

    render_submit(view, "draft-plan", @agreed)
    assert has_element?(view, "h1", "Ecco il piano")
    view |> element("button[phx-click=accept]") |> render_click()
    assert %{"kcal" => 2000, "protein" => 100, "source" => "concordato"} = body(scope)["plan"]
    assert body(scope)["targets"]["fat"] == 66
  end

  test "changing one habit keeps the rest of the plan and the meals already logged", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    key = Kitchen.key({Date.day_of_week(today) - 1, "lunch"})
    week = Kitchen.week_id(today)

    Kitchens.ready(
      scope,
      &(&1 |> Kitchens.with_menu() |> put_in(["weeks", week, "meals", key, "done"], true))
    )

    before = body(scope)
    view = open(conn)
    assert has_element?(view, "h1", "Il piano")
    assert render(view) =~ "Deciso con il consulente"
    view |> element("a[href='/piano?modifica=mano']") |> render_click()

    view
    |> form("#piano-form", %{"weekday_times" => %{"dinner" => "15"}})
    |> render_submit()

    view |> element("button[phx-click=accept]") |> render_click()
    assert body(scope)["plan"]["weekday_times"]["dinner"] == "15"
    assert body(scope)["plan"]["stores"] == before["plan"]["stores"]
    assert Kitchens.meal(body(scope), today, "lunch") == Kitchens.meal(before, today, "lunch")

    past = Kitchen.week_id(Date.add(today, -7))
    assert Kitchen.meals(body(scope), past) == Kitchen.meals(before, past)
    assert has_element?(open(conn), "section", "Piani precedenti")
  end

  test "a plan is not saved over a change made elsewhere", %{scope: scope, conn: conn} do
    Kitchens.ready(scope)
    view = open(conn, "?modifica=mano")
    view |> form("#piano-form") |> render_submit()
    doc = Kitchen.load(scope)
    {:ok, other} = Kitchen.save(doc, put_in(doc.body, ["stock", "riso"], 100))
    view |> element("button[phx-click=accept]") |> render_click()
    assert render(view) =~ "altro dispositivo"
    assert Kitchen.load(scope) == other
  end

  test "erasing personal data keeps the plan, the diary and the pantry", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    Kitchens.ready(scope, fn body ->
      body
      |> Kitchens.with_menu()
      |> Map.put("stock", %{"riso" => 500})
      |> Map.put("progress", %{Date.to_iso8601(today) => %{"weight" => 78.4}})
    end)

    before = body(scope)
    view = open(conn)
    view |> element("button[phx-value-name=erase]") |> render_click()
    view |> element("#elimina button[phx-click=erase]") |> render_click()
    now = body(scope)
    refute now["profile"]
    refute now["progress"]
    assert now["plan"]["kcal"] == before["plan"]["kcal"]
    assert now["plan"]["why"] == ""
    assert now["stock"] == before["stock"]
    assert now["weeks"] == before["weeks"]
    # Every page still opens without them.
    for path <- ~w(/ /andamento /piano /spesa), do: assert({:ok, _, _} = live(conn, path))
  end
end
