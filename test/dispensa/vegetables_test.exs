defmodule Dispensa.VegetablesTest do
  @moduledoc "Products known only as vegetables get the role of what they are."
  use ExUnit.Case, async: true
  alias Dispensa.{Bands, Kitchen, MenuForms, Pieces, Planner}

  # Name, ingredients, salt and fat of an invented pack, then role and family.
  @vegetables [
    {"Fagiolini", "fagiolini", 0.0, 0.2, :fresh_vegetable, "fagiolini"},
    {"Fagiolini fini", "fagiolini, acqua, sale", 0.7, 0.2, :green_beans, "fagiolini"},
    {"Fagiolini al vapore", "fagiolini", 0.0, 0.2, :green_beans, "fagiolini"},
    {"Fagiolini finissimi", "fagiolini surgelati", 0.0, 0.2, :frozen_vegetable, "fagiolini"},
    {"Champignon", "champignon", 0.0, 0.3, :fresh_vegetable, "funghi"},
    {"Funghi champignon", "funghi, acqua, sale", 0.8, 0.2, :ready_vegetable, "funghi"},
    {"Funghi champignon", "funghi champignon surgelati", 0.0, 0.2, :frozen_mushrooms, "funghi"},
    {"Funghi champignon trifolati", "funghi, olio, sale", 1.5, 6.0, :seasoned_mushrooms,
     "funghi"},
    {"Spinaci in foglia", "spinaci surgelati", 0.1, 0.5, :frozen_spinach, "spinaci"},
    {"Cuori di carciofo", "carciofi, acqua, sale", 1.1, 0.4, :ready_vegetable, "carciofi"},
    {"Carciofi tagliati", "carciofi, olio di semi, sale", 1.2, 9.0, :seasoned_vegetable,
     "carciofi"},
    {"Carciofi alla griglia", "carciofi, olio, sale", 0.4, 4.8, :artichokes, "carciofi"},
    {"Carote extra fini", "carote, acqua, sale", 0.5, 0.0, :ready_vegetable, "carote"},
    {"Friarielli lessati", "friarielli", 0.1, 0.5, :ready_vegetable, "friarielli"},
    {"Peperoni grigliati", "peperoni rossi grigliati", 0.0, 0.4, :ready_vegetable, "peperoni"},
    {"Zucchine alla griglia", "zucchine, olio di semi, sale", 1.0, 5.0, :seasoned_vegetable,
     "zucchine"},
    {"Cavolo cappuccio", "cavolo cappuccio", 0.0, 0.2, :raw_vegetable, "cavolo cappuccio"},
    {"Piselli fini", "piselli, acqua, zucchero, sale", 0.6, 0.8, :legume, "piselli"},
    {"Piselli finissimi", "piselli", 0.0, 0.8, :fresh_vegetable, "piselli"},
    {"Piselli e carotine", "piselli, carote, acqua, zucchero, sale", 0.5, 0.5, :ready_vegetable,
     "piselli e carote"},
    {"Mix 3 verdure", "carote, broccoli, cavolfiori", 0.0, 0.5, :fresh_vegetable,
     "verdure miste"},
    {"Cipolle perline", "cipolle, acqua, aceto di vino, sale", 1.0, 0.3, :pickled, "sottaceti"}
  ]

  # Never a vegetable of the plate, or not sure enough to say which.
  @left_out [
    {"Ace arancia carota limone", "acqua, succo di arancia, carota", 0.0, 0.1},
    {"Omogeneizzato verdure miste", "verdure 70%, acqua", 0.0, 0.2},
    {"Margherite agli spinaci", "spinaci, farina di grano, olio", 1.8, 9.0},
    {"Panzerotti alle verdure grigliate", "", 0.9, 5.8},
    {"Insaporitore per verdure", "sale marino, erbe", 80.0, 0.5},
    {"Melanzane a cubetti prefritte", "melanzane, olio di semi", 0.0, 12.0},
    {"Asparagi verdi", "asparagi", 0.5, 0.0},
    {"Ortolana", "peperoni, carote, zucchine, vino bianco, zucchero e sale", 1.8, 0.4},
    {"Funghi porcini", "", 0.9, 20.0}
  ]

  defp food({name, text, salt, fat}) do
    %{
      "id" => "off-test",
      "name" => name,
      "ingredients" => text,
      "salt" => salt,
      "fat" => fat,
      "kcal" => 40,
      "unit" => "g"
    }
  end

  test "the state of a vegetable decides its role, its name the family" do
    for {name, text, salt, fat, role, family} <- @vegetables do
      assert [{^role, label}] = MenuForms.classify(food({name, text, salt, fat})),
             "#{name} (#{text})"

      assert Bands.family(role, label) == family, "#{name} (#{text})"
    end
  end

  test "whole onions and chopped mixes are cooked in small amounts as a base" do
    onion = food({"Cipolla bianca", "cipolla", 0.1, 0.1})
    assert MenuForms.classify(onion) == [soffritto: "cipolla"]

    assert Dispensa.Vegetables.refine([cook_veg: "ortaggi"], onion, "cipolla bianca", "cipolla") ==
             [soffritto: "cipolla"]

    mixed = food({"Misto per soffritto surgelato", "carote, sedano, cipolla", 0.1, 1.0})
    assert MenuForms.classify(mixed) == [soffritto: "soffritto"]

    for f <- [onion, mixed] do
      [{role, label}] = MenuForms.classify(f)
      info = %{band: "T", role: role, label: label, piece: nil}
      assert Enum.max(Dispensa.Plates.sizes(f, info)) <= 45
    end
  end

  test "stored frozen vegetables keep their cooking requirement when renamed" do
    for {name, label} <- [{"Piselli fini", "piselli"}, {"Cimette di rapa", "cime di rapa"}] do
      f = Map.put(food({name, label, 0.1, 0.4}), "storage", "frozen")

      for generic <- [[cook_veg: "ortaggi"], [frozen_vegetable: "verdure da cuocere"]] do
        assert Dispensa.Vegetables.refine(generic, f, String.downcase(name), label) ==
                 [frozen_vegetable: label]
      end
    end
  end

  test "the frozen state can appear only in the sales denomination" do
    f = food({"Porcini a cubetti", "porcini", 0.1, 0.3})
    frozen = Map.put(f, "sales_name", "Funghi porcini a cubetti, congelati")
    generic = [cook_veg: "ortaggi"]

    assert Dispensa.Vegetables.refine(generic, frozen, "porcini a cubetti", "porcini") ==
             [frozen_mushrooms: "funghi porcini"]

    assert Dispensa.Vegetables.refine(generic, f, "porcini a cubetti", "porcini") ==
             [fresh_vegetable: "funghi"]
  end

  test "what is not a plain vegetable, or is not clear, is not guessed" do
    for {name, _, _, _} = product <- @left_out do
      assert MenuForms.classify(food(product)) in [[], [cook_veg: "ortaggi"]], name
    end
  end

  test "soups, spreads and fermented cabbage go to their own roles" do
    classify = &MenuForms.classify(food(&1))

    assert classify.({"Passato estivo con verdure", "acqua, verdure", 1.0, 0.9}) ==
             [ready_soup: "passato di verdure"]

    assert [{:kimchi, _}] = classify.({"Kimchi di cavolo", "cavolo, sale", 1.4, 0.5})

    assert classify.({"Babaganoush con crema di melanzane", "melanzane, olio", 1.3, 15.0}) ==
             [savory_spread: "crema di verdure"]
  end

  test "green beans and champignons at home go on a plate" do
    foods = Kitchen.catalog("catalog")
    # A jar of green beans, a jar and a tray of champignons.
    ids = ~w(off-8019730000008 off-8005695001242 off-8030452190006)

    plate = %{"tofu-affumicato" => 180, "riso" => 80}
    stock = Map.merge(plate, Map.new(ids, &{&1, 500}))
    body = Dispensa.Kitchens.planned(Kitchen.initial()) |> Map.put("stock", stock)
    kitchen = %{body: body, foods: foods, month: 7, home: true}

    offered = for o <- Pieces.additions(kitchen, plate, "V"), do: o.id
    assert Enum.all?(ids, &(&1 in offered)), inspect(offered)

    # What is drained is not the weight written on the jar.
    jar = foods["off-8005695001242"]
    assert jar["pack"] == nil and jar["weight_basis"] == "drained"
  end

  test "frozen food is not ice cream, and neither is what only sounds like it" do
    role = fn name, text, fat ->
      case MenuForms.classify(food({name, text, 0.1, fat})) do
        [{role, label}] -> {role, Bands.family(role, label)}
        [] -> nil
      end
    end

    assert role.("Marca Bio Piselli fini surgelati 450 g", "piselli", 0.8) ==
             {:frozen_vegetable, "piselli"}

    assert role.("Marca Spinaci in foglie surgelati", "spinaci", 0.5) ==
             {:frozen_spinach, "spinaci"}

    assert role.("Funghi champignon congelati", "funghi", 0.3) == {:frozen_mushrooms, "funghi"}

    assert role.("Contorno leggero surgelato", "carote, fagiolini, broccoli", 0.3) ==
             {:frozen_vegetable, "verdure miste"}

    assert {:stew_fruit, _} = role.("Marca Mirtilli surgelati 300 g", "mirtilli", 0.8)
    assert {:soup_mix, _} = role.("Marca Minestrone surgelato", "patate, carote, piselli", 0.3)

    assert role.("Verdure pastellate surgelate", "verdure, farina, olio", 1.0) ==
             {:breaded_vegetable, "verdure pastellate"}

    # Beans and processed soy are not vegetable sides.
    for {name, text} <- [
          {"Fagioli borlotti surgelati", "fagioli borlotti"},
          {"Bistecche di soia", "farina di soia"}
        ],
        do: assert(role.(name, text, 1.0) == nil, name)

    for name <- [
          "Gelato alla soia",
          "Coni gelato soia",
          "Ministecco al cocco",
          "Ghiaccioli misti"
        ],
        do: assert({:ice_cream, _} = role.(name, "acqua, zucchero", 5.0))

    # An empty cone is a wafer, a filled one says so in its list.
    assert {:ice_cream, _} = role.("Cono variegato", "gelato 85%, cialda", 15.0)
    refute match?({:ice_cream, _}, role.("Coni in cialda", "farina, zucchero", 4.0))
  end

  test "fish is recognised, and is not in the catalogue" do
    for text <- ["Totano atlantico 89%, acqua, sale", "Filetto di branzino, patate", "Orata 60%"],
        do: assert(Dispensa.Barcode.blocked?(text), text)

    # A golden crust is not a fish.
    for text <- ["Farina, olio, crosta dorata", "tofu con doratura"],
        do: refute(Dispensa.Barcode.blocked?(text), text)

    # Eight of them had come in with a shop's list. The archive's own rule reads them all.
    animal? = &Dispensa.Discovery.ArchiveRecovery.animal?/1

    for {id, %{"archive" => true} = food} <- Kitchen.catalog("catalog"),
        do: refute(animal?.(food["ingredients"]), id)
  end

  test "little is left without a role of its own" do
    foods = Kitchen.catalog("catalog")

    generic =
      for {id, food} <- foods,
          info = Bands.info(food),
          info.role == :cook_veg,
          info.eligible,
          Planner.suggestible_food?(id, food),
          do: food["name"]

    # Ambiguous packs and prepared dishes may need a specific technique.
    # Preserve the original bound even after adding the supermarket catalogues.
    assert length(generic) <= 50, inspect(generic)

    refute Enum.any?(
             generic,
             &(&1 =~ ~r/fagiolin|champign|cimette di rapa|^cipolle (?:dorate|bianche)$/iu)
           )
  end
end
