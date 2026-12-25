defmodule Dispensa.ShelfTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Bands, Discovery, Kitchen, Kitchens, Planner, Shelf, Stores}

  @today ~D[2027-01-11]
  @stores ["Lidl", "Esselunga"]

  setup_all do
    body = Kitchens.planned(Kitchen.initial(), %{"stores" => @stores}, @today)
    %{foods: Discovery.base_snapshot_data().foods, body: body}
  end

  # Tofu of the catalogue with other values: the kind is real, the rest is not.
  defp tofu(c, id, changes) do
    c.foods["tofu-affumicato"]
    |> Map.drop(~w(also_at official_stores duplicate_of))
    |> Map.merge(%{
      "id" => id,
      "brand" => id,
      "barcode" => nil,
      "store" => "Lidl",
      "kcal" => 150,
      "protein" => 14,
      "carbs" => 3,
      "fat" => 9,
      "fiber" => 2,
      "salt" => 1.0,
      "estimated" => false
    })
    |> Map.merge(changes)
  end

  defp judge(c, list, shop, opts \\ []) do
    foods = Map.new(list, &{&1["id"], &1})
    body = Map.merge(c.body, opts[:body] || %{})
    Shelf.judge(hd(list), %{body: body, foods: foods}, shop, opts[:seen] || [])
  end

  defp better(result), do: Enum.map(result.better, & &1.food["id"])

  @good %{"protein" => 19, "salt" => 0.3}

  describe "a better one in the same shop" do
    test "is offered only when the shop is known to sell it", c do
      list = [tofu(c, "a", %{}), tofu(c, "b", @good)]
      assert %{answer: :better, known: 1} = result = judge(c, list, "Lidl")
      assert better(result) == ["b"]
      assert [%{reasons: [{"protein", 5}, {"salt", _}]}] = result.better

      assert %{better: [], known: 0} = judge(c, list, "Esselunga")

      unknown = [hd(list), tofu(c, "b", Map.put(@good, "store", "Altro"))]
      assert %{better: [], known: 0} = judge(c, unknown, "Lidl")
      # Seen a moment ago on the same shelf: no need to know the shop.
      assert better(judge(c, unknown, "Lidl", seen: ["b"])) == ["b"]
    end

    test "without a shop the person's own shops count", c do
      list = [
        tofu(c, "a", %{}),
        tofu(c, "b", @good),
        tofu(c, "c", Map.put(@good, "store", "Coop"))
      ]

      assert better(judge(c, list, nil)) == ["b"]
    end

    test "is never a disliked, avoided, personal, estimated or other product", c do
      a = tofu(c, "a", %{})
      list = [a, tofu(c, "b", @good)]

      for vote <- [1, 2],
          do: assert(better(judge(c, list, "Lidl", body: %{"ratings" => %{"b" => vote}})) == [])

      soy = put_in(c.body, ["plan", "avoid"], ["soia"])
      assert better(judge(c, list, "Lidl", body: soy)) == []

      for change <- [
            %{"manual_only" => true},
            %{"estimated" => true},
            %{"unit" => "ml"},
            %{"duplicate_of" => "a"},
            %{"ingredients" => "Tofu, latte"}
          ],
          do: assert(better(judge(c, [a, tofu(c, "b", Map.merge(@good, change))], "Lidl")) == [])
    end

    test "a missing value is no advantage for either", c do
      a = tofu(c, "a", %{"salt" => nil, "fiber" => nil})
      assert better(judge(c, [a, tofu(c, "b", %{"salt" => 0.1, "fiber" => 6})], "Lidl")) == []

      salty = tofu(c, "a", %{"salt" => 1.5})
      assert better(judge(c, [salty, tofu(c, "b", %{"salt" => nil})], "Lidl")) == []
    end
  end

  test "an appreciated product keeps its yes even when others have better values", c do
    list = [tofu(c, "a", %{}), tofu(c, "b", @good)]
    result = judge(c, list, "Lidl", body: %{"ratings" => %{"a" => 5}})
    assert result.answer == :liked
    assert better(result) == ["b"]
    assert judge(c, list, "Lidl", body: %{"ratings" => %{"a" => 1}}).answer == :never
  end

  test "the place among its kind needs enough products and a real difference", c do
    a = tofu(c, "a", %{})

    many = fn changes ->
      for n <- 1..6, do: tofu(c, "b#{n}", Map.put(changes, "store", "Altro"))
    end

    assert judge(c, [a | Enum.take(many.(%{}), 3)], "Lidl").place == nil
    assert %{level: :middle, count: 6} = judge(c, [a | many.(%{})], "Lidl").place
    assert %{level: :low} = judge(c, [a | many.(@good)], "Lidl").place
    assert %{level: :high} = judge(c, [a | many.(%{"protein" => 7, "salt" => 2})], "Lidl").place
  end

  describe "vegan" do
    test "the shared catalogue says where it knows it from", c do
      for {food, words} <- [
            {%{"vegan_mark" => "VEGANOK"}, "VEGANOK"},
            {%{"vegan_claim" => "confezione"}, "confezione"},
            {%{"review_notes" => "aromi"}, "aromi"},
            {%{"evidence" => "label", "ingredients" => ""}, "Manca la lista"}
          ] do
        assert {:yes, reason} = judge(c, [tofu(c, "a", food)], nil).vegan
        assert reason =~ words
      end
    end

    test "a product outside the catalogue is read and never assumed", c do
      # As it arrives from Open Food Facts, without an id.
      read = fn verdict, ingredients ->
        food = %{
          "name" => "Prodotto",
          "ingredients" => ingredients,
          "verdict" => verdict,
          "reason" => "Motivo",
          "unit" => nil,
          "kcal" => nil
        }

        Shelf.judge(food, %{body: c.body, foods: c.foods}, "Lidl")
      end

      assert %{answer: :animal, vegan: {:no, "Motivo"}} = read.("blocked", "latte")
      assert %{answer: :check, vegan: {:check, _}} = read.("review", "")
      assert %{answer: :alone, vegan: {:yes, _}, better: []} = read.("compatible", "ceci")
    end

    test "a card with missing values is still judged", c do
      full = %{"kcal" => 250, "protein" => 9, "carbs" => 30, "fat" => 8, "salt" => 1}
      kitchen = %{body: c.body, foods: c.foods}
      keys = Map.keys(full)

      for name <- ["Prodotto misterioso", "Tofu affumicato", "Hummus", "Zuppa di ceci", "Pane"],
          gone <- [keys | Enum.map(keys, &[&1])] ++ [~w(protein fat), ~w(protein carbs)],
          unit <- ["g", nil] do
        food =
          full
          |> Map.merge(Map.new(gone, &{&1, nil}))
          |> Map.merge(%{"name" => name, "unit" => unit, "ingredients" => "ceci"})
          |> Map.merge(%{"source" => "https://it.openfoodfacts.org/product/1"})

        result = Shelf.judge(food, kitchen, "Lidl")
        assert result.answer
        for key <- gone, key in ~w(kcal protein salt), do: assert(key in result.points.missing)
      end
    end

    test "only a serving with much of the salt of a day gets a warning", c do
      kitchen = %{body: c.body, foods: c.foods}

      warned? = fn salt ->
        food = tofu(c, "a", %{"salt" => salt})
        result = Shelf.judge(food, kitchen, "Lidl")
        {Enum.any?(result.points.notes, &match?({:care, :salt, _}, &1)), result.points.portion}
      end

      {_, portion} = warned?.(1.0)
      grams = if is_map(portion), do: portion.grams, else: portion
      # Of the 5 g of reference.
      refute grams |> then(&(0.3 * 5 / &1 * 100)) |> warned?.() |> elem(0)
      assert grams |> then(&(0.5 * 5 / &1 * 100)) |> warned?.() |> elem(0)
    end

    test "a personal product is read, unless the catalogue has the same one", c do
      mine = Kitchens.food("my-1", %{"ingredients" => "Latte, sale"})
      body = %{"foods" => %{"my-1" => mine}}
      assert {:no, _} = judge(c, [mine], nil, body: body).vegan

      twin = tofu(c, "b", %{"duplicate_of" => "my-1", "vegan_mark" => "VEGANOK"})
      assert {:yes, _} = judge(c, [mine, twin], nil, body: body).vegan
    end
  end

  test "what the plan avoids stops it, a missing list is only a warning", c do
    soy = put_in(c.body, ["plan", "avoid"], ["soia"])
    result = judge(c, [tofu(c, "a", %{})], nil, body: soy)
    assert %{answer: :avoid, avoid: {:contains, ["soia"]}} = result

    blind = %{
      "name" => "Crackers",
      "evidence" => "label",
      "ingredients" => "",
      "allergens" => nil
    }

    result = judge(c, [Map.merge(c.foods["riso"], blind)], nil, body: soy)
    assert {:unknown, ["soia"]} = result.avoid
    refute result.answer == :avoid
  end

  test "on the real catalogue every answer is sound", c do
    kitchen = %{body: c.body, foods: c.foods}
    lidl = for {_, f} <- c.foods, "Lidl" in Stores.outlets(f), do: f

    for food <- Enum.take_every(lidl, 6) do
      result = Shelf.judge(food, kitchen, "Lidl")
      assert result.answer
      refute result.vegan |> elem(0) == :no

      for option <- result.better do
        assert "Lidl" in Stores.outlets(option.food)
        assert Planner.suggestible_food?(option.food["id"], option.food)
        refute option.food["id"] == food["id"]
        if role = Bands.info(food).role, do: assert(Bands.info(option.food).role == role)
      end
    end
  end
end
