defmodule Dispensa.SchemesTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Barcode, Functions, Ideas, Kitchen, Kitchens, Pairings}
  alias Dispensa.{Planner, Schemes, Times}

  @today ~D[2027-01-11]
  @shops ~w(Esselunga KoRo Lidl Tigros)

  setup_all do
    %{foods: Kitchen.catalog("catalog")}
  end

  defp body(changes \\ %{}) do
    Kitchen.initial()
    |> Kitchens.planned(%{"stores" => @shops}, @today, Kitchens.fields())
    |> Map.merge(changes)
  end

  defp dishes(body, foods, opts \\ %{}) do
    {recipes, votes} = Ideas.candidates(body, foods, Map.merge(%{month: 1, seed: 1}, opts))
    {for({_, r} <- recipes, Schemes.scheme?(r["template"]), do: r), votes}
  end

  test "every scheme makes dishes, with a word and a function for each place" do
    made = Schemes.all() |> Map.values() |> Enum.frequencies_by(& &1["scheme"])

    for scheme <- Schemes.written() do
      assert made[scheme["id"]] > 0, scheme["id"]
      slots = Enum.map(scheme["slots"], & &1["slot"])
      assert Enum.any?(scheme["slots"], & &1["each"])
      assert Enum.all?(scheme["slots"], &(&1["take"] in Functions.all()))

      for [_, slot] <- Regex.scan(~r/\{(\w+)\}/, scheme["name"]), do: assert(slot in slots)

      texts = [scheme["name"], scheme["why"], scheme["serve"] | scheme["seasoning"]]
      refute Enum.any?(texts, &Barcode.blocked?/1), scheme["id"]
    end
  end

  test "a combination holds only foods that go together", %{foods: foods} do
    table = Pairings.table(%{})

    for {id, idea} <- Schemes.all() do
      assert id == idea["id"] and id =~ ~r/\Aidea-f-[a-z0-9-]+\z/
      fixed = Enum.reject(idea["items"], & &1["or"])
      open = for i <- idea["items"], c <- i["or"] || [], do: [c | fixed -- [i]]

      for items <- [fixed | open], a <- items, b <- items, a != b do
        [a, b] = for i <- [a, b], do: Bands.info(foods[i["id"]])
        assert a.family != b.family, id
        assert Pairings.score(table, a.family, b.family) >= 0, id
      end
    end
  end

  test "the dishes of a menu are complete, vegan and named after their products", %{foods: foods} do
    table = Pairings.table(%{})

    for seed <- 1..4, {dishes, _} = dishes(body(), foods, %{seed: seed}), dish <- dishes do
      refute dish["name"] =~ ~r/[{}]/
      assert dish["name"] =~ ~r/\A\p{Lu}/u
      refute Enum.any?(dish["steps"], &(&1 =~ ~r/[{}%]/))
      assert length(dish["steps"]) >= 3
      assert Times.needed(dish) <= dish["total"]

      infos =
        for {id, grams} <- dish["items"] do
          assert Planner.suggestible_food?(id, foods[id])
          assert foods[id]["store"] != "Altro"
          assert is_number(grams) and grams > 0
          Bands.info(foods[id])
        end

      # Also the places left open, filled one after the other.
      for a <- infos, b <- infos, a != b do
        assert Pairings.score(table, a.family, b.family) >= 0, dish["name"]
      end
    end
  end

  test "chickpea curry is the sauce of a bowl of rice", %{foods: foods} do
    curry = foods["curry"]
    assert Functions.of(Bands.info(curry)) == ["sauce"]

    idea = Schemes.all()["idea-f-base-sugo-ceci-al-curry-tofu-affumicato"]
    assert idea

    # Rice varieties have different cooking times. Check the names of all
    # variants and ensure the rotation still offers a quick one.
    variants =
      for seed <- 1..40,
          {options, _} = dishes(body(), foods, %{seed: seed}),
          dish <- options,
          dish["items"]["curry"] == 215,
          do: dish

    assert variants != []
    for dish <- variants, do: assert(dish["name"] =~ "con ceci al curry")
    dish = Enum.min_by(variants, & &1["total"])
    assert dish["total"] <= 25
  end

  test "without time to slice, rice and curry do without the raw vegetable", %{foods: foods} do
    found =
      for seed <- 1..12, {dishes, _} = dishes(body(), foods, %{seed: seed}), do: dishes

    bowls =
      found |> List.flatten() |> Enum.filter(&(&1["template"] =~ "base-sugo-ceci-al-curry-tofu"))

    {full, brief} = Enum.split_with(bowls, &(map_size(&1["items"]) == 4))
    assert full != [] and brief != []

    for dish <- brief do
      assert map_size(dish["items"]) == 3
      refute Enum.join(dish["steps"]) =~ "verdura cruda"
      assert dish["name"] =~ ~r/ con ceci al curry e tofu/
    end

    # Washing and slicing a cabbage is not a matter of five minutes.
    for dish <- full, is_map_key(dish["items"], "fr-cavolo-cappuccio") do
      assert Times.needed(dish) >= 15
    end

    assert Enum.any?(brief, &(Times.needed(&1) == 5))
  end

  test "a breaded cutlet is not served on rice with a sauce" do
    refute Enum.any?(Map.keys(Schemes.all()), &(&1 =~ "base-sugo" and &1 =~ "impanati"))
  end

  test "a new product of a known role enters without writing anything", %{foods: foods} do
    new = foods["curry"] |> Map.merge(%{"id" => "nuovo", "store" => "Lidl"})
    liked = %{"nuovo" => 5}

    found =
      Enum.any?(1..10, fn seed ->
        foods = Map.put(foods, "nuovo", new)
        {dishes, _} = dishes(body(%{"ratings" => liked}), foods, %{seed: seed})
        Enum.any?(dishes, &is_map_key(&1["items"], "nuovo"))
      end)

    assert found
  end

  test "a refused dish does not come back and a liked one always does", %{foods: foods} do
    {[dish | _], _} = dishes(body(), foods)
    recipes = %{dish["id"] => dish}

    for seed <- 1..5 do
      no = body(%{"recipes" => recipes, "recipe_ratings" => %{dish["id"] => 1}})
      {found, _} = dishes(no, foods, %{seed: seed})
      refute Enum.any?(found, &(&1["template"] == dish["template"]))

      yes = body(%{"recipes" => recipes, "recipe_ratings" => %{dish["id"] => 5}})
      {found, votes} = dishes(yes, foods, %{seed: seed})
      liked = Enum.filter(found, &(&1["template"] == dish["template"]))
      assert liked != []
      assert Enum.all?(liked, &(votes[&1["id"]] == 5))
    end
  end

  test "another brand, or another food in an open place, keeps the dish", %{foods: foods} do
    {dishes, _} = dishes(body(), foods)

    changed =
      for dish <- dishes,
          {id, grams} <- dish["items"],
          other <- Ideas.alternatives(dish, dish["items"], id, body(), foods, %{month: 1}, 2) do
        items = dish["items"] |> Map.delete(id) |> Map.put(other, grams)
        new = Ideas.change(dish, dish["items"], items, foods)
        assert new["template"] == dish["template"]
        refute new["name"] =~ "{"
        assert length(new["steps"]) == length(dish["steps"])
        new
      end

    assert changed != []
  end

  test "the arrows offer only foods that go with the rest of the dish", %{foods: foods} do
    {dishes, _} = dishes(body(), foods)
    table = Pairings.table()

    checked =
      for dish <- dishes,
          {id, _} <- dish["items"],
          other <- Ideas.alternatives(dish, dish["items"], id, body(), foods, %{month: 1}, 200),
          {rest, _} <- Map.delete(dish["items"], id) do
        assert Schemes.suits?(Bands.info(foods[other]), Bands.info(foods[rest]), table),
               "#{dish["name"]}: #{other}, #{rest}"
      end

    assert checked != []
  end

  test "the catalogue says which foods have no card yet", %{foods: foods} do
    without = Functions.without(foods)
    refute is_map_key(without, :curry)
    assert is_map_key(without, :ready_soup)
  end
end
