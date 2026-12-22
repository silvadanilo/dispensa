defmodule DispensaWeb.PantryLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Dispensa.{Kitchen, Repo}
  alias DispensaWeb.Display
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint
  @stock %{"pasta" => 85, "ld-pesto-basilico" => 28}
  @amounts %{"pasta" => 70, "ld-pesto-basilico" => 28}

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    today = Display.today_in_rome()

    conn =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    %{conn: conn, week: Kitchen.week_id(today), day: Date.day_of_week(today) - 1}
  end

  defp open(c, stock \\ @stock) do
    doc = Kitchen.load(:home)
    {:ok, _} = Kitchen.save(doc, Map.put(doc.body, "stock", stock))
    {:ok, view, _} = live(recycle(c.conn), "/?tab=pantry")
    view
  end

  defp meal(c, slot \\ "lunch") do
    Kitchen.meals(Kitchen.load(:home).body, c.week)[Kitchen.key({c.day, slot})]
  end

  defp preview(view), do: view |> element("#cook-stock") |> render_click()

  defp filters(view, slot, time),
    do: view |> form("#pantry-filters", slot: slot, time: time) |> render_change()

  defp confirm(view), do: view |> element("#pantry-confirm") |> render_click()
  defp another(view), do: view |> element("#pantry-next") |> render_click()

  test "preview and alternatives are read-only, save pins only the shown serving and replays are inert",
       c do
    view = open(c)
    old = Kitchen.load(:home)
    preview(view)
    assert has_element?(view, "#pop-pantry", "Cosa preparo?")
    assert has_element?(view, "#pantry-offer", "Pasta di semola con pesto")
    assert has_element?(view, "#pantry-dose-pasta", "70 g")
    assert has_element?(view, "#pantry-dose-pasta small", "su 85 g")
    refute has_element?(view, "#pantry-dose-pomodorini")
    assert has_element?(view, "#pantry-offer li", "fuori dal fuoco")
    assert has_element?(view, "#pantry-offer .nutrients b", "kcal")
    assert Kitchen.load(:home) == old
    another(view)
    assert has_element?(view, "#pantry-next", "Ricomincia")
    another(view)
    refute has_element?(view, "#pantry-next", "Ricomincia")
    render_click(view, "close")
    assert Kitchen.load(:home) == old
    preview(view)
    filters(view, "dinner", "express")
    assert has_element?(view, "#pantry-offer", "Cena")

    [ref] =
      render(view)
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#pantry-confirm")
      |> LazyHTML.attribute("phx-value-ref")

    render_click(view, "pantry-confirm", %{"ref" => "bogus", "id" => "other"})
    assert Kitchen.load(:home) == old

    render_click(view, "pantry-confirm", %{
      "ref" => ref,
      "items" => %{"pasta" => 1000},
      "slot" => "breakfast",
      "id" => "other"
    })

    saved = Kitchen.load(:home)
    assert saved.version == old.version + 1
    assert_patch(view, "/")
    assert saved.body["stock"] == @stock
    dinner = meal(c, "dinner")
    assert dinner["pin"] and dinner["items"] == @amounts
    assert saved.body["recipes"][dinner["id"]]["template"] == "pasta-pesto"
    assert Kitchen.meal_mode(saved.body, c.week, {c.day, "dinner"}) == "express"
    other = fn doc -> Map.delete(Kitchen.meals(doc.body, c.week), "#{c.day}-dinner") end
    assert other.(saved) == other.(old)
    assert has_element?(view, "#dish-dinner", "Fissato")
    assert has_element?(view, ".notice.info", "Pasto fissato")
    render_click(view, "pantry-confirm", %{"ref" => ref})
    assert Kitchen.load(:home) == saved
    render_click(view, "done", %{"slot" => "dinner"})
    assert meal(c, "dinner")["used"] == @amounts
    assert Kitchen.load(:home).body["stock"] == %{"pasta" => 15, "ld-pesto-basilico" => 0}
    render_click(view, "done", %{"slot" => "dinner"})
    assert Kitchen.load(:home).body == saved.body

    {:ok, again, _} = live(recycle(c.conn), "/")
    again |> element("#dish-dinner .dish-main") |> render_click()
    assert has_element?(again, "#pop-meal li", "fuori dal fuoco")
    assert has_element?(again, "#line-pasta input[value='70']")
    refute has_element?(again, "#line-pomodorini")
  end

  test "a meal chosen for a different date opens and reloads the pinned day", c do
    view = open(c)
    render_click(view, "week", %{"step" => "7"})
    monday = Date.add(Date.from_iso8601!(c.week), 7)
    day = if c.day == 6, do: 5, else: 6
    date = Date.add(monday, day)
    old = Kitchen.load(:home)
    preview(view)

    view
    |> form("#pantry-filters", day: to_string(day), slot: "dinner", time: "express")
    |> render_change()

    assert Kitchen.load(:home) == old
    confirm(view)
    path = "/?date=#{date}"
    assert_patch(view, path)
    assert has_element?(view, "#dish-dinner", "Fissato")
    saved = Kitchen.load(:home)
    assert saved.version == old.version + 1
    assert Kitchen.meals(saved.body, c.week) == Kitchen.meals(old.body, c.week)
    {:ok, again, _} = live(recycle(c.conn), path)
    assert has_element?(again, "#dish-dinner", "Pasta di semola con pesto")
    assert Kitchen.load(:home) == saved
  end

  test "the last trial for this exact serving is visible before saving, separately from the estimate",
       c do
    doc = Kitchen.load(:home)
    past = Date.add(Display.today_in_rome(), -7)
    week = Kitchen.week_id(past)
    key = Kitchen.key({c.day, "lunch"})
    request = {{c.day, "lunch"}, "express", []}
    b = Map.put(doc.body, "stock", @stock)

    {:ok, offer, draft} =
      Kitchen.stock_meal(
        b,
        week,
        Kitchen.catalog("catalog"),
        Kitchen.catalog("recipes"),
        request,
        past
      )

    logged = Kitchen.toggle_done(draft, week, key, draft["recipes"])

    {:ok, recorded} =
      Dispensa.CookingTrial.save(logged, week, key, offer.recipe["id"], %{
        "total" => "26",
        "texture" => "dry"
      })

    {:ok, _} = Kitchen.save(doc, recorded)
    view = open(c)
    before = Kitchen.load(:home)
    preview(view)
    view |> form("#pantry-filters", max_total: "20") |> render_change()
    assert has_element?(view, "#pantry-offer", "20 min totali")
    assert has_element?(view, ".previous-trial", "26 min totali")
    assert has_element?(view, ".previous-trial", "troppo asciutta")
    assert has_element?(view, ".previous-trial .warn", "superato il limite")
    assert Kitchen.load(:home) == before

    other = open(c, %{"pasta" => 100, "ld-pesto-basilico" => 40})
    preview(other)
    assert has_element?(other, "#pantry-dose-pasta", "100 g")
    refute has_element?(other, ".previous-trial")
  end

  test "record a trial in the diary, correct it and remove it without a second stock deduction",
       c do
    view = open(c)
    preview(view)
    confirm(view)
    before = Kitchen.load(:home)
    view |> element("#dish-lunch .dish-main") |> render_click()
    refute has_element?(view, "#trial-form")
    render_click(view, "close")
    render_click(view, "done", %{"slot" => "lunch"})
    logged = Kitchen.load(:home)
    view |> element("#dish-lunch .dish-main") |> render_click()
    trial = %{"active" => "6", "total" => "5", "texture" => "dry"}
    submit = fn data -> view |> form("#trial-form", %{"trial" => data}) |> render_submit() end
    submit.(trial)
    assert has_element?(view, "#cooking-trial[open] [role=alert]", "tempo totale")
    assert has_element?(view, "#trial-form input[name='trial[active]'][value='6']")
    assert Kitchen.load(:home) == logged
    valid = Map.put(trial, "total", "22")
    submit.(valid)
    assert has_element?(view, ".trial-result", "22 min totali")
    assert has_element?(view, ".trial-result", "troppo asciutta")
    saved = Kitchen.load(:home)
    assert saved.body["stock"] == logged.body["stock"]
    assert meal(c)["trial"]["active"] == 6
    submit.(valid)
    assert Kitchen.load(:home) == saved
    submit.(Map.put(valid, "active", "5"))
    assert meal(c)["trial"]["active"] == 5
    view |> element("#trial-form [phx-click=delete-trial]") |> render_click()
    assert Kitchen.load(:home).body == logged.body
    submit.(valid)
    render_click(view, "close")
    assert has_element?(view, "#dish-lunch .tick[data-confirm]")
    render_click(view, "done", %{"slot" => "lunch"})
    assert Kitchen.load(:home).body == before.body
  end

  test "the existing swap checkbox opens the same preview and honors the selected mode", c do
    view = open(c)
    render_click(view, "nav", %{"tab" => "menu"})
    before = Kitchen.load(:home)
    view |> element("#dish-lunch [phx-value-panel=swap]") |> render_click()

    view
    |> form("form[phx-submit=swap]", %{"mode" => "instant", "home" => "yes"})
    |> render_submit()

    assert has_element?(view, "#pantry-empty", "un’alternativa")
    refute has_element?(view, "#pantry-confirm")
    filters(view, "lunch", "express")
    assert has_element?(view, "#pantry-offer")
    assert Kitchen.load(:home) == before
    confirm(view)
    assert meal(c)["items"] == @amounts

    render_click(view, "pin", %{"slot" => "lunch"})
    view |> element("#dish-lunch [phx-value-panel=swap]") |> render_click()

    view
    |> form("form[phx-submit=swap]", %{"mode" => "express", "home" => "yes"})
    |> render_submit()

    assert has_element?(view, "#pantry-empty", "un’alternativa")
    refute has_element?(view, "#pantry-confirm")
  end

  test "two open packs are shown, pinned, debited and restored individually", c do
    stock = %{"pasta" => 90, "ceci" => 43, "ceci-primia" => 55}
    view = open(c, stock)
    before = Kitchen.load(:home)
    preview(view)

    view
    |> form("#pantry-filters", slot: "lunch", time: "cook", use_food: "ceci")
    |> render_change()

    assert has_element?(view, "#pantry-dose-ceci b", "43 g")
    assert has_element?(view, "#pantry-dose-ceci-primia b", "55 g")
    assert has_element?(view, "#pantry-offer li", "due confezioni")
    another(view)
    assert has_element?(view, "#pantry-next", "Ricomincia")
    assert Kitchen.load(:home) == before
    confirm(view)
    assert meal(c)["items"] == stock
    saved = Kitchen.load(:home)
    assert saved.body["stock"] == stock
    render_click(view, "done", %{"slot" => "lunch"})
    assert meal(c)["used"] == stock
    assert Enum.all?(Kitchen.load(:home).body["stock"], fn {_, q} -> q == 0 end)
    render_click(view, "done", %{"slot" => "lunch"})
    assert Kitchen.load(:home).body == saved.body
  end

  test "another idea is distinct and a stale click cannot choose the previous one", c do
    view = open(c, Map.put(@stock, "passata", 200))
    old = Kitchen.load(:home)
    preview(view)
    name = fn -> view |> element("#pantry-offer h3") |> render() end
    first = name.()

    [ref] =
      render(view)
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#pantry-confirm")
      |> LazyHTML.attribute("phx-value-ref")

    another(view)
    refute name.() == first
    second = name.()
    render_click(view, "pantry-confirm", %{"ref" => ref})
    assert Kitchen.load(:home) == old
    confirm(view)
    now = Kitchen.load(:home)
    assert second =~ now.body["recipes"][meal(c)["id"]]["name"]
    assert now.body["stock"] == old.body["stock"]
    assert now.version == old.version + 1
  end

  test "the total time filter survives changes, suggestions and restart without altering the schedule",
       c do
    view = open(c, Map.put(@stock, "passata", 150))
    old = Kitchen.load(:home)
    preview(view)
    change = fn fields -> view |> form("#pantry-filters", fields) |> render_change() end
    change.(max_total: "10", use_food: "pasta")
    assert has_element?(view, "#pantry-hint", "Togli il limite")
    refute has_element?(view, "#pantry-confirm")
    view |> element("#pantry-hint") |> render_click()
    assert has_element?(view, "#pantry-offer")
    assert has_element?(view, ~s|[name=max_total] option[value=""][selected]|)
    change.(max_total: "20", time: "instant")
    assert has_element?(view, "#pantry-hint", "Veloce")
    view |> element("#pantry-hint") |> render_click()
    assert has_element?(view, "#pantry-offer", "20 min totali")
    assert has_element?(view, "#pantry-dose-ld-pesto-basilico")
    another(view)
    assert has_element?(view, "#pantry-next", "Ricomincia")
    another(view)
    assert has_element?(view, ~s|[name=max_total] option[value="20"][selected]|)
    assert has_element?(view, "[name=use_food] option[value=pasta][selected]")
    filters(view, "dinner", "schedule")

    render_change(view, "pantry-preview", %{
      "day" => to_string(c.day),
      "slot" => "lunch",
      "time" => "any",
      "max_total" => "999"
    })

    assert has_element?(view, "#pantry-offer", "Cena")
    assert Kitchen.load(:home) == old
    confirm(view)
    saved = Kitchen.load(:home)
    assert meal(c, "dinner")["items"] == @amounts
    assert saved.body["weeks"][c.week]["modes"] == old.body["weeks"][c.week]["modes"]
    assert saved.body["stock"] == old.body["stock"]
  end

  test "empty pantry, time, unavailable slot and locked meals are actionable with no write", c do
    view = open(c, %{})
    before = Kitchen.load(:home)
    preview(view)
    assert has_element?(view, "#pantry-empty", "Non hai ancora scorte")
    refute has_element?(view, "#pantry-confirm")
    render_click(view, "pantry-confirm", %{"ref" => "fake"})
    view |> element("#pantry-empty [phx-value-tab=catalog]") |> render_click()
    assert has_element?(view, "h1", "Scopri i prodotti")
    assert Kitchen.load(:home) == before

    view = open(c)
    render_click(view, "pin", %{"slot" => "lunch"})
    render_click(view, "done", %{"slot" => "dinner"})
    saved = Kitchen.load(:home)
    preview(view)

    for slot <- ~w(lunch dinner) do
      filters(view, slot, "any")
      assert has_element?(view, "#pantry-empty", "fissato o già registrato")
      refute has_element?(view, "#pantry-confirm")
    end

    filters(view, "breakfast", "instant")
    assert has_element?(view, "#pantry-empty", "per colazione")
    render_change(view, "pantry-preview", %{"day" => "9", "slot" => "bad", "time" => "bad"})
    refute has_element?(view, "#pantry-confirm")
    assert Kitchen.load(:home) == saved
  end

  test "concurrent stock edits cause a conflict without changes to the menu or a false success",
       c do
    view = open(c)
    preview(view)
    doc = Kitchen.load(:home)
    {:ok, other} = Kitchen.save(doc, put_in(doc.body, ["stock", "pasta"], 0))
    confirm(view)
    assert has_element?(view, ".notice.error", "altro dispositivo")
    refute has_element?(view, ".notice.info")
    assert Kitchen.load(:home) == other
  end

  test "past menu cells cannot be used to save a pantry suggestion", c do
    view = open(c)
    render_click(view, "nav", %{"tab" => "menu"})
    render_click(view, "week", %{"step" => "-7"})
    old = Kitchen.load(:home)
    view |> element("#dish-lunch [phx-value-panel=swap]") |> render_click()
    view |> form("form[phx-submit=swap]", %{"mode" => "any", "home" => "yes"}) |> render_submit()
    assert has_element?(view, "#pantry-empty", "data è passata")
    refute has_element?(view, "#pantry-confirm")
    render_click(view, "close")
    render_click(view, "nav", %{"tab" => "pantry"})
    preview(view)
    assert has_element?(view, "#pantry-filters option[selected]", "Oggi")
    assert has_element?(view, "#pantry-offer")
    assert Kitchen.load(:home) == old
  end

  test "the pantry can find a snack when there is no lunch or breakfast", c do
    view = open(c, %{"banana" => 100, "burro" => 20})
    old = Kitchen.load(:home)
    preview(view)
    assert has_element?(view, "#pantry-filters [name=slot] option[selected][value=snack]")
    assert has_element?(view, "#pantry-dose-banana")
    assert has_element?(view, "#pantry-dose-burro")
    assert Kitchen.load(:home) == old
  end

  test "a short serving is explained but cannot be confirmed even from an older offer", c do
    view = open(c, %{"pasta" => 85, "passata" => 155, "ld-pesto-basilico" => 27.99})
    before = Kitchen.load(:home)
    preview(view)

    [ref] =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#pantry-confirm")
      |> LazyHTML.attribute("phx-value-ref")

    view
    |> form("#pantry-filters", slot: "lunch", time: "express", use_food: "ld-pesto-basilico")
    |> render_change()

    assert has_element?(view, "#pantry-shortage", "28 g")
    assert has_element?(view, "#pantry-shortage", "27,99 g")
    assert has_element?(view, "#pantry-shortage", "Pesto vegano")
    refute has_element?(view, "#pantry-confirm")
    refute has_element?(view, "#pantry-offer")
    render_click(view, "pantry-confirm", %{"ref" => ref})
    assert Kitchen.load(:home) == before

    view |> form("#pantry-filters", max_total: "10") |> render_change()
    refute has_element?(view, "#pantry-shortage")
    view |> form("#pantry-filters", max_total: "", use_food: "") |> render_change()
    refute has_element?(view, "#pantry-shortage")
    assert has_element?(view, "#pantry-confirm")
    assert Kitchen.load(:home) == before
  end

  test "a shortage hint keeps the whole wrap and does not imply several gaps can be fixed at once",
       c do
    view = open(c, %{"ld-piadina" => 119, "hummus" => 65})
    preview(view)
    filters(view, "lunch", "instant")
    assert has_element?(view, "#pantry-shortage", "120 g")
    refute has_element?(view, "#pantry-confirm")

    view = open(c, %{"pasta" => 69, "ld-pesto-basilico" => 27})
    preview(view)
    refute has_element?(view, "#pantry-shortage")
    refute has_element?(view, "#pantry-confirm")
  end

  test "a shortage never counts expired or vetoed products", c do
    doc = Kitchen.load(:home)
    past = Display.today_in_rome() |> Date.add(-1) |> Date.to_iso8601()

    movement = %{
      "changes" => %{"ld-pesto-basilico" => %{"after" => 25, "unit" => "g", "expiry" => past}}
    }

    {:ok, _} = Kitchen.save(doc, Map.put(doc.body, "imports", %{"fixture" => movement}))
    view = open(c, %{"pasta" => 85, "ld-pesto-basilico" => 25, "banana" => 200})
    preview(view)

    view
    |> form("#pantry-filters", slot: "lunch", use_food: "ld-pesto-basilico")
    |> render_change()

    assert has_element?(view, "#pantry-empty", "scadenza")
    refute has_element?(view, "#pantry-shortage")
    doc = Kitchen.load(:home)
    {:ok, _} = Kitchen.save(doc, put_in(doc.body, ["ratings", "pasta"], 1))
    view = open(c, %{"pasta" => 85, "ld-pesto-basilico" => 26})
    preview(view)
    refute has_element?(view, "#pantry-shortage")
    refute has_element?(view, "#pantry-confirm")
  end

  test "show a time suggestion only when another mode really works, without changing preferences",
       c do
    view = open(c)
    old = Kitchen.load(:home)
    preview(view)
    filters(view, "breakfast", "instant")
    refute has_element?(view, "#pantry-hint")
    filters(view, "lunch", "instant")
    assert has_element?(view, "#pantry-hint", "Veloce")
    refute has_element?(view, "#pantry-confirm")
    view |> element("#pantry-hint") |> render_click()
    assert has_element?(view, "#pantry-offer", "Pasta di semola")
    assert has_element?(view, "#pantry-filters [name=time] option[selected][value=express]")
    assert Kitchen.load(:home) == old

    confirm(view)
    render_click(view, "nav", %{"tab" => "pantry"})
    preview(view)
    assert has_element?(view, "#pantry-shared", "Pasta di semola")
    assert has_element?(view, "#pantry-shared", "Pesto")
  end

  test "a mandatory food can suggest another slot without giving up the time or auto-switching",
       c do
    view = open(c)
    old = Kitchen.load(:home)
    preview(view)

    for {time, limit} <- [{"instant", "20"}, {"any", "10"}] do
      view
      |> form("#pantry-filters",
        slot: "breakfast",
        time: time,
        use_food: "pasta",
        max_total: limit
      )
      |> render_change()

      refute has_element?(view, "#pantry-hint")
      refute has_element?(view, "#pantry-confirm")
    end

    filters(view, "breakfast", "any")
    view |> form("#pantry-filters", max_total: "20") |> render_change()
    assert has_element?(view, "#pantry-empty", "per colazione")
    assert has_element?(view, "#pantry-hint", "Pranzo")
    refute has_element?(view, "#pantry-confirm")
    view |> element("#pantry-hint") |> render_click()
    assert has_element?(view, "#pantry-dose-pasta")

    for {name, value} <- [slot: "lunch", time: "any", use_food: "pasta", max_total: "20"] do
      assert has_element?(
               view,
               "#pantry-filters [name=#{name}] option[selected][value='#{value}']"
             )
    end

    assert Kitchen.load(:home) == old
  end

  test "a meal chosen from the hint cannot replace a pinned slot", c do
    view = open(c)
    render_click(view, "pin", %{"slot" => "lunch"})
    saved = Kitchen.load(:home)
    preview(view)

    view
    |> form("#pantry-filters", slot: "breakfast", time: "any", use_food: "pasta")
    |> render_change()

    assert has_element?(view, "#pantry-hint", "Cena")
    view |> element("#pantry-hint") |> render_click()
    assert has_element?(view, "#pantry-dose-pasta")
    assert Kitchen.load(:home) == saved
  end

  test "unrecognized foods are distinguished from incomplete recipes", c do
    beans = "kr-fagioli-neri-bio-2-kg"
    view = open(c, Map.merge(@stock, %{beans => 250, "chia" => 25}))
    saved = Kitchen.load(:home)
    preview(view)
    view |> form("#pantry-filters", time: "any", use_food: beans) |> render_change()
    assert has_element?(view, "#pantry-unsupported", "Componi il tuo pasto")
    refute has_element?(view, "#pantry-hint")
    refute has_element?(view, "#pantry-confirm")

    view |> form("#pantry-filters", use_food: "chia") |> render_change()
    assert has_element?(view, "#pantry-empty")
    refute has_element?(view, "#pantry-unsupported")
    assert Kitchen.load(:home) == saved
  end

  test "a label change during preview requires a new review even for the same recipe ID", c do
    view = open(c)
    before = Kitchen.load(:home)
    preview(view)

    :sys.replace_state(view.pid, fn state ->
      updated = put_in(state.socket.assigns.foods, ["pasta", "kcal"], 345)
      socket = Phoenix.Component.assign(state.socket, :foods, updated)
      %{state | socket: socket}
    end)

    confirm(view)
    assert has_element?(view, ".notice.error", "proposta è cambiata")
    refute has_element?(view, "#pantry-confirm")
    assert Kitchen.load(:home) == before
  end

  test "selecting one product persists across time hints, new ideas and confirmation", c do
    view = open(c, Map.merge(@stock, %{"passata" => 180, "banana" => 120}))
    old = Kitchen.load(:home)
    preview(view)

    filter = fn food, time ->
      view
      |> form("#pantry-filters", slot: "lunch", time: time, use_food: food)
      |> render_change()
    end

    filter.("passata", "instant")
    assert has_element?(view, "#pantry-hint")
    view |> element("#pantry-hint") |> render_click()
    assert has_element?(view, "#pantry-dose-passata")
    refute has_element?(view, "#pantry-dose-ld-pesto-basilico")
    another(view)
    assert has_element?(view, "#pantry-next", "Ricomincia")
    another(view)
    assert has_element?(view, "#pantry-filters [name=use_food] option[selected][value=passata]")
    assert has_element?(view, "#pantry-dose-passata")
    filter.("banana", "any")
    assert has_element?(view, "#pantry-empty", "altro prodotto")
    refute has_element?(view, "#pantry-confirm")
    filter.("ld-pesto-basilico", "express")
    refute has_element?(view, "#pantry-dose-passata")
    assert Kitchen.load(:home) == old
    confirm(view)
    assert meal(c)["items"] == @amounts
  end
end
