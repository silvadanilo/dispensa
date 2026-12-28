defmodule DispensaWeb.ProductsLiveTest do
  @moduledoc "Shared catalogue changes and owner barcode verification."
  use ExUnit.Case, async: false
  import Phoenix.LiveViewTest
  import DispensaWeb.ProductsLiveFixtures
  alias Dispensa.{Barcode, Discovery, Kitchen, Kitchens, LookupWorker, Repo}
  alias Dispensa.Discovery.Off
  alias Ecto.Adapters.SQL.Sandbox

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    %{conn: Kitchens.sign_in()}
  end

  test "search opens incomplete shared labels without an invented protein value", %{conn: conn} do
    ready(:home)
    # Pick an actual missing table. A fixed SKU can become usable on the next import.
    card =
      Dispensa.Catalog.pending()
      |> Map.values()
      |> Enum.filter(
        &(is_binary(&1["barcode"]) and &1["nutrition_issue"] == "missing_table" and
            is_nil(&1["protein"]) and is_list(&1["article_codes"]))
      )
      |> Enum.min_by(& &1["barcode"])

    view = open(conn, "?cerca=" <> card["barcode"])
    button = element(view, "[phx-click=retail-card][phx-value-id='#{card["id"]}']")
    render_click(button)
    assert has_element?(view, "#retail-card h2", card["name"])
    assert has_element?(view, "#retail-card", "—")
    refute has_element?(view, "#retail-card [phx-click=at-home]")
    view |> element("#retail-card .round.close") |> render_click()
    refute has_element?(view, "#retail-card")
  end

  test "a dry herb with a generic estimate now opens as a usable product", %{conn: conn} do
    ready(:home)
    view = open(conn, "?cerca=80655473")
    assert has_element?(view, "[phx-click=product]", "Rosmarino")
    refute has_element?(view, "[phx-click=retail-card]", "Rosmarino")
  end

  test "products never tried are ranked with their reasons, gaps included", %{conn: conn} do
    # Isolate the synthetic ranking from the changing Fresh assortment.
    base = %{
      "store" => "Amazon Fresh",
      "unit" => "g",
      "pack" => 200,
      "kcal" => 110,
      "protein" => 20,
      "carbs" => 2,
      "fat" => 2,
      "fiber" => 4,
      "salt" => 0.2,
      "ingredients" => "Soia, acqua",
      "estimated" => false,
      "source" => "https://example.org/prova",
      "added_at" => 1_797_840_000
    }

    added =
      for {id, changes} <- [
            {"off-completo", %{"name" => "Tofu affumicato"}},
            {"off-ignoto", %{"name" => "Tempeh", "fiber" => nil, "salt" => nil}},
            {"off-latte", %{"name" => "Fiocchi di latte", "ingredients" => "Latte, sale"}},
            {"off-crudo", %{"name" => "Tofu naturale", "requires_cooking" => true}},
            {"off-votato", %{"name" => "Ceci lessati"}}
          ],
          into: %{},
          do: {id, base |> Map.merge(%{"id" => id, "brand" => id}) |> Map.merge(changes)}

    Repo.insert!(%Kitchen{key: "catalog.v1.barcode", body: %{"added" => added}})
    # The catalogue is refreshed as it is when a product passes the checks.
    Discovery.notify()
    snapshot = Discovery.current()

    fixture =
      Map.reject(snapshot.foods, fn {id, food} ->
        not Map.has_key?(added, id) and "Amazon Fresh" in Dispensa.Stores.outlets(food)
      end)

    Mimic.verify_on_exit!()
    Mimic.stub(Discovery, :current, fn -> %{snapshot | foods: fixture} end)

    ready(
      :home,
      &(&1
        |> Map.put("stores", %{"preferred" => ["Amazon Fresh"], "strict" => false})
        |> put_in(["ratings", "off-votato"], 5))
    )

    view = open(conn)
    shown = ids(view, "section[aria-label^='Mai provati'] .row")
    assert "off-completo" in shown
    assert "off-ignoto" in shown
    for id <- ~w(off-latte off-votato), do: refute(id in shown)
    assert has_element?(view, "[phx-value-id=off-completo]", "g di proteine")
    assert has_element?(view, "[phx-value-id=off-ignoto]", "dato mancante: fibre e sale")
    view |> element("[phx-value-id=off-completo]") |> render_click()
    assert has_element?(view, "#prodotto", "Tofu")
    assert body(:home)["ratings"] == %{"off-votato" => 5}
  end

  test "a barcode is looked up beside the page, sending only the code", %{conn: conn} do
    ready(:home)
    view = open(conn)
    render_click(view, "new")
    view |> form("#codice-form", code: "12") |> render_submit()
    assert render(view) =~ "Controlla le cifre"
    assert Repo.aggregate(Oban.Job, :count) == 0

    view |> form("#codice-form", code: "1234 5670") |> render_submit()
    [job] = Repo.all(Oban.Job)
    assert %{"code" => "12345670", "topic" => topic, "candidate" => false} = job.args
    assert map_size(job.args) == 3
    assert has_element?(view, "#nuovo button[disabled]", "Cerco…")

    draft =
      Barcode.draft(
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
        "12345670"
      )

    assert draft["verdict"] == "blocked"
    Phoenix.PubSub.broadcast(Dispensa.PubSub, topic, {:preview, topic, {:ok, draft}})
    # Not vegan: said, never forced into the catalogue, free for personal use.
    assert has_element?(view, "#nuovo .note", "animale")
    view |> form("#nuovo form.stack", %{"store" => "Lidl"}) |> render_submit()

    assert [%{"barcode" => "12345670", "name" => "Latte", "manual_only" => true}] =
             Map.values(body(:home)["foods"])
  end

  test "a code nobody knows leaves the form open to write the values by hand", %{conn: conn} do
    ready(:home)
    view = open(conn)
    render_click(view, "new")
    view |> form("#codice-form", code: "11111111") |> render_submit()
    [job] = Repo.all(Oban.Job)
    assert :ok = LookupWorker.perform(job)
    assert has_element?(view, "#nuovo")
    refute has_element?(view, "#nuovo button[disabled]")
    assert body(:home)["foods"] == %{}
  end

  test "an indexed product whose label passes the checks joins the catalogue", %{conn: conn} do
    ready(:home)
    before = Kitchen.load(:home)
    {row, view, topic} = candidate(conn)
    finish(row, topic, "Ceci, aromi, E471")
    assert has_element?(view, "#prodotto", "Prova del catalogo")
    assert Kitchen.load(:home) == before
    assert Discovery.current().foods["off-" <> row["barcode"]]
  end

  test "an uncertain label waits for a person, with the values already read", %{conn: conn} do
    ready(:home)
    {row, view, topic} = candidate(conn)
    finish(row, topic, "Ceci, acqua e sale", ["en:milk"])
    assert has_element?(view, "#nuovo input[name=kcal][value='130']")
    render_click(view, "close")
    render_click(view, "candidate", %{"code" => row["barcode"]})
    assert has_element?(view, "#nuovo input[name=protein][value='8']")
    # Checked once: opening it again does not ask Open Food Facts twice.
    assert Repo.aggregate(Oban.Job, :count) == 1
    assert body(:home)["foods"] == %{}
  end

  test "a refused label can still be a personal product", %{conn: conn} do
    ready(:home)
    {row, view, topic} = candidate(conn)
    finish(row, topic, "Latte, zucchero")
    assert has_element?(view, "#nuovo .note", "Non entra nelle proposte automatiche")
    refute Discovery.current().foods["off-" <> row["barcode"]]
    view |> form("#nuovo form.stack", Map.delete(entry(), "store")) |> render_submit()
    assert [%{"manual_only" => true, "barcode" => barcode}] = Map.values(body(:home)["foods"])
    assert barcode == row["barcode"]
  end

  test "an answer that comes after the sheet is closed opens nothing", %{conn: conn} do
    ready(:home)
    {row, view, topic} = candidate(conn)
    render_click(view, "close")
    finish(row, topic, "Ceci, aromi, E471")
    render(view)
    refute has_element?(view, "[role=dialog] #nuovo, #nuovo")
  end

  # ---------------------------------------------------------------- archive

  test "a completed card keeps the warnings and is not added twice", %{conn: conn} do
    ready(:home)
    before = Kitchen.load(:home)
    code = "3270190022534"
    view = card(conn, code)
    assert has_element?(view, "#nuovo", "Origine vegetale incerta")
    assert has_element?(view, "#nuovo", "Possibili tracce: latte")

    view
    |> form("#nuovo form.stack", %{"pack" => "", "name" => "Zuppa di prova"})
    |> render_submit()

    assert has_element?(view, "#prodotto", "Possibili tracce")
    assert has_element?(view, "#prodotto", "Allergeni secondo Open Food Facts")
    saved = Kitchen.load(:home)

    assert [%{"barcode" => ^code, "manual_only" => true, "pack" => nil}] =
             Map.values(saved.body["foods"])

    assert Map.delete(before.body, "foods") == Map.delete(saved.body, "foods")
    assert has_element?(view, "button[phx-click=archive-open]", "Tra i tuoi prodotti")
    assert conn |> card(code) |> has_element?("#prodotto", "Zuppa di prova")
    # A card that is already in the catalogue opens the product, not a form.
    assert conn |> card("4260718291510") |> has_element?("#prodotto", "Cornetti di lenticchie")
    assert Kitchen.load(:home) == saved
  end

  test "a reference without a valid barcode stays findable and says so", %{conn: conn} do
    ready(:home)
    code = "05151811"
    view = card(conn, code)
    assert has_element?(view, "#nuovo .note", "resta senza codice a barre")

    view
    |> form("#nuovo form.stack", %{"name" => "Prova", "ingredients" => "Farina, zucchero"})
    |> render_submit()

    assert [%{"barcode" => nil}] = Map.values(body(:home)["foods"])
    assert conn |> card(code) |> has_element?("#prodotto", "Prova")
  end

  defp candidate(conn) do
    {code, row} =
      Discovery.current().candidates |> Enum.find(fn {_, f} -> f["store"] == "Lidl" end)

    view = conn |> open() |> search(code)
    view |> element("button[phx-click=candidate][phx-value-code='#{code}']") |> render_click()
    assert has_element?(view, "#nuovo [name=code][readonly]")
    [job] = Repo.all(Oban.Job)
    assert job.args["candidate"] and job.args["code"] == code
    {row, view, job.args["topic"]}
  end

  defp finish(row, topic, ingredients, allergens \\ []) do
    code = row["barcode"]

    product = %{
      "code" => code,
      "quantity" => "200 g",
      "ingredients_text_it" => ingredients,
      "allergens_tags" => allergens,
      "product_name_it" => "Prova del catalogo",
      "brands" => "Marca test",
      "nutriments" => %{
        "energy-kcal_100g" => 130,
        "proteins_100g" => 8,
        "fat_100g" => 2,
        "carbohydrates_100g" => 20
      }
    }

    result =
      Off.lookup(code, fn _ -> {:ok, Jason.encode!(%{"status" => 1, "product" => product})} end)

    Phoenix.PubSub.broadcast(Dispensa.PubSub, topic, {:preview, topic, result})
  end
end
