defmodule DispensaWeb.LinkProductLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Accounts, Discovery, Kitchen, Kitchens, Planner, Repo}
  alias Dispensa.Discovery.Added
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  @url "https://negozio.example/p/hummus-di-prova"
  @code "4006381333931"
  @read %{
    "name" => "Hummus di prova",
    "brand" => "Marca test",
    "barcode" => @code,
    "store" => "Lidl",
    "source" => @url,
    "pack" => 200,
    "unit" => "g",
    "kcal" => 220,
    "protein" => 7,
    "carbs" => 15,
    "fat" => 14.123,
    "ingredients" => "Ceci, sesamo, sale",
    "verdict" => "compatible",
    "missing" => []
  }

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    Kitchens.ready(:home, &Kitchens.with_menu/1)
    %{conn: Kitchens.sign_in()}
  end

  defp body(scope \\ :home), do: Kitchen.load(scope).body
  defp shared, do: Discovery.snapshot().foods

  defp open(conn, query \\ "") do
    {:ok, view, _} = live(conn, "/prodotti" <> query)
    view
  end

  defp paste(view, text \\ @url) do
    view |> form("#cerca-prodotti", query: text) |> render_change()
    view
  end

  # What the worker would say after reading the page.
  defp answer(view, draft) do
    [job | _] = Repo.all(Oban.Job) |> Enum.sort_by(&(-&1.id))
    assert job.worker == "Dispensa.LinkWorker"
    topic = job.args["topic"]
    Phoenix.PubSub.broadcast(Dispensa.PubSub, topic, {:preview, topic, {:ok, draft}})
    view
  end

  defp save(view, changes \\ %{}),
    do: view |> form("#nuovo form[phx-submit=save-product]", changes) |> render_submit()

  defp member do
    {:ok, _, code} = Accounts.invite(:home)

    conn =
      post(build_conn(), "/registrati", %{
        "invite_token" => code,
        "username" => "pippo",
        "password" => "example phrase 123!"
      })

    {:ok, scope} = DispensaWeb.Auth.kitchen(Plug.Conn.get_session(conn))
    Kitchens.ready(scope, & &1)
    {recycle(conn), scope}
  end

  test "a pasted link adds the product to the catalogue of every account", %{conn: conn} do
    before = body()
    view = conn |> open() |> paste()
    assert has_element?(view, "#nuovo", "Leggo la pagina del prodotto")
    answer(view, @read)
    assert has_element?(view, "#nuovo", "negozio.example")
    assert has_element?(view, "#nuovo button", "Aggiungi al catalogo")
    refute has_element?(view, "#nuovo [name=vegan]")
    save(view)

    assert has_element?(view, "#prodotto", "Hummus di prova")
    assert render(view) =~ "Aggiunto al catalogo."
    assert body() == before

    food = shared()["off-" <> @code]
    assert %{"kcal" => 220, "source" => @url, "linked" => true, "pack" => 200} = food
    assert Planner.suggestible_food?(food["id"], food)

    {other, _} = member()
    found = other |> open("?cerca=#{@code}")
    assert has_element?(found, "[phx-value-id=off-#{@code}]")
  end

  test "the link works from its field and from the share menu of the phone", %{conn: conn} do
    view = open(conn)
    render_click(view, "new")
    view |> form("#link-form", url: "non è un link") |> render_submit()
    assert render(view) =~ "inizia con https://"
    view |> form("#link-form", url: @url) |> render_submit()
    answer(view, @read)
    assert has_element?(view, "#nuovo [name=name][value='Hummus di prova']")

    view = open(conn, "?" <> URI.encode_query(titolo: "Hummus", testo: "Guarda #{@url}"))
    assert length(Repo.all(Oban.Job)) == 2
    answer(view, @read)
    assert has_element?(view, "#nuovo [name=name][value='Hummus di prova']")
  end

  test "a known product opens instead of entering twice", %{conn: conn} do
    {:ok, id} = Added.put(Map.put(@read, "fat", 14.12), @read, owner: true)
    view = conn |> open() |> paste()
    assert has_element?(view, "#prodotto", "Hummus di prova")
    assert Repo.all(Oban.Job) == []

    # Another page of the same barcode.
    view = conn |> open() |> paste("https://negozio.example/altra")
    answer(view, @read)
    assert has_element?(view, "#prodotto", "Hummus di prova")
    assert {:known, ^id} = Added.put(@read, @read, owner: true)
  end

  test "the owner confirms what the ingredients leave uncertain", %{conn: conn} do
    draft = Map.merge(@read, %{"ingredients" => "Ceci, aroma", "verdict" => "review"})
    view = conn |> open() |> paste() |> answer(draft)
    assert has_element?(view, "#nuovo", "Sulla confezione c’è scritto")
    save(view)
    assert render(view) =~ "Salvato solo tra i tuoi prodotti."
    refute shared()["off-" <> @code]
    assert [{"my-" <> _, _}] = Map.to_list(body()["foods"])

    # It is already personal: the same link still brings it to the catalogue.
    view = conn |> open() |> paste() |> answer(draft)
    save(view, %{vegan: "yes"})
    assert render(view) =~ "Aggiunto al catalogo."
    assert shared()["off-" <> @code]["vegan_claim"] == "confezione"
  end

  test "a corrected list does not replace the confirmation", %{conn: conn} do
    draft = Map.merge(@read, %{"verdict" => "review"})
    view = conn |> open() |> paste() |> answer(draft)
    save(view, %{ingredients: "Ceci, acqua, sesamo, sale"})
    assert render(view) =~ "Salvato solo tra i tuoi prodotti."
    refute shared()["off-" <> @code]
  end

  test "an animal ingredient never reaches the catalogue", %{conn: conn} do
    draft = Map.merge(@read, %{"ingredients" => "Latte, sale", "verdict" => "blocked"})
    view = conn |> open() |> paste() |> answer(draft)
    refute has_element?(view, "#nuovo [name=vegan]")
    save(view)
    refute shared()["off-" <> @code]
    assert [{_, %{"name" => "Hummus di prova"}}] = Map.to_list(body()["foods"])

    for {food, draft} <- [
          {Map.put(@read, "ingredients", "Latte"), @read},
          {Map.put(@read, "name", "Tonno vegano al burro"), @read},
          {Map.put(@read, "ingredients", ""), draft}
        ],
        do: assert({:personal, _} = Added.put(food, draft, owner: true, claim: true))
  end

  test "what another account adds stays personal" do
    {conn, scope} = member()
    view = conn |> open() |> paste() |> answer(@read)
    refute has_element?(view, "#nuovo button", "Aggiungi al catalogo")
    save(view)
    assert has_element?(view, "#prodotto", "Hummus di prova")
    refute shared()["off-" <> @code]
    assert [{"my-" <> _, %{"kcal" => 220}}] = Map.to_list(body(scope)["foods"])
    assert {:personal, _} = Added.put(@read, @read, owner: false, claim: true)
  end

  test "only an unchanged single food from the page can skip a missing ingredient list" do
    sugar =
      Map.merge(@read, %{
        "name" => "Zucchero",
        "ingredients" => "",
        "kcal" => 400,
        "carbs" => 100,
        "protein" => 0,
        "fat" => 0,
        "verdict" => "review"
      })

    assert {:personal, _} = Added.put(sugar, @read, owner: true)
    assert {:personal, _} = Added.put(sugar, sugar, owner: false)

    assert {:personal, _} =
             Added.put(sugar, Map.put(sugar, "allergens", "Contiene latte"), owner: true)

    assert {:ok, id} =
             Added.put(sugar, Map.put(sugar, "sales_name", "Zucchero semolato"), owner: true)

    assert %{"evidence" => "single", "roles" => [["sugar", _]]} = shared()[id]
    html = render_component(&DispensaWeb.ProductParts.label_details/1, food: shared()[id])
    assert html =~ "Zucchero semolato"
    assert html =~ "manca la lista degli ingredienti"
    refute html =~ "Open Food Facts indica il prodotto come vegano"
  end

  test "values out of balance stay out of the automatic meals" do
    assert {:ok, id} = Added.put(Map.put(@read, "kcal", 600), @read, owner: true)
    refute Planner.suggestible_food?(id, shared()[id])
  end

  test "a page without barcode has a stable identity" do
    food = Map.delete(@read, "barcode")
    assert {:ok, "link-" <> _ = id} = Added.put(food, food, owner: true)
    assert {:known, ^id} = Added.put(food, food, owner: true)
  end

  test "only the owner corrects a product added from a link", %{conn: conn} do
    {:ok, id} = Added.put(@read, @read, owner: true)
    view = open(conn, "?cerca=#{@code}")
    view |> element(".row[phx-value-id=#{id}]") |> render_click()
    view |> element("#prodotto button", "Correggi la scheda") |> render_click()
    save(view, %{pack: "250"})
    assert render(view) =~ "Scheda corretta nel catalogo."
    assert %{"pack" => 250, "kcal" => 220} = shared()[id]

    # The same product, opened before the correction above.
    old = Map.merge(@read, %{"id" => id, "rev" => 1})
    assert {:error, "La scheda è cambiata" <> _} = Added.put(@read, old, owner: true)
    assert %{"pack" => 250} = shared()[id]
    view |> element("#prodotto button", "Correggi la scheda") |> render_click()
    save(view, %{pack: "300"})
    assert %{"pack" => 300} = shared()[id]

    {other, _} = member()
    view = open(other, "?cerca=#{@code}")
    view |> element(".row[phx-value-id=#{id}]") |> render_click()
    refute has_element?(view, "#prodotto button", "Correggi la scheda")
    render_click(view, "edit", %{"id" => id})
    refute has_element?(view, "#nuovo")
  end

  test "a page that cannot be read leaves the form ready", %{conn: conn} do
    view = conn |> open() |> paste()
    [job] = Repo.all(Oban.Job)
    topic = job.args["topic"]

    Phoenix.PubSub.broadcast(
      Dispensa.PubSub,
      topic,
      {:preview, topic, {:error, "La pagina non risponde."}}
    )

    assert render(view) =~ "La pagina non risponde."
    refute has_element?(view, "#nuovo button[disabled]")
  end
end
