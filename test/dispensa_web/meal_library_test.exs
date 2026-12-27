defmodule DispensaWeb.MealLibraryTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Extras, Kitchen, Kitchens, MealBook}
  @endpoint DispensaWeb.Endpoint
  @milk "off-8003180000138"
  @snack "a merenda 250 ml di 8003180000138 e un gelato"

  setup do
    %{scope: scope} = context = Kitchens.isolated_live()

    Kitchens.ready(scope, fn body ->
      body |> Kitchens.with_menu() |> put_in(["stock", @milk], 800)
    end)

    context
  end

  defp body(ctx), do: Kitchen.load(ctx.scope).body

  defp open(ctx, path \\ "/registra") do
    {:ok, view, _} = live(ctx.conn, path)
    view
  end

  defp say(view, text) do
    view |> form("#frase", text: text) |> render_change()
    view
  end

  defp click(view, selector), do: view |> element(selector) |> render_click()

  defp save(view, ctx, button \\ "add") do
    {:ok, result, _} = click(view, "button[phx-click=#{button}]") |> follow_redirect(ctx.conn)
    result
  end

  test "a named favourite can be searched, reused with edits and removed independently", ctx do
    original = body(ctx)
    v = open(ctx) |> say(@snack)
    click(v, "#capito-0 [phx-value-dir=up]")
    click(v, "[phx-click=book-star]")
    v |> form("#favourite-name", name: "Dopo la corsa") |> render_submit()
    assert [fav] = MealBook.favourites(body(ctx))
    assert [%{"qty" => 375}, %{"name" => "Gelato"}] = fav["rows"]
    assert Map.delete(body(ctx), "meal_favourites") == original
    v = open(ctx)
    click(v, "[phx-value-tab=favourites]")
    assert has_element?(v, "#meal-book", "Dopo la corsa")
    v |> form("#book-search", q: "zzz") |> render_change()
    refute has_element?(v, ".book-item")
    v |> form("#book-search", q: "gelato") |> render_change()
    click(v, ".book-item")
    assert has_element?(v, "[phx-value-slot=snack][aria-pressed=true]")
    assert has_element?(v, "#meal-stock", "800 → 425 ml")
    click(v, "#capito--2 [phx-click=remove-food]")
    click(v, "#capito--1 [phx-click=portion]")
    v |> form("#meal-dose", qty: "180", unit: "ml") |> render_submit()
    save(v, ctx)
    assert [%{"qty" => 180, "slot" => "snack"}] = Extras.on(body(ctx), ctx.today)
    assert [^fav] = MealBook.favourites(body(ctx))
    v = open(ctx)
    click(v, "[phx-value-tab=favourites]")
    click(v, "[phx-click=book-remove]")
    assert MealBook.favourites(body(ctx)) == []
    assert body(ctx)["stock"][@milk] == 620
    click(v, "[phx-click=undo]")
    assert [^fav] = MealBook.favourites(body(ctx))
  end

  test "the last batch reopens as a copy, with a second decision for an exact duplicate", ctx do
    v = open(ctx) |> say(@snack)
    save(v, ctx)
    before = body(ctx)
    v = open(ctx)
    click(v, "[phx-value-tab=recent]")
    assert has_element?(v, ".book-item", "Gelato")
    click(v, ".book-links [phx-click=book-use]")
    assert has_element?(v, ".recalled", "Nuova copia")
    assert has_element?(v, "[phx-value-slot=extra][aria-pressed=true]")
    click(v, "[phx-click=add]")
    assert has_element?(v, "#meal-duplicate")
    assert body(ctx) == before
    click(v, "#meal-duplicate .close")
    click(v, "[phx-click=add]")
    after_save = save(v, ctx, "confirm-copy")
    assert length(Extras.on(body(ctx), ctx.today)) == 4
    assert body(ctx)["stock"][@milk] == 300
    click(after_save, "[phx-click=undo]")
    assert body(ctx) == before
  end

  test "edit a group in place, restore stock once, move to another slot and undo", ctx do
    before = body(ctx)
    day = open(ctx) |> say(@snack) |> save(ctx)
    saved = body(ctx)
    assert saved["stock"][@milk] == 550

    {:ok, v, _} =
      day |> element("a", "Modifica registrazione") |> render_click() |> follow_redirect(ctx.conn)

    assert has_element?(v, "[phx-value-slot=snack][aria-pressed=true]")
    assert has_element?(v, "#meal-stock", "800 → 550 ml")
    click(v, "#capito--1 [phx-value-dir=down]")
    click(v, "#capito--2 [phx-click=remove-food]")
    click(v, "[phx-value-slot=lunch]")
    assert body(ctx) == saved
    result = save(v, ctx)
    assert body(ctx)["stock"][@milk] == 675
    assert [%{"qty" => 125, "slot" => "lunch", "used" => 125}] = Extras.on(body(ctx), ctx.today)

    assert Kitchens.meal(body(ctx), ctx.today, "snack") ==
             Kitchens.meal(before, ctx.today, "snack")

    click(result, "[phx-click=undo]")
    assert body(ctx) == saved
  end

  test "draft for tomorrow stays out of the diary until confirmed and only then consumes stock",
       ctx do
    before = body(ctx)
    v = open(ctx) |> say("domani " <> @snack)
    assert has_element?(v, "[phx-click=add]", "Salva per domani")
    save(v, ctx)
    tomorrow = Date.add(ctx.today, 1)
    assert [draft] = MealBook.pending(body(ctx), tomorrow)
    assert Map.delete(body(ctx), "meal_drafts") == before
    day = open(ctx, "/?giorno=#{tomorrow}")
    assert has_element?(day, ".pending-meal", "Da confermare")
    v = open(ctx, "/registra?bozza=#{draft["id"]}")
    click(v, "[phx-value-day=today]")
    assert has_element?(v, "[phx-value-slot=snack][aria-pressed=true]")
    result = save(v, ctx)
    assert MealBook.drafts(body(ctx)) == []
    assert body(ctx)["stock"][@milk] == 550
    assert length(Extras.on(body(ctx), ctx.today)) == 2
    click(result, "[phx-click=undo]")
    assert [^draft] = MealBook.drafts(body(ctx))
    assert body(ctx)["stock"][@milk] == 800
  end

  test "manual drafts preserve excluded stock, can be updated and discarded", ctx do
    v = open(ctx) |> say(@snack)
    click(v, "[phx-click=stock-all]")
    v = save(v, ctx, "book-draft")
    click(v, "[phx-value-tab=drafts]")
    click(v, ".book-item")
    assert has_element?(v, "[phx-click=stock-row][aria-pressed=false]")
    click(v, "#capito--2 [phx-click=remove-food]")
    v = save(v, ctx, "book-draft")
    assert [%{"rows" => [_]}] = MealBook.drafts(body(ctx))
    click(v, "[phx-value-tab=drafts]")
    click(v, "[phx-click=book-remove]")
    assert MealBook.drafts(body(ctx)) == []
    assert Extras.on(body(ctx), ctx.today) == []
    assert body(ctx)["stock"][@milk] == 800
  end

  test "another device cannot silently replace a corrected log", ctx do
    open(ctx) |> say(@snack) |> save(ctx)
    [first | _] = Extras.on(body(ctx), ctx.today)
    path = "/registra?giorno=#{ctx.today}&modifica=#{first["id"]}"
    a = open(ctx, path)
    b = open(ctx, path)
    click(a, "#capito--1 [phx-value-dir=up]")
    save(a, ctx)
    latest = body(ctx)
    click(b, "[phx-click=add]")
    assert render(b) =~ "altro dispositivo"
    refute has_element?(b, ".recalled")
    assert body(ctx) == latest
  end

  test "recent menu meals are the ones actually eaten and support starring", ctx do
    key = Kitchen.key({Date.day_of_week(ctx.today) - 1, "lunch"})
    doc = Kitchen.load(ctx.scope)

    Kitchen.save(
      doc,
      put_in(doc.body, ["weeks", Kitchen.week_id(ctx.today), "meals", key, "done"], true)
    )

    v = open(ctx)
    click(v, "[phx-value-tab=recent]")
    assert has_element?(v, ".book-item", "Pranzo")
    refute has_element?(v, ".book-item", "Cena")
    click(v, "[phx-click=book-star]")
    v |> form("#favourite-name", name: "Il mio pranzo") |> render_submit()
    assert [%{"rows" => rows}] = MealBook.favourites(body(ctx))
    assert Map.new(rows, &{&1["food"], &1["qty"]}) == Kitchens.plate("lunch")
  end

  test "copying an older extra leaves its original day and stock history intact", ctx do
    yesterday = Date.add(ctx.today, -1)
    v = open(ctx) |> say("un gelato")
    click(v, "[phx-value-day=yesterday]")
    click(v, "[phx-value-slot=extra]")
    day = save(v, ctx)
    original = Extras.on(body(ctx), yesterday)

    {:ok, v, _} =
      day
      |> element("a[aria-label^='Modifica registrazione di']")
      |> render_click()
      |> follow_redirect(ctx.conn)

    click(v, "[phx-click=book-copy]")
    assert has_element?(v, ".recalled", "Nuova copia")
    click(v, "#capito--1 [phx-value-dir=up]")
    save(v, ctx)
    assert Extras.on(body(ctx), yesterday) == original
    assert [new] = Extras.on(body(ctx), ctx.today)
    assert new["kcal"] > hd(original)["kcal"]
    assert new["meal_id"] != hd(original)["meal_id"]
  end

  test "a meal for later today must wait for confirmation, even when submitted with Enter", ctx do
    v = open(ctx) |> say("a cena mangerò una pizza con verdure")
    assert has_element?(v, "[phx-value-state=later][aria-pressed=true]")
    refute has_element?(v, "[phx-click=balance]")

    v
    |> form("#frase", text: "a cena mangerò una pizza con verdure")
    |> render_submit()
    |> follow_redirect(ctx.conn)

    assert [%{"slot" => "dinner"}] = MealBook.pending(body(ctx), ctx.today)
    assert Extras.on(body(ctx), ctx.today) == []
    refute Kitchens.meal(body(ctx), ctx.today, "dinner")["done"]
  end

  test "an empty or unrelated identifier cannot expose or change a private meal", ctx do
    v = open(ctx) |> say(@snack)
    save(v, ctx, "book-draft")
    [draft] = MealBook.drafts(body(ctx))
    other = Kitchens.member()
    Kitchens.ready(other.scope, &Kitchens.with_menu/1)
    view = open(other, "/registra?bozza=#{draft["id"]}")
    refute has_element?(view, ".recalled")
    refute render(view) =~ "Bevanda di soia"
    click(view, "[phx-value-tab=drafts]")
    render_click(view, "book-remove", %{"id" => draft["id"]})
    assert MealBook.drafts(body(other)) == []
    assert [^draft] = MealBook.drafts(body(ctx))
  end
end
