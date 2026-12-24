defmodule Dispensa.Discovery.ArchiveChoicesTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Barcode, Planner}
  alias Dispensa.Discovery.{ArchiveCatalog, ArchiveChoices, ArchiveRecovery}

  # Products he answered "No" to: names of animal foods.
  @no ~w(4099200865294)

  setup_all do
    foods =
      for food <- Jason.decode!(File.read!("priv/products/off_auto.json")),
          into: %{},
          do: {String.replace_prefix(food["id"], "off-", ""), food}

    {:ok, foods: foods}
  end

  defp of_kind(kind, foods) do
    for {code, %{"kind" => ^kind} = choice} <- ArchiveChoices.choices(),
        do: {choice, Map.fetch!(foods, code)}
  end

  defp record(code, change \\ %{}) do
    Map.merge(
      %{
        "code" => code,
        "last_modified_t" => ArchiveChoices.choices()[code]["revision"],
        "product_name" => "Acqua minerale naturale",
        "brands" => "Marca di prova",
        "ingredients_text" => "Acqua minerale",
        "labels_tags" => [],
        "quantity" => "500 ml",
        "product_quantity" => "500",
        "product_quantity_unit" => "ml",
        # A figure typed by mistake on the OFF card must not reach the diary.
        "nutriments" => %{"energy-kcal_100g" => 100, "carbohydrates_100g" => 8}
      },
      change
    )
  end

  defp item(raw),
    do: %{
      "code" => raw["code"],
      "name" => raw["product_name"],
      "brand" => raw["brands"],
      "shops" => ["Altro"]
    }

  test "every choice is in the catalogue by hand and never in a proposal", %{foods: foods} do
    assert map_size(ArchiveChoices.choices()) > 800

    for {code, choice} <- ArchiveChoices.choices() do
      food = foods[code]
      assert %{"manual_only" => true, "archive" => true} = food, code
      refute Bands.info(food).eligible
      refute Planner.suggestible_food?(food["id"], food)
      refute Barcode.blocked?(food["ingredients"]), code

      for key <- ~w(kcal protein carbs fat), do: assert(is_number(food[key]), "#{code}: #{key}")

      if choice["reference"] do
        assert food["estimated"]
        assert food["nutrition_source"] == ArchiveChoices.references()[choice["reference"]]["url"]
        assert food["nutrition_note"] =~ "non dall’etichetta" or food["nutrition_note"] =~ "stima"
      end
    end

    for code <- @no, do: refute(foods[code])
  end

  test "an owner choice fits one revision and still needs a vegan recipe" do
    code = "8001120002778"
    raw = record(code)

    assert {:ok, water, :owner_water} = ArchiveChoices.read(item(raw), raw)
    assert %{"kcal" => +0.0, "carbs" => +0.0, "unit" => "ml", "pack" => 500.0} = water

    newer = record(code, %{"last_modified_t" => raw["last_modified_t"] + 1})
    assert ArchiveChoices.read(item(newer), newer) == nil

    animal = record(code, %{"ingredients_text" => "Acqua, latte scremato in polvere"})
    assert ArchiveChoices.read(item(animal), animal) == nil

    # The other language of the card counts too.
    split = record(code, %{"ingredients_text_it" => "Acqua", "ingredients_text" => "Water, milk"})
    assert ArchiveChoices.read(item(split), split) == nil

    unproven = record(code, %{"ingredients_text" => nil})
    assert ArchiveChoices.read(item(unproven), unproven) == nil

    # The generator uses the same reading and keeps the reason of the refusal.
    {[food], results} = ArchiveCatalog.audit([item(raw)], %{}, %{code => raw}, %{})
    assert %{"kcal" => +0.0, "manual_only" => true} = food
    assert %{status: :catalog, second: %{rules: [:owner_water]}} = results[code]
  end

  test "the ordinary checks remain for a food mistaken for coffee or alcohol" do
    {code, _} = Enum.find(ArchiveChoices.choices(), fn {_, c} -> c["kind"] == "food" end)
    raw = record(code, %{"product_name" => "Torta al caffè", "ingredients_text" => nil})
    assert ArchiveChoices.read(item(raw), raw) == :form

    assert {:error, obstacles} = ArchiveRecovery.read(item(raw), raw, MapSet.new(), form: false)
    assert :no_ingredients in obstacles
    refute :infusion in obstacles
  end

  test "shells and stones are never counted as food in the pantry", %{foods: foods} do
    noted =
      for {code, food} <- foods, (food["nutrition_note"] || "") =~ "Pesa solo la parte", do: code

    assert length(noted) > 40
    assert "8005120226448" in noted
    for code <- noted, do: assert(foods[code]["pack"] == nil, code)
  end

  test "water, salt and brewed drinks count what the person consumes", %{foods: foods} do
    for {_, food} <- of_kind("water", foods),
        do: assert(%{"kcal" => +0.0, "unit" => "ml", "salt" => +0.0} = food)

    for {_, food} <- of_kind("salt", foods),
        do: assert(%{"kcal" => +0.0, "unit" => "g", "salt" => 100.0} = food)

    # The figures of the powder on a cup would count forty times too much.
    for {_, food} <- of_kind("brew", foods) do
      assert %{"unit" => "ml", "pack" => nil} = food
      assert food["kcal"] <= 12
      assert food["nutrition_note"] =~ "bevanda pronta"
    end

    for {_, food} <- of_kind("soluble", foods), do: assert(food["unit"] == "g")
  end

  test "the name says which drink it is and the shelf does not follow the calories", %{
    foods: foods
  } do
    # "Classico" and "Melograno" would answer a search for something else.
    assert foods["3245414249950"]["name"] == "Caffè classico"
    assert foods["8021003500566"]["name"] == "Tisana melograno"

    for {kind, band} <- [{"brew", "C"}, {"water", "C"}, {"salt", "T"}, {"fruit", "V"}],
        {_, food} <- of_kind(kind, foods),
        do: assert(Bands.info(food).band == band)
  end

  test "salt that the list does not name is left unknown", %{foods: foods} do
    # 14.5 g on the OFF card, the same figure as the protein.
    assert %{"salt" => nil, "protein" => 14.5} = Map.put_new(foods["8000965210409"], "salt", nil)

    for {code, %{"kind" => kind}} <- ArchiveChoices.choices(), kind not in ~w(salt photo food) do
      food = foods[code]

      assert (food["salt"] || 0) <= 1 or food["ingredients"] =~ ~r/\b(?:sale|salt\w*|salz)\b/iu,
             code
    end
  end

  test "alcoholic drinks can be logged with the energy of the alcohol", %{foods: foods} do
    for kind <- ~w(beer wine spirit),
        {choice, food} <- of_kind(kind, foods),
        choice["alcohol"] != false do
      assert food["unit"] == "ml"
      assert food["kcal"] > 25 and food["kcal"] < 320
      assert food["nutrition_note"] =~ "non la propone mai"
    end
  end

  test "figures and corrections read on the packages", %{foods: foods} do
    # The OFF card holds the table of another product.
    assert %{"kcal" => 325, "fat" => 3, "requires_cooking" => true} = foods["8002885005615"]
    # "Senza glutine" on OFF, wheat on the package.
    assert %{"gluten" => true, "name" => "Dolce Natale vegan con uvetta"} = foods["8018699020010"]
    assert foods["22213570"]["ingredients"] =~ "Tè nero"
    assert foods["7630294506327"]["brand"] == "Planted"
    # "Albu(me)", egg white, can be read on the edge of the photographed list.
    refute foods["8022822200446"]
  end
end
