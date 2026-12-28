defmodule Dispensa.StorageTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Bands, Barcode, Catalog, Kitchen, Season, Storage}

  defp food(name, extra \\ %{}), do: Map.merge(%{"name" => name}, extra)

  test "unknown stays unknown, also for a brand and a shop" do
    assert Storage.of(food("Minestrone", %{"brand" => "Orogel", "store" => "Lidl"})) == nil
    assert Storage.of(food("Pasta ripiena", %{"ingredients" => "spinaci surgelati 20%"})) == nil
    assert Storage.of(food("Ceci", %{"storage" => "forse"})) == nil
    assert Storage.label(food("Ceci")) == nil
  end

  test "an explicit value wins, then the words of the card" do
    assert Storage.of(food("Piselli surgelati", %{"storage" => "ambient"})) == :ambient
    assert Storage.of(food("Piselli surgelati")) == :frozen
    assert Storage.of(food("Lenticchie in lattina")) == :ambient
    assert Storage.of(food("Ceci", %{"source" => "https://x.it/p/ceci-vaso-vetro"})) == :ambient
    assert Storage.of(food("Yogurt di soia in vetro")) == nil

    assert Storage.of(food("Zuppa", %{"ingredients" => "Conservare in frigorifero a +4°C."})) ==
             :fridge

    after_opening = "Dopo l'apertura conservare in frigorifero."
    assert Storage.of(food("Sugo", %{"ingredients" => after_opening})) == nil

    shelf = "Conservare in luogo fresco e asciutto. " <> after_opening
    assert Storage.of(food("Sugo", %{"ingredients" => shelf})) == :ambient
  end

  test "what can be frozen later is not sold frozen" do
    of = &Storage.of(food("Pane fresco", %{"label_instructions" => &1}))

    assert of.("Conservare in frigorifero. Il prodotto può essere congelato.") == :fridge
    assert of.("Il prodotto può essere surgelato in casa.") == nil
    assert of.("Conservare in frigorifero. Ottimo anche surgelato.") == :fridge
    assert of.("Prodotto surgelato, 5 minuti in padella.") == :frozen
  end

  test "categories count only where they have one reading and agree with the card" do
    tags = fn name, list -> Storage.of(food(name, %{"off_categories" => list})) end

    assert tags.("Ratatouille", ["en:frozen-foods"]) == :frozen
    assert tags.("Insalata mista", ["en:leaf-salads"]) == :fridge
    assert tags.("Spaghetti", ["en:dry-pastas"]) == :ambient
    assert tags.("Spaghetti", ["en:fresh-pasta"]) == nil
    assert tags.("Cuori di palma", ["en:fresh-foods"]) == nil
    assert tags.("Polpa datterini", ["en:frozen-foods", "en:canned-foods"]) == nil
    assert tags.("Doppio concentrato", ["en:frozen-foods"]) == nil
    assert tags.("Zuppa con farro", ["en:soups", "en:canned-soups"]) == nil
    assert tags.("Cono cioccolato", ["en:frozen-desserts", "en:chocolates"]) == :frozen
    assert tags.("Lenticchie in lattina", ["en:frozen-foods"]) == nil
    assert tags.("Lenticchie surgelate", ["en:canned-foods"]) == :frozen
  end

  test "the role says it only where the card is silent" do
    assert Storage.of(food("Spaghetti"), :pasta) == :ambient
    assert Storage.of(food("Pasta fresca"), :pasta) == nil
    assert Storage.of(food("Ceci"), :legume) == nil
    assert Storage.of(food("Ceci, sgocciolati"), :legume) == :ambient
    assert Storage.of(food("Ceci surgelati", %{"drained_g" => 240}), :legume) == :frozen
    assert Storage.of(food("Vellutata"), :ready_soup) == nil

    # Sources that disagree stay unknown.
    disagree = %{
      "label_instructions" => "Conservare in frigorifero.",
      "off_categories" => ["en:dry-pastas"]
    }

    assert Storage.of(food("Spaghetti", disagree), :pasta) == nil

    assert Storage.label(food("Spaghetti"), :pasta) ==
             Storage.label(food("Lenticchie in lattina"))
  end

  test "one response of Open Food Facts" do
    assert Storage.from_off(%{"categories_tags" => ["en:frozen-foods"]}) == "frozen"
    assert Storage.from_off(%{"packaging_tags" => ["en:can"]}) == "ambient"

    assert Storage.from_off(%{
             "conservation_conditions_it" => "Conservare nel congelatore a -18°C."
           }) == "frozen"

    assert Storage.from_off(%{"categories_tags" => ["en:soups"]}) == nil
    assert Barcode.draft(%{"categories_tags" => ["en:frozen-foods"]}, "1")["storage"] == "frozen"
    refute Map.has_key?(Barcode.draft(%{}, "1"), "storage")
  end

  test "the catalogue takes the card, then the hand check, then Open Food Facts" do
    storage = %{
      "reviewed" => %{"a" => %{"storage" => "fridge", "source" => "https://example.org"}},
      "off" => %{"1" => "frozen"}
    }

    merged = fn extra ->
      Catalog.with_storage(
        food("Zuppa", Map.merge(%{"id" => "a", "barcode" => "1"}, extra)),
        storage
      )
    end

    assert merged.(%{})["storage"] == "fridge"
    assert merged.(%{"storage" => "ambient"})["storage"] == "ambient"
    assert merged.(%{"id" => "b"})["storage"] == "frozen"

    jar = merged.(%{"id" => "b", "name" => "Zuppa in vetro"})
    refute jar["storage"]
    assert Storage.of(jar) == nil
  end

  test "only a matched retailer can supply storage before OFF, including a recovered barcode" do
    item = food("Zucca cotta", %{"id" => "a", "barcode" => "1", "storage" => "unknown"})
    storage = %{"off" => %{"1" => "ambient"}}
    source = "https://example.org/zucca"
    fields = %{"storage" => "fridge", "storage_source" => source, "storage_estimated" => false}
    update = %{"barcode" => "1", "fields" => fields}
    stored = Catalog.with_storage(item, storage, update)
    assert Storage.of(stored) == :fridge
    assert stored["storage_source"] == source
    assert stored["storage_estimated"] == false
    assert Catalog.with_storage(stored, storage, update) == stored

    wrong = %{update | "barcode" => "2"}
    assert Catalog.with_storage(item, storage, wrong)["storage"] == "ambient"
    assert Storage.of(food("Ceci", %{"storage" => "pantry"})) == :ambient

    no_code = item |> Map.delete("barcode") |> Map.put("source", source)

    recovered = %{
      "barcode" => nil,
      "original_source" => source,
      "fields" => Map.put(fields, "barcode", "4006381333931")
    }

    assert Catalog.with_storage(no_code, storage, recovered)["storage"] == "fridge"
    other = %{recovered | "original_source" => "https://example.org/altro"}
    assert Catalog.with_storage(no_code, storage, other) == no_code
  end

  test "the frozen ratatouille does not perish and has no season" do
    food = Kitchen.catalog("catalog")["ld-ratatouille"]

    assert food["storage"] == "frozen"
    refute Bands.info(food).perishable
    assert Season.kept?(food)
  end

  test "the hand checks name a product and a page" do
    path = Application.app_dir(:dispensa, "priv/storage.json")
    %{"reviewed" => reviewed} = path |> File.read!() |> Jason.decode!()
    foods = Kitchen.catalog("catalog")

    for {id, entry} <- reviewed do
      assert Map.has_key?(foods, id)
      assert entry["storage"] in ~w(frozen fridge ambient)
      assert "https://" <> _ = entry["source"]
    end
  end
end
