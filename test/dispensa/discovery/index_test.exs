defmodule Dispensa.Discovery.IndexTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Barcode, Discovery.Index, Stores}

  @header "code,name,brand,chain,verdict\r\n"
  @ean "8002670504019"
  @record "#{@ean},Burger vegetale,Test,esselunga,label"

  test "handles BOM, escaped quotes, CRLF, commas, missing brand and leading zeroes" do
    csv =
      <<0xEF, 0xBB, 0xBF>> <>
        @header <>
        ~s|#{@ean},"Ceci, ""naturali""","Marca\r\nBio",lidl,ingredients\r\n| <>
        "0202017353074,Cipolle,,tigros,label"

    assert {:ok, index} = Index.parse(csv)
    assert index[@ean]["name"] == ~s|Ceci, "naturali"|
    assert index[@ean]["brand"] == "Marca Bio"
    assert index["0202017353074"]["brand"] == ""
    assert index["0202017353074"]["store"] == "Tigros"
  end

  test "merges EAN across eligible stores without inventing unknown nutrition fields" do
    rows =
      for store <- ~w(tigros lidl coop lidl esselunga),
          do: String.replace(@record, "esselunga", store)

    assert {:ok, index} = Index.parse(@header <> Enum.join(rows, "\n"))
    assert map_size(index) == 1
    url = "https://spesaveg.com/prodotto/" <> @ean

    assert index[@ean] == %{
             "store" => "Esselunga",
             "also_at" => %{"Tigros" => url, "Lidl" => url, "Coop" => url},
             "name" => "Burger vegetale",
             "brand" => "Test",
             "source" => url,
             "barcode" => @ean,
             "verdict" => "label"
           }

    assert {:ok, ^index} = Index.parse(@header <> Enum.join(Enum.reverse(rows), "\n"))
  end

  test "all supermarket slugs from the December feed resolve to selectable labels" do
    slugs =
      ~w(aldi bennet carrefour conad coop crai deco despar dpiu esselunga eurospin
               famila il-gigante ins iper iperal lidl md naturasi pam penny tigros todis tosano unes)

    shops = Stores.retailers() -- ["Amazon", "Amazon Fresh", "KoRo", "Prix"]
    assert length(slugs) == length(shops)

    for {slug, shop} <- Enum.zip(slugs, shops) do
      assert {:ok, index} = Index.parse(@header <> String.replace(@record, "esselunga", slug))
      assert index[@ean]["store"] == shop
    end
  end

  test "store evidence only augments exact public codes and keeps existing sources" do
    csv = @header <> "#{@ean},Tofu,Test,dpiu,label\n#{@ean},Tofu,Test,coop,label"
    assert {:ok, index} = Index.parse(csv)
    source = index[@ean]["source"]
    codes = %{@ean => "pack"}
    food = %{"name" => "Tofu", "barcode" => @ean, "store" => "Altro", "manual_only" => true}
    foods = %{"pack" => food, "other" => Map.delete(food, "barcode")}
    next = Index.add_stores(foods, codes, index)
    assert next["other"] == foods["other"]

    assert next["pack"] ==
             Map.merge(food, %{
               "store" => "Coop",
               "also_at" => %{"Dpiù" => source},
               "index_source" => source,
               "index_stores" => ["Coop", "Dpiù"]
             })

    assert next == Index.add_stores(next, codes, index)

    known =
      Map.merge(food, %{"store" => "Lidl", "also_at" => %{"Coop" => "https://example.org/coop"}})

    pack = Index.add_stores(%{"pack" => known}, codes, index)["pack"]
    assert pack["store"] == "Lidl"
    assert pack["also_at"] == %{"Coop" => "https://example.org/coop", "Dpiù" => source}
    assert Stores.shop(pack, ["Dpiù"]) == "Dpiù"
    assert Index.add_stores(foods, %{}, index) == foods
  end

  test "rejects short or malformed data rather than losing existing candidates" do
    for invalid <- [
          "",
          "<!doctype html>",
          String.replace(@header, "code", "ean") <> @record,
          @header,
          @header <> @record <> "\nmalformed,row",
          @header <> @record <> ",unexpected",
          @header <> "\"unterminated",
          @header <> @record <> <<0xFF>>,
          @header <> String.replace(@record, "Test", <<0>>),
          nil
        ] do
      assert {:error, :format} = Index.parse(invalid)
    end
  end

  test "seitan is indexed under the same rules as other plant products" do
    assert {:ok, index} =
             Index.parse(@header <> "#{@ean},Seitan al naturale,Test,lidl,ingredients")

    assert index[@ean]["name"] == "Seitan al naturale"
  end

  test "unknown chains, unsafe names, invalid codes and unapproved verdicts are excluded" do
    rejected = [
      "8002330032753,Seitan con uova,Test,lidl,ingredients",
      "8002330011536,Burger,Test,tigros,doubtful",
      "8002330032784,Burger,Test,lidl,to_verify",
      "8002330003432,Burger,Test,esselunga,new_verdict",
      "8002330014896,Pollo,Test,tigros,label",
      "8002330033118,Latte e miele,Test,lidl,label",
      "8002330032814,Tofu,Test,unknown,label",
      "8002670504018,Patate,Test,lidl,label",
      "00000000,Patate,Test,lidl,label",
      "1234,Patate,Test,lidl,label",
      "4056489068211,,Test,lidl,label"
    ]

    assert {:ok, index} = Index.parse(@header <> Enum.join([@record | rejected], "\n"))
    assert Map.keys(index) == [@ean]
  end

  test "does not accept an EAN with contradictory information in any order" do
    for change <- [
          {"label", "doubtful"},
          {"Test", "Altro"},
          {"vegetale", "al pollo"},
          {"label", "ingredients"}
        ] do
      {old, new} = change
      other = String.replace(@record, old, new)

      for rows <- [[@record, other], [other, @record]] do
        assert {:error, :format} = Index.parse(@header <> Enum.join(rows, "\n"))
      end
    end
  end

  test "the shipped compact snapshot has only accepted EAN and store evidence" do
    index = Index.snapshot()
    assert map_size(index) == 3352
    assert map_size(Stores.counts(index)) == 25

    for {code, entry} <- index do
      assert code == Barcode.normalize(code)
      assert code == entry["barcode"]
      assert entry["verdict"] in ~w(label ingredients)
      assert Enum.all?(Stores.outlets(entry), &(&1 in Stores.retailers()))
      refute Barcode.blocked?(entry["name"])
      refute Map.has_key?(entry, "kcal")
    end

    assert Index.compact(index) ==
             Application.app_dir(:dispensa, "priv/discovery/index.json")
             |> File.read!()
             |> Jason.decode!()
  end
end
