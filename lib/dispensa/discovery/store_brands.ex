defmodule Dispensa.Discovery.StoreBrands do
  @moduledoc """
  Private labels checked against the retailers' own pages on 24 December 2026.
  Verification concerns the chain, never stock, ingredients or a particular branch.
  """

  alias Dispensa.Stores

  @lines [
    {"Lidl", ["Vemondo", "Lidl Vemondo", "Vemondo Lidl", "Lidl"],
     "https://corporate.lidl.it/la-nostra-promessa"},
    {"Eurospin", ["Amo Essere Veg", "Amo Essere Veg Eurospin", "Eurospin"],
     "https://www.eurospin.it/amo-essere-veg/"},
    {"Eurospin", ["Amo Essere Bio"], "https://b2b.eurospin.it/product/fiocchi-davena-bio-500g"},
    {"Coop",
     [
       "Vivi Verde",
       "ViviVerde",
       "Vivi Verde Coop",
       "Coop Vivi Verde",
       "ViviVerde Bio Coop",
       "Coop Viviverde"
     ], "https://coopetruria.coop.it/blog/prodotti/i-prodotti-viviverde-coop"},
    {"Coop", ["Coop", "Fiorfiore Coop", "Origine Coop", "Solidal Coop"],
     "https://www.coop.it/prodotti-coop/catalogo-prodotti"},
    {"Conad",
     [
       "Verso Natura",
       "Verso Natura Conad",
       "Conad Verso Natura",
       "Verso Natura Bio",
       "Verso Natura Veg"
     ], "https://www.conad.it/consigli/verso-natura"},
    {"Conad", ["Conad"], "https://www.conad.it/prodotti-e-marchi/conad"},
    {"Esselunga", ["Esselunga Bio"], "https://www.esselunga.it/it-it/i-nostri-marchi/bio.html"},
    {"Esselunga", ["Esselunga", "Esselunga Equilibrio", "Esselunga Naturama", "Esselunga Smart"],
     "https://www.esselunga.it/it-it/area-stampa/cartella-stampa/i-prodotti-esselunga.html"},
    {"Aldi", ["My Vay", "MyVay", "My Vay Bio"], "https://www.aldi.it/le-nostre-marche/my-vay"},
    {"Despar", ["Despar", "Despar Premium", "Despar Vital"],
     "https://www.despar.it/it/linea-prodotti-a-marchio/despar"},
    {"Carrefour", ["Carrefour", "Carrefour Bio", "Carrefour Classic"],
     "https://www.carrefour.it/nostri-marchi.html"},
    {"Decò", ["Decò"], "https://supermercatideco.it/prodotti-marchio-banco-fresco"},
    {"MD", ["MD"], "https://www.mdspa.it/marchi-md/"},
    {"Pam", ["Pam", "Pam & Panorama", "Pam&Panorama", "Pam Panorama", "Pam Bio"],
     "https://www.pampanorama.it/marchi"},
    {"Todis", ["Todis"], "https://www.todis.it/marchi/"}
  ]

  @brands for {shop, names, url} <- @lines,
              name <- names,
              into: %{},
              do: {String.downcase(name), {shop, url}}

  def verified(brand) when is_binary(brand) do
    matches =
      for part <- String.split(brand, ","),
          match = @brands[part |> String.trim() |> String.downcase()],
          do: match

    case Enum.uniq_by(matches, &elem(&1, 0)) do
      [one] -> one
      _ -> nil
    end
  end

  def verified(_), do: nil

  # Keep unchanged records identical to the ones in the menu's static indexes.
  def apply_to(foods) do
    for {id, food} <- foods,
        food["store"] != "Base",
        {shop, url} <- [verified(food["brand"])],
        shop not in Stores.outlets(food),
        reduce: foods do
      acc -> Map.put(acc, id, Stores.associate(food, shop, url))
    end
  end

  # The same immutable file seeds off_products. Include new store matches
  # before pagination even if the original OFF entry has no store hints.
  def archive_codes(shops) do
    key = {__MODULE__, :archive}

    by_shop = :persistent_term.get(key, nil) || begin_archive(key)
    Enum.flat_map(shops, &Map.get(by_shop, &1, []))
  end

  defp begin_archive(key) do
    %{"items" => items} =
      Application.app_dir(:dispensa, "priv/discovery/off-20261222.json.gz")
      |> File.read!()
      |> :zlib.gunzip()
      |> Jason.decode!()

    links =
      for item <- items,
          {shop, _} <- [verified(item["brand"])],
          shop not in item["shops"],
          reduce: %{} do
        acc -> Map.update(acc, shop, [item["code"]], &[item["code"] | &1])
      end

    :persistent_term.put(key, links)
    links
  end

  def archive_item(item) do
    case verified(item["brand"]) do
      {shop, _} ->
        shops = Enum.uniq((item["shops"] -- ["Altro"]) ++ [shop])
        hints = (item["brand_shops"] || []) -- shops

        Map.merge(item, %{
          "shops" => shops,
          "verified_brand" => shop,
          "brand_shops" => if(hints != [], do: hints)
        })

      nil ->
        item
    end
  end
end
