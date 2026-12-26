defmodule Dispensa.CulinaryTest do
  use ExUnit.Case, async: true

  alias Dispensa.{
    Bands,
    Breakfasts,
    Catalog,
    Culinary,
    Kitchen,
    Kitchens,
    MenuForms,
    Offers,
    Planner,
    Plates
  }

  @date ~D[2027-01-11]
  @misto "off-3083681151121"
  @condimento "off-8034076240536"
  @brodo "cf-8000050030226"
  @vaniglia "cf-8003000382802"
  @frittata "off-8057733610381"

  setup_all do
    foods = Kitchen.catalog("catalog")

    raw =
      for {_, r} <- Catalog.source_cards(),
          r["id"] in [
            @misto,
            @condimento,
            @brodo,
            @vaniglia,
            @frittata,
            "cf-8008440249036",
            "cf-8002411102153"
          ],
          into: %{},
          do: {r["id"], r}

    %{
      foods: foods,
      raw: raw,
      recipes: Kitchen.catalog("recipes"),
      body: Kitchens.planned(Kitchen.initial())
    }
  end

  test "uses the import decision and keeps trial failures distinct", c do
    for {id, raw} <- c.raw do
      d = MenuForms.decision(raw)
      assert d.food == MenuForms.apply_to(raw)
      f = c.foods[id]
      p = Culinary.profile(raw, f, Bands.info(f))
      assert p.trial == :untested

      if p.eligible do
        assert p.roles != []
        assert Culinary.reasons(d, true, :failed) == [:no_meal]
        assert p.reasons == []
      end
    end

    assert :alcohol in MenuForms.decision(c.raw["cf-8008440249036"]).reasons
    refute Bands.info(c.foods["cf-8002411102153"]).eligible
    assert Bands.info(c.foods[@brodo]).role == :broth
    refute Keyword.has_key?(Bands.info(c.foods[@brodo]).roles, :drink)

    assert %{roles: [%{basis: "a secco", techniques: [%{amount: 60, total: 20}]}]} =
             Culinary.profile(
               c.raw[@frittata],
               c.foods[@frittata],
               Bands.info(c.foods[@frittata])
             )
  end

  test "vegetable mixes generalize beyond the name and never bypass holds", c do
    raw =
      Map.merge(c.raw[@misto], %{
        "name" => "Soffritto a dadini",
        "id" => "off-synthetic",
        "ingredients" => "Cipolla, sedano, carote. Può contenere latte.",
        "barcode" => nil
      })

    assert %{stage: :classified, attempted: [:soffritto]} = MenuForms.decision(raw)

    for {change, reason} <- [
          {%{"ingredients" => "Cipolla, carote, sedano, burro"}, :vegan},
          {%{"id" => "my-test"}, :personal},
          {%{"archive" => false}, :manual},
          {%{"nutrition_checked" => false}, :nutrition}
        ] do
      result = MenuForms.decision(Map.merge(raw, change))
      assert reason in result.reasons
      assert result.food["manual_only"]
    end

    assert %{reasons: reasons} =
             MenuForms.decision(Map.merge(raw, %{"vegan" => false, "nutrition_checked" => false}))

    assert :nutrition in reasons and :vegan in reasons
  end

  test "mandatory cooking on an older panel must be fulfilled by the technique", c do
    for {id, role} <- [
          {"off-4061464596535", :pizza_base},
          {"off-8024370061234", :bake_bread},
          {"off-8002635104865", :dried_mushrooms}
        ] do
      f = c.foods[id]
      assert f["requires_cooking"] and f["cooked_in_recipe"]
      assert Bands.info(f).role == role
      assert Planner.suggestible_food?(id, f)
    end

    # A bread without a supported cooking technique still cannot be served cold.
    bread =
      c.foods["off-8024370061234"]
      |> Map.drop(~w(roles cooked_in_recipe menu_form))
      |> Map.merge(%{
        "manual_only" => true,
        "name" => "Pane biologico",
        "ingredients" => "Farina di grano, acqua, lievito. Consumare previa cottura."
      })

    assert :cooking in MenuForms.decision(bread).reasons
  end

  test "the soffritto fits a warm plate with pulses but cannot dress a sandwich", c do
    assert Plates.role?(:soffritto)

    for id <- [@misto, @condimento, "cf-8012666063550"] do
      assert %{role: :soffritto, eligible: true} = info = Bands.info(c.foods[id])
      assert Enum.all?(Plates.sizes(c.foods[id], info), &(&1 >= 25 and &1 <= 45))
      parts = %{"T" => {info, 35}, "P" => {%{role: :legume}, 150}, "B" => {%{role: :rice}, 80}}
      assert Plates.accompaniments_fit?(parts)
      refute Plates.accompaniments_fit?(put_in(parts, ["B"], {%{role: :bread}, 80}))

      plate =
        Plates.recipe(
          for {key, q} <- [{id, 35}, {"riso", 80}, {"ceci", 150}, {"carote", 150}],
              do: {c.foods[key], Bands.info(c.foods[key]), q}
        )

      assert Enum.join(plate["steps"]) =~ "appassire"
    end
  end

  test "real offers for new roles, ingredients and reference products", c do
    for {id, slot, range} <- [
          {@misto, "dinner", 15..65},
          {@condimento, "dinner", 15..65},
          {@brodo, "dinner", 180..450},
          {@frittata, "dinner", 40..85},
          {@vaniglia, "breakfast", 1..3},
          {"off-8003440136744", "snack", 4..20},
          {"off-8050705970254", "snack", 10..40},
          {"off-8032484130067", "dinner", 100..300}
        ] do
      ideas =
        Offers.find(c.body, @date, slot, c.foods, c.recipes, @date, %{
          query: "",
          with: [id],
          home: false
        }).shop

      assert Enum.any?(ideas, fn idea ->
               r = idea.recipe
               items = Kitchen.items(idea.meal, %{r["id"] => r})

               items[id] && round(items[id]) in range && r["steps"] != [] &&
                 Planner.suggestible?(r, c.foods) &&
                 (id != "off-8003440136744" or rem(round(items[id]), 4) == 0)
             end),
             id
    end
  end

  test "warm desserts use corn starch and a plant drink with explicit preparation", c do
    recipes =
      Breakfasts.candidates(c.foods, %{requested: [{0, "snack"}], must: [MapSet.new([@vaniglia])]})

    assert Enum.any?(recipes, fn {_, r} ->
             r["template"] == "spuntino-crema-vaniglia" and r["items"][@vaniglia] == 1 and
               r["minutes"] == 9 and r["total"] == 15 and Enum.join(r["steps"]) =~ "bollore"
           end)

    refute Enum.any?(Breakfasts.uses(:starch, %{"name" => "Fecola di patate"}), fn {id, _} ->
             id =~ "crema"
           end)
  end

  @tag :tmp_dir
  test "batch audit is repeatable and reads the new input instead of the cached product", c do
    path = Path.join(c.tmp_dir, "new.json")
    File.write!(path, Jason.encode!([Map.put(c.raw[@misto], "vegan", false)]))

    for _ <- 1..2 do
      assert :ok = Culinary.audit_batch!(path, c.tmp_dir)
      row = File.read!(Path.join(c.tmp_dir, "new.jsonl")) |> Jason.decode!()
      assert row["reasons"] == ["vegan"]
      assert [@misto] == Jason.decode!(File.read!(Path.join(c.tmp_dir, "new-ids.json")))
    end

    assert Bands.info(c.foods[@misto]).eligible
  end
end
