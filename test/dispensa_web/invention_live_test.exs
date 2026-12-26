defmodule DispensaWeb.InventionLiveTest do
  use ExUnit.Case, async: true, group: :owner_ai
  import Dispensa.FakeAi
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Invention, Kitchen, Kitchens, Repo, Talk}
  alias DispensaWeb.Display
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup context do
    owner = Sandbox.start_owner!(Repo, shared: false)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    if context[:curated_catalog], do: Kitchens.curated_catalog()
    %{conn: Kitchens.sign_in(), tomorrow: Date.add(Display.today_in_rome(), 1)}
  end

  defp body, do: Kitchen.load(:home).body

  defp ready(stock \\ %{"tofu-affumicato" => 180, "sedanini" => 30}),
    do: Kitchens.ready(:home, &(&1 |> Kitchens.with_menu() |> Map.put("stock", stock)))

  defp open(conn, date, slot \\ "cena") do
    {:ok, view, _} = live(conn, "/inventa?giorno=#{date}&pasto=#{slot}")
    view
  end

  defp start(view, time \\ "15") do
    view |> form("#consenso", %{"share" => "yes"}) |> render_submit()
    # The time comes first: without it there is nothing to write to.
    refute has_element?(view, "#composer")
    view |> element("#m-tempo button[phx-value-time='#{time}']") |> render_click()
    view
  end

  defp saved, do: Invention.saved(body())
  defp card(name), do: "#conversazione .dish button[phx-value-id='#{id(name)}']"

  defp say(view, text) do
    view |> form("#message-form", text: text) |> render_submit()
    render_async(view, 5_000)
  end

  test "from the meal to three dishes, a correction and the calendar", %{
    conn: conn,
    tomorrow: day
  } do
    simulate(invents())
    ready()
    {:ok, today, _} = live(conn, "/?giorno=#{day}&pasto=cena")
    today |> element(".tools button", "Cambia piatto") |> render_click()

    assert has_element?(
             today,
             "#idee a[href='/inventa?giorno=#{day}&pasto=cena']",
             "Inventa un piatto"
           )

    view = open(conn, day)
    # Nothing leaves before the consent.
    render_submit(view, "say", %{"text" => "Ciao"})
    refute_received {:request, _, _, _, _}
    start(view)

    view |> element(".composer .chip", "Proponimi tre piatti") |> render_click()
    render_async(view, 5_000)
    html = render(view)
    assert length(Regex.scan(~r/class="dish"/, html)) == 3
    assert has_element?(view, ".dish", "da comprare")
    assert has_element?(view, ".composer .chip", "Più veloce")

    simulate(invents([invented(%{"nome" => "Tofu croccante"})], "Eccolo."))
    say(view, "Il secondo più croccante")
    assert has_element?(view, ".mine", "Il secondo più croccante")

    # Closing the page loses nothing.
    view = open(conn, day)
    before = Kitchens.meal(body(), day, "dinner")
    assert has_element?(view, ".dish h2", "Tofu croccante")

    view
    |> element(".dish:has(h2) button[phx-click=choose][phx-value-id='#{id("Tofu croccante")}']")
    |> render_click()

    {path, _} = assert_redirect(view)
    assert path == "/?giorno=#{day}&pasto=cena"

    meal = Kitchens.meal(body(), day, "dinner")
    refute meal["id"] == before["id"]
    assert %{"items" => %{"tofu-affumicato" => 180, "sedanini" => 60}, "pin" => true} = meal
    assert body()["recipes"][meal["id"]]["mode"] == "manual"

    {:ok, today, _} = live(conn, path)
    assert has_element?(today, ".why button", "Tofu croccante")
    today |> element(".why button") |> render_click()
    assert has_element?(today, "#ricetta .steps", "limone")
    assert has_element?(today, "#ricetta .steps", "Dora il tofu")
  end

  test "a photographed cooking requirement stays visible and rules out raw assembly", %{
    conn: conn,
    tomorrow: day
  } do
    falafel = "off-4056289451893"
    avocado = "off-2017360001682"
    beans = "off-8019730009469"
    ready(%{falafel => 120, avocado => 60, beans => 155})

    dish =
      invented(%{
        "nome" => "Falafel e avocado",
        "ingredienti" => [
          %{"codice" => falafel, "quantita" => 120},
          %{"codice" => avocado, "quantita" => 60}
        ],
        "passi" => ["Cuoci i falafel e servili con la polpa di avocado."],
        "minuti" => 15
      })

    simulate(invents([%{dish | "stile" => "da assemblare"}, dish]))
    view = conn |> open(day) |> start()
    say(view, "Parto dai falafel")
    assert has_element?(view, ".dish p.note", "Cuoci i falafel prima del consumo")
    refute has_element?(view, ".dish", "Da assemblare")
    assert has_element?(view, ".dish .ingredients", "60 g di polpa")

    assert_receive {:request, "https://api.openai.com/v1/responses", _, _, raw}
    facts = Jason.decode!(hd(Jason.decode!(raw)["input"])["content"])
    assert facts["cottura_obbligatoria"][falafel] =~ "Cuoci i falafel"
    assert Enum.any?(facts["prodotti"], &(&1 =~ avocado and &1 =~ "| g di polpa |"))
    assert Enum.any?(facts["prodotti"], &(&1 =~ beans and &1 =~ "| g sgocciolati |"))
  end

  defp id(name) do
    Invention.load(:home).body["messages"]
    |> Enum.flat_map(&(&1["dishes"] || []))
    |> Enum.find_value(&(&1["name"] == name && &1["id"]))
  end

  test "an open mini cake pack has a shorter deadline", %{conn: conn, tomorrow: day} do
    cake = "off-4335619023314"
    ready(%{cake => 150})

    dish =
      invented(%{
        "nome" => "Mini Cake",
        "ingredienti" => [%{"codice" => cake, "quantita" => 75}],
        "passi" => ["Cuoci in padella a fuoco lento per 10 minuti."]
      })

    simulate(invents([dish]))
    view = conn |> open(day) |> start()
    say(view, "E per dolce?")
    assert has_element?(view, ".dish .caution", "entro 24 ore dall’apertura")
    refute has_element?(view, ".dish .caution", "due giorni")
  end

  @tag :curated_catalog
  test "a failed answer can be asked again, and the message is kept", %{conn: conn, tomorrow: day} do
    simulate({:error, :timeout})
    ready()
    view = conn |> open(day) |> start()
    say(view, "Parto dal tofu")
    assert has_element?(view, "#m-errore")
    assert has_element?(view, ".mine", "Parto dal tofu")

    simulate(invents())
    view |> element("#m-errore button") |> render_click()
    render_async(view, 5_000)
    refute has_element?(view, "#m-errore")
    assert has_element?(view, ".dish")

    view |> element("button[aria-label=Opzioni]") |> render_click()
    view |> element("#opzioni button[phx-click=delete]") |> render_click()
    assert has_element?(view, "#consenso")
    assert Invention.load(:home).body["messages"] == []
  end

  @tag :curated_catalog
  test "an answer that arrives while the page is closed is found", %{conn: conn, tomorrow: day} do
    simulate(invents())
    ready()
    conn |> open(day) |> start()
    doc = Invention.load(:home)
    {:ok, chat} = Talk.add_user(doc.body, "Tre idee")
    {:ok, doc} = Talk.save(doc, chat)
    view = open(conn, day)
    assert has_element?(view, "#m-attesa")
    message = %{"role" => "assistant", "text" => "Eccomi.", "chips" => []}
    {:ok, _} = Talk.answer(doc, :invention, fn -> {:ok, Talk.append(doc.body, message)} end)
    render(view)
    refute has_element?(view, "#m-attesa")
    assert has_element?(view, ".theirs", "Eccomi.")
  end

  @tag :curated_catalog
  test "a logged meal is safe, and only meals to come are invented", %{
    conn: conn,
    tomorrow: day
  } do
    simulate(invents())
    ready()
    view = conn |> open(day) |> start()
    say(view, "Tre idee")

    doc = Kitchen.load(:home)
    key = Kitchen.key({Date.day_of_week(day) - 1, "dinner"})
    path = ["weeks", Kitchen.week_id(day), "meals", key, "done"]
    {:ok, _} = Kitchen.save(doc, put_in(doc.body, path, true))
    saved = Kitchens.meal(body(), day, "dinner")
    dish = id("Pasta golosa")

    # An old page cannot overwrite it, and a new one offers no button.
    render_click(view, "choose", %{"id" => dish})
    assert Kitchens.meal(body(), day, "dinner") == saved
    view = open(conn, day)
    refute has_element?(view, ".dish button[phx-click=choose]")
    refute has_element?(view, "#message-form")
    render_click(view, "choose", %{"id" => dish})
    assert Kitchens.meal(body(), day, "dinner") == saved

    assert {:error, {:live_redirect, %{to: "/inventa" <> _}}} =
             live(conn, "/inventa?giorno=#{Date.add(day, -5)}&pasto=cena")

    {:ok, view, _} = live(conn, "/?giorno=#{Date.add(day, -2)}&pasto=colazione")
    refute has_element?(view, "a[href^='/inventa']")
  end

  defp cream(name, style) do
    invented(%{
      "nome" => name,
      "stile" => style,
      "ingredienti" => [
        %{"codice" => "silken", "quantita" => 170},
        %{"codice" => "cacao", "quantita" => 8}
      ],
      "aromi" => ["cannella"],
      "passi" => ["Frulla il tofu vellutato con il cacao."],
      "minuti" => 5
    })
  end

  @tag :curated_catalog
  test "a breakfast is invented, chosen, and saved for the next ones", %{
    conn: conn,
    tomorrow: day
  } do
    names = [{"Crema al cacao", "dolce"}, {"Crema salata", "salato"}, {"Crema ricca", "proteico"}]
    simulate(invents(for {name, style} <- names, do: cream(name, style)))
    ready(%{"silken" => 400, "cacao" => 100})
    {:ok, today, _} = live(conn, "/?giorno=#{day}&pasto=colazione")
    link = "a[href='/inventa?giorno=#{day}&pasto=colazione']"
    today |> element(".tools button", "Cambia piatto") |> render_click()
    assert has_element?(today, "#idee " <> link, "Inventa una colazione")

    view = open(conn, day, "colazione")
    assert has_element?(view, "h1", "Inventa una colazione")
    assert has_element?(view, "#consenso h2", "Inventiamo una colazione")
    start(view, "5")
    assert has_element?(view, "#m-tempo", "Quanto tempo hai per la colazione?")
    assert has_element?(view, ".chip", "Qualcosa di salato")
    view |> element(".composer .chip", "Proponimi tre colazioni") |> render_click()
    render_async(view, 5_000)
    assert length(Regex.scan(~r/class="dish"/, render(view))) == 3
    assert %{"pasto" => "colazione", "minuti" => 5} = facts()

    # A double tap saves once and changes no meal.
    before = body()["weeks"]
    dish = id("Crema al cacao")
    render_click(view, "save", %{"id" => dish})
    render_click(view, "save", %{"id" => dish})
    assert has_element?(view, "[role=status]", "scegli una colazione")
    assert map_size(saved()) == 1
    assert body()["weeks"] == before

    # Choosing twice, or from a page left open, writes the same meal.
    render_click(view, "choose", %{"id" => dish})
    {path, _} = assert_redirect(view)
    assert path == "/?giorno=#{day}&pasto=colazione"
    meal = Kitchens.meal(body(), day, "breakfast")
    assert %{"id" => ^dish, "items" => %{"silken" => 170}, "pin" => true} = meal
    stale = open(conn, day, "colazione")
    render_click(stale, "choose", %{"id" => dish})
    assert Kitchens.meal(body(), day, "breakfast") == meal

    # It is found among the breakfasts, without a request.
    simulate({:error, :none})
    next = Date.add(day, 1)
    {:ok, today, _} = live(conn, "/?giorno=#{next}&pasto=colazione")
    today |> element("button[phx-value-name=ideas]") |> render_click()
    render_async(today, 20_000)
    assert has_element?(today, "#piatti-saved .idea", "Crema al cacao")

    # For a dinner the list says what it is for, and does not offer it.
    view = open(conn, next)
    view |> element(".saved-link", "Piatti salvati (1)") |> render_click()
    assert has_element?(view, "#salvati .dish header", "per colazione")
    refute has_element?(view, "#salvati .dish", "Con questo piatto")
    refute has_element?(view, "#salvati button[phx-click=choose]")
    before = body()
    render_click(view, "choose", %{"id" => dish})
    assert body() == before
  end

  @tag :curated_catalog
  test "a snack can be a sweet for after dinner", %{conn: conn, tomorrow: day} do
    simulate(invents([cream("Coppa al cacao", "goloso")]))
    ready(%{"silken" => 400, "cacao" => 100})
    view = conn |> open(day, "merenda") |> start("5")
    assert has_element?(view, "h1", "Inventa una merenda")
    view |> element(".composer .chip", "Un dolce per dopo cena") |> render_click()
    render_async(view, 5_000)
    assert has_element?(view, ".dish h2", "Coppa al cacao")
    assert facts()["pasto"] == "merenda"
    # The conversation is about one meal: dinner starts another one.
    refute has_element?(open(conn, day), ".dish")
    refute has_element?(open(conn, day), ".saved-link")
  end

  @tag :curated_catalog
  test "a dish composed by the app is among the saved ones", %{conn: conn, tomorrow: day} do
    doc = ready(%{"silken" => 400, "cacao" => 100})

    recipe = %{
      "id" => "pezzi-prova",
      "template" => "spuntino-prova",
      "name" => "Tofu vellutato al cacao",
      "slots" => ["snack"],
      "items" => %{"silken" => 170, "cacao" => 8},
      "total" => 5,
      "hands" => 5,
      "steps" => ["Frulla tutto."]
    }

    doc = Kitchen.load(:home) || doc
    {:ok, saved} = Invention.save_recipe(doc.body, recipe, "È cremoso.", day)
    {:ok, _} = Kitchen.save(doc, saved)

    view = open(conn, day, "merenda")
    view |> element(".saved-link") |> render_click()
    assert has_element?(view, "#salvati .dish header", "Per merenda o dopo cena")
    view |> element("#salvati button[phx-click=choose]") |> render_click()
    assert_redirect(view)

    assert %{"id" => "pezzi-prova", "items" => %{"silken" => 170, "cacao" => 8}} =
             Kitchens.meal(body(), day, "snack")
  end

  @tag :curated_catalog
  test "when no dish is good the page says why, and leads to those of the app", %{
    conn: conn,
    tomorrow: day
  } do
    simulate(invents())
    ready()
    view = conn |> open(day) |> start("5")
    say(view, "Tre idee")
    assert has_element?(view, "#m-errore", "5 minuti che hai")
    refute has_element?(view, ".dish")
    # Two requests: the count and the answer. Another one only when it is asked for.
    assert_received {:request, _, _, _, _}
    assert_received {:request, _, _, _, _}
    refute_received {:request, _, _, _, _}

    href = "/?giorno=#{day}&pasto=cena&piatti=tutti"
    assert has_element?(view, "#m-errore a[href='#{href}']", "Scegli un altro piatto")
    {:ok, today, _} = live(conn, href)
    assert has_element?(today, "#idee")
    render_async(today, 20_000)
  end

  @tag :curated_catalog
  test "an old proposal follows the choices of now", %{conn: conn, tomorrow: day} do
    simulate(invents())
    ready()
    view = conn |> open(day) |> start()
    say(view, "Tre idee")
    dish = id("Pasta golosa")
    before = Kitchens.meal(body(), day, "dinner")
    button = ".dish button[phx-click=choose]"
    assert has_element?(view, button)

    change = fn change ->
      doc = Kitchen.load(:home)
      {:ok, _} = Kitchen.save(doc, change.(doc.body))
      view = open(conn, day)
      refute has_element?(view, button)
      render_click(view, "choose", %{"id" => dish})
      assert Kitchens.meal(body(), day, "dinner") == before
      view
    end

    # The dish needs more pasta than there is.
    view = change.(&Map.put(&1, "home_only", true))
    assert has_element?(view, ".dish .caution", "manca qualcosa in casa")
    refused = &Map.merge(&1, %{"home_only" => false, "ratings" => %{"sedanini" => 1}})
    assert has_element?(change.(refused), ".dish .caution", "hai escluso")
    avoided = &put_in(Map.put(&1, "ratings", %{}), ["plan", "avoid"], ["tofu"])
    assert has_element?(change.(avoided), ".dish .caution", "hai escluso")
  end

  @tag :curated_catalog
  test "after midnight the meal of yesterday does not change", %{conn: conn, tomorrow: day} do
    simulate(invents())
    ready()
    view = conn |> open(day) |> start()
    say(view, "Tre idee")
    yesterday = Date.add(day, -2)
    before = body()

    :sys.replace_state(view.pid, fn state ->
      update_in(state.socket, &Phoenix.Component.assign(&1, date: yesterday))
    end)

    render_click(view, "choose", %{"id" => id("Pasta golosa")})
    assert body() == before
  end

  @tag :curated_catalog
  test "the time is asked first, and can change for the next proposals", %{
    conn: conn,
    tomorrow: day
  } do
    simulate(invents())
    ready()
    view = open(conn, day)
    view |> form("#consenso", %{"share" => "yes"}) |> render_submit()
    assert has_element?(view, "#m-tempo", "Quanto tempo hai per la cena?")
    refute has_element?(view, "#m-tempo", "Fuori")
    # Nothing is asked without a time, or with one that is not a time to cook.
    render_submit(view, "say", %{"text" => "Ciao"})
    render_click(view, "time", %{"time" => "skip"})
    refute has_element?(view, "#composer")
    refute_received {:request, _, _, _, _}

    quick = for name <- ~w(Uno Due Tre), do: invented(%{"nome" => name, "minuti" => 5})
    simulate(invents(quick))
    view |> element("#m-tempo button", "Assemblo o scaldo") |> render_click()
    assert has_element?(view, "#composer .chip", "Ho 5 minuti")
    say(view, "Tre idee")
    assert %{"minuti" => 5, "tempo" => "poco"} = facts()
    refute has_element?(view, "#composer .chip", "Tre idee per il tempo che ho")

    view |> element("#composer .chip", "Ho 5 minuti") |> render_click()
    view |> element("#tempo button", "Ho tempo") |> render_click()
    refute has_element?(view, "#tempo")
    simulate(invents())
    view |> element("#composer .chip", "Tre idee per il tempo che ho") |> render_click()
    render_async(view, 5_000)
    assert %{"minuti" => "senza limiti", "tempo" => "con calma"} = facts()

    # The answer holds for this meal and does not touch the usual week.
    assert has_element?(open(conn, day), "#composer .chip", "Ho tempo")
    refute has_element?(open(conn, day, "pranzo"), "#composer")
    assert body()["weeks"][Kitchen.week_id(day)]["modes"] in [nil, %{}]
  end

  @tag :curated_catalog
  test "a conversation begun before the question goes on", %{conn: conn, tomorrow: day} do
    simulate(invents())
    ready()
    view = conn |> open(day) |> start()
    say(view, "Tre idee")
    doc = Invention.load(:home)
    {:ok, _} = Talk.save(doc, Map.delete(doc.body, "time"))
    view = open(conn, day)
    assert has_element?(view, "#message-form")
    refute has_element?(view, "#m-tempo button")
  end

  # The last generation that was asked, without the count of its tokens.
  defp facts do
    assert_receive {:request, "https://api.openai.com/v1/responses", _, _, raw}
    Jason.decode!(hd(Jason.decode!(raw)["input"])["content"])
  end

  @tag :curated_catalog
  test "a dish is saved, found for another meal without a request, and taken away", %{
    conn: conn,
    tomorrow: day
  } do
    simulate(invents())
    ready(%{"tofu-affumicato" => 180, "sedanini" => 500})
    view = conn |> open(day) |> start()
    before = Kitchens.meal(body(), day, "dinner")
    say(view, "Tre idee")
    dish = id("Pasta golosa")
    refute has_element?(view, ".saved-link")
    view |> element(card("Pasta golosa") <> "[phx-click=save]") |> render_click()
    assert %{^dish => %{"name" => "Pasta golosa", "mode" => "manual"}} = saved()
    assert Kitchens.meal(body(), day, "dinner") == before
    assert has_element?(view, card("Pasta golosa") <> "[phx-click=unsave]")

    # It stays when the conversation is over.
    assert_received {:request, _, _, _, _}
    assert_received {:request, _, _, _, _}
    :ok = Invention.delete(:home)
    simulate({:error, :none})
    lunch = Date.add(day, 1)
    {:ok, today, _} = live(conn, "/?giorno=#{lunch}&pasto=pranzo")
    today |> element("button[phx-value-name=ideas]") |> render_click()
    render_async(today, 20_000)
    assert has_element?(today, "#piatti-saved .idea", "Pasta golosa")
    today |> element("#piatti-saved .idea", "Pasta golosa") |> render_click()
    assert %{"id" => ^dish} = Kitchens.meal(body(), lunch, "lunch")

    # And it can be chosen from the page of the invented dishes, without consent.
    view = open(conn, day)
    assert has_element?(view, "#consenso")
    view |> element(".saved-link", "Piatti salvati (1)") |> render_click()
    view |> element("#salvati button[phx-click=choose]") |> render_click()
    assert_redirect(view)
    assert %{"id" => ^dish} = Kitchens.meal(body(), day, "dinner")
    assert is_map_key(saved(), dish)

    # A dish refused later is still there to be taken away, not to be chosen.
    doc = Kitchen.load(:home)
    {:ok, _} = Kitchen.save(doc, Map.put(doc.body, "recipe_ratings", %{dish => 1}))
    view = open(conn, Date.add(day, 2))
    before = body()
    view |> element(".saved-link") |> render_click()
    assert has_element?(view, "#salvati .caution", "Hai votato «Mai»")
    refute has_element?(view, "#salvati button[phx-click=choose]")
    render_click(view, "choose", %{"id" => dish})
    assert body() == before

    view = open(conn, day)
    view |> element(".saved-link") |> render_click()
    view |> element("#salvati button[phx-click=unsave]") |> render_click()
    assert has_element?(view, "#salvati", "nessun piatto salvato")
    assert saved() == %{}
    # The meals that have it keep their recipe.
    assert body()["recipes"][dish]["steps"] != []
    refute_received {:request, _, _, _, _}
  end
end
