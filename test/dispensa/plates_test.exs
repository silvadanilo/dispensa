defmodule Dispensa.PlatesTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Bands, Kitchen, Plates}

  setup_all do
    %{foods: Kitchen.catalog("catalog")}
  end

  # Words that name one food, to find a sentence written for another dish.
  @named ~w(broccoli carote spinaci funghi zucchine zucca fagiolini pomodorini insalata cavolo
    cavolfiore ratatouille carciofi mais piselli edamame ceci lenticchie fagioli cannellini
    borlotti lupini tofu tempeh falafel burger polpette straccetti riso pasta farro quinoa orzo
    patate polenta gnocchi pane piadina friselle hummus pesto olive tahina lievito limone soia)

  defp plate(foods, items) do
    Plates.recipe(for {id, qty} <- items, food = foods[id], do: {food, Bands.info(food), qty})
  end

  defp words(text), do: text |> String.downcase() |> String.split(~r/[^\p{L}]+/u, trim: true)

  # The last letter changes between "carota" and "carote".
  defp same?(a, b), do: String.starts_with?(b, String.slice(a, 0, max(String.length(a) - 1, 3)))

  # The foods a step talks about although they are not in the dish.
  defp foreign(recipe, foods) do
    own =
      Enum.flat_map(recipe["items"], fn {id, _} ->
        food = foods[id]
        info = Bands.info(food)
        words("#{food["name"]} #{food["ingredients"]} #{info.label} #{info.family}")
      end)

    for step <- recipe["steps"],
        word <- words(step),
        word in @named,
        not Enum.any?(own, &same?(word, &1)),
        do: {recipe["name"], word, step}
  end

  test "no step names a food that is not in the dish, whatever the product", %{foods: foods} do
    # Alone and beside each kind of base, because the closing sentence depends on it.
    beside = [nil, "ld-minestrone", "ld-filone", "ld-piadina", "ld-pinsa", "sedanini", "riso"]
    assert Enum.all?(tl(beside), &foods[&1])

    pieces = for {id, food} <- foods, Plates.role?(Bands.info(food).role), do: id
    assert length(pieces) > 500

    wrong =
      for id <- pieces, other <- beside do
        items = for piece <- Enum.uniq([id, other]), piece, do: {piece, 100}
        recipe = plate(foods, items)
        assert recipe["steps"] != [], recipe["name"]
        foreign(recipe, foods)
      end

    assert wrong |> List.flatten() |> Enum.uniq() == []
  end

  test "carrots are prepared as carrots, broccoli as broccoli", %{foods: foods} do
    dish = &plate(foods, %{"edamame" => 130, &1 => 150, "riso" => 60})
    text = &(&1["steps"] |> Enum.join(" ") |> String.downcase())

    carrots = dish.("carote")
    assert carrots["name"] == "Edamame con carote e basmati"
    assert text.(carrots) =~ "carote"
    refute text.(carrots) =~ "broccoli"

    broccoli = dish.("broccoli")
    assert text.(broccoli) =~ "broccoli"
    refute text.(broccoli) =~ "carote"
  end

  test "a saved plate takes the words of today and keeps the rest", %{foods: foods} do
    plate = plate(foods, %{"edamame" => 130, "carote" => 150, "riso" => 60})
    old = Map.merge(plate, %{"steps" => ["Dividi i broccoli in cimette."], "extra" => "resta"})
    gone = put_in(old, ["items", "prodotto-tolto"], 10)
    mine = %{"mode" => "manual", "items" => %{"riso" => 60}, "steps" => ["Come vuoi."]}

    saved = Plates.reword(%{"a" => old, "b" => gone, "c" => mine}, foods)
    assert saved["a"] == Map.put(plate, "extra", "resta")
    # Without one of its products there is nothing to write from.
    assert saved["b"] == gone
    assert saved["c"] == mine
  end

  test "at home a serving stops at what is there, and what is left can be one", %{foods: foods} do
    at_home = fn id, home, whole ->
      info = Bands.info(foods[id])
      Plates.at_home(Plates.sizes(foods[id], info, 1.0, whole), foods[id], info, home, whole)
    end

    for {home, servings} <- [
          {1000, [120, 180]},
          {150, [120, 150]},
          {110, [110]},
          {60, []},
          {0, []}
        ] do
      assert at_home.("tofu-affumicato", home, false) == servings
    end

    # Half a wrap is not a small wrap.
    assert at_home.("piadina", 200, false) == [100]
    assert at_home.("piadina", 60, false) == []

    # A product to use whole finishes the open pack, then takes one at a time.
    for {home, servings} <- [{540, [180]}, {300, [300]}, {180, [180]}, {40, []}] do
      assert at_home.("tofu-affumicato", home, true) == servings
    end
  end
end
