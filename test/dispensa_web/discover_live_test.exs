defmodule DispensaWeb.DiscoverLiveTest do
  @moduledoc "The three intentions of «Scegli», the tools and the snack after dinner."
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Invention, Kitchen, Kitchens, Repo, Tools}
  alias DispensaWeb.Display
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  @cream "Crema di tofu vellutato al cacao"

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    %{conn: Kitchens.sign_in(), today: Display.today_in_rome()}
  end

  defp body(scope \\ :home), do: Kitchen.load(scope).body
  defp meal(date, slot \\ "snack"), do: Kitchens.meal(body(), date, slot)

  # Somebody who eats yogurt with cocoa.
  defp ready(today, change \\ & &1) do
    Kitchens.ready(:home, fn body ->
      body = body |> Kitchens.with_menu() |> put_in(["recipe_ratings", "yogurt-cacao"], 5)

      for back <- 1..2, reduce: body do
        body -> put_meal(body, Date.add(today, -back), %{"id" => "yogurt-cacao", "done" => true})
      end
      |> change.()
    end)
  end

  defp put_meal(body, date, meal, slot \\ "snack") do
    key = Kitchen.key({Date.day_of_week(date) - 1, slot})
    put_in(body, ["weeks", Kitchen.week_id(date), "meals", key], meal)
  end

  defp open(conn, date, name \\ "merenda") do
    {:ok, view, _} = live(conn, "/?giorno=#{date}&pasto=#{name}")
    view
  end

  defp sheet(view) do
    view |> element("button[phx-value-name=ideas]") |> render_click()
    view
  end

  defp discover(view, intent \\ "Fammi scoprire") do
    view |> element(".intents button", intent) |> render_click()
    assert has_element?(view, ".proposal[aria-busy=true]", "Cerco un’idea")
    render_async(view, 30_000)
    view
  end

  defp press(view, text), do: view |> element(".proposal button", text) |> render_click()

  defp name(view) do
    [name] =
      Regex.run(~r/id="proposta-nome"[^>]*>\s*([^<]+?)\s*</, render(view),
        capture: :all_but_first
      )

    name
  end

  # The grams of tofu on the page: they follow the plan.
  defp tofu(view) do
    text = Regex.replace(~r/<[^>]*>|\s+/, render(view), " ")

    [_, grams] =
      Regex.run(
        ~r/Tofu vellutato(?: bio)? (?:[^,]{0,20}, )?(\d+) g/,
        String.replace(text, ~r/ +/, " ")
      )

    String.to_integer(grams)
  end

  # Look at one proposal after the other, until the name.
  defp reach(view, text) do
    Enum.find(1..12, fn _ ->
      has_element?(view, "#proposta-nome", text) or (press(view, "Un’altra idea") && false)
    end) || flunk("#{text} is not among the proposals")

    view
  end

  defp stale(change) do
    doc = Kitchen.load(:home)
    {:ok, _} = Kitchen.save(doc, change.(doc.body))
  end

  test "from yogurt with cocoa to a cream, the shopping, after dinner and the diary", %{
    conn: conn,
    today: today
  } do
    ready(today)
    before = body()
    view = conn |> open(today) |> sheet()
    assert has_element?(view, "#cerca-piatto")
    view |> discover() |> reach(@cream)
    refute has_element?(view, "#cerca-piatto")
    assert has_element?(view, ".intents [aria-pressed=true]", "Fammi scoprire")

    assert has_element?(view, ".proposal", "tofu vellutato invece di yogurt di soia")
    assert has_element?(view, ".proposal .figures", "kcal")
    grams = tofu(view)
    assert grams in 150..220
    assert has_element?(view, ".proposal", "10 minuti di lavoro, poi 25 in frigorifero.")
    refute has_element?(view, ".proposal", "cottura")
    assert has_element?(view, ".proposal .caution", "hai 5 minuti")
    assert has_element?(view, ".proposal", "tofu vellutato bio (Esselunga)")

    assert has_element?(
             view,
             ".proposal .leftover",
             "Restano #{400 - grams} g di tofu vellutato bio"
           )

    assert has_element?(view, ".proposal .leftover", "controlla sulla confezione")
    assert has_element?(view, ".proposal details:not([open]) .steps li")
    assert body() == before

    # Nobody said that there is a blender.
    refute has_element?(view, ".proposal button", "Scegli per questo pasto")
    assert has_element?(view, ".tool-question", "Ti serve il frullatore. Ce l’hai?")
    render_click(view, "proposal-take", %{})
    assert body() == before
    cream = name(view)
    press(view, "Sì")
    assert Tools.get(body()) == %{"frullatore" => true}
    assert name(view) == cream
    refute has_element?(view, ".tool-question")

    # A double tap writes once.
    version = Kitchen.load(:home).version
    press(view, "Scegli per questo pasto")
    render_click(view, "proposal-take", %{})
    assert Kitchen.load(:home).version == version + 1
    refute has_element?(view, "#idee")
    assert has_element?(view, ".why button", cream)
    assert meal(today)["items"]["silken"] == grams
    assert body()["stock"] == before["stock"]

    basket = fn ->
      body = body()
      recipes = Map.merge(Kitchen.catalog("recipes"), body["recipes"])
      Kitchen.basket(body, Kitchen.catalog("catalog"), recipes, today, 1).rows
    end

    assert [%{need: need}] = Enum.filter(basket.(), &(&1.id == "silken"))
    assert need == grams

    # The same portion, after dinner.
    view |> element("button", "Sposta dopo cena") |> render_click()
    assert Kitchen.after_dinner?(meal(today))
    assert has_element?(view, "h1", "Dopo cena")
    assert view |> meals() |> List.last() == "Dopo cena"
    assert Enum.count(basket.(), &(&1.id == "silken")) == 1
    {:ok, week, _} = live(conn, "/settimana")
    assert has_element?(week, ".is-today .week-meal:last-child", ~r/Dopo cena.*#{cream}/s)
    {:ok, shop, _} = live(conn, "/spesa")
    assert length(Regex.scan(~r/Tofu vellutato/i, render(shop))) >= 1

    stale(&Map.put(&1, "stock", %{"silken" => 400}))
    view = open(conn, today)
    view |> element(".act button", "Mangiato") |> render_click()
    assert has_element?(view, "[data-toast]", "Dopo cena: segnato.")
    assert body()["stock"]["silken"] == 400 - grams
    refute has_element?(view, "button[phx-click=after-dinner]")
    view |> element("button[phx-click=undo]") |> render_click()
    assert body()["stock"]["silken"] == 400
    refute meal(today)["done"]

    view = open(conn, today)
    view |> element("button", "Riporta a merenda") |> render_click()
    refute Kitchen.after_dinner?(meal(today))
    assert has_element?(view, "h1", "Merenda")
    assert view |> meals() |> Enum.at(2) == "Merenda"
  end

  test "a proposal that was cooked before says how it went, with its doses", %{
    conn: conn,
    today: today
  } do
    ready(today, &Tools.put(&1, "frullatore", true))
    view = conn |> open(today) |> sheet() |> discover() |> reach(@cream)
    grams = tofu(view)
    refute has_element?(view, ".proposal", "L’altra volta")
    press(view, "Scegli per questo pasto")

    # Cooked on another day, with a little more tofu.
    stale(fn body ->
      cream = Map.delete(meal(today), "pin")
      cream = put_in(cream, ["items", "silken"], grams + 30)
      yesterday = Date.add(today, -1)

      body =
        body
        |> put_meal(yesterday, Map.merge(cream, %{"done" => true, "used" => %{}}))
        |> put_meal(today, %{"id" => "banana-arachidi"})

      answers = %{"result" => "good", "changes" => "più cacao"}
      recipes = Map.merge(Kitchen.catalog("recipes"), body["recipes"])
      {:ok, body} = Dispensa.Trials.put(body, yesterday, "snack", answers, recipes)
      body
    end)

    view = conn |> open(today) |> sheet()

    view |> element(".intents button", "Vai sul sicuro") |> render_click()
    render_async(view, 30_000)
    view |> reach(@cream)
    before = body()
    assert has_element?(view, ".proposal", "Venuto bene. «più cacao»")
    press(view, "Come l’altra volta")
    assert tofu(view) == grams + 30
    refute has_element?(view, ".proposal button", "Come l’altra volta")
    assert body() == before
    press(view, "Scegli per questo pasto")
    assert meal(today)["items"]["silken"] == grams + 30
  end

  defp meals(view) do
    ~r/class="[^"]*meal-row.*?<b>\s*([^<]+?)\s*<\/b>/s
    |> Regex.scan(render(view), capture: :all_but_first)
    |> List.flatten()
  end

  test "a dish for after dinner at once, and a way back", %{conn: conn, today: today} do
    day = Date.add(today, 1)
    ready(today, &Tools.put(&1, "frullatore", true))
    before = body()
    view = conn |> open(day) |> sheet() |> discover()
    press(view, "Scegli per dopo cena")
    assert Kitchen.after_dinner?(meal(day))
    assert has_element?(view, "[data-toast]", "Dopo cena: ")
    view |> element("button[phx-click=undo]") |> render_click()
    assert meal(day) == Kitchens.meal(before, day, "snack")

    # Another dish leaves the snack where the person put it.
    view = open(conn, day)
    view |> element("button", "Sposta dopo cena") |> render_click()
    view |> sheet() |> discover()
    assert has_element?(view, "#idee h1", "Scegli per dopo cena")
    refute has_element?(view, ".proposal button", "Scegli per dopo cena")
    press(view, "Scegli per questo pasto")
    assert Kitchen.after_dinner?(meal(day))
  end

  test "a kept snack does not move", %{conn: conn, today: today} do
    ready(today, &put_meal(&1, today, %{"id" => "yogurt-cacao", "pin" => true}))
    view = open(conn, today)
    refute has_element?(view, "button[phx-click=after-dinner]")
    before = body()
    render_click(view, "after-dinner", %{})
    assert body() == before
    refute has_element?(open(conn, today, "cena"), "button[phx-click=after-dinner]")
  end

  test "saved for later the week does not change, and the dish asks again when chosen", %{
    conn: conn,
    today: today
  } do
    day = Date.add(today, 1)
    ready(today)
    before = body()
    view = conn |> open(day) |> sheet() |> discover() |> reach(@cream)
    cream = name(view)
    press(view, "Salva per dopo")
    assert [%{"name" => ^cream}] = Invention.saved_dishes(body(), "snack")
    assert body()["weeks"] == before["weeks"]
    # The proposal is still the same one, and the tap can be taken back.
    assert name(view) == cream
    press(view, "Salvato per dopo")
    assert Invention.saved_dishes(body()) == []
    press(view, "Salva per dopo")

    view |> element("#idee .close") |> render_click()
    refute has_element?(view, "#idee")
    view |> open_next(conn, Date.add(day, 1))
  end

  defp open_next(_, conn, day) do
    view = conn |> open(day) |> sheet()
    render_async(view, 30_000)
    before = body()
    view |> element("#piatti-saved .idea", @cream) |> render_click()
    assert body() == before
    assert has_element?(view, ".tool-question", "frullatore")
    refute has_element?(view, ".proposal button", "Un’altra idea")
    press(view, "Sì")
    press(view, "Scegli per questo pasto")
    [dish] = Invention.saved_dishes(body())
    assert meal(day)["items"] == dish["items"]

    # Without a blender it is not offered, there and in «Inventa».
    {:ok, settings, _} = live(conn, "/impostazioni")
    tool(settings, "frullatore", "no")
    view = conn |> open(Date.add(day, 1)) |> sheet()
    render_async(view, 30_000)
    refute has_element?(view, "#piatti-saved")
    {:ok, page, _} = live(conn, "/inventa?giorno=#{day}&pasto=merenda")
    page |> element(".saved-link") |> render_click()
    assert has_element?(page, "#salvati .caution", "Ti manca: frullatore")
    refute has_element?(page, "#salvati button[phx-click=choose]")

    # Nobody knows: the page asks there too.
    tool(settings, "frullatore", "unknown")
    {:ok, page, _} = live(conn, "/inventa?giorno=#{day}&pasto=merenda")
    page |> element(".saved-link") |> render_click()
    refute has_element?(page, "#salvati button[phx-click=choose]")
    page |> element("#salvati .tool-question button", "Sì") |> render_click()
    assert has_element?(page, "#salvati button[phx-click=choose]")
  end

  defp tool(view, id, has),
    do: view |> element("button[phx-value-id=#{id}][phx-value-has=#{has}]") |> render_click()

  test "without the tool the next dish comes, and none needs it", %{conn: conn, today: today} do
    ready(today)
    view = conn |> open(today) |> sheet() |> discover() |> reach(@cream)
    press(view, "No")
    assert Tools.get(body()) == %{"frullatore" => false}
    assert has_element?(view, ".proposal .note", "niente frullatore")
    refute has_element?(view, "#proposta-nome", "Crema di tofu")
    refute has_element?(view, ".tool-question", "frullatore")
  end

  test "one after the other to the last, back to the first and to the lists", %{
    conn: conn,
    today: today
  } do
    ready(today, &Tools.put(&1, "frullatore", true))
    view = conn |> open(today) |> sheet() |> discover()
    first = name(view)

    names =
      Stream.repeatedly(fn ->
        if has_element?(view, "#proposta-nome"),
          do: tap(name(view), fn _ -> press(view, "Un’altra idea") end)
      end)
      |> Enum.take_while(& &1)

    assert length(names) > 2 and names == Enum.uniq(names)
    assert has_element?(view, ".proposal", "Le idee così sono finite.")
    press(view, "Rivedile dall’inizio")
    assert name(view) == first
    press(view, "Torna all’elenco")
    render_async(view, 30_000)
    assert has_element?(view, "#idee .idea")
    refute has_element?(view, ".proposal")
    view |> element(".intents button", "Sorprendimi") |> render_click()
    view |> element(".intents button", "Vai sul sicuro") |> render_click()
    render_async(view, 30_000)
    assert has_element?(view, ".intents [aria-pressed=true]", "Vai sul sicuro")
    assert has_element?(view, "#proposta-nome")
  end

  test "a meal that can use the rest is a real one, and is said when it is found", %{
    conn: conn,
    today: today
  } do
    ready(today, &Tools.put(&1, "frullatore", true))
    view = conn |> open(today) |> sheet() |> discover() |> reach(@cream)
    assert has_element?(view, ".leftover", "Restano #{400 - tofu(view)} g di tofu vellutato bio")
    render_async(view, 30_000)

    said =
      ~r/Potresti usare \d+ g di tofu vellutato bio (oggi|domani|\p{L}+ \d+) a (pranzo|cena): /u

    assert has_element?(view, ".leftover", said)

    # With every meal decided there is nothing to say.
    stale(fn body ->
      update_in(body["weeks"], fn weeks ->
        Map.new(weeks, fn {id, week} ->
          {id,
           update_in(
             week["meals"],
             &Map.new(&1, fn {k, m} ->
               {k, if(k =~ "snack", do: m, else: Map.put(m, "pin", true))}
             end)
           )}
        end)
      end)
    end)

    view = conn |> open(today) |> sheet() |> discover() |> reach(@cream)
    render_async(view, 30_000)
    refute has_element?(view, ".leftover", "Potresti")
  end

  test "nothing is known of who never voted", %{conn: conn, today: today} do
    Kitchens.ready(:home, &Kitchens.with_menu/1)
    view = conn |> open(today, "colazione") |> sheet() |> discover("Vai sul sicuro")
    assert has_element?(view, ".proposal", "Vota i piatti")
    refute has_element?(view, ".proposal", ~r/Hai (votato|mangiato)/)
    refute has_element?(view, ".proposal button", "dopo cena")
  end

  test "why there is no dish, and what can be done", %{conn: conn, today: today} do
    ready(today, &Map.put(&1, "home_only", true))
    view = conn |> open(today) |> sheet() |> discover()
    assert has_element?(view, ".proposal", "Con quello che hai in casa")
    # The search starts again with something to buy.
    press(view, "Guarda anche con qualcosa da comprare")
    render_async(view, 30_000)
    assert has_element?(view, "#proposta-nome")

    stock = %{"silken" => 400, "cacao" => 100, "sciroppo" => 250}

    stale(
      &(&1
        |> Map.merge(%{"home_only" => true, "stock" => stock})
        |> Tools.put("frullatore", false))
    )

    view = conn |> open(today) |> sheet() |> discover()
    assert has_element?(view, ".proposal", "Senza frullatore")
    assert has_element?(view, ".proposal a[href='/impostazioni#attrezzatura']")

    # A day that is gone has only the lists.
    view = conn |> open(Date.add(today, -3)) |> sheet()
    refute has_element?(view, ".intents")
    render_click(view, "discover", %{"intent" => "new"})
    refute has_element?(view, ".proposal")
  end

  test "a kitchen changed elsewhere is searched again before choosing", %{
    conn: conn,
    today: today
  } do
    ready(today, &Tools.put(&1, "frullatore", true))
    view = conn |> open(today) |> sheet() |> discover() |> reach(@cream)
    before = meal(today)

    # What does not touch the proposals is no conflict.
    stale(&put_in(&1, ["ratings", "silken"], 1))
    press(view, "Scegli per questo pasto")
    assert meal(today) == before
    assert has_element?(view, ".proposal .note", "è cambiato qualcosa")
    render_async(view, 30_000)
    assert has_element?(view, "#proposta-nome")
    refute has_element?(view, "#proposta-nome", "tofu vellutato")

    # Logged elsewhere meanwhile.
    stale(&put_meal(&1, today, Map.put(before, "done", true)))
    press(view, "Scegli per questo pasto")
    render_async(view, 30_000)
    assert has_element?(view, ".proposal", "già segnato")
    assert meal(today)["id"] == before["id"]
  end

  test "closing leaves the week, and a late answer is dropped", %{conn: conn, today: today} do
    ready(today)
    before = Kitchen.load(:home)
    view = conn |> open(today) |> sheet()
    view |> element(".intents button", "Sorprendimi") |> render_click()
    view |> element("#idee .close") |> render_click()
    render_async(view, 30_000)
    refute has_element?(view, "#idee")
    for event <- ~w(proposal-take proposal-next proposal-keep), do: render_click(view, event, %{})
    assert Kitchen.load(:home) == before
    sheet(view)
    refute has_element?(view, ".proposal")
    assert has_element?(view, ".intents [aria-pressed=false]", "Sorprendimi")
  end

  test "what one kitchen says stays there", %{conn: conn, today: today} do
    ready(today)
    guest = Kitchens.ready({:user, 7_341}, &Kitchens.with_menu/1)
    view = conn |> open(today) |> sheet() |> discover() |> reach(@cream)
    press(view, "Salva per dopo")
    press(view, "Sì")
    assert body({:user, 7_341}) == guest.body
  end

  test "the tools are said in the settings, and the menus follow", %{conn: conn, today: today} do
    day = Date.add(today, 1)

    dish = %{
      "id" => "prova",
      "name" => "Prova",
      "items" => %{"banana" => 80},
      "slots" => ["snack"],
      "steps" => ["Frulla la banana."],
      "tools" => ["frullatore"],
      "total" => 5
    }

    ready(today, fn body ->
      body
      |> put_in(["recipes", "prova"], dish)
      |> put_meal(today, %{"id" => "prova", "done" => true})
      |> put_meal(day, %{"id" => "prova"})
      |> put_meal(Date.add(day, 1), %{"id" => "prova", "pin" => true})
      |> put_meal(Date.add(today, -1), %{"id" => "prova"})
    end)

    before = body()
    {:ok, view, _} = live(conn, "/impostazioni")
    assert has_element?(view, "#tool-frullatore + .toggle [aria-pressed=true]", "Non so")
    tool(view, "forno", "yes")
    tool(view, "forno", "no")
    assert Tools.get(body()) == %{"forno" => false}
    assert has_element?(view, "#tool-forno + .toggle [aria-pressed=true]", "Non ce l’ho")
    tool(view, "forno", "unknown")
    assert body()["weeks"] == before["weeks"]
    refute is_map_key(body(), "tools")

    tool(view, "frullatore", "no")

    assert has_element?(
             view,
             "[data-toast]",
             "Cambio i prossimi piatti che chiedono il frullatore."
           )

    render_async(view, 60_000)
    assert %{"id" => other} = Kitchens.meal(body(), day, "snack")
    refute other == "prova"

    for date <- [today, Date.add(today, -1), Date.add(day, 1)],
        do: assert(Kitchens.meal(body(), date, "snack")["id"] == "prova")

    view |> element("button[phx-click=undo]") |> render_click()
    assert body()["weeks"] == before["weeks"]
    assert Tools.get(body()) == %{}
    render_click(view, "tool", %{"id" => "laser", "has" => "yes"})
    assert Tools.get(body()) == %{}
  end
end
