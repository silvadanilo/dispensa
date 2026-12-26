defmodule Dispensa.AlternativesTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Alternatives, Kitchen}

  @today ~D[2026-12-26]
  @shops ["Esselunga", "Lidl", "Tigros"]

  setup_all do
    %{foods: Kitchen.catalog("catalog")}
  end

  defp kitchen_body(more \\ %{}) do
    Kitchen.initial()
    |> Map.put("stores", %{"preferred" => @shops, "strict" => false})
    |> Map.merge(more)
  end

  # Eaten beside the menu on the last days.
  defp eaten(body, ids, days \\ 2) do
    extras =
      Map.new(0..(days - 1), fn d ->
        {Date.to_iso8601(Date.add(@today, -d)), Enum.map(ids, &%{"food" => &1})}
      end)

    Map.put(body, "extras", extras)
  end

  # Two cards of the catalogue, kept as told.
  defp pair(c, old, new, storage, other \\ nil) do
    foods = %{
      old => Map.put(c.foods[old], "storage", storage),
      new => Map.put(c.foods[new], "storage", other || storage)
    }

    Alternatives.weekly(
      %{body: eaten(kitchen_body(), [old]), foods: foods},
      Kitchen.catalog("recipes"),
      @today,
      7,
      []
    )
  end

  # ---------------------------------------------------- the owner's ten pairs

  test "1: a frozen ratatouille does not replace a ready one, nor comes now and then", c do
    assert pair(c, "tg-bonduelle-ratatouille", "ld-ratatouille", "ambient", "frozen") == nil
  end

  test "2: lentils in tomato sauce and plain lentils are different products", c do
    assert pair(c, "off-8000571050956", "off-3560071530075", "ambient") == nil
  end

  test "3, 4, 5 and 10 are good substitutions", c do
    for {old, new, storage} <- [
          {"tg-valfrutta-vellutata-zucca", "off-8002330030766", "fridge"},
          {"tg-zerbinati-pasta-e-lenticchie", "zuppa-lenticchie", "fridge"},
          {"edamame", "tg-bonduelle-il-tuo-tocco-edamame-al-naturale", "ambient"},
          {"tg-valfrutta-ceci-al-vapore-tre-lattine", "ceci", "ambient"}
        ] do
      assert %{kind: :better, old: ^old, new: ^new, gains: [_ | _]} = pair(c, old, new, storage)
    end
  end

  test "6 and 7: frozen vegetables come now and then, never as a substitution", c do
    for new <- ["off-8052789531598", "off-8002330113087"] do
      assert %{kind: :change, new: ^new, swap: false} =
               pair(c, "tg-bonduelle-ratatouille", new, "ambient", "frozen")
    end
  end

  test "8: plain potatoes to season are neither", c do
    assert pair(c, "tg-ortonuovo-patate-al-rosmarino", "es-755606", "fridge") == nil
  end

  test "9: artichokes of another kind are never said to be better", c do
    result = pair(c, "tg-ortonuovo-carciofi-trifolati", "cf-8015944009554", "fridge")
    assert result == nil or result.kind == :change
  end

  test "the gains and the losses are said with both values", c do
    result = pair(c, "tg-zerbinati-pasta-e-lenticchie", "zuppa-lenticchie", "fridge")
    assert {"fiber", 4.8, 7.5} in result.gains
    assert {"salt", 0.83, 0.53} in result.gains
    assert result.losses == [{"protein", 7.2, 5.8}]
  end

  # ----------------------------------------------------------------- rules

  test "frozen never replaces ready, a carton and a fresh soup are alike", c do
    old = "tg-valfrutta-vellutata-zucca"
    new = "off-8002330030766"
    assert pair(c, old, new, "ambient", "frozen") == nil
    assert %{kind: :better} = pair(c, old, new, "ambient", "fridge")
  end

  test "dressed and plain, cream and pieces, much salt: not the same", c do
    # A plain chickpea tin does not replace a curry of chickpeas.
    result = pair(c, "tg-valfrutta-ceci-al-vapore-tre-lattine", "ceci", "ambient")
    assert result.kind == :better

    salty = update_in(c.foods["ceci"], &Map.put(&1, "salt", 1.8))

    assert pair(salty, "tg-valfrutta-ceci-al-vapore-tre-lattine", "ceci", "ambient") ==
             nil

    flavoured = update_in(c.foods["ceci"], &Map.put(&1, "ingredients", "Ceci, olio, rosmarino"))
    old = "tg-valfrutta-ceci-al-vapore-tre-lattine"
    assert pair(flavoured, old, "ceci", "ambient") == nil

    soup = update_in(c.foods["off-8002330030766"], &Map.put(&1, "name", "Zuppa di borlotti"))
    old = "tg-valfrutta-vellutata-zucca"
    assert pair(soup, old, "off-8002330030766", "fridge") == nil
  end

  test "salt listed and none declared is not believed", c do
    broken = update_in(c.foods["ceci"], &Map.put(&1, "salt", 0))
    old = "tg-valfrutta-ceci-al-vapore-tre-lattine"
    assert pair(broken, old, "ceci", "ambient") == nil
  end

  test "disliked, avoided, estimated or sold elsewhere: not offered", c do
    old = "tg-valfrutta-ceci-al-vapore-tre-lattine"
    foods = Map.take(c.foods, [old, "ceci"])
    foods = Map.new(foods, fn {id, f} -> {id, Map.put(f, "storage", "ambient")} end)
    offer = fn body, foods -> weekly(eaten(body, [old]), foods) end

    assert offer.(kitchen_body(), foods)
    refute offer.(kitchen_body(%{"ratings" => %{"ceci" => 2}}), foods)
    refute offer.(kitchen_body(%{"stores" => %{"preferred" => ["Lidl"]}}), foods)
    refute offer.(kitchen_body(), put_in(foods, ["ceci", "estimated"], true))
    refute offer.(kitchen_body(%{"plan" => %{"avoid" => ["ceci"]}}), foods)
    # What the list already buys is not a discovery.
    refute offer.(kitchen_body(%{"list" => [%{"food" => "ceci"}]}), foods)
  end

  test "a food refused or paused in the tastes is not offered", c do
    old = "tg-valfrutta-ceci-al-vapore-tre-lattine"
    foods = Map.new([old, "ceci"], &{&1, Map.put(c.foods[&1], "storage", "ambient")})
    rule = &Dispensa.Rules.add(eaten(kitchen_body(), [old]), &1, @today)

    for attrs <- [%{"feel" => "never"}, %{"feel" => "pause", "days" => 14}] do
      {:ok, body} = rule.(Map.put(attrs, "about", "legumi"))
      assert weekly(body, foods) == nil
    end

    {:ok, only_lunch} = rule.(%{"about" => "legumi", "feel" => "never", "slot" => "lunch"})
    assert weekly(only_lunch, foods)
  end

  test "a protein food that loses much protein is not better", c do
    weak = update_in(c.foods["ceci"], &Map.merge(&1, %{"protein" => 4.0, "fiber" => 12}))
    old = "tg-valfrutta-ceci-al-vapore-tre-lattine"
    assert pair(weak, old, "ceci", "ambient") == nil
  end

  test "fiber is kept, and fewer calories alone are not a gain", c do
    old = "tg-valfrutta-ceci-al-vapore-tre-lattine"

    for change <- [%{"fiber" => 3.0, "protein" => 14}, %{"kcal" => 60, "fiber" => 5.5}] do
      other = Map.merge(c.foods["ceci"], Map.merge(%{"salt" => 0.9, "protein" => 7}, change))
      assert pair(put_in(c.foods["ceci"], other), old, "ceci", "ambient") == nil
    end
  end

  test "a light soup is not changed for a whole meal", c do
    old = "tg-valfrutta-vellutata-zucca"
    new = "off-8002330030766"
    assert pair(c, old, new, "fridge")
    rich = put_in(c.foods[new]["kcal"], 120)
    assert pair(rich, old, new, "fridge") == nil
  end

  test "chocolate, nuts and flours have no better label", c do
    index = Dispensa.Bands.index(c.foods)
    shops = Map.filter(c.foods, fn {_, f} -> Dispensa.Stores.preferred?(f, @shops) end)

    for role <- ~w(chocolate nuts flour rice)a do
      ids = for {id, _} <- shops, index[id].role == role, do: id
      assert ids != []
      assert weekly(eaten(kitchen_body(), Enum.take(Enum.sort(ids), 3)), shops) == nil
    end
  end

  test "peas are no change for a vegetable", c do
    foods = Map.take(c.foods, ["tg-ortonuovo-carciofi-trifolati", "off-20009816"])
    assert weekly(eaten(kitchen_body(), ["tg-ortonuovo-carciofi-trifolati"]), foods) == nil
  end

  test "who only eats fresh vegetables gets no ready one", c do
    index = Dispensa.Bands.index(c.foods)

    vegetables =
      for {id, f} <- c.foods,
          index[id].band == "V",
          Dispensa.Stores.preferred?(f, @shops),
          into: %{},
          do: {id, Map.put(f, "storage", "fridge")}

    fresh =
      for {id, f} <- c.foods,
          f["store"] == "Base",
          index[id].band == "V",
          into: %{},
          do: {id, Map.put(f, "storage", "fridge")}

    eat = fresh |> Map.keys() |> Enum.sort() |> Enum.take(8)
    result = weekly(eaten(kitchen_body(), eat), Map.merge(vegetables, fresh))
    assert eat != []
    assert result == nil
  end

  test "no habits, nothing", c do
    assert weekly(kitchen_body(), c.foods) == nil
    assert weekly(eaten(kitchen_body(), ["ceci"], 1), c.foods) == nil
  end

  # ---------------------------------------------------------------- habits

  test "habits are eaten twice in six weeks, or voted high and eaten or at home", c do
    done = %{"id" => "x", "done" => true, "used" => %{"ceci" => 100}, "items" => %{}}
    old = Date.add(@today, -60)

    body =
      kitchen_body(%{
        "weeks" => %{"2026-12-14" => %{"meals" => %{"0-lunch" => done, "1-lunch" => done}}},
        "extras" => %{
          Date.to_iso8601(@today) => [%{"food" => "tempeh"}, %{"food" => "lievito"}],
          Date.to_iso8601(old) => [%{"food" => "tempeh"}]
        },
        "ratings" => %{"tempeh" => 5, "lievito" => 1, "zuppa-lenticchie" => 4},
        "stock" => %{"zuppa-lenticchie" => 1}
      })

    habits = Alternatives.habits(body, c.foods, Kitchen.catalog("recipes"), @today)
    assert Enum.map(habits, & &1.id) == ["ceci", "tempeh", "zuppa-lenticchie"]
    assert hd(habits).days == 2
  end

  # ---------------------------------------------------------------- memory

  test "an answered product stays away for 26 weeks, then is forgotten", c do
    old = "tg-valfrutta-ceci-al-vapore-tre-lattine"
    foods = Map.take(c.foods, [old, "ceci"])
    foods = Map.new(foods, fn {id, f} -> {id, Map.put(f, "storage", "ambient")} end)

    body = Alternatives.remember(eaten(kitchen_body(), [old]), "ceci", "no", @today)
    assert Alternatives.offered?(body, "ceci", Date.add(@today, 25 * 7))
    refute Alternatives.offered?(body, "ceci", Date.add(@today, 26 * 7))
    assert weekly(body, foods) == nil

    later = Alternatives.remember(body, "tempeh", "yes", Date.add(@today, 30 * 7))
    assert Map.keys(later["alternatives"]) == ["tempeh"]
  end

  # ------------------------------------------------------------------ dish

  test "the dish is the next one with the product, and it can take its place", c do
    old = "tg-valfrutta-ceci-al-vapore-tre-lattine"

    recipe = %{
      "id" => "ciotola",
      "name" => "Ciotola di ceci",
      "items" => %{old => 150},
      "slots" => ["dinner"]
    }

    body =
      kitchen_body(%{
        "recipes" => %{"ciotola" => recipe},
        "weeks" => %{
          "2026-12-21" => %{"meals" => %{"5-dinner" => %{"id" => "ciotola"}}}
        }
      })

    foods = Map.new([old, "ceci"], &{&1, Map.put(c.foods[&1], "storage", "ambient")})

    result =
      Alternatives.weekly(
        %{body: eaten(body, [old]), foods: foods},
        %{},
        @today,
        7,
        []
      )

    assert result.dish == "Ciotola di ceci"
    assert is_boolean(result.swap)
  end

  defp weekly(body, foods),
    do: Alternatives.weekly(%{body: body, foods: foods}, %{}, @today, 7, [])
end
