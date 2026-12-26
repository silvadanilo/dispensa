defmodule DispensaWeb.TastesLiveTest do
  @moduledoc "«I tuoi gusti», and «Non mi va così» under a dish."
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Kitchen, Kitchens, Offers, Rules}
  alias DispensaWeb.Display
  @endpoint DispensaWeb.Endpoint

  setup do
    %{scope: scope, today: today} = browser = Kitchens.isolated_live()
    Kitchens.curated_catalog()
    Kitchens.ready(scope, &Kitchens.with_menu/1)
    Map.put(browser, :date, Date.add(today, 1))
  end

  defp body(scope), do: Kitchen.load(scope).body
  defp rules(scope), do: Rules.list(body(scope), Display.today_in_rome())

  defp page(conn, path) do
    {:ok, view, _} = live(conn, path)
    view
  end

  defp open(conn, date, name), do: page(conn, "/?giorno=#{date}&pasto=#{name}")

  # «Non mi va così» is with the dishes to choose.
  defp ask_not_this(view) do
    view |> element("button", "Cambia piatto") |> render_click()
    view |> element("#idee button", "Non mi va così") |> render_click()
  end

  defp not_this(view, what, feel, more \\ %{}) do
    ask_not_this(view)
    view |> form(".dislike", Map.put(more, "what", what)) |> render_submit(%{"feel" => feel})
  end

  test "a taste is added, changed and taken away", %{scope: scope, conn: conn, date: date} do
    view = page(conn, "/gusti")
    assert render(view) =~ "Aggiungi un gusto"
    view |> element("button", "Aggiungi un gusto") |> render_click()
    refute has_element?(view, "legend", "Fatto come?")

    pick = &(view |> form("#nuovo-gusto") |> render_change(&1))
    pick.(%{"_target" => ["about"], "about" => "tofu"})
    assert has_element?(view, "legend", "Fatto come?")
    pick.(%{"_target" => ["shape"], "about" => "tofu", "shape" => "cubetti", "slot" => "lunch"})
    view |> form("#nuovo-gusto") |> render_submit(%{"feel" => "less"})

    assert [%{"about" => "tofu", "form" => "cubetti", "slot" => "lunch", "feel" => "less"}] =
             rules(scope)

    assert has_element?(view, ".row b", "Tofu a cubetti a pranzo")
    assert has_element?(view, "button", "Rifai i prossimi pasti")
    assert Kitchens.meal(body(scope), date, "lunch")

    view |> element(".row", "Tofu a cubetti a pranzo") |> render_click()
    html = view |> element("#gusto button", "Mai") |> render_click()
    assert html =~ "Cambio i prossimi piatti."
    assert [%{"feel" => "never"}] = rules(scope)
    render_async(view, 60_000)

    foods = Dispensa.Discovery.current().foods
    items = Kitchens.meal(body(scope), date, "lunch")["items"]
    refute Rules.refuses?(body(scope), %{}, items, {date, "lunch"}, foods)

    view |> element(".row", "Tofu a cubetti a pranzo") |> render_click()
    view |> element("#gusto button", "Togli questo gusto") |> render_click()
    assert rules(scope) == []
  end

  test "a kind of the long list, then a common one", %{scope: scope, conn: conn} do
    view = page(conn, "/gusti")
    view |> element("button", "Aggiungi un gusto") |> render_click()
    pick = &(view |> form("#nuovo-gusto") |> render_change(&1))
    pick.(%{"_target" => ["other"], "other" => "zucca"})
    pick.(%{"_target" => ["about"], "about" => "riso", "other" => "zucca"})
    view |> form("#nuovo-gusto") |> render_submit(%{"feel" => "curious"})
    assert [%{"about" => "riso", "feel" => "curious"}] = rules(scope)
  end

  test "sweets and novelty are optional and start from nothing", %{scope: scope, conn: conn} do
    view = page(conn, "/gusti")
    assert has_element?(view, "[aria-labelledby=dolci] [aria-pressed=true]", "Come viene")
    refute has_element?(view, "button", "Dopo cena")

    view |> element("button", "3-4 giorni") |> render_click()
    view |> element("button", "Dopo cena") |> render_click()
    view |> element("button", "Poche") |> render_click()
    assert %{"days" => "3-4", "place" => "dinner"} = body(scope)["sweets"]
    assert body(scope)["novelty"] == "few"
    assert render(view) =~ "Per ora non so che cosa conosci"
    # Nobody chooses a level hoping for more new dishes than without one.
    assert has_element?(view, "[aria-labelledby=novita] .row", "meno piatti del tutto nuovi")
    assert has_element?(view, "#contenuto", "è quella con più piatti nuovi")

    view |> element("[aria-labelledby=dolci] button", "Come viene") |> render_click()
    view |> element("[aria-labelledby=novita] button", "Come viene") |> render_click()
    refute is_map_key(body(scope), "sweets")
    refute is_map_key(body(scope), "novelty")
  end

  test "a question is answered once", %{scope: scope, conn: conn} do
    dishes = [
      {"fagioli", 5, "Sbriciola il tofu."},
      {"riso", 2, "Taglia il tofu a cubetti."},
      {"funghi", 1, "Taglia il tofu a cubetti."},
      {"sedanini", 2, "Taglia il tofu a cubetti."}
    ]

    Kitchens.ready(scope, fn body ->
      Enum.reduce(dishes, body, fn {id, vote, step}, body ->
        items = %{"tofu-affumicato" => 150, id => 90}
        recipe = %{"id" => "my-#{id}", "name" => "Prova #{id}", "slots" => ["dinner"]}

        body
        |> put_in(
          ["recipes", "my-#{id}"],
          Map.merge(recipe, %{"items" => items, "steps" => [step]})
        )
        |> put_in(["recipe_ratings", "my-#{id}"], vote)
      end)
    end)

    view = page(conn, "/gusti")
    assert render(view) =~ "a cubetti: ti piace meno?"
    assert rules(scope) == []
    view |> element("[phx-value-answer=no]") |> render_click()
    refute render(view) =~ "ti piace meno?"
    assert rules(scope) == []
    refute render(page(conn, "/gusti")) =~ "ti piace meno?"

    view |> element("button", "Dimentica il no") |> render_click()
    view |> element("[phx-value-answer=yes]") |> render_click()
    assert [%{"from" => "guess", "feel" => "less"}] = rules(scope)
  end

  test "under a dish: the dish has its vote, the food a rule", %{
    scope: scope,
    conn: conn,
    date: date
  } do
    view = open(conn, date, "pranzo")
    id = Kitchens.meal(body(scope), date, "lunch")["id"]
    assert not_this(view, "dish", "less") =~ "«Solo se serve»"
    assert body(scope)["recipe_ratings"][id] == 2
    assert rules(scope) == []

    assert not_this(view, "0", "14", %{"here" => "yes"}) =~ "Cambio i prossimi piatti."

    assert [%{"feel" => "pause", "slot" => "lunch", "about" => "tofu", "form" => "cubetti"}] =
             rules(scope)

    render_async(view, 60_000)
    assert Kitchens.meal(body(scope), date, "lunch")["id"] != id

    # One tap takes it back, with the meals.
    view |> element("button", "Annulla") |> render_click()
    assert rules(scope) == []
    assert Kitchens.meal(body(scope), date, "lunch")["id"] == id
  end

  test "a meal the person chose stays, and says so", %{scope: scope, conn: conn, date: date} do
    Kitchens.ready(scope, fn body ->
      body = Kitchens.with_menu(body)
      week = Kitchen.week_id(date)
      Kitchen.pin(body, week, Kitchen.key({Date.day_of_week(date) - 1, "dinner"}), true)
    end)

    view = open(conn, date, "cena")
    before = Kitchens.meal(body(scope), date, "dinner")
    html = not_this(view, "0", "never")
    assert html =~ "Segnato: tempeh, mai."
    assert Kitchens.meal(body(scope), date, "dinner") == before
  end

  test "a pause covers the day of the dish it was asked for", ctx do
    scope = ctx.scope
    %{conn: conn, today: today} = ctx
    later = Date.add(today, 20)
    week = Kitchen.week_id(later)
    known = Kitchen.catalog("recipes")

    Kitchens.ready(scope, fn body ->
      meal = %{"id" => "riso-spinaci"}
      body = put_in(body, ["weeks", week], %{"meals" => %{}, "modes" => %{}, "seed" => 1})
      Kitchen.put_meal(body, later, "lunch", meal, known)
    end)

    view = open(conn, later, "pranzo")
    render_async(view, 60_000)
    assert not_this(view, "dish", "14") =~ "Cambio i prossimi piatti."
    assert [%{"feel" => "pause", "until" => until}] = rules(scope)
    assert until == Date.to_iso8601(Date.add(later, 14))
  end

  test "what comes from the page is not trusted", %{scope: scope, conn: conn, date: date} do
    view = open(conn, date, "pranzo")
    id = Kitchens.meal(body(scope), date, "lunch")["id"]

    for what <- [%{"0" => "x"}, ["0"], nil, "-1", "99"] do
      render_click(view, "dislike", %{"dish" => id, "what" => what, "feel" => "never"})
      assert rules(scope) == []
    end
  end

  # A browser presses the first button that is not disabled.
  test "Enter in a field does not choose the first answer", %{
    scope: scope,
    conn: conn,
    date: date
  } do
    first = "form.dislike > button[hidden]:not([name]):not([disabled]):first-child"
    view = open(conn, date, "pranzo")
    ask_not_this(view)
    assert has_element?(view, first)
    view |> form(".dislike", %{"what" => "0"}) |> render_submit()
    assert has_element?(view, ".dislike")
    assert rules(scope) == []

    view = page(conn, "/gusti")
    view |> element("button", "Aggiungi un gusto") |> render_click()
    assert has_element?(view, first)
    pick = %{"_target" => ["about"], "about" => "tofu"}
    view |> form("#nuovo-gusto") |> render_change(pick)
    view |> form("#nuovo-gusto") |> render_submit()
    assert has_element?(view, "#nuovo-gusto")
    assert rules(scope) == []
  end

  test "a proposal that is not right leaves the page for the next one", ctx do
    scope = ctx.scope
    %{conn: conn, date: date} = ctx
    owner = self()

    empty = %{saved: [], home: [], longer: [], book: [], shop: []}

    Mimic.stub(Offers, :find, fn
      _, ^date, "dinner", _, _, _, _ ->
        send(owner, :dinner_offers)
        empty

      _, _, _, _, _, _, _ ->
        empty
    end)

    view = open(conn, date, "cena")
    Mimic.allow(Offers, self(), view.pid)
    view |> element("button", "Cambia piatto") |> render_click()
    render_async(view, 60_000)
    assert_receive :dinner_offers, 5_000
    view |> element("button", "Fammi scoprire") |> render_click()
    render_async(view, 60_000)
    assert has_element?(view, ".proposal summary", "Non mi va così")
    name = view |> element("#proposta-nome") |> render()

    view |> form(".dislike", %{"what" => "dish"}) |> render_submit(%{"feel" => "30"})
    render_async(view, 60_000)
    assert [%{"about" => "dish:" <> _, "feel" => "pause"}] = rules(scope)
    refute view |> element("#proposta-nome") |> render() == name
  end

  test "the settings and the page point to each other", %{scope: scope, conn: conn} do
    assert has_element?(page(conn, "/impostazioni"), "a[href='/gusti']")
    view = page(conn, "/gusti")

    for path <- ~w(/piano /prodotti?vista=esclusi /impostazioni?apri=piatti),
        do: assert(has_element?(view, "a[href='#{path}']"))

    Kitchens.ready(scope, &put_in(&1, ["recipe_ratings", "riso-spinaci"], 4))
    assert render(page(conn, "/impostazioni?apri=piatti")) =~ "Riso saltato"
  end
end
