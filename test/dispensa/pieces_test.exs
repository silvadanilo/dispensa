defmodule Dispensa.PiecesTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Bands, Kitchen, Kitchens, Pairings, Pieces, Plates, Times}

  setup_all do
    foods = Kitchen.catalog("catalog")
    %{kitchen: %{body: Kitchens.planned(Kitchen.initial()), foods: foods, minutes: 30, month: 12}}
  end

  # The families that a pairing excludes from the same plate.
  defp clashes(kitchen, items, ids) do
    table = Pairings.table()
    family = &Bands.info(kitchen.foods[&1]).family

    for id <- ids,
        other <- Map.keys(items),
        family.(id) && family.(other),
        Pairings.score(table, family.(id), family.(other)) <= -2,
        do: {id, other}
  end

  test "grouped choices preserve order, servings and filters on changed and personal cards", %{
    kitchen: kitchen
  } do
    foods =
      kitchen.foods
      |> Map.put(
        "personal-test",
        Map.put(kitchen.foods["tempeh"], "id", "personal-test") |> Map.put("manual_only", true)
      )
      |> put_in(["tempeh", "vegan"], false)

    kitchen = %{kitchen | foods: foods}
    grouped = Pieces.prepare_tracks(kitchen)
    plain = Pieces.prepare(kitchen)
    items = Kitchens.plate("lunch")

    for id <- Map.keys(items) do
      choices = Pieces.choices(grouped, items, id)
      assert choices == Pieces.choices(plain, items, id)
      assert Pieces.alternatives(grouped, items, id) == Pieces.alternatives(plain, items, id)
      refute "tempeh" in choices
      refute "personal-test" in choices
    end
  end

  test "changing a protein uses the agreed targets to choose its brand", %{kitchen: kitchen} do
    plain =
      kitchen.foods["tempeh"]
      |> Map.delete("barcode")
      |> Map.put("source", "https://example.org/tempeh")
      |> Map.merge(%{"name" => "Tempeh di soia", "kcal" => 200, "protein" => 17})

    a = Map.merge(plain, %{"id" => "a", "brand" => "Marca A", "carbs" => 20, "fat" => 6})
    b = Map.merge(plain, %{"id" => "b", "brand" => "Marca B", "carbs" => 8, "fat" => 11})
    foods = %{"a" => a, "b" => b, "tofu-affumicato" => kitchen.foods["tofu-affumicato"]}
    items = %{"tofu-affumicato" => 100}

    choices = fn carbs, fat ->
      targets = %{"set" => true, "kcal" => 2000, "protein" => 170, "carbs" => carbs, "fat" => fat}
      body = Map.put(kitchen.body, "targets", targets)
      Pieces.choices(%{kitchen | body: body, foods: foods}, items, "tofu-affumicato")
    end

    assert choices.(200, 60) == ["tofu-affumicato", "a"]
    assert choices.(80, 110) == ["tofu-affumicato", "b"]
  end

  test "changing a piece checks again the choices of the others", %{kitchen: kitchen} do
    items = %{"tofu-affumicato" => 180, "broccoli" => 200, "riso" => 80}
    rest = &Map.delete(&1, "riso")
    proteins = Pieces.choices(kitchen, items, "tofu-affumicato")
    bases = Pieces.choices(kitchen, items, "riso")
    assert hd(bases) == "riso" and length(bases) > 5
    assert clashes(kitchen, rest.(items), bases -- ["riso"]) == []

    # At least one other protein does not go with everything that was offered.
    changed =
      for new <- proteins -- ["tofu-affumicato"],
          items = Pieces.replace(kitchen, items, "tofu-affumicato", new),
          lost = clashes(kitchen, rest.(items), bases -- ["riso"]),
          lost != [],
          do: {items, Enum.map(lost, &elem(&1, 0))}

    assert changed != []

    for {items, lost} <- changed do
      left = Pieces.choices(kitchen, items, "riso", bases)
      assert clashes(kitchen, rest.(items), left -- ["riso"]) == []
      assert lost -- left == lost
      # What still goes well keeps its order, and new choices come after.
      kept = Enum.filter(bases, &(&1 in left))
      assert List.starts_with?(left, kept)
      assert left == Enum.uniq(left) and length(left) <= length(bases) + length(lost)
    end
  end

  test "a second protein comes in a smaller serving", %{kitchen: kitchen} do
    items = %{"tofu-affumicato" => 180, "broccoli" => 200, "riso" => 80}
    assert "L" in Pieces.open_bands(items, kitchen.foods)

    seconds = Pieces.additions(kitchen, items, "L")
    assert "edamame" in Enum.map(seconds, & &1.info.family)
    assert Enum.all?(seconds, &(&1.info.band == "P" and &1.info.family != "tofu affumicato"))

    both = Pieces.add(kitchen, items, "edamame")
    alone = Pieces.add(kitchen, %{"broccoli" => 200}, "edamame")
    assert both["edamame"] < alone["edamame"]
    refute "L" in Pieces.open_bands(both, kitchen.foods)

    # Beside legumes a main protein keeps its serving, beside another main not.
    legumes = %{"edamame" => 130, "broccoli" => 200}
    assert "L" in Pieces.open_bands(legumes, kitchen.foods)
    led = Pieces.add(kitchen, legumes, "tempeh")["tempeh"]
    assert led == Pieces.add(kitchen, %{"broccoli" => 200}, "tempeh")["tempeh"]
    assert Pieces.add(kitchen, items, "tempeh")["tempeh"] < led
  end

  test "a cutlet added by hand is one, not two", %{kitchen: kitchen} do
    items = Pieces.add(kitchen, %{"broccoli" => 200}, "cotolette-vemondo")
    assert items["cotolette-vemondo"] == 100
  end

  test "strict shops limit both the alternatives and their portions", %{kitchen: kitchen} do
    id = "cotolette-vemondo"
    items = %{"tempeh" => 300}
    strict = put_in(kitchen.body["stores"]["strict"], true)
    short = put_in(strict.body["stock"][id], 50)
    enough = put_in(strict.body["stock"][id], 100)

    refute id in Pieces.choices(short, items, "tempeh", ["tempeh", id])
    assert id in Pieces.choices(enough, items, "tempeh")
    assert Pieces.replace(enough, items, "tempeh", id) == %{id => 100}
    assert Pieces.replace(kitchen, items, "tempeh", id) == %{id => 200}
  end

  test "manual additions start with the serving printed on the label", %{kitchen: kitchen} do
    for {id, grams} <- [{"off-4335619023314", 75}, {"off-8003440136744", 4}] do
      assert Pieces.add(kitchen, %{}, id)[id] == grams
      assert Dispensa.Happened.from_label(kitchen.foods[id], 2, nil).qty == grams * 2
      assert Dispensa.Happened.from_label(kitchen.foods[id], 2, 20).qty == 20
    end
  end

  test "changing a piece preserves the accompaniments of cold soup and salad", %{kitchen: kitchen} do
    soup = "off-8055118488006"
    avocado = "off-2017360001682"
    grated = "off-4335619280786"
    items = %{soup => 150, "ceci" => 180, "pane" => 65}
    proteins = Pieces.choices(kitchen, items, "ceci", ["ceci", "tofu-affumicato"])
    assert Enum.any?(proteins, &(Bands.info(kitchen.foods[&1]).role == :edamame))

    for id <- proteins,
        do: assert(Bands.info(kitchen.foods[id]).role in [:legume, :pulse, :edamame])

    refute "tofu-affumicato" in proteins
    assert Pieces.additions(kitchen, items, "T") == []

    salad = %{avocado => 60, "ceci" => 180, "insalata" => 60, "pane" => 65}
    refute "broccoli" in Pieces.choices(kitchen, salad, "insalata", ["insalata", "broccoli"])
    refute grated in Pieces.choices(kitchen, salad, avocado, [avocado, grated])
    refute "pasta" in Pieces.choices(kitchen, salad, "pane", ["pane", "pasta"])
  end

  test "the search by hand finds singular and plural", %{kitchen: kitchen} do
    found = fn query ->
      %{query: query, foods: kitchen.foods, draft: %{}, body: kitchen.body}
      |> DispensaWeb.TodayLive.products()
      |> Enum.map(& &1["id"])
    end

    assert "cotolette-vemondo" in found.("cotoletta")
    assert "cotolette-vemondo" in found.("cotoletta vemondo")
    assert "cotolette-vemondo" in found.("Cotolette impanate")
    assert found.("cotolettina") == []
  end

  test "results with the same name say whose they are", %{kitchen: kitchen} do
    puffed = %{"name" => "Amaranto soffiato", "unit" => "g", "pack" => 100}

    foods =
      for {id, more} <- [
            {"a", %{"brand" => "Germinal"}},
            {"b", %{"brand" => "NaturaSì"}},
            {"c", %{"store" => "Lidl"}},
            {"d", %{"brand" => "Germinal", "pack" => 250}}
          ],
          into: %{},
          do: {id, puffed |> Map.merge(more) |> Map.put("id", id)}

    asked = %{query: "amaranto", foods: foods, draft: %{}, body: kitchen.body}
    results = asked |> DispensaWeb.TodayLive.products() |> DispensaWeb.TodayLive.found()

    said =
      for {food, _, detail} <- results,
          into: %{},
          do: {food["id"], detail}

    assert said == %{
             "a" => "Germinal, 100 g",
             "b" => "NaturaSì",
             "c" => "Lidl",
             "d" => "Germinal, 250 g"
           }
  end

  test "looking through the same piece never moves the list", %{kitchen: kitchen} do
    items = %{"tofu-affumicato" => 180, "broccoli" => 200, "riso" => 80}
    list = Pieces.choices(kitchen, items, "riso")

    for new <- list do
      items = Pieces.replace(kitchen, items, "riso", new)
      assert Pieces.choices(kitchen, items, new, list) == list
    end
  end

  test "the arrows keep the whole plate within the minutes of the meal", c do
    kitchen = %{c.kitchen | minutes: 15}

    needed = fn items ->
      pieces = for {id, q} <- items, f = kitchen.foods[id], do: {f, Bands.info(f), q}
      pieces |> Plates.recipe() |> Times.needed()
    end

    # Two pans are cooking. With a vegetable to clean beside the tempeh, five
    # minutes more.
    items = %{"tempeh" => 150, "broccoli" => 200, "riso" => 80}
    assert needed.(items) == 15
    greens = Pieces.choices(kitchen, items, "broccoli")
    assert length(greens) > 5
    for id <- greens, do: assert(needed.(Pieces.replace(kitchen, items, "broccoli", id)) <= 15)
    slower = Pieces.choices(c.kitchen, items, "broccoli")
    assert Enum.any?(slower, &(needed.(Pieces.replace(c.kitchen, items, "broccoli", &1)) > 15))

    # A plate that already takes longer still has choices, none of them slower.
    items = %{"tempeh" => 150, "fr-funghi" => 180, "sedanini" => 80}
    assert needed.(items) == 20
    greens = Pieces.choices(kitchen, items, "fr-funghi")
    assert length(greens) > 5
    for id <- greens, do: assert(needed.(Pieces.replace(kitchen, items, "fr-funghi", id)) <= 20)
  end

  test "with only what is at home, choices and quantities are those of the pantry", c do
    stock = %{
      "tofu-affumicato" => 110,
      "tempeh" => 150,
      "ceci" => 0,
      "riso" => 60,
      "sedanini" => 250,
      "pane" => 15,
      "carote" => 500,
      "tahina" => 100
    }

    body = Map.put(c.kitchen.body, "stock", stock)
    kitchen = Map.merge(c.kitchen, %{body: body, home: true})
    items = %{"tofu-rosso" => 160, "fagiolini" => 200, "quinoa" => 80}
    choices = fn kitchen, id -> kitchen |> Pieces.choices(items, id) |> Enum.sort() end

    # Neither what is finished nor a crumb of bread is a choice.
    assert choices.(kitchen, "quinoa") == ~w(quinoa riso sedanini)
    assert choices.(kitchen, "tofu-rosso") == ~w(tempeh tofu-affumicato tofu-rosso)
    assert choices.(kitchen, "fagiolini") == ~w(carote fagiolini)
    anywhere = %{kitchen | home: false}
    assert length(choices.(anywhere, "quinoa")) > 5

    # The person usually has more tofu and more rice than this.
    tofu = "tofu-affumicato"
    assert Pieces.replace(kitchen, items, "tofu-rosso", tofu)[tofu] <= 110
    assert Pieces.replace(anywhere, items, "tofu-rosso", tofu)[tofu] > 110
    assert Pieces.replace(kitchen, items, "quinoa", "riso")["riso"] <= 60

    touches = for %{id: id, qty: qty} <- Pieces.additions(kitchen, items, "T"), do: {id, qty}
    assert Enum.sort(Enum.map(touches, &elem(&1, 0))) == ~w(olio tahina)
    for {id, qty} <- touches, home = stock[id], do: assert(qty <= home)
  end
end
