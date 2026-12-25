defmodule DispensaWeb.ShelfLiveTest do
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Dispensa.Repo
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Discovery, Kitchen, Kitchens, LookupWorker, Repo}
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  # The breaded cutlets sold by Lidl, and a code that nobody has.
  @cutlets "4056489892106"
  @unknown "8000000000019"

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    Kitchens.ready(:home, &Kitchens.with_menu/1)
    %{conn: Kitchens.sign_in()}
  end

  defp body, do: Kitchen.load(:home).body

  defp open(conn, query \\ "") do
    {:ok, view, _} = live(conn, "/compro" <> query)
    view
  end

  defp scan(view, code), do: render_hook(view, "code", %{"code" => code})

  # What Open Food Facts answered, without asking it.
  defp answer(view, result) do
    [%{args: %{"topic" => topic, "code" => code}} | _] = all_enqueued(worker: LookupWorker)
    Phoenix.PubSub.broadcast(Dispensa.PubSub, topic, {:preview, topic, result})
    {code, render(view)}
  end

  test "the shopping list leads here with the shop already chosen", %{conn: conn} do
    {:ok, view, _} = live(conn, "/spesa")
    assert has_element?(view, "a[href='/compro']", "Lo compro?")
  end

  test "a product of the catalogue is answered at once and nothing changes", %{conn: conn} do
    before = body()
    view = open(conn)
    scan(view, @cutlets)
    assert_patch(view, "/compro?codice=#{@cutlets}")
    assert has_element?(view, "#risposta", "Cotolette impanate vegetali")
    assert has_element?(view, "#risposta dt", "Vegano")
    assert has_element?(view, "#risposta", "della tua giornata")
    assert all_enqueued(worker: LookupWorker) == []
    assert body() == before

    # The page opened again on the same address gives the same answer.
    assert open(conn, "?codice=#{@cutlets}") |> has_element?("#risposta h2")
  end

  test "the shop changes the comparison and can be taken back", %{conn: conn} do
    view = open(conn, "?codice=#{@cutlets}")
    view |> element(".chips button", "Esselunga") |> render_click()
    assert_patch(view, "/compro?negozio=Esselunga&codice=#{@cutlets}")
    assert has_element?(view, "section[aria-label='Alternative migliori'] h3", "da Esselunga")
    view |> element(".chips button[aria-pressed=true]") |> render_click()
    assert_patch(view, "/compro?codice=#{@cutlets}")
  end

  test "an unknown shop is said, not guessed", %{conn: conn} do
    html = conn |> open("?negozio=Prix&codice=#{@cutlets}") |> render()
    assert html =~ "Non so quali altri prodotti di questo tipo venda Prix"
  end

  test "the product goes in the trolley once and can be undone", %{conn: conn} do
    view = open(conn, "?codice=#{@cutlets}")

    food =
      Enum.find_value(Discovery.current().foods, fn {_, f} -> f["barcode"] == @cutlets && f end)

    view |> element("button", "Lo prendo") |> render_click()
    assert body()["cart"] == %{food["id"] => food["pack"]}
    assert has_element?(view, "button[disabled]", "Nel carrello")
    render_click(view, "undo")
    assert (body()["cart"] || %{}) == %{}
    assert has_element?(view, "button:not([disabled])", "Lo prendo")
  end

  test "the same product written in the list is one purchase", %{conn: conn} do
    food =
      Enum.find_value(Discovery.current().foods, fn {_, f} -> f["barcode"] == @cutlets && f end)

    doc = Kitchen.load(:home)
    item = %{"id" => "voce", "name" => "Cotolette", "food" => food["id"], "done" => false}
    {:ok, _} = Kitchen.save(doc, Map.put(doc.body, "list", [item]))

    conn |> open("?codice=#{@cutlets}") |> element("button", "Lo prendo") |> render_click()
    assert body()["list"] == []

    {:ok, shop, _} = live(conn, "/spesa")
    render_click(shop, "finish", %{"all" => "yes"})
    assert body()["stock"][food["id"]] == food["pack"]
  end

  test "a product seen in one shop is not on the shelf of another", %{conn: conn} do
    # Better cutlets, known to be sold by Esselunga alone.
    better = "8002330003289"
    alternative = "section[aria-label='Alternative migliori'] .row"

    view = open(conn, "?negozio=Lidl")
    scan(view, better)
    scan(view, @cutlets)
    assert has_element?(view, alternative, "guardato poco fa")

    view |> element(".chips button", "Tigros") |> render_click()
    refute has_element?(view, alternative, "guardato poco fa")
    assert has_element?(view, "section[aria-label='Guardati prima'] a")

    # Opening it from the list is not a scan, scanning it here is.
    view |> element("section[aria-label='Guardati prima'] a") |> render_click()
    view |> element("section[aria-label='Guardati prima'] a") |> render_click()
    refute has_element?(view, alternative, "guardato poco fa")
    scan(view, better)
    view |> element("section[aria-label='Guardati prima'] a") |> render_click()
    assert has_element?(view, alternative, "guardato poco fa")
  end

  test "a code outside the catalogue is looked up and judged as it is", %{conn: conn} do
    view = open(conn)
    scan(view, @unknown)
    assert render(view) =~ "Lo cerco su Open Food Facts"

    draft = %{
      "barcode" => @unknown,
      "source" => "https://it.openfoodfacts.org/product/#{@unknown}",
      "name" => "Crema al latte",
      "brand" => "",
      "ingredients" => "Latte",
      "verdict" => "blocked",
      "reason" => "«latte» indica una possibile origine animale.",
      "unit" => "g",
      "pack" => nil,
      "kcal" => 200,
      "protein" => 3,
      "carbs" => 20,
      "fat" => 12
    }

    assert {@unknown, html} = answer(view, {:ok, draft})
    assert html =~ "No, non sembra vegano"
    assert html =~ "Crema al latte"
    refute has_element?(view, "button", "Lo prendo")
    assert has_element?(view, "a[href='/prodotti?nuovo=#{@unknown}']", "Salvalo")
  end

  test "an incomplete card is shown with what it has", %{conn: conn} do
    view = open(conn)
    scan(view, @unknown)
    product = %{"product_name" => "Misterioso", "nutriments" => %{"energy-kcal_100g" => 200}}
    {_, html} = answer(view, {:ok, Dispensa.Barcode.draft(product, @unknown)})
    assert html =~ "Misterioso"
    assert html =~ "Mancano i dati su proteine, fibre, sale."
    assert has_element?(view, "a", "Salvalo tra i tuoi prodotti")
  end

  test "a missing product, a wrong code and a late answer are explained", %{conn: conn} do
    view = open(conn)
    assert scan(view, "8000000000010") =~ "Controlla le cifre"

    scan(view, @unknown)
    {_, html} = answer(view, {:error, "Prodotto assente su Open Food Facts."})
    assert html =~ "Non lo conosco"

    # The answer for the previous code never lands on the next product.
    scan(view, "8000000000026")
    [%{args: %{"topic" => topic}} | _] = all_enqueued(worker: LookupWorker)
    scan(view, @cutlets)
    send(view.pid, {:preview, topic, {:error, :late}})
    html = render(view)
    assert html =~ "Cotolette impanate vegetali"
    refute html =~ "Non lo conosco"
  end

  test "the products seen before stay at hand", %{conn: conn} do
    view = open(conn, "?codice=#{@cutlets}")
    other = Discovery.current().foods["tofu-affumicato"]["barcode"]
    scan(view, other)
    assert has_element?(view, "section[aria-label='Guardati prima'] a", "Cotolette")
    view |> element("section[aria-label='Guardati prima'] a") |> render_click()
    assert has_element?(view, "#risposta", "Cotolette")
  end

  test "the label form of Prodotti opens with the code", %{conn: conn} do
    {:ok, view, _} = live(conn, "/prodotti?nuovo=#{@unknown}")
    assert has_element?(view, "#codice-form input[value='#{@unknown}']")
    assert [%{args: %{"code" => @unknown}}] = all_enqueued(worker: LookupWorker)
  end
end
