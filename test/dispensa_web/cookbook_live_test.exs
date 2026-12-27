defmodule DispensaWeb.CookbookLiveTest do
  use ExUnit.Case, async: true
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Cookbook, Invention, Kitchen, Kitchens}
  @endpoint DispensaWeb.Endpoint

  @chickpeas "off-8001120910035"
  @stock %{"pasta" => 500, @chickpeas => 480, "avena" => 500, "soia" => 1000, "banana" => 300}

  setup do
    c = Kitchens.isolated_live()
    Kitchens.ready(c.scope, &(&1 |> Kitchens.with_menu() |> Map.put("stock", @stock)))
    Map.put(c, :day, Date.add(c.today, 1))
  end

  defp body(c), do: Kitchen.load(c.scope).body

  defp change(c, change) do
    doc = Kitchen.load(c.scope)
    {:ok, doc} = Kitchen.save(doc, change.(doc.body))
    doc
  end

  defp page(c, query \\ "") do
    {:ok, view, _} = live(c.conn, "/ricette" <> query)
    view
  end

  defp open(view, id),
    do: view |> element("button.recipe[phx-value-id='#{id}']") |> render_click()

  defp dinner(c), do: page(c, "?giorno=#{c.day}&pasto=cena")

  test "the list starts from what is at home, and can be searched", c do
    view = page(c)
    assert has_element?(view, "#ricette-0 button", "Pasta e ceci")
    assert has_element?(view, "#ricette-1 button", "Manca: carote")
    assert has_element?(view, "#ricette-1 button", "altri 2 ingredienti da controllare sul sito")
    refute has_element?(view, "button.recipe", "Cous cous ricco")

    # A title is only text.
    html = view |> form("#cerca-ricetta", query: "lenticchie") |> render_change()
    assert html =~ "&lt;script&gt;alert(1)&lt;/script&gt; Riso &amp; lenticchie"

    view |> form("#cerca-ricetta", query: "melanzane") |> render_change()
    assert has_element?(view, "#ricette-3 button", "Cous cous ricco")
    view |> form("#cerca-ricetta", query: "niente di niente") |> render_change()
    assert has_element?(view, "[role=status]", "Nessuna ricetta con «niente di niente»")
    view |> element("button.search-clear") |> render_click()

    view |> element("button[phx-value-name=colazione]") |> render_click()
    assert has_element?(view, "#ricette-0 button", "Porridge alla banana")
  end

  test "all the recipes can be browsed, by kind of dish", c do
    view = page(c)
    refute has_element?(view, "button.recipe", "Cous cous ricco")
    view |> element("button[phx-value-name=tutte]") |> render_click()
    assert has_element?(view, "#ricette-all h2", "Tutte le ricette (")
    assert has_element?(view, "button.recipe", "Cous cous ricco")
    assert has_element?(view, "#ricette-all button", "Hai già tutto")
    assert has_element?(view, "#ricette-all button", "Mancano 4 cose")
    assert has_element?(view, "#ricette-all button", "Manca: carote")

    partial = element(view, "button.recipe[phx-value-id=parziale]")
    assert render(partial) =~ "Alcuni ingredienti sono da vedere sul sito"
    refute render(partial) =~ "Hai già tutto"

    view |> element("button.chip[phx-value-name=salsa]", "Salse (1)") |> render_click()
    assert has_element?(view, "button.chip[phx-value-name=salsa][aria-pressed=true]")
    assert has_element?(view, "#ricette-all h2", "(1)")
    assert open(view, "salsa") =~ "non so proporre dosi"
    assert has_element?(view, "#ricetta a[href='https://ricette.example/salsa']")

    view |> element("button.chip[phx-value-name=salsa]") |> render_click()
    assert has_element?(view, "button.recipe", "Tofu Stir-Fry")
    view |> element("button.chip[phx-click=italian]", "Solo italiane") |> render_click()
    refute has_element?(view, "button.recipe", "Tofu Stir-Fry")

    view |> element("button[phx-value-name=colazione]") |> render_click()
    refute has_element?(view, "button.chip[phx-click=course]")
    render_click(view, "course", %{"name" => "boh"})
    render_click(view, "view", %{"name" => "boh"})
    render_click(view, "more", %{"section" => "all"})
    assert has_element?(view, "button.recipe", "Porridge alla banana")
  end

  test "the requested group is ready at mount and follows URL changes", c do
    view = page(c, "?pasto=colazione")
    assert has_element?(view, "button.recipe", "Porridge alla banana")
    render_patch(view, "/ricette?pasto=pranzo")
    assert has_element?(view, "button.recipe", "Pasta e ceci")
    refute has_element?(view, "button.recipe", "Porridge alla banana")
  end

  test "an empty kitchen is told where to start", c do
    change(c, &Map.put(&1, "stock", %{}))
    assert has_element?(page(c), "a.secondary[href='/casa']", "Segna quello che hai in casa")
  end

  test "the ideas of Dispensa leave the room to a search", c do
    view = page(c)
    assert has_element?(view, "h1", "Ricette")
    assert has_element?(view, "nav.menu a", "Cosa posso cucinare adesso")
    view |> form("#cerca-ricetta", %{"query" => "ceci"}) |> render_change()
    refute has_element?(view, "nav.menu")
  end

  test "the tab and the dishes of a meal lead here", c do
    {:ok, pantry, _} = live(c.conn, "/casa")
    assert has_element?(pantry, "nav.tabs a[href='/ricette']", "Ricette")
    {:ok, today, _} = live(c.conn, "/?giorno=#{c.day}&pasto=cena")
    render_click(today, "sheet", %{"name" => "ideas"})
    assert has_element?(today, "a[href='/ricette?giorno=#{c.day}&pasto=cena']")
  end

  test "a recipe with its doses goes in a meal, and keeps the link there", c do
    view = dinner(c)
    open(view, "pasta-ceci-carote")

    link = "a[href='https://ricette.example/pasta-ceci-carote'][rel='noopener noreferrer']"
    assert has_element?(view, "#ricetta #{link}[target=_blank]", "Apri la ricetta su")
    assert has_element?(view, "#ricetta .ingredients li", "da comprare")
    assert has_element?(view, "#ricetta .figures", "obiettivo")
    assert has_element?(view, "#quando option[value='#{c.day}'][selected]")

    # Lunch is another goal, and the button says where it goes.
    view |> form("#quando", day: c.day, slot: "lunch") |> render_change()
    assert has_element?(view, "button[phx-click=choose]", "Mettila a pranzo")
    view |> form("#quando", day: c.day, slot: "dinner") |> render_change()

    view |> element("button[phx-click=choose]", "Mettila a cena") |> render_click()
    {path, flash} = assert_redirect(view)
    assert path == "/?giorno=#{c.day}&pasto=cena"
    assert flash["info"] =~ "Cena: Pasta, ceci e carote. Quello che manca è in Spesa."

    meal = Kitchens.meal(body(c), c.day, "dinner")
    assert Cookbook.real?(body(c)["recipes"][meal["id"]])

    {:ok, today, _} = live(c.conn, path)
    assert has_element?(today, ".original #{link}", "ricette.example")
    assert has_element?(today, ".figures .big", "+")
    render_click(today, "sheet", %{"name" => "recipe"})
    assert has_element?(today, "#ricetta .original #{link}")
    assert has_element?(today, "#ricetta", "Ricetta di ricette.example, con le dosi di Dispensa.")

    # Now it is the choice of the person: another one does not take its place.
    view = dinner(c)
    open(view, "pasta-ceci")
    assert has_element?(view, "#ricetta .caution", "Questo pasto è fissato")
    render_click(view, "choose", %{})
    assert Kitchens.meal(body(c), c.day, "dinner") == meal
  end

  test "without doses there is the link and nothing to choose", c do
    view = page(c)
    view |> form("#cerca-ricetta", query: "pizza") |> render_change()
    html = open(view, "pizza-verdure")
    assert html =~ "non so proporre dosi"
    assert has_element?(view, "#ricetta a[href='https://ricette.example/pizza-verdure']")
    refute has_element?(view, "button[phx-click=choose]")
    before = body(c)
    render_click(view, "choose", %{})
    render_click(view, "save", %{})
    assert body(c) == before
  end

  test "another device came first: nothing is written until the person looks again", c do
    view = dinner(c)
    open(view, "pasta-ceci")
    before = Kitchens.meal(body(c), c.day, "dinner")
    change(c, &put_in(&1, ["stock", "pasta"], 60))

    assert view |> element("button[phx-click=choose]") |> render_click() =~
             "Nel frattempo è cambiato qualcosa"

    assert Kitchens.meal(body(c), c.day, "dinner") == before
    view |> element("button[phx-click=choose]") |> render_click()
    assert Kitchens.meal(body(c), c.day, "dinner")["items"]["pasta"] <= 60
  end

  test "a meal already logged is refused", c do
    key = Kitchen.key({Date.day_of_week(c.day) - 1, "dinner"})
    change(c, &put_in(&1, ["weeks", Kitchen.week_id(c.day), "meals", key, "done"], true))
    view = dinner(c)
    open(view, "pasta-ceci")
    assert has_element?(view, "#ricetta .caution", "Questo pasto è già segnato.")
    refute has_element?(view, "button[phx-click=choose]")
    before = body(c)
    assert render_click(view, "choose", %{}) =~ "Questo pasto è già segnato."
    assert body(c) == before
  end

  test "a recipe can be saved for later and taken away", c do
    view = dinner(c)
    open(view, "pasta-ceci")
    view |> element("button[phx-click=save]", "Salva per dopo") |> render_click()
    assert [%{"name" => "Pasta e ceci"}] = Invention.saved_dishes(body(c))
    view |> element("button[phx-click=save]", "Salvata per dopo") |> render_click()
    assert Invention.saved(body(c)) == %{}
  end

  defp limit(c, mode) do
    key = Kitchen.key({Date.day_of_week(c.day) - 1, "dinner"})
    week = Kitchen.week_id(c.day)
    change(c, &put_in(&1, ["weeks", week, "modes", key], mode))
  end

  test "rows say the minutes, and the meal orders them without hiding any", c do
    limit(c, "15")
    view = dinner(c)
    assert has_element?(view, "button[phx-value-id=tofu-broccoli] small", "· 10 min")
    assert has_element?(view, "button[phx-value-id=risotto-funghi] small", "· 3 h 20")

    html = view |> element("#ricette-2") |> render()
    at = &elem(:binary.match(html, "phx-value-id=\"#{&1}\""), 0)
    assert at.("tofu-broccoli") < at.("titolo-strano")
    assert at.("titolo-strano") < at.("risotto-funghi")
  end

  test "the chip keeps only what is known to fit, with the other filters", c do
    limit(c, "15")
    view = dinner(c)
    chip = "button.chip[phx-click=quick]"
    assert has_element?(view, chip <> "[aria-pressed=false]", "Entro 15 min (1)")

    view |> element(chip) |> render_click()
    assert has_element?(view, "button.recipe", "Tofu Stir-Fry")
    refute has_element?(view, "button.recipe", "Pasta e ceci")
    assert has_element?(view, "button.chip[phx-value-name=secondo]", "(1)")

    view |> element("button[phx-value-name=tutte]") |> render_click()
    assert has_element?(view, "#ricette-all h2", "(1)")
    view |> element(chip) |> render_click()
    assert has_element?(view, "button.recipe", "Pasta e ceci")

    # Without a limit, half an hour.
    limit(c, "free")
    assert has_element?(dinner(c), chip, "Entro 30 min")
  end

  test "the sheet says the time of the site, and that the meal has less", c do
    limit(c, "15")
    view = dinner(c)
    view |> form("#cerca-ricetta", query: "riso e ceci") |> render_change()
    open(view, "riso-ceci")
    assert has_element?(view, "#ricetta", "Sul sito: 40 minuti, 15 di preparazione.")
    assert has_element?(view, "#ricetta .caution", "Per questo pasto hai 15 minuti.")
    assert has_element?(view, "button[phx-click=choose]")

    view |> form("#cerca-ricetta", query: "biscotti") |> render_change()
    view |> element("button[phx-value-name=dolci]") |> render_click()
    open(view, "biscotti")
    assert has_element?(view, "#ricetta", "Sul sito: 50 minuti, 15 di preparazione.")
  end

  test "an address or an event with odd values changes nothing", c do
    view = page(c, "?giorno=1999-01-01&pasto=boh")
    render_click(view, "open", %{"id" => "nessuna"})
    refute has_element?(view, "#ricetta")
    open(view, "pasta-ceci")
    render_click(view, "place", %{"day" => "2999-01-01", "slot" => "dinner"})
    render_click(view, "place", %{"day" => to_string(c.day), "slot" => "snack"})
    render_click(view, "group", %{"name" => "boh"})
    assert has_element?(view, "#ricetta")
  end
end
