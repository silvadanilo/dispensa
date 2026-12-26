defmodule DispensaWeb.TrialLiveTest do
  @moduledoc "«Com’è venuto?» after a dish somebody cooked, and what it says the next time."
  use ExUnit.Case, async: true
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Dishes, Kitchen, Kitchens, Rules, Trials}
  alias DispensaWeb.Display
  @endpoint DispensaWeb.Endpoint

  setup do
    browser = Kitchens.isolated_live()
    Kitchens.curated_catalog()
    browser
  end

  defp body(scope), do: Kitchen.load(scope).body
  defp trials(scope), do: body(scope)["trials"]

  defp ready(scope, change \\ & &1),
    do: Kitchens.ready(scope, &(&1 |> Kitchens.with_menu() |> change.()))

  defp elsewhere(scope, change) do
    doc = Kitchen.load(scope)
    {:ok, _} = Kitchen.save(doc, change.(doc.body))
  end

  defp known(body), do: Map.merge(Kitchen.catalog("recipes"), body["recipes"])

  defp cooked(body, date, answers, slot \\ "lunch") do
    key = Kitchen.key({Date.day_of_week(date) - 1, slot})
    body = Kitchen.toggle_done(body, Kitchen.week_id(date), key, known(body))
    {:ok, body} = Trials.put(body, date, slot, answers, known(body))
    body
  end

  defp open(conn, slot \\ "pranzo", date \\ nil) do
    day = if date, do: "giorno=#{date}&", else: ""
    {:ok, view, _} = live(conn, "/?#{day}pasto=#{slot}")
    view
  end

  defp eat(view, text \\ "Mangiato") do
    view |> element(".act button", text) |> render_click()
    view
  end

  defp quick(view, text), do: view |> element(".trial-ask .chip", text) |> render_click()
  defp press(view, text), do: view |> element("#prova button", text) |> render_click()

  defp more(view),
    do: view |> element(".trial-ask button", "Aggiungi qualcosa") |> render_click()

  test "one tap answers after a dish somebody cooked, and can be taken back", %{
    scope: scope,
    conn: conn
  } do
    ready(scope)
    view = conn |> open() |> eat()
    assert has_element?(view, ".trial-ask h2", "Com’è venuto?")
    # The page went on, and the question does not stand in the way.
    assert has_element?(view, ".hero h1", "Colazione")
    refute has_element?(view, ".sheet")
    refute trials(scope)

    quick(view, "Così così")
    assert [%{"result" => "soso"} = trial] = trials(scope)
    assert trial["items"] == Kitchens.plate("lunch")
    assert has_element?(view, ".trial-ask .chip[aria-pressed=true]", "Così così")
    assert has_element?(view, ".toast", "Segnato: così così.")

    # A second tap on the same answer is the same answer.
    version = Kitchen.load(scope).version
    quick(view, "Così così")
    assert Kitchen.load(scope).version == version

    quick(view, "Venuto bene")
    assert [%{"result" => "good"}] = trials(scope)
    view |> element("button[phx-click=undo]") |> render_click()
    assert [%{"result" => "soso"}] = trials(scope)
  end

  test "a quick snack is asked about, a single product is not", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    view = conn |> open("merenda") |> eat()
    assert has_element?(view, ".trial-ask")

    fruit = %{"id" => "frutto", "name" => "Banana", "mode" => "manual", "total" => 5}

    fruit =
      Map.merge(fruit, %{"items" => %{"banana" => 120}, "slots" => ["snack"], "steps" => []})

    elsewhere(scope, fn body ->
      day = "#{Date.day_of_week(today) - 1}-snack"
      meal = %{"id" => "frutto", "items" => fruit["items"]}

      body
      |> Map.delete("trial_prompts")
      |> put_in(["recipes", "frutto"], fruit)
      |> put_in(["weeks", Kitchen.week_id(today), "meals", day], meal)
    end)

    view = conn |> open("merenda") |> eat()
    refute has_element?(view, ".trial-ask")
    refute body(scope)["trial_prompts"]
  end

  test "nothing is asked after a meal of last week or a second question", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)

    view = conn |> open("pranzo", Date.add(today, -3)) |> eat()
    refute has_element?(view, ".trial-ask")
    refute body(scope)["trial_prompts"]

    view = conn |> open() |> eat()
    assert has_element?(view, ".trial-ask")
    view |> element(".trial-ask button[aria-label='Chiudi la domanda']") |> render_click()
    refute has_element?(view, ".trial-ask")

    # Taken back and logged again: the question was there already.
    for _ <- 1..2,
        do: view |> element(".meal-row button[phx-value-slot=lunch]") |> render_click()

    assert Kitchens.meal(body(scope), today, "lunch")["done"]
    refute has_element?(view, ".trial-ask")
  end

  test "the question goes when the meal is taken back", %{scope: scope, conn: conn, today: today} do
    ready(scope)
    view = conn |> open() |> eat()
    view |> element("button[phx-click=undo]") |> render_click()
    refute Kitchens.meal(body(scope), today, "lunch")["done"]
    refute has_element?(view, ".trial-ask")
    render_click(view, "trial-quick", %{"answer" => "good"})
    refute trials(scope)
    refute body(scope)["trial_prompts"]
  end

  test "after three questions without an answer it stops, and says so before", %{
    scope: scope,
    conn: conn
  } do
    ready(scope, &Map.put(&1, "trial_prompts", %{"ignored" => 2}))
    view = conn |> open() |> eat()
    assert has_element?(view, ".trial-ask", "Se non rispondi, non lo chiedo più.")
    # Who logged the meal from the bottom of the page is taken to the question.
    assert has_element?(view, ".trial-ask[tabindex='-1'][phx-mounted*=focus]")
    view = conn |> open("cena") |> eat()
    refute has_element?(view, ".trial-ask")

    # It is still there for who looks for it, with the way to be asked again.
    view = open(conn, "cena")
    view |> element("button[phx-click=trial-open]") |> render_click()
    assert has_element?(view, "#prova .switch[aria-checked=false]", "In pausa")
    view |> element("#prova .switch") |> render_click()
    assert has_element?(view, "#prova .switch[aria-checked=true]")
    assert Trials.asking(body(scope)) == :on
    view |> element("#prova .switch") |> render_click()
    assert Trials.asking(body(scope)) == :off
  end

  test "the details are optional and are found again in the meal and in its recipe", %{
    scope: scope,
    conn: conn
  } do
    ready(scope)
    view = conn |> open() |> eat()
    quick(view, "Così così")
    more(view)
    assert has_element?(view, "#prova .chip[aria-pressed=true]", "Così così")
    press(view, "Troppo liquida")
    press(view, "Di più")
    form = element(view, "#prova-form")

    render_submit(form, %{"trial" => %{"minutes" => "10", "changes" => "meno acqua"}})
    assert has_element?(view, "#prova [role=alert]", "La ricetta dice già")
    assert has_element?(view, "#prova textarea", "meno acqua")

    render_change(form, %{"trial" => %{"minutes" => "35", "changes" => "meno acqua"}})
    press(view, "Con una modifica")
    render_submit(form, %{"trial" => %{"minutes" => "35", "changes" => "meno acqua"}})
    refute has_element?(view, "#prova")

    assert [%{"minutes" => 35, "texture" => "wet", "again" => "changed"} = trial] = trials(scope)
    assert trial["changes"] == "meno acqua"

    view = open(conn)

    assert has_element?(
             view,
             ".trial-said",
             "Così così, consistenza troppo liquida, 35 minuti in tutto"
           )

    view |> element(".chips button[phx-value-name=recipe]") |> render_click()
    assert has_element?(view, "#ricetta .trial-said", "«meno acqua»")
    assert has_element?(view, "#ricetta", "Provato da te una volta, oggi.")
    view |> element("#ricetta button[phx-click=trial-open]") |> render_click()
    press(view, "Togli queste risposte")
    refute trials(scope)
  end

  test "«Lo rifaresti? No» offers the vote and decides nothing", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope, &cooked(&1, today, %{"result" => "bad"}))
    view = open(conn)
    view |> element("button[phx-click=trial-open]") |> render_click()
    view |> element("#prova [aria-label='Lo rifaresti?'] .chip", "No") |> render_click()
    view |> element("#prova-form") |> render_submit(%{"trial" => %{"changes" => ""}})
    assert has_element?(view, "#prova-voto .votes")
    assert body(scope)["recipe_ratings"] == %{}
    view |> element("#prova-voto .votes button", "Solo se serve") |> render_click()

    assert body(scope)["recipe_ratings"] == %{
             Kitchens.meal(body(scope), today, "lunch")["id"] => 2
           }

    refute has_element?(view, ".sheet")
  end

  test "the dish that comes back says how it went, with its minutes and its doses", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    items = %{Kitchens.plate("lunch") | "sedanini" => 85}

    ready(scope, fn body ->
      body
      |> cooked(Date.add(today, -1), %{
        "result" => "good",
        "time" => "more",
        "minutes" => 40,
        "changes" => "aggiunto limone"
      })
      |> then(&Dishes.put(&1, today, "lunch", items, Kitchen.catalog("catalog"), known(&1)))
    end)

    view = open(conn)
    assert has_element?(view, ".why", "«aggiunto limone»")
    assert has_element?(view, ".figures div", "40")
    assert has_element?(view, ".hero-text", "Il tempo è quello che hai segnato tu")

    # The same from «Altro», which closes after it; then taken back.
    before = Kitchens.meal(body(scope), today, "lunch")["items"]
    view |> element(".tools button", "Altro") |> render_click()
    view |> element("#altro button", "Come l’altra volta") |> render_click()
    refute has_element?(view, "#altro")
    assert Kitchens.meal(body(scope), today, "lunch")["items"] == Kitchens.plate("lunch")
    view |> element("button[phx-click=undo]") |> render_click()
    assert Kitchens.meal(body(scope), today, "lunch")["items"] == before

    view |> element(".chips button[phx-value-name=recipe]") |> render_click()
    assert has_element?(view, "#ricetta .trial-last", "ieri")
    assert has_element?(view, "#ricetta .trial-last", "60 g invece di 85 g")

    assert has_element?(
             view,
             "#ricetta",
             "Composto da Dispensa con una sua tecnica, senza una prova"
           )

    view |> element("#ricetta button", "Come l’altra volta") |> render_click()
    assert Kitchens.meal(body(scope), today, "lunch")["items"] == Kitchens.plate("lunch")
    refute has_element?(view, "button", "Come l’altra volta")

    # Late taps do nothing.
    render_click(view, "trial-doses", %{})
    assert length(trials(scope)) == 1
  end

  test "a dish that failed offers the vote once", %{scope: scope, conn: conn, today: today} do
    ready(scope)
    view = conn |> open() |> eat()
    refute has_element?(view, "button[phx-click=trial-vote]")
    render_click(view, "trial-vote", %{})
    refute has_element?(view, ".sheet")

    quick(view, "Non riuscito")
    refute has_element?(view, ".sheet")
    assert has_element?(view, ".trial-ask button[phx-click=trial-vote]")

    # The offer is on the page already: the details do not repeat it.
    more(view)
    view |> element("#prova [aria-label='Lo rifaresti?'] .chip", "No") |> render_click()
    view |> element("#prova-form") |> render_submit(%{"trial" => %{"changes" => ""}})
    refute has_element?(view, ".sheet")

    view |> element("button[phx-click=trial-vote]") |> render_click()
    assert has_element?(view, "#prova-voto", "non lo rifaresti")
    view |> element("#prova-voto .votes button", "Solo se serve") |> render_click()
    refute has_element?(view, ".sheet")
    refute has_element?(view, "button[phx-click=trial-vote]")
    assert Kitchens.meal(body(scope), today, "lunch")["done"]
  end

  test "who said «Non mi va così» of a dish is not offered the vote", %{scope: scope, conn: conn} do
    ready(scope, fn body ->
      recipe = known(body)[Kitchens.meal(body, Display.today_in_rome(), "lunch")["id"]]
      dish = Rules.dish(recipe, Kitchens.plate("lunch"))
      attrs = Map.merge(dish, %{"feel" => "less", "slot" => "lunch"})
      {:ok, body} = Rules.add(body, attrs, Display.today_in_rome())
      body
    end)

    view = conn |> open() |> eat()
    quick(view, "Non riuscito")
    refute has_element?(view, "button[phx-click=trial-vote]")
  end

  test "the question can be turned off and on in the settings", %{scope: scope, conn: conn} do
    ready(scope)
    {:ok, settings, _} = live(conn, "/impostazioni?apri=cucina")
    settings |> element("button[role=switch]", "Chiedimi com’è venuto") |> render_click()
    assert has_element?(settings, "button[phx-click=trial-prompts][aria-checked=false]")
    refute conn |> open() |> eat() |> has_element?(".trial-ask")

    {:ok, settings, _} = live(conn, "/impostazioni?apri=cucina")
    settings |> element("button[phx-click=trial-prompts][aria-checked=false]") |> render_click()
    assert has_element?(settings, "button[phx-click=trial-prompts][aria-checked=true]")
    refute body(scope)["trial_prompts"]["off"]
  end

  test "an answer on a kitchen changed elsewhere is not written over it", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    view = conn |> open() |> eat()
    more(view)
    press(view, "Troppo densa")
    elsewhere(scope, &Map.put(&1, "home_only", true))
    view |> element("#prova-form") |> render_submit(%{"trial" => %{"changes" => ""}})
    assert has_element?(view, ".toast.error", "altro dispositivo")
    refute trials(scope)
    refute has_element?(view, "#prova")
    quick(view, "Venuto bene")
    assert length(trials(scope)) == 1

    # Taken back on the other device: there is nothing to answer about.
    elsewhere(scope, fn body ->
      key = Kitchen.key({Date.day_of_week(today) - 1, "lunch"})
      Kitchen.toggle_done(body, Kitchen.week_id(today), key, known(body))
    end)

    quick(view, "Non riuscito")
    assert has_element?(view, ".toast.error")
    refute has_element?(view, ".trial-ask")
  end

  test "what comes from the page is not trusted", %{scope: scope, conn: conn} do
    ready(scope)
    view = open(conn)

    for {event, params} <- [
          {"trial-quick", %{"answer" => "good"}},
          {"trial-open", %{}},
          {"trial-open", %{"from" => "asked"}},
          {"trial-set", %{"field" => "result", "answer" => "good"}},
          {"trial-type", %{"trial" => %{"changes" => "x"}}},
          {"trial-save", %{"trial" => "x"}},
          {"trial-remove", %{}},
          {"trial-doses", %{}}
        ] do
      render_click(view, event, params)
      refute trials(scope)
    end

    eat(view)
    render_click(view, "trial-quick", %{"answer" => "ottimo"})
    more(view)
    render_click(view, "trial-set", %{"field" => "nome", "answer" => "good"})
    render_click(view, "trial-set", %{"field" => "result", "answer" => "x"})
    render_click(view, "trial-type", %{"trial" => %{"changes" => %{}, "minutes" => ["5"]}})
    render_click(view, "trial-type", %{"trial" => "x"})
    view |> element("#prova-form") |> render_submit(%{})
    refute trials(scope)
    render_click(view, "trial-save", %{"trial" => "x"})
    refute trials(scope)
  end

  test "a damaged kitchen still opens", %{scope: scope, conn: conn, today: today} do
    dish = %{"id" => "a", "on" => true, "about" => "dish:x", "feel" => "never"}

    ready(scope, fn body ->
      [trial] = cooked(body, today, %{"result" => "good"})["trials"]
      body = cooked(body, today, %{"result" => "good"})

      Map.merge(body, %{
        "trials" => [Map.delete(trial, "items"), %{trial | "items" => "riso"}],
        "trial_prompts" => "?",
        "sweets" => "?",
        "rules" => [
          Map.merge(dish, %{"name" => "X", "foods" => "riso"}),
          Map.merge(dish, %{"name" => %{}, "foods" => ["riso"]})
        ]
      })
    end)

    for path <- ["/", "/?pasto=pranzo", "/?pasto=cena", "/gusti", "/impostazioni"],
        do: assert({:ok, _, _} = live(conn, path))

    {:ok, view, _} = live(conn, "/gusti")
    view |> element("button", "3-4 giorni") |> render_click()
    assert body(scope)["sweets"]["days"] == "3-4"
  end
end
