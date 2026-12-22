defmodule DispensaWeb.HomeLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Dispensa.{Kitchen, Repo}
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)

    conn =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    assert redirected_to(conn) == "/"
    {:ok, view, _} = live(recycle(conn), "/")
    render_click(view, "day", %{"value" => "0"})
    [week] = Map.keys(body()["weeks"])
    %{view: view, week: week, conn: conn}
  end

  defp recipes, do: Map.merge(Kitchen.catalog("recipes"), body()["recipes"])
  defp body, do: Kitchen.load(:home).body
  defp meals(week), do: Kitchen.meals(body(), week)

  # Staples sold everywhere fill a week in every shop. Personal copies are not
  # used in suggestions, so a shop without catalogued products leaves gaps.
  defp without_staples(conn) do
    doc = Kitchen.load(:home)
    staples = Map.take(Kitchen.catalog("catalog"), ~w(pasta toscana burro))
    {:ok, _} = Kitchen.save(doc, Map.put(doc.body, "foods", staples))
    {:ok, view, _} = live(recycle(conn), "/")
    view
  end

  test "a product can be marked to be used whole, off by default", %{view: view, week: week} do
    id = "tg-bonduelle-ratatouille"
    planned = body()["weeks"]
    render_click(view, "product", %{"id" => id})
    assert has_element?(view, "#use-whole", "tutti i 375 g")
    refute has_element?(view, "#use-whole input[checked]")
    view |> element("#use-whole input") |> render_click()
    assert body()["use_whole"] == %{id => true}
    assert has_element?(view, "#use-whole input[checked]")
    assert body()["weeks"] == planned
    view |> element("#use-whole input") |> render_click()
    assert body()["use_whole"] == %{}

    # A whole pack of pasta is not a serving.
    render_click(view, "product", %{"id" => "pasta"})
    refute has_element?(view, "#use-whole")
    render_click(view, "use-whole", %{"id" => "pasta"})
    assert body()["use_whole"] == %{}

    # A dish picked by hand uses it up as well.
    {dish, food} =
      Enum.find_value(Kitchen.catalog("recipes"), fn {dish, r} ->
        food =
          "lunch" in r["slots"] and r["pizza"] != true and
            Enum.find(Map.keys(r["items"]), fn food ->
              pack = Dispensa.Portions.whole_pack(Kitchen.catalog("catalog")[food])
              pack && pack != r["items"][food]
            end)

        food && {dish, food}
      end)

    render_click(view, "use-whole", %{"id" => food})
    render_click(view, "panel", %{"panel" => "swap", "slot" => "lunch"})
    render_click(view, "choose", %{"id" => dish})
    lunch = meals(week)["0-lunch"]
    assert lunch["id"] == dish
    assert lunch["items"][food] == Dispensa.Portions.whole_pack(Kitchen.catalog("catalog")[food])
  end

  test "search a cooked dish by ingredient, inspect timing and preserve it across regeneration",
       %{view: view, week: week, conn: conn} do
    before = body()
    view |> element("#dish-lunch [phx-value-panel=swap]") |> render_click()
    view |> form("#find-dish", query: "inesistente") |> render_change()
    assert has_element?(view, "#pop-swap [role=status]", "Nessun piatto trovato")
    refute has_element?(view, "#pop-swap .option")
    view |> form("#find-dish", query: "  RAGU DI TOFU ") |> render_change()
    assert has_element?(view, "#pop-swap [phx-value-id^=auto-pasta-ragu-]", "ragù di tofu")
    view |> form("#find-dish", query: "Soffritto") |> render_change()
    selector = "#pop-swap .option[phx-value-id^=auto-pasta-legumi-]"
    assert has_element?(view, selector, "10 min attivi · 25 min totali")
    refute has_element?(view, "#pop-swap [phx-value-id^=auto-bowl-]")
    assert body() == before

    [id | _] =
      LazyHTML.from_fragment(render(view))
      |> LazyHTML.query(selector)
      |> LazyHTML.attribute("phx-value-id")

    view |> element("#pop-swap [phx-value-id='#{id}']") |> render_click()
    saved = body()["recipes"][id]
    assert saved["items"]["soffritto"] == 40
    assert meals(week)["0-lunch"] == %{"id" => id, "pin" => true}
    view |> form(".regen", mode: "instant") |> render_submit()
    assert meals(week)["0-lunch"]["id"] == id
    assert body()["recipes"][id] == saved
    assert body()["stock"] == before["stock"]
    {:ok, again, _} = live(recycle(conn), "/")
    render_click(again, "day", %{"value" => "0"})
    assert has_element?(again, "#dish-lunch img[src='/art/pasta.svg']")
    again |> element("#dish-lunch .dish-main") |> render_click()
    assert has_element?(again, "#pop-meal li", "sgocciolati")
    assert has_element?(again, "#pop-meal", "25 min totali")
    assert has_element?(again, "#pop-meal", "10 min attivi")
  end

  test "a stale breakfast choice never overwrites a concurrent save or reports success", %{
    view: view,
    week: week,
    conn: conn
  } do
    render_click(view, "panel", %{"panel" => "swap", "slot" => "breakfast"})
    {:ok, other, _} = live(recycle(conn), "/")
    render_click(other, "day", %{"value" => "0"})
    render_click(other, "done", %{"slot" => "breakfast"})
    saved = Kitchen.load(:home)
    assert Kitchen.meals(saved.body, week)["0-breakfast"]["done"]
    render_click(view, "choose", %{"id" => "limone-cruesli"})
    assert has_element?(view, ".notice.error", "altro dispositivo")
    refute has_element?(view, ".notice.info")
    assert has_element?(view, "#dish-breakfast.logged")
    assert Kitchen.load(:home) == saved
  end

  test "a shared arrival supplies a new idea without changing saved meals or overriding a later filter",
       %{view: view, week: week} do
    render_submit(view, "save-stores", %{"stores" => ["Crai"], "strict" => "yes"})
    old = body()
    id = "off-4006381333931"

    soy = %{
      "id" => id,
      "barcode" => "4006381333931",
      "brand" => "Prova",
      "store" => "Crai",
      "name" => "Yogurt di soia ai mirtilli",
      "unit" => "g",
      "pack" => 400,
      "ingredients" => "Soia, acqua e mirtilli",
      "kcal" => 60,
      "carbs" => 5,
      "protein" => 4,
      "fat" => 2.5,
      "discovered" => true,
      "source" => "https://example.org/soy",
      "added_at" => 1_797_840_000
    }

    Repo.insert!(%Kitchen{key: "catalog.v1.barcode", body: %{"added" => %{id => soy}}})
    send(view.pid, :catalog_changed)
    render_click(view, "nav", %{"tab" => "catalog"})
    render_change(view, "search", %{"query" => "", "store" => "Crai", "filter" => "recent"})
    suggestion = ".discover [phx-value-id='#{id}']"
    assert has_element?(view, suggestion <> " .fit-reasons", "proteine")
    assert has_element?(view, suggestion, "Idea veloce")
    view |> element(suggestion) |> render_click()
    assert has_element?(view, "#pop-product .suggest", "mirtilli")
    assert body() == old

    [variant | _] =
      LazyHTML.from_fragment(render(view))
      |> LazyHTML.query("#pop-product [phx-click=idea]")
      |> LazyHTML.attribute("phx-value-id")

    render_click(view, "close")
    render_submit(view, "save-stores", %{"stores" => ["Tigros"], "strict" => "yes"})
    render_click(view, "idea", %{"id" => variant, "slot" => "breakfast"})
    assert meals(week) == Kitchen.meals(old, week)
    assert has_element?(view, ".notice.error", "preferenze attuali")
    refute body()["recipes"][variant]
    render_submit(view, "save-stores", %{"stores" => ["Crai"], "strict" => "yes"})
    render_click(view, "idea", %{"id" => variant, "slot" => "breakfast"})
    assert meals(week)["0-breakfast"] == %{"id" => variant, "pin" => true}
    assert body()["recipes"][variant]["items"][id] == 200
  end

  test "catalogue variants can be chosen, rated and reopened without rewriting the week", %{
    view: view,
    week: week,
    conn: conn
  } do
    for {slot, family} <- [{"breakfast", "yogurt"}, {"lunch", "bowl"}] do
      original = body()
      render_click(view, "panel", %{"panel" => "swap", "slot" => slot})
      selector = "#pop-swap .option[phx-value-id^='auto-#{family}-']"
      assert has_element?(view, selector, "Dal catalogo")
      assert body() == original

      [id | _] =
        LazyHTML.from_fragment(render(view))
        |> LazyHTML.query(selector)
        |> LazyHTML.attribute("phx-value-id")

      view |> element("#pop-swap [phx-value-id='#{id}']") |> render_click()
      m = meals(week)["0-#{slot}"]
      assert m["pin"]
      r = body()["recipes"][m["id"]]
      assert r["template"] == family
      assert body()["stock"] == original["stock"]
      render_click(view, "panel", %{"panel" => "meal", "slot" => slot})
      assert has_element?(view, "#pop-meal", "Piatto composto dal catalogo")
      assert has_element?(view, "#pop-meal li", hd(r["steps"]))
      view |> element("#pop-meal [title=Preferito]") |> render_click()
      assert body()["recipe_ratings"][m["id"]] == 5
      render_click(view, "close")
    end

    saved = body()
    {:ok, other, _} = live(recycle(conn), "/")
    render_click(other, "day", %{"value" => "0"})
    assert saved == body()

    for slot <- ["breakfast", "lunch"] do
      m = meals(week)["0-#{slot}"]
      assert has_element?(other, "#dish-#{slot}", saved["recipes"][m["id"]]["name"])
    end
  end

  test "a session left open across midnight does not fill a past week on store change", %{
    conn: conn
  } do
    view = without_staples(conn)
    # Open a partial week from the outset. Regenerating a saved past
    # week is no longer allowed to erase meals to create test gaps.
    render_submit(view, "save-stores", %{"stores" => ["Crai"], "strict" => "yes"})
    render_click(view, "week", %{"step" => "-7"})
    [week, _] = Map.keys(body()["weeks"]) |> Enum.sort()

    previous = meals(week)
    assert map_size(previous) < 28

    # Simulate a socket mounted on the last Sunday, before the week ended.
    sunday = Date.add(Date.from_iso8601!(week), 6)
    {:ok, view, _} = live(recycle(conn), "/?date=#{sunday}")

    :sys.replace_state(view.pid, fn state ->
      %{state | socket: Phoenix.Component.assign(state.socket, :today, sunday)}
    end)

    render_submit(view, "save-stores", %{"stores" => ~w(Lidl Tigros Esselunga), "strict" => "yes"})

    assert body()["stores"]["preferred"] == ~w(Esselunga Lidl Tigros)
    assert meals(week) == previous
  end

  for action <- ~w(targets stores ratings recipe_ratings) do
    test "#{action} changes leave the unlogged meals of a past week alone", %{view: view} do
      render_click(view, "week", %{"step" => "-7"})
      [week, _] = Map.keys(body()["weeks"]) |> Enum.sort()
      previous = meals(week)
      assert map_size(previous) == 28
      refute Enum.any?(previous, fn {_, m} -> m["done"] || m["pin"] end)
      lunch = previous["0-lunch"]

      case unquote(action) do
        "targets" ->
          params = %{"kcal" => "2200", "protein" => "120", "carbs" => "280", "fat" => "67"}
          render_submit(view, "targets", params)
          assert body()["targets"]["kcal"] == 2200

        "stores" ->
          params = %{"stores" => ["Crai"], "strict" => "yes", "apply" => "yes"}
          render_submit(view, "save-stores", params)
          assert body()["stores"]["preferred"] == ["Crai"]

        field ->
          [food | _] = Map.keys(Kitchen.items(lunch, recipes()))
          id = if field == "ratings", do: food, else: lunch["id"]
          render_click(view, "rate", %{"field" => field, "id" => id, "value" => "1"})
          assert body()[field][id] == 1
      end

      assert meals(week) == previous
    end
  end

  test "reopening a partial week fills only the missing breakfasts from today onward", %{
    week: week,
    conn: conn
  } do
    doc = Kitchen.load(:home)
    remaining = Map.reject(meals(week), fn {k, _} -> String.ends_with?(k, "-breakfast") end)
    assert map_size(remaining) == 21

    partial =
      doc.body
      |> put_in(["weeks", week, "meals"], remaining)
      |> put_in(["weeks", week, "modes", "6-breakfast"], "instant")
      |> Map.put("stores", %{"strict" => true, "preferred" => ~w(Esselunga Lidl Tigros)})

    {:ok, saved} = Kitchen.save(doc, partial)
    {:ok, view, _} = live(recycle(conn), "/")
    render_click(view, "day", %{"value" => "6"})
    assert has_element?(view, "#dish-breakfast", "Zero cucina")
    recovered = meals(week)
    assert Map.take(recovered, Map.keys(remaining)) == remaining
    today = DispensaWeb.Display.today_in_rome()
    assert map_size(recovered) == 21 + 8 - Date.day_of_week(today)
    assert Kitchen.load(:home).version == saved.version + 1
    {:ok, _, _} = live(recycle(conn), "/")
    assert Kitchen.load(:home).version == saved.version + 1
  end

  test "explains a store filter and completes gaps without regenerating the chosen dishes", %{
    conn: conn
  } do
    view = without_staples(conn)
    render_click(view, "week", %{"step" => "7"})
    [_, week] = Map.keys(body()["weeks"]) |> Enum.sort()

    render_submit(view, "save-stores", %{
      "stores" => ["Crai"],
      "strict" => "yes",
      "apply" => "yes"
    })

    assert has_element?(view, "#empty-lunch", "filtro sui supermercati")
    assert has_element?(view, "#dish-breakfast")
    existing = meals(week)
    assert map_size(existing) == 7
    render_submit(view, "regenerate", %{"mode" => "keep"})
    assert has_element?(view, ".notice", "21 pasti sono rimasti vuoti")
    kept = meals(week)
    view |> element("#empty-lunch button.text-btn") |> render_click()
    assert has_element?(view, "#store-preferences")

    render_submit(view, "save-stores", %{"stores" => ~w(Lidl Tigros Esselunga), "strict" => "yes"})

    assert map_size(meals(week)) == 28
    assert Map.take(meals(week), Map.keys(kept)) == kept
  end

  test "restoring an excluded dish fills the empty breakfast without changing other meals", %{
    conn: conn
  } do
    view = without_staples(conn)
    render_click(view, "week", %{"step" => "7"})
    [_, week] = Map.keys(body()["weeks"]) |> Enum.sort()
    render_submit(view, "save-stores", %{"stores" => ["Crai"], "strict" => "yes"})
    render_submit(view, "regenerate", %{"mode" => "instant"})
    vote = %{"field" => "recipe_ratings", "id" => "limone-cruesli", "value" => "1"}
    render_click(view, "rate", vote)
    assert has_element?(view, "#empty-breakfast", "Zero cucina")
    view |> element("#empty-breakfast button[phx-value-panel=swap]") |> render_click()
    assert has_element?(view, "#pop-swap", "Suggerisci un piatto")
    render_click(view, "close")

    for id <- ~w(saraceno-banana-cacao pane-mele-limone) do
      render_click(view, "rate", %{vote | "id" => id})
    end

    assert has_element?(view, "#empty-breakfast", "una stella")
    refute meals(week)["0-breakfast"]
    render_click(view, "rate", %{vote | "value" => "0"})
    assert has_element?(view, "#dish-breakfast", "Cruesli")
    assert meals(week)["0-breakfast"]["id"] == "limone-cruesli"
  end

  test "changing lunch portions, logging and undoing updates stock exactly once", %{
    view: view,
    week: week
  } do
    lunch = meals(week)["0-lunch"]
    items = Kitchen.items(lunch, recipes())
    id = items |> Map.keys() |> hd()
    portions = Map.put(items, id, 71)
    qty = Map.new(portions, fn {key, amount} -> {key, to_string(amount)} end)

    render_click(view, "product", %{"id" => id})
    render_submit(view, "stock", %{"qty" => "200"})
    render_click(view, "panel", %{"panel" => "meal", "slot" => "lunch"})
    render_submit(view, "portions", %{"qty" => qty})
    edited = meals(week)["0-lunch"]
    assert edited["pin"]
    assert edited["items"] == portions

    render_click(view, "done", %{"slot" => "lunch"})
    assert meals(week)["0-lunch"]["done"]
    assert body()["stock"][id] == 129

    render_click(view, "done", %{"slot" => "lunch"})
    assert meals(week)["0-lunch"] == edited
    assert body()["stock"][id] == 200
  end

  test "manual meals allow any ingredients and shopping rounds up to whole packs", %{
    view: view,
    week: week
  } do
    label = %{
      "name" => "Formaggio personale",
      "brand" => "Prova",
      "ingredients" => "latte vaccino, sale",
      "store" => "Tigros",
      "unit" => "g",
      "pack" => "240",
      "kcal" => "120",
      "protein" => "7,5",
      "carbs" => "17",
      "fat" => "2"
    }

    render_click(view, "nav", %{"tab" => "catalog"})
    render_click(view, "new")
    refute has_element?(view, "#pop-new input[name=confirmed]")
    refute has_element?(view, "#pop-new textarea[name=ingredients][required]")
    view |> form("#product-manual-ready", label) |> render_submit()
    assert has_element?(view, "#pop-product", "Prodotto personale")
    refute has_element?(view, "#pop-product", "Idee per usarlo")
    [{id, product}] = Map.to_list(body()["foods"])
    assert product["protein"] == 7.5
    assert product["manual_only"]
    assert product["ingredients"] == "latte vaccino, sale"
    refute Dispensa.Discovery.snapshot().foods[id]
    refute has_element?(view, "#use-whole")
    render_click(view, "use-whole", %{"id" => id})
    refute body()["use_whole"][id]
    render_click(view, "rate", %{"field" => "ratings", "id" => id, "value" => "5"})
    assert body()["ratings"][id] == 5

    render_click(view, "nav", %{"tab" => "menu"})
    # Sunday is never past, so its shopping is still needed on any test day.
    render_click(view, "day", %{"value" => "6"})
    render_click(view, "panel", %{"panel" => "compose", "slot" => "lunch"})
    render_change(view, "edit", %{"extra" => id})
    render_submit(view, "portions", %{"name" => "Formaggio personale", "qty" => %{id => "300"}})
    recipe = meals(week)["6-lunch"]["id"]
    assert body()["recipes"][recipe]["items"] == %{id => 300}
    render_click(view, "regenerate")
    assert meals(week)["6-lunch"] == %{"id" => recipe, "pin" => true}
    assert Enum.count(meals(week), fn {_, meal} -> meal["id"] == recipe end) == 1

    render_click(view, "nav", %{"tab" => "shopping"})
    render_click(view, "buy", %{"id" => id})
    assert body()["stock"][id] == 480
    render_click(view, "buy", %{"id" => id})
    assert body()["stock"][id] == 480
  end

  test "a negative manual barcode preview is advisory and accepts a personal copy", %{view: view} do
    render_click(view, "new")
    code = "12345670"
    render_submit(view, "lookup", %{"code" => code})
    [job] = Repo.all(Oban.Job)
    topic = job.args["topic"]

    draft =
      Dispensa.Barcode.draft(
        %{
          "product_name_it" => "Latte",
          "ingredients_text_it" => "Latte",
          "quantity" => "500 ml",
          "nutriments" => %{
            "energy-kcal_100g" => 64,
            "proteins_100g" => 3,
            "carbohydrates_100g" => 5,
            "fat_100g" => 3.5
          }
        },
        code
      )

    assert draft["verdict"] == "blocked"
    Phoenix.PubSub.broadcast(Dispensa.PubSub, topic, {:preview, topic, {:ok, draft}})
    assert has_element?(view, "#pop-new .warn", "animale")
    refute has_element?(view, "#pop-new button.primary[disabled]")
    view |> form("#product-#{code}-ready", %{"store" => "Lidl"}) |> render_submit()

    assert [%{"barcode" => ^code, "name" => "Latte", "manual_only" => true}] =
             Map.values(body()["foods"])
  end

  test "a one-star ingredient changes only affected pending suggestions", %{
    view: view,
    week: week
  } do
    before = meals(week)
    render_click(view, "week", %{"step" => "7"})
    [_, future] = Map.keys(body()["weeks"]) |> Enum.sort()
    planned = meals(future)
    lunch = planned["0-lunch"]
    [id | _] = Map.keys(Kitchen.items(lunch, recipes()))
    render_click(view, "product", %{"id" => id})
    render_click(view, "rate", %{"field" => "ratings", "id" => id, "value" => "1"})
    assert body()["ratings"][id] == 1

    recipes = recipes()

    next = meals(future)

    refute Enum.any?(next, fn {_, meal} ->
             Map.has_key?(Kitchen.items(meal, recipes), id)
           end)

    for {key, meal} <- planned, not Map.has_key?(Kitchen.items(meal, recipes), id) do
      assert next[key] == meal
    end

    today = DispensaWeb.Display.today_in_rome()
    first = Date.diff(today, Date.from_iso8601!(week))
    after_vote = meals(week)

    for {key, meal} <- before, String.to_integer(String.first(key)) < first do
      assert after_vote[key] == meal
    end
  end

  test "valid targets regenerate the menu while retaining logged and pinned meals", %{
    view: view,
    week: week
  } do
    render_click(view, "done", %{"slot" => "breakfast"})
    render_click(view, "pin", %{"slot" => "lunch"})
    before = body()
    render_click(view, "nav", %{"tab" => "settings"})

    params = %{
      "kcal" => "2200",
      "protein" => "120",
      "carbs" => "280",
      "fat" => "67",
      "gluten" => "yes",
      "pizza" => "yes"
    }

    render_submit(view, "targets", Map.put(params, "kcal", "0"))
    assert body() == before
    render_submit(view, "targets", params)

    assert body()["targets"] == %{
             "kcal" => 2200,
             "protein" => 120,
             "carbs" => 280,
             "fat" => 67,
             "gluten" => true,
             "pizza" => true,
             "set" => true
           }

    assert body()["weeks"][week]["seed"] > before["weeks"][week]["seed"]

    for key <- ["0-breakfast", "0-lunch"] do
      assert meals(week)[key] == Kitchen.meals(before, week)[key]
    end
  end

  test "day selector, weekly mode, and Wednesday pizza work together", %{view: view, week: week} do
    before = meals(week)
    today_day = Date.day_of_week(DispensaWeb.Display.today_in_rome()) - 1
    view |> element(".days button[value='2']") |> render_click()
    assert has_element?(view, "h1", "Mercoledì")
    view |> form(".regen", %{"mode" => "express"}) |> render_submit()
    assert map_size(meals(week)) == 28
    assert recipes()[meals(week)["2-dinner"]["id"]]["pizza"]

    assert Enum.all?(meals(week), fn {k, m} ->
             day = k |> String.first() |> String.to_integer()

             if day < today_day,
               do: m == before[k],
               else: recipes()[m["id"]]["mode"] in ~w(instant express)
           end)

    assert has_element?(view, "#dish-dinner img[src='/art/pizza.svg']")
  end

  test "meal time grid applies whole days while keeping locked dishes and other days", %{
    view: view,
    week: week
  } do
    render_click(view, "done", %{"slot" => "breakfast"})
    render_click(view, "pin", %{"slot" => "lunch"})
    original = meals(week)

    view |> element(".edit-times") |> render_click()
    assert has_element?(view, "#pop-times[role=dialog] form[phx-hook=MealTimes]")
    assert has_element?(view, "[data-scope=routine][aria-pressed=true]")
    assert has_element?(view, "[data-scope=times]")
    assert has_element?(view, "[data-grid=times] button[disabled][title=Registrato]")
    assert has_element?(view, "[data-grid=times] button[disabled][title=Fissato]")
    refute has_element?(view, "#pop-times input[name='times[0-breakfast]']")
    refute has_element?(view, "#pop-times input[name='times[0-lunch]']")
    refute has_element?(view, "#pop-times [data-copy]")

    for grid <- ~w(routine times), group <- ["all" | Kitchen.slots()] ++ Enum.to_list(0..6) do
      assert has_element?(view, "[data-grid=#{grid}] [data-fill='#{group}']")
    end

    times =
      for {key, meal} <- original, !meal["done"], !meal["pin"], into: %{} do
        assert has_element?(view, "[data-grid=times] [data-key='#{key}'][data-mode=any]")
        mode = Map.get(%{"0" => "instant", "5" => "cook"}, String.first(key), "inherit")
        {key, mode}
      end

    view |> form("#pop-times form") |> render_submit(%{"times" => times})
    refute has_element?(view, "#pop-times")
    assert has_element?(view, ".notice.info", "6 pasti")
    updated = meals(week)
    assert map_size(updated) == 28

    for {key, meal} <- original do
      cond do
        meal["done"] || meal["pin"] ->
          assert updated[key] == meal

        String.starts_with?(key, "0-") ->
          assert recipes()[updated[key]["id"]]["mode"] == "instant"

        String.starts_with?(key, "5-") ->
          assert recipes()[updated[key]["id"]]["mode"] == "cook"

        true ->
          assert updated[key] == meal
      end
    end

    view |> form(".regen") |> render_submit()
    assert %{0 => "mixed", 1 => "any", 5 => "cook"} = Kitchen.day_modes(body(), week)
    assert recipes()[meals(week)["5-dinner"]["id"]]["mode"] == "cook"
    render_click(view, "panel", %{"panel" => "swap", "slot" => "dinner"})
    assert has_element?(view, "#pop-swap .quick-modes [phx-value-mode=instant][aria-current]")
  end

  test "editing one meal keeps a previous swap on the same day", %{view: view, week: week} do
    render_click(view, "panel", %{"panel" => "swap", "slot" => "dinner"})

    view
    |> element("#pop-swap .quick-modes [phx-value-mode=express]:not(.from-home)")
    |> render_click()

    assert has_element?(view, ".edit-times", "Tempi diversi")
    original = meals(week)
    view |> element(".edit-times") |> render_click()

    assert has_element?(
             view,
             "[data-grid=times] .exception[data-key='0-dinner'][data-mode=express]"
           )

    view |> form("#pop-times form") |> render_submit(%{"times" => %{"0-lunch" => "instant"}})
    assert has_element?(view, ".notice.info", "un pasto")
    assert Map.delete(meals(week), "0-lunch") == Map.delete(original, "0-lunch")
    assert Kitchen.meal_mode(body(), week, {0, "lunch"}) == "instant"
    assert Kitchen.meal_mode(body(), week, {0, "dinner"}) == "express"
    assert Kitchen.meal_mode(body(), week, {0, "breakfast"}) == "any"

    saved = body()
    view |> element(".edit-times") |> render_click()
    view |> form("#pop-times form") |> render_submit()
    assert body() == saved
  end

  test "the copy action offers last week's times without applying them on navigation", %{
    view: view,
    week: week
  } do
    view |> element(".edit-times") |> render_click()
    times = %{"0-lunch" => "instant", "0-dinner" => "cook"}
    view |> form("#pop-times form") |> render_submit(%{"times" => times})
    previous = body()["weeks"][week]

    render_click(view, "week", %{"step" => "7"})
    next = week |> Date.from_iso8601!() |> Date.add(7) |> Date.to_iso8601()
    view |> element(".edit-times") |> render_click()
    assert has_element?(view, "#pop-times [data-copy]")

    for {key, mode} <- times do
      assert has_element?(
               view,
               "[data-grid=times] [data-key='#{key}'][data-mode=any][data-previous='#{mode}']"
             )
    end

    assert Kitchen.day_modes(body(), next)[0] == "any"

    view |> form("#pop-times form") |> render_submit(%{"times" => times})
    assert Kitchen.meal_modes(body(), next) == Kitchen.meal_modes(body(), week)
    assert body()["weeks"][week] == previous
    render_click(view, "week", %{"step" => "-7"})
    view |> element(".edit-times") |> render_click()
    assert has_element?(view, "[data-grid=times] [data-key='0-dinner'][data-mode=cook]")
    refute has_element?(view, "#pop-times [data-copy]")
  end

  test "a holiday changes one Friday lunch while every other Friday follows the routine", %{
    view: view,
    week: week
  } do
    monday = Date.from_iso8601!(week)
    normal = Kitchen.week_id(Date.add(monday, 7))
    holiday = Kitchen.week_id(Date.add(monday, 14))
    following = Kitchen.week_id(Date.add(monday, 21))
    friday = {4, "lunch"}

    render_click(view, "week", %{"step" => "7"})
    view |> element(".edit-times") |> render_click()
    view |> form("#pop-times form") |> render_submit(%{"routine" => %{"4-lunch" => "instant"}})
    assert Kitchen.weekly_modes(body())[friday] == "instant"
    assert recipes()[meals(normal)["4-lunch"]["id"]]["mode"] == "instant"
    assert Kitchen.exceptions(body(), normal) == %{}
    unchanged = meals(normal)

    render_click(view, "week", %{"step" => "7"})
    before = meals(holiday)
    assert recipes()[before["4-lunch"]["id"]]["mode"] == "instant"
    view |> element(".edit-times") |> render_click()
    assert has_element?(view, "[data-grid=times] [data-key='4-lunch'][data-mode=instant]")
    assert has_element?(view, "#pop-times input[name='times[4-lunch]'][value=inherit]")
    view |> form("#pop-times form") |> render_submit(%{"times" => %{"4-lunch" => "cook"}})
    assert Kitchen.exceptions(body(), holiday) == %{friday => "cook"}
    assert Map.delete(meals(holiday), "4-lunch") == Map.delete(before, "4-lunch")
    assert meals(normal) == unchanged
    view |> form(".regen") |> render_submit()
    assert recipes()[meals(holiday)["4-lunch"]["id"]]["mode"] == "cook"

    render_click(view, "week", %{"step" => "7"})
    assert Kitchen.exceptions(body(), following) == %{}
    assert recipes()[meals(following)["4-lunch"]["id"]]["mode"] == "instant"
    render_click(view, "week", %{"step" => "-7"})
    view |> element(".edit-times") |> render_click()
    assert has_element?(view, "[data-grid=routine] [data-key='4-lunch'][data-mode=instant]")
    assert has_element?(view, "[data-grid=times] .exception[data-key='4-lunch'][data-mode=cook]")
    assert has_element?(view, "[data-choice=inherit]")
    view |> form("#pop-times form") |> render_submit(%{"times" => %{"4-lunch" => "inherit"}})
    assert Kitchen.exceptions(body(), holiday) == %{}
    assert recipes()[meals(holiday)["4-lunch"]["id"]]["mode"] == "instant"
    assert meals(normal) == unchanged
  end

  test "a single save sets the routine and a dated exception while respecting locks", %{
    view: view,
    week: week
  } do
    monday = Date.from_iso8601!(week)
    current = Kitchen.week_id(Date.add(monday, 7))
    following = Kitchen.week_id(Date.add(monday, 14))
    render_click(view, "week", %{"step" => "7"})
    render_click(view, "done", %{"slot" => "breakfast"})
    render_click(view, "pin", %{"slot" => "lunch"})
    before = body()
    view |> element(".edit-times") |> render_click()

    for key <- ~w(0-breakfast 0-lunch) do
      assert has_element?(view, "[data-grid=routine] [data-key='#{key}']:not([disabled])")
      assert has_element?(view, "#pop-times input[name='routine[#{key}]']")
      refute has_element?(view, "#pop-times input[name='times[#{key}]']")
    end

    routine = %{"0-breakfast" => "instant", "0-lunch" => "cook", "4-lunch" => "instant"}

    view
    |> form("#pop-times form")
    |> render_submit(%{"routine" => routine, "times" => %{"4-lunch" => "cook"}})

    assert Kitchen.exceptions(body(), current) == %{{4, "lunch"} => "cook"}
    assert Kitchen.weekly_modes(body())[{4, "lunch"}] == "instant"

    assert Map.delete(meals(current), "4-lunch") ==
             Map.delete(Kitchen.meals(before, current), "4-lunch")

    assert body()["stock"] == before["stock"]
    render_click(view, "week", %{"step" => "7"})

    recipes = recipes()

    for {key, mode} <- routine do
      assert recipes[meals(following)[key]["id"]]["mode"] == mode
    end
  end

  test "meal time edits reject stale, malformed or locked submissions atomically", %{
    view: view,
    week: week
  } do
    render_click(view, "done", %{"slot" => "breakfast"})
    render_click(view, "pin", %{"slot" => "lunch"})
    saved = body()
    seed = saved["weeks"][week]["seed"]

    valid = %{
      "week" => week,
      "seed" => to_string(seed),
      "times" => %{"1-lunch" => "instant"},
      "routine" => %{"2-lunch" => "cook"}
    }

    render_submit(view, "meal-times", valid)
    assert body() == saved

    view |> element(".edit-times") |> render_click()

    for params <- [
          %{"week" => "2001-01-01"},
          %{"seed" => to_string(seed - 1)},
          %{"routine" => "express"},
          %{"routine" => %{"0-lunch" => "inherit"}},
          %{"routine" => %{"4-lunch" => "manual"}},
          %{"routine" => %{"7-lunch" => "instant"}},
          %{"routine" => %{"0-night" => "cook"}},
          %{"times" => "instant"},
          %{"times" => %{"1-lunch" => "instant", "0-lunch" => "express"}},
          %{"times" => %{"1-lunch" => "instant", "0-breakfast" => "cook"}},
          %{"times" => %{"1-lunch" => "instant", "4-lunch" => "manual"}},
          %{"times" => %{"-1-lunch" => "express"}},
          %{"times" => %{"0-night" => "express"}},
          %{"times" => %{"0-dinner" => "mixed"}}
        ] do
      render_submit(view, "meal-times", Map.merge(valid, params))
      assert has_element?(view, ".notice.error")
      assert body() == saved
    end
  end

  test "untried products can be rated, the same vote clears them", %{view: view} do
    view |> element("nav button[phx-value-tab=catalog]") |> render_click()
    assert has_element?(view, ".discover .option")
    render_change(view, "search", %{"query" => "toscana"})
    view |> element(".food[phx-value-id=toscana]") |> render_click()
    view |> element(".votes button[title=Preferito]") |> render_click()
    assert body()["ratings"]["toscana"] == 5
    view |> element(".votes button[title=Preferito]") |> render_click()
    refute body()["ratings"]["toscana"]
  end

  test "the shopping list uses a confirmed balance only through the expiry day", %{
    conn: conn,
    week: week
  } do
    doc = Kitchen.load(:home)
    monday = Date.add(Date.from_iso8601!(week), 7)
    future = Kitchen.week_id(monday)
    foods = Kitchen.catalog("catalog")
    {:ok, planned} = Kitchen.generate(doc.body, future, foods, recipes(), :all, monday)
    meal = %{"id" => "pane-banana-cacao", "pin" => true}
    change = %{"unit" => "g", "after" => 1000, "expiry" => future}

    b =
      planned
      |> put_in(["weeks", future, "meals", "0-breakfast"], meal)
      |> put_in(["weeks", future, "meals", "1-breakfast"], meal)
      |> put_in(["stock", "banana"], 1000)
      |> Map.put("imports", %{"sample" => %{"changes" => %{"banana" => change}}})

    {:ok, saved} = Kitchen.save(doc, b)
    {:ok, view, _} = live(recycle(conn), "/")
    render_click(view, "week", %{"step" => "7"})
    render_click(view, "day", %{"value" => "0"})
    render_click(view, "nav", %{"tab" => "shopping"})
    assert has_element?(view, ".muted", "dopo una scadenza confermata")
    assert has_element?(view, "[phx-click=buy][phx-value-id=banana]")
    render_change(view, "range", %{"range" => "today"})
    refute has_element?(view, "[phx-click=buy][phx-value-id=banana]")
    render_click(view, "day", %{"value" => "1"})
    assert has_element?(view, "[phx-click=buy][phx-value-id=banana]")
    assert Kitchen.load(:home) == saved
  end

  test "a meal other than the next one can be recorded from any day", %{conn: conn, week: week} do
    {:ok, view, _} = live(recycle(conn), "/")
    today = :sys.get_state(view.pid).socket.assigns.day

    # Today, dinner can be recorded while earlier meals are still open.
    view |> element("#dish-dinner [phx-click=done]") |> render_click()

    assert meals(week)["#{today}-dinner"]["done"]

    other = if today == 0, do: 1, else: today - 1
    render_click(view, "day", %{"value" => "#{other}"})
    refute has_element?(view, ".next-meal")
    view |> element("#dish-lunch [phx-click=done]") |> render_click()
    assert has_element?(view, "#dish-lunch.logged", "Annulla")
  end

  test "the default list leaves out unrecorded meals of past days", %{conn: conn} do
    today = DispensaWeb.Display.today_in_rome()
    {:ok, view, _} = live(recycle(conn), "/?tab=shopping")
    assert has_element?(view, "[name=range] option[selected]", "Da oggi a domenica")
    refute has_element?(view, "[name=range] option[value=rest]")

    a = :sys.get_state(view.pid).socket.assigns
    first = Date.day_of_week(today) - 1

    planned =
      for {k, m} <- a.meals, String.to_integer(String.first(k)) >= first, into: %{}, do: {k, m}

    expected =
      Kitchen.shopping(
        planned,
        a.recipes,
        a.foods,
        a.b["stock"],
        a.prefs["preferred"],
        a.planning
      )

    assert a.shopping == expected

    render_click(view, "week", %{"step" => "7"})
    assert has_element?(view, "[name=range] option[value=week]", "Tutta la settimana")
  end

  test "shopping list can be limited to a single selected day", %{view: view, week: week} do
    render_click(view, "nav", %{"tab" => "shopping"})
    render_change(view, "range", %{"range" => "today"})

    expected =
      meals(week)
      |> Map.filter(fn {k, _} -> String.starts_with?(k, "0-") end)
      |> Kitchen.sum(recipes())

    for {id, _} <- expected,
        do: assert(has_element?(view, ".item [phx-click=buy][phx-value-id='#{id}']"))

    assert Enum.count(LazyHTML.from_fragment(render(view)) |> LazyHTML.query(".item")) ==
             map_size(expected)
  end

  test "a purchase from a tab left open overnight cannot silently change quantity", %{view: view} do
    render_click(view, "nav", %{"tab" => "shopping"})
    before = Kitchen.load(:home)
    [row | _] = :sys.get_state(view.pid).socket.assigns.shopping

    # Simulate the smaller quantity shown while more stock was still usable.
    :sys.replace_state(view.pid, fn state ->
      a = state.socket.assigns
      stale = [%{row | buy: row.buy / 2} | tl(a.shopping)]

      socket =
        Phoenix.Component.assign(state.socket,
          today: Date.add(a.today, -1),
          shopping: stale
        )

      %{state | socket: socket}
    end)

    selector = "[phx-click=buy][phx-value-id='#{row.id}']"
    view |> element(selector) |> render_click()
    assert has_element?(view, ".notice.error", "quantità")
    assert Kitchen.load(:home) == before
    assert row in :sys.get_state(view.pid).socket.assigns.shopping
    view |> element(selector) |> render_click()
    assert body()["stock"][row.id] == row.buy
    assert body()["weeks"] == before.body["weeks"]
  end

  test "a lookup is queued for preview and does not add a product", %{view: view} do
    render_click(view, "new")
    render_submit(view, "lookup", %{"code" => "11111111"})
    import Ecto.Query
    [job] = Repo.all(from j in Oban.Job, where: j.queue == "catalog")
    assert job.args["code"] == "11111111"
    assert :ok = Dispensa.LookupWorker.perform(job)
    assert render(view) =~ "Controlla il codice a barre"
    assert has_element?(view, "#product-manual-ready")
    render_click(view, "dismiss")
    assert has_element?(view, "#pop-new")
    assert body()["foods"] == %{}

    # Typing a valid barcode (even with spaces) preserves it when saving manually without OFF.
    render_change(view, "draft-code", %{"code" => "800 1234 567897"})

    view
    |> form("#product-manual-ready", %{
      "name" => "Hummus manuale",
      "brand" => "Casa",
      "store" => "Lidl",
      "unit" => "g",
      "pack" => "200",
      "kcal" => "220",
      "protein" => "7",
      "carbs" => "15",
      "fat" => "14"
    })
    |> render_submit()

    saved = body()["foods"] |> Map.values() |> Enum.find(&(&1["name"] == "Hummus manuale"))
    assert saved["barcode"] == "8001234567897"
  end

  test "store preferences are independent of targets, diary and stock", %{view: view} do
    render_click(view, "nav", %{"tab" => "settings"})
    before = body()

    for shop <- ~w(Esselunga KoRo Lidl Tigros) do
      assert has_element?(view, "#store-preferences input[value=#{shop}][checked]")
    end

    refute has_element?(view, "#store-preferences input[value=Conad][checked]")

    render_submit(view, "save-stores", %{
      "stores" => ["Lidl", "KoRo"],
      "strict" => "yes",
      "scope" => "user:5"
    })

    assert body()["stores"] == %{"preferred" => ["KoRo", "Lidl"], "strict" => true}
    assert Map.delete(body(), "stores") == Map.delete(before, "stores")
    render_click(view, "nav", %{"tab" => "catalog"})
    assert has_element?(view, "#filters option[value=mine][selected]")
    render_change(view, "search", %{"store" => "mine", "query" => "avena"})
    assert has_element?(view, ".food[phx-value-id=avena]")
    render_change(view, "search", %{"store" => "mine", "query" => "senza zuccheri"})
    refute has_element?(view, ".food[phx-value-id=soia]")
    render_change(view, "search", %{"store" => "Tigros", "query" => "senza zuccheri"})
    assert has_element?(view, ".food[phx-value-id=soia]")
    render_click(view, "new")
    assert has_element?(view, ~s|optgroup[label="I miei negozi"] option|, "KoRo")
  end

  test "saving strict mode validates stores and optional regeneration preserves locks", %{
    view: view,
    week: this_week
  } do
    # Use a full future week even when today is not Monday.
    history = meals(this_week)
    render_click(view, "week", %{"step" => "7"})
    week = this_week |> Date.from_iso8601!() |> Date.add(7) |> Date.to_iso8601()
    render_click(view, "done", %{"slot" => "breakfast"})
    render_click(view, "pin", %{"slot" => "lunch"})
    original = body()
    render_click(view, "nav", %{"tab" => "settings"})
    render_submit(view, "save-stores", %{"strict" => "yes"})
    assert has_element?(view, ".notice.error")
    assert body() == original

    render_submit(view, "save-stores", %{
      "stores" => ["KoRo"],
      "strict" => "yes",
      "apply" => "yes"
    })

    assert body()["weeks"][week]["seed"] > original["weeks"][week]["seed"]
    assert meals(this_week) == history
    current = meals(week)

    for k <- ["0-breakfast", "0-lunch"],
        do: assert(current[k] == Kitchen.meals(original, week)[k])

    foods = Kitchen.catalog("catalog")

    recipes = recipes()

    for {k, m} <- current, k not in ["0-breakfast", "0-lunch"] do
      assert Dispensa.Stores.outside_items(Kitchen.items(m, recipes), foods, ["KoRo"]) == []
    end
  end

  test "search, paging, candidates and recent arrivals stay separate from the weekly menu", %{
    view: view
  } do
    before = body()
    render_click(view, "nav", %{"tab" => "catalog"})
    assert has_element?(view, "#discovery-status", "Ricerca automatica")

    count = fn ->
      LazyHTML.from_fragment(render(view)) |> LazyHTML.query(".cards .food") |> Enum.count()
    end

    assert count.() == 36
    view |> element(".more-food") |> render_click()
    assert count.() == 72

    render_change(view, "search", %{
      "filter" => "recent",
      "store" => "Tigros",
      "query" => "bulgur e quinoa"
    })

    assert has_element?(view, ".food[phx-value-id=es-109188]", "Tigros")
    refute has_element?(view, ".candidate")
    render_change(view, "search", %{"filter" => "recent", "query" => "4335619023352"})
    assert count.() == 1
    assert has_element?(view, ".food", "Crunchy burger")
    render_change(view, "search", %{"filter" => "pending", "store" => "Lidl"})
    assert count.() == 36
    refute has_element?(view, ".food[phx-click=product]")

    [code | _] =
      render(view)
      |> LazyHTML.from_fragment()
      |> LazyHTML.query(".candidate")
      |> LazyHTML.attribute("phx-value-code")

    view |> element(".candidate[phx-value-code='#{code}']") |> render_click()
    assert has_element?(view, "#pop-new input[name=code][value='#{code}']")
    assert has_element?(view, "#pop-new option[selected]", "Lidl")
    refute has_element?(view, "#pop-new input[name=kcal][value]")
    assert body() == before
  end

  test "new products are searchable in a meal, with quantities preserved", %{view: view} do
    render_click(view, "panel", %{"panel" => "meal", "slot" => "lunch"})
    render_change(view, "edit", %{"ingredient_search" => "4335619023352"})
    assert has_element?(view, "#portions option[value=ld-burger-zucca]")
    refute has_element?(view, "#portions option[value=avena]")
    render_change(view, "edit", %{"extra" => "ld-burger-zucca"})
    assert has_element?(view, "#line-ld-burger-zucca input[value='100']")

    render_change(view, "edit", %{
      "ingredient_search" => "avena",
      "qty" => %{"ld-burger-zucca" => "80"}
    })

    assert has_element?(view, "#line-ld-burger-zucca input[value='80']")
  end

  defp open_candidate(view) do
    {code, row} =
      Dispensa.Discovery.snapshot().candidates |> Enum.find(fn {_, f} -> f["store"] == "Lidl" end)

    render_click(view, "nav", %{"tab" => "catalog"})
    render_change(view, "search", %{"filter" => "pending", "query" => code})
    view |> element(".candidate[phx-value-code='#{code}']") |> render_click()
    assert has_element?(view, "#pop-new [name=code][readonly]")
    [job] = Repo.all(Oban.Job)
    assert job.args["candidate"]
    assert job.args["code"] == code
    {row, job.args["topic"]}
  end

  defp finish_candidate(row, topic, ingredients) do
    code = row["barcode"]

    result =
      Dispensa.Discovery.Off.lookup(code, fn _ ->
        p = %{
          "code" => code,
          "quantity" => "200 g",
          "ingredients_text_it" => ingredients,
          "product_name_it" => "Prova del catalogo",
          "brands" => "Marca test",
          "nutriments" => %{
            "energy-kcal_100g" => 130,
            "proteins_100g" => 8,
            "fat_100g" => 2,
            "carbohydrates_100g" => 20
          }
        }

        {:ok, Jason.encode!(%{"status" => 1, "product" => p})}
      end)

    Phoenix.PubSub.broadcast(Dispensa.PubSub, topic, {:preview, topic, result})
  end

  test "opening an unchecked code immediately imports valid OFF data without confirmation", %{
    view: view
  } do
    before = body()
    {row, topic} = open_candidate(view)
    finish_candidate(row, topic, "Ceci, acqua e sale")
    assert has_element?(view, "#pop-product .checked", "Valori nutrizionali verificati")
    refute has_element?(view, ".candidate")
    assert has_element?(view, "#pop-product", "Prova del catalogo")
    assert body() == before
    render_click(view, "close")
    render_change(view, "search", %{"filter" => "recent", "query" => row["barcode"]})
    assert has_element?(view, ".food[phx-value-id='off-#{row["barcode"]}']")
  end

  test "saved OFF values are shown on reopening when the ingredient check needs a person", %{
    view: view
  } do
    {row, topic} = open_candidate(view)
    finish_candidate(row, topic, "Ceci, aromi, E471")
    assert has_element?(view, "#pop-new input[name=kcal][value='130']")
    assert has_element?(view, "#pop-new .warn", "Ingredienti")
    render_click(view, "close")
    render_click(view, "candidate", %{"code" => row["barcode"]})
    assert has_element?(view, "#pop-new input[name=protein][value='8']")
    assert has_element?(view, "#pop-new .pill", "Valori nutrizionali verificati")
    assert length(Repo.all(Oban.Job)) == 1
    assert body()["foods"] == %{}
  end

  test "a late lookup cannot reopen a closed dialog", %{view: view} do
    {row, topic} = open_candidate(view)
    render_click(view, "close")
    finish_candidate(row, topic, "Ceci, acqua e sale")
    refute has_element?(view, "[role=dialog]")
    refute has_element?(view, ".candidate")
  end

  test "a rejected shared candidate still allows personal entry", %{view: view} do
    {row, topic} = open_candidate(view)
    finish_candidate(row, topic, "Latte, zucchero")
    assert has_element?(view, "#pop-new .warn", "Escluso dalle proposte automatiche")
    assert has_element?(view, "#pop-new input[name=code][value='#{row["barcode"]}']")
    refute has_element?(view, "#pop-new button.primary[disabled]")
    refute Dispensa.Discovery.snapshot().foods["off-" <> row["barcode"]]

    render_submit(view, "add", %{
      "name" => "Mio prodotto",
      "unit" => "g",
      "store" => "Lidl",
      "kcal" => "120",
      "fat" => "2",
      "carbs" => "20",
      "protein" => "5"
    })

    assert [item] = Map.values(body()["foods"])
    assert item["manual_only"] and item["barcode"] == row["barcode"]
  end

  test "URL parameters open tabs directly, buy supports undo, and product modal returns to meal editor",
       %{conn: conn, view: view} do
    {:ok, shop, _} = live(recycle(conn), "/?tab=shopping")
    assert has_element?(shop, "h1", "Lista della spesa")
    assert has_element?(shop, "nav button[aria-current=page][phx-value-tab=shopping]")

    # Undo a shopping buy restores stock exactly.
    item_id =
      shop
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query(".item [phx-click=buy]")
      |> Enum.at(0)
      |> LazyHTML.attribute("phx-value-id")
      |> hd()

    before = body()["stock"][item_id] || 0
    render_click(shop, "buy", %{"id" => item_id})
    assert (body()["stock"][item_id] || 0) > before
    assert has_element?(shop, "button.flash-undo[phx-click=undo-buy]")
    render_click(shop, "undo-buy")
    assert (body()["stock"][item_id] || 0) == before

    # Opening an ingredient from meal editor returns to meal editor without losing edits.
    view |> element("#dish-lunch .dish-main") |> render_click()
    assert has_element?(view, "#pop-meal")

    first_ing =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#pop-meal .ingredient button[phx-click=product]")
      |> Enum.at(0)
      |> LazyHTML.attribute("phx-value-id")
      |> hd()

    view
    |> element("#pop-meal .ingredient button[phx-click=product][phx-value-id='#{first_ing}']")
    |> render_click()

    assert has_element?(view, "#pop-product button[phx-click=back-modal]", "Torna al pasto")
    view |> element("#pop-product button[phx-click=back-modal]") |> render_click()
    assert has_element?(view, "#pop-meal")
  end

  test "stock is entered in packs and shown with its weight", %{view: view} do
    id = "tg-bonduelle-ratatouille"
    render_click(view, "product", %{"id" => id})
    assert has_element?(view, "#stock-form option[selected]", "confezioni")
    view |> form("#stock-form", qty: "2") |> render_change()
    assert has_element?(view, "#stock-weight", "In tutto 750 g")
    view |> form("#stock-form", qty: "2") |> render_submit()
    assert body()["stock"][id] == 750
    render_click(view, "nav", %{"tab" => "pantry"})
    assert has_element?(view, ".pantry-rows .item b", "2 confezioni")
    assert has_element?(view, ".pantry-rows .item b small", "750 g")

    # Switching unit converts the count and never rounds the saved quantity.
    render_click(view, "product", %{"id" => id})
    view |> form("#stock-form", qty: "200", unit: "base") |> render_submit()
    assert body()["stock"][id] == 200
    render_click(view, "product", %{"id" => id})
    assert has_element?(view, "#stock-form option[selected]", "grammi")

    view
    |> element("#stock-form")
    |> render_change(%{_target: ["unit"], qty: "200", unit: "pack"})

    assert has_element?(view, "#stock-form input[name=qty][value='0.53']")
    view |> form("#stock-form") |> render_submit()
    assert body()["stock"][id] == 200

    render_click(view, "product", %{"id" => id})
    render_submit(view, "stock", %{"qty" => "9000", "unit" => "pack"})
    assert body()["stock"][id] == 200
  end

  test "a finished product leaves the stock and can be put back", %{view: view} do
    render_click(view, "nav", %{"tab" => "pantry"})
    render_click(view, "product", %{"id" => "hummus"})
    render_submit(view, "stock", %{"qty" => "175"})
    assert has_element?(view, ".pantry-rows .item", "175")

    view |> element(".pantry-rows [phx-click=finish][phx-value-id=hummus]") |> render_click()
    assert body()["stock"]["hummus"] == 0
    refute has_element?(view, ".pantry-rows [phx-value-id=hummus]")

    view |> element(".flash-undo") |> render_click()
    assert body()["stock"]["hummus"] == 175
    assert has_element?(view, ".notice", "di nuovo in casa")
  end

  test "today highlights the first meal still to record", %{view: view} do
    render_click(view, "week", %{"step" => "0"})
    assert has_element?(view, "#dish-breakfast.next-meal")
    view |> element(".next-meal .next-actions [phx-click=done]") |> render_click()
    assert has_element?(view, "#dish-breakfast.logged")
    assert has_element?(view, "#dish-lunch.next-meal a[href*='/fuori-menu']")
    view |> element("#dish-breakfast > .text-btn") |> render_click()
    assert has_element?(view, "#dish-breakfast.next-meal")

    render_click(view, "week", %{"step" => "7"})
    refute has_element?(view, ".next-meal")
  end

  test "the meal list starts with the dishes that need the fewest purchases", %{view: view} do
    render_click(view, "panel", %{"panel" => "swap", "slot" => "lunch"})

    missing =
      Regex.scan(~r/in casa (\d+) su (\d+)/, render(view))
      |> Enum.map(fn [_, have, all] -> String.to_integer(all) - String.to_integer(have) end)

    assert missing != []
    assert missing == Enum.sort(missing)
  end
end
