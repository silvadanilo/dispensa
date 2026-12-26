defmodule Dispensa.PantryTest do
  use ExUnit.Case, async: true

  alias Dispensa.{DynamicRecipes, Kitchen, Planner, Portions}
  alias Dispensa.DynamicRecipes.{Composer, Ingredients, Pantry, Templates}

  @week "2026-12-21"
  @today ~D[2026-12-22]
  @breakfast {{1, "breakfast"}, "instant", []}
  @lunch {{1, "lunch"}, "express", []}
  @pesto %{"pasta" => 85, "ld-pesto-basilico" => 28}
  @examples [
    {"lunch", "cook", %{"pasta" => 85, "limone" => 12, "tahina" => 20}, "pasta-limone"},
    {"dinner", "express", %{"tempeh" => 145, "broccoli" => 170, "limone" => 10},
     "tempeh-contorno"},
    {"dinner", "cook", %{"spinaci" => 190, "tofu-affumicato" => 160, "olio" => 8}, "padellata"},
    {"lunch", "instant", %{"es-109188" => 230, "insalata" => 55, "hummus" => 75},
     "cereali-verdure"},
    {"dinner", "express", %{"burger" => 110, "hummus" => 70, "edamame" => 130}, "secondo-hummus"},
    {"breakfast", "instant", %{"caffe" => 240, "biscotti" => 25, "nocciole" => 20},
     "coppa-croccante"},
    {"snack", "cook", %{"mela" => 150, "soia" => 220}, "frullato"},
    {"lunch", "express", @pesto, "pasta-pesto"},
    {"lunch", "cook", %{"pasta" => 90, "passata" => 160, "ceci" => 120}, "pasta-legumi"},
    {"dinner", "instant", %{"pane" => 125, "hummus" => 100, "carote" => 80}, "panino-hummus"},
    {"lunch", "instant", %{"riso-pronto" => 200, "ceci" => 180, "pomodorini" => 100, "olio" => 5},
     "insalata-cereali"},
    {"dinner", "cook",
     %{"riso" => 85, "ld-tofu-naturale" => 125, "carote" => 125, "tamari" => 12}, "riso-tofu"},
    {"breakfast", "cook", %{"avena" => 55, "soia" => 200, "mela" => 100}, "porridge"},
    {"breakfast", "instant", %{"tg-alpro-soia-fermentata-bianca" => 150, "cruesli" => 55},
     "yogurt"},
    {"snack", "instant", %{"banana" => 100, "burro" => 20}, "frutta-crema"},
    {"snack", "cook", %{"banana" => 80, "avena" => 40}, "biscotti"}
  ]

  setup_all do
    %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes")}
  end

  defp kitchen(stock), do: Map.put(Kitchen.initial(), "stock", stock)
  defp plan(b, c, filters), do: Kitchen.stock_meal(b, @week, c.foods, c.recipes, filters, @today)

  test "a total time cap includes waiting, heating and the full curated preparation", c do
    lunch = %{key: {1, "lunch"}, mode: "express", skip: [], food: nil, max_total: 20}
    assert {:ok, offer, _} = plan(kitchen(@pesto), c, lunch)
    assert offer.recipe["total"] == 20
    assert {:error, :unavailable} = plan(kitchen(@pesto), c, %{lunch | max_total: 19})
    assert {:error, :invalid} = plan(kitchen(@pesto), c, %{lunch | max_total: 0})

    breakfast = %{lunch | key: {1, "breakfast"}, mode: "instant", max_total: 60}
    oats = kitchen(%{"avena" => 60, "alpro-cacao" => 240})
    assert {:error, :unavailable} = plan(oats, c, breakfast)
    assert {:ok, rested, _} = plan(oats, c, %{breakfast | max_total: nil})
    assert rested.recipe["total"] == 480

    hot = kitchen(%{"riso-pronto" => 220, "ceci" => 160})
    assert {:error, :unavailable} = plan(hot, c, %{lunch | max_total: 5})
    assert {:ok, reheated, _} = plan(hot, c, %{lunch | max_total: 7})
    assert reheated.recipe["total"] == 7

    soup = kitchen(c.recipes["toscana"]["items"])
    assert {:ok, curated, _} = plan(soup, c, %{lunch | max_total: 9})
    assert curated.recipe["id"] == "toscana"
    assert {:error, :unavailable} = plan(soup, c, %{lunch | max_total: 8})
    unknown = update_in(c.recipes, ["toscana"], &Map.delete(&1, "total"))
    assert {:error, :unavailable} = plan(soup, %{c | recipes: unknown}, %{lunch | max_total: 9})
    request = Map.put(lunch, :seen, MapSet.new([Enum.sort(Map.keys(soup["stock"]))]))
    assert {:error, :unavailable} = plan(soup, c, request)
  end

  test "incomplete pantries yield a real serving, with no shopping or debit until logged", c do
    for {slot, mode, stock, family} <- @examples do
      input = kitchen(stock)
      key = {1, slot}
      request = {key, mode, []}
      {:ok, offer, draft} = plan(input, c, request)
      assert {:ok, ^offer, ^draft} = plan(input, c, request)
      assert offer.recipe["template"] == family
      assert Planner.suggestible?(offer.recipe, c.foods)
      assert Planner.fits_mode?(%{mode: offer.recipe["mode"]}, mode)
      assert offer.items |> Map.keys() |> Enum.sort() == Enum.sort(Map.keys(stock))
      assert Planner.stocked?(offer.items, stock)
      assert Map.keys(draft["recipes"]) == [offer.recipe["id"]]
      assert draft["stock"] == stock
      meals = Kitchen.meals(draft, @week)
      assert map_size(meals) == 1
      assert Kitchen.shopping(meals, draft["recipes"], c.foods, stock) == []
      assert Kitchen.sum(meals, draft["recipes"]) == offer.items
      assert Planner.totals(c.foods, offer.items).kcal > 0
      done = Kitchen.toggle_done(draft, @week, Kitchen.key(key), draft["recipes"])
      assert Kitchen.meals(done, @week)[Kitchen.key(key)]["used"] == offer.items
      assert Enum.all?(done["stock"], fn {_, q} -> q >= 0 end)
      assert Kitchen.toggle_done(done, @week, Kitchen.key(key), done["recipes"]) == draft
    end
  end

  test "same recipe identity for scaled servings with or without a target, absent extras never implied",
       c do
    input = kitchen(@pesto)
    {:ok, small, _} = plan(input, c, @lunch)
    assert small.items == %{"pasta" => 70, "ld-pesto-basilico" => 28}
    refute Enum.join(small.recipe["steps"]) =~ ~r/pomodor|olio|sale/i
    more = kitchen(%{"pasta" => 140, "ld-pesto-basilico" => 55})
    {:ok, large, _} = plan(put_in(more, ["targets", "set"], true), c, @lunch)
    assert large.recipe == small.recipe
    assert large.items["pasta"] > small.items["pasta"]

    assert {:error, :unavailable} =
             plan(put_in(more, ["recipe_ratings", large.recipe["id"]], 1), c, @lunch)

    assert {:error, :unavailable} = plan(put_in(input, ["stock", "pasta"], 69.99), c, @lunch)

    assert {:error, :unavailable} =
             plan(put_in(input, ["stock", "ld-pesto-basilico"], 27.99), c, @lunch)

    assert {:error, :unavailable} = plan(input, c, {{1, "lunch"}, "instant", []})
  end

  test "changing supplies rebuilds the steps and can replace a missing dressing or liquid", c do
    options = {{1, "lunch"}, "cook", []}
    base = kitchen(%{"pasta" => 100, "ceci" => 135})
    {:ok, plain, _} = plan(base, c, options)
    steps = Enum.join(plain.recipe["steps"], " ")
    assert steps =~ "Schiacciane metà"
    refute steps =~ ~r/pomodor|olio|soffritto|sale/i

    {:ok, tomato, _} = plan(put_in(base, ["stock", "passata"], 150), c, options)
    assert Enum.join(tomato.recipe["steps"]) =~ "pomodoro"
    refute tomato.recipe["id"] == plain.recipe["id"]

    for stock <- [%{"avena" => 46, "banana" => 84}, %{"avena" => 60, "burro" => 20}] do
      {:ok, porridge, _} = plan(kitchen(stock), c, {{1, "breakfast"}, "cook", []})
      assert porridge.recipe["template"] == "porridge"
      assert Enum.join(porridge.recipe["steps"]) =~ "acqua"
      refute Enum.join(porridge.recipe["steps"]) =~ "bevanda"
    end
  end

  test "stock permits other stores, respects recipe and food votes, time, expiry and protective locks",
       c do
    input = Map.put(kitchen(@pesto), "stores", %{"preferred" => ["Crai"], "strict" => true})
    assert {:ok, original, draft} = plan(input, c, @lunch)
    assert {:error, :unavailable} = plan(put_in(input, ["ratings", "pasta"], 1), c, @lunch)
    assert {:error, :past} = plan(input, c, {{0, "lunch"}, "any", []})
    assert {:error, :invalid} = plan(input, c, {{7, "lunch"}, "any", []})
    assert {:error, :invalid} = plan(input, c, {{1, "lunch"}, "bogus", []})
    assert {:error, :invalid} = plan(input, c, {{1, "other"}, "any", []})
    assert {:error, :empty} = plan(kitchen(%{"ceci" => 0}), c, @lunch)
    assert {:error, :unavailable} = plan(input, c, put_elem(@lunch, 2, [original.recipe["id"]]))

    assert {:error, _} =
             Kitchen.generate(
               draft,
               @week,
               c.foods,
               c.recipes,
               {:swap, {1, "lunch"}, "express", true},
               @today
             )

    for lock <- ~w(pin done) do
      locked = put_in(draft, ["weeks", @week, "meals", "1-lunch", lock], true)
      assert {:error, :locked} = plan(locked, c, @lunch)
    end

    supply = put_in(input, ["stock", "pomodorini"], 120)
    change = %{"after" => 120, "expiry" => "2026-12-22", "unit" => "g"}
    stocked = Map.put(supply, "imports", %{"sample" => %{"changes" => %{"pomodorini" => change}}})
    {:ok, today, _} = plan(stocked, c, @lunch)
    assert today.items["pomodorini"]
    {:ok, tomorrow, _} = plan(stocked, c, {{2, "lunch"}, "express", []})
    assert tomorrow.recipe == original.recipe
    {:ok, veto, _} = plan(put_in(stocked, ["ratings", "pomodorini"], 1), c, @lunch)
    assert veto.items == original.items

    expired =
      put_in(input, ["imports"], %{
        "sample" => %{
          "changes" => %{"pasta" => %{"after" => 85, "expiry" => "2026-12-21", "unit" => "g"}}
        }
      })

    assert {:error, :unavailable} = plan(expired, c, @lunch)
  end

  test "a new verified product can stand in for the base, personal and ambiguous products stay out",
       c do
    id = "sample-grain"
    food = Map.merge(c.foods["es-109188"], %{"id" => id, "source" => "https://example.org/grain"})
    input = kitchen(%{id => 215, "kidney" => 155, "limone" => 10})
    lunch = {{1, "lunch"}, "instant", []}
    updated = %{c | foods: Map.put(c.foods, id, food)}
    {:ok, meal, _} = plan(input, updated, lunch)
    assert meal.recipe["name"] =~ "bulgur e quinoa"
    assert meal.items[id] == 215
    assert meal.items["kidney"] == 155
    assert {:error, :unavailable} = plan(put_in(input, ["foods", id], food), updated, lunch)

    for patch <- [
          %{"manual_only" => true},
          %{"vegan" => false},
          %{"requires_cooking" => true},
          %{"unit" => "ml"},
          %{"nutrition_checked" => false},
          %{"name" => "Bulgur e quinoa"},
          %{"ingredients" => "Grano, quinoa, latte vaccino"},
          %{"ingredients" => "Quinoa da cuocere, bulgur"},
          %{"name" => "Bulgur e quinoa precotti secchi"},
          %{"kcal" => 365},
          %{"verdict" => "review"}
        ] do
      edited = put_in(updated, [:foods, id], Map.merge(food, patch))
      assert {:error, :unavailable} = plan(input, edited, lunch), inspect(patch)
    end
  end

  test "cold forms and flavour compatibility hold with optional ingredients", c do
    refute Map.has_key?(
             Ingredients.group(
               Map.take(c.foods, ~w(ld-fagioli-neri kr-fagioli-neri-bio-2-kg es-755606)),
               %{}
             ),
             :legume
           )

    inputs = kitchen(%{"tg-alpro-soia-fermentata-al-mango" => 250, "cruesli" => 75})
    assert {:error, :unavailable} = plan(inputs, c, @breakfast)

    assert {:error, :unavailable} =
             plan(kitchen(%{"fusilli" => 90, "ceci" => 150}), c, {{1, "lunch"}, "cook", []})

    for id <- ~w(es-114348 pasta) do
      assert {:ok, _, _} = plan(kitchen(%{id => 100, "ld-pesto-basilico" => 40}), c, @lunch)
    end

    for id <-
          ~w(kr-fagioli-neri-bio-in-scatola-240-g kr-fagioli-rossi-kidney-pronti-all-uso-in-barattolo-bio-240-g tg-bonduelle-fagioli-rossi-tre-lattine) do
      stock = %{id => 200, "riso-pronto" => 240, "limone" => 12}
      assert {:ok, offer, _} = plan(kitchen(stock), c, {{1, "lunch"}, "instant", []}), id
      assert offer.items[id] > 0
    end
  end

  test "each technique can render every supported subset of one product per role", c do
    groups = Ingredients.group(c.foods, %{}, true)

    for t <- Templates.all() ++ Pantry.extras() do
      base =
        for {role, q} <- t.roles, into: %{} do
          {food, _} =
            groups[role]
            |> Enum.filter(fn {_, label} -> Templates.accepts?(t.id, role, label) end)
            |> Enum.min_by(fn {f, _} ->
              {f["id"] not in ~w(ceci pasta pane pomodorini limone olio soffritto tg-alpro-soia-fermentata-bianca),
               f["id"]}
            end)

          {food["id"], Portions.base(role, food, q)}
        end

      assert length(t.roles) == map_size(base)

      cases =
        for subset <- subsets(Map.to_list(base)),
            stock = Map.new(subset),
            meal <- Map.values(DynamicRecipes.candidates(c.foods, kitchen(stock), true)),
            meal["template"] == t.id do
          assert map_size(meal["items"]) >= 2
          assert length(meal["steps"]) >= 2
          assert Enum.all?(meal["steps"], &(is_binary(&1) and String.length(&1) > 10))
          assert meal["minutes"] <= meal["total"]
          text = Enum.join([meal["name"] | meal["steps"]], " ")
          refute text =~ ~r/\bnil\b|  | ,|\. \./

          if !stock["olio"] and not Keyword.has_key?(t.roles, :cold_oil) do
            extra =
              cond do
                Keyword.has_key?(t.roles, :oil_preserve) ->
                  assert text =~ "l’olio della porzione"
                  String.replace(text, ["l’olio della porzione", "distribuire l’olio"], "")

                Keyword.has_key?(t.roles, :hot_relish) ->
                  assert text =~ "il suo olio"
                  String.replace(text, "il suo olio", "")

                true ->
                  text
              end

            refute extra =~ ~r/\bolio\b/iu
          end

          if !stock["limone"], do: refute(text =~ ~r/\blimone\b/iu)
          if !stock["soffritto"], do: refute(text =~ ~r/\bsoffritto\b/iu)
          if !stock["pomodorini"], do: refute(text =~ ~r/\bpomodorini\b/iu)
          assert Planner.stocked?(meal["items"], stock)

          smallest =
            Map.new(stock, fn {id, q} ->
              {id, if(id in (meal["whole"] || []), do: q, else: Portions.minimum(id, q))}
            end)

          for ratio <- [nil, {0.6, 0.03}, {1.6, 0.08}] do
            portions = Portions.options(meal, c.foods, ratio, smallest)
            assert portions != []
            assert Enum.all?(portions, &Planner.stocked?(&1, smallest))
          end

          meal
        end

      assert cases != [], t.id
    end
  end

  defp subsets([]), do: [[]]
  defp subsets([head | tail]), do: for(rest <- subsets(tail), x <- [[], [head]], do: x ++ rest)

  test "only reviewed curated directions are available, with the original ID, rating and archive intact",
       c do
    for {id, r} <- c.recipes do
      assert is_map(r["pantry"])
      assert Map.keys(r["pantry"]) -- ~w(name steps) == []
      revised = Kitchen.recipe(%{"id" => id, "pantry" => r["pantry"]}, c.recipes)
      text = Enum.join([revised["name"] | revised["steps"]], " ")
      refute text =~ ~r/\b(aglio|cannella|origano|pepe|paprica|paprika|rosmarino)\b/iu
      assert revised["items"] == r["items"]
      assert revised["id"] == id
      assert Kitchen.recipe(%{"id" => id}, c.recipes) == r
    end

    r = c.recipes["toscana"]
    b = kitchen(r["items"])
    {:ok, offer, draft} = plan(b, c, @lunch)
    assert offer.recipe["id"] == r["id"]
    assert Enum.join(r["steps"]) =~ "rosmarino"
    refute Enum.join(offer.recipe["steps"]) =~ "rosmarino"
    m = Kitchen.meals(draft, @week)["1-lunch"]
    assert Kitchen.recipe(m, c.recipes) == offer.recipe
    assert {:error, :unavailable} = plan(put_in(b, ["recipe_ratings", r["id"]], 1), c, @lunch)
    unreviewed = %{c | recipes: %{r["id"] => Map.delete(r, "pantry")}}
    assert {:ok, alternate, _} = plan(b, unreviewed, @lunch)
    assert alternate.recipe["template"] == "zuppa"
    refute Enum.join(alternate.recipe["steps"]) =~ "rosmarino"
    assert {:error, :unavailable} = plan(b, c, put_elem(@lunch, 2, [r["id"]]))
  end

  test "optional garnishes can shrink independently and a poorly rated garnish is omitted", c do
    stock = %{"pasta" => 100, "ld-pesto-basilico" => 40, "pomodorini" => 88}
    input = kitchen(stock)
    assert {:ok, meal, _} = plan(input, c, @lunch)
    assert meal.items == stock
    assert {:ok, plain, _} = plan(put_in(input, ["ratings", "pomodorini"], 2), c, @lunch)
    assert plain.items == Map.delete(stock, "pomodorini")
    assert {:ok, small, _} = plan(put_in(input, ["stock", "ld-pesto-basilico"], 30), c, @lunch)
    assert small.items == %{"pasta" => 75, "ld-pesto-basilico" => 30, "pomodorini" => 88}
    assert {:ok, _, draft} = plan(input, c, @lunch)
    assert {:ok, other, _} = plan(draft, c, {{1, "dinner"}, "express", []})
    assert Enum.sort(other.shared) == Enum.sort(Map.keys(other.items))
    assert {:ok, same, _} = plan(draft, c, @lunch)
    assert same.shared == []
    assert same.replaces == meal.recipe["name"]
    assert other.items == meal.items
  end

  test "reviewed portions respect fixed units and proportional amounts even before setting targets",
       c do
    for {id, r} <- c.recipes do
      base = r["items"]
      stock = Map.new(base, fn {item, q} -> {item, ceil(0.85 * q)} end)

      for ratio <- [nil, {0.6, 0.03}, {1.6, 0.08}] do
        options = Portions.options(r, c.foods, ratio, stock)
        if r["pizza"], do: assert(options == [base])

        for amounts <- options, Planner.stocked?(amounts, stock) do
          for {item, value} <- amounts do
            assert value >= Portions.minimum(item, base[item]), id
            assert value <= base[item] * 1.3, id
          end
        end
      end
    end

    r = c.recipes["toscana"]
    stock = %{"pane" => 88, "lenticchie" => 125, "toscana" => 310}

    assert Portions.options(r, c.foods, nil, stock) == [
             %{"pane" => 88, "lenticchie" => 100, "toscana" => 248}
           ]

    for {id, fixed} <- [
          {"falafel-piadina", "piadina"},
          {"snack-brownie", "barretta"},
          {"burger-senape", "burger"}
        ] do
      r = c.recipes[id]
      stock = Map.update!(r["items"], fixed, &(&1 - 1))
      assert Portions.options(r, c.foods, nil, stock) == []
    end
  end

  test "alternative forms change dose, title and instructions only when available", c do
    for {family, base, substitute, dose, label, absent} <- [
          {"yogurt", %{"tg-alpro-soia-fermentata-bianca" => 200, "cruesli" => 65},
           "off-8001040201534", 90, "purea", ~r/taglia|banana/},
          {"porridge", %{"avena" => 65}, "kr-purea-di-pere-bio-350-g", 100, "purea",
           ~r/taglia|banana/},
          {"pane-frutta", %{"pane" => 90, "burro" => 25}, "es-231103", 25, "confettura",
           ~r/banana/},
          {"gallette", %{"tg-matt-gallette-di-riso-bio-senza-sale" => 40, "burro" => 22},
           "banana", 80, "banana", ~r/confettura/},
          {"insalata-cereali", %{"es-109188" => 240, "ceci" => 160}, "carote", 85, "carote",
           ~r/pomodor/},
          {"insalata-cereali", %{"es-109188" => 240, "ceci" => 160}, "tg-valfrutta-mais-italiano",
           100, "mais", ~r/pomodor/},
          {"insalata-farro", %{"es-109190" => 250, "ceci" => 150}, "pomodorini", 120,
           "pomodorini", ~r/fagiolini/},
          {"insalata-farro", %{"es-109190" => 250, "ceci" => 150}, "kr-mais-bio-in-scatola-140-g",
           100, "mais", ~r/fagiolini/},
          {"bowl", %{"es-109188" => 160, "ceci" => 140}, "tahina", 22, "tahina", ~r/hummus/},
          {"pasta-pomodoro", %{"pasta" => 100}, "pomodorini", 180, "pomodorini", ~r/passata/}
        ] do
      stock = Map.put(base, substitute, 300)
      [r] = alternatives(c, family, stock)
      assert r["items"][substitute] == dose
      text = Enum.join(r["steps"], " ")
      assert r["name"] =~ label
      assert text =~ label
      refute text =~ absent
    end

    assert alternatives(c, "pasta-hummus", %{"fusilli" => 95, "hummus" => 75}) == []
    assert [_] = alternatives(c, "pasta-hummus", %{"pasta" => 95, "hummus" => 75})
  end

  test "protein and dressing can vary at once without crowding out the other choices", c do
    stock = %{
      "riso" => 85,
      "tofu-affumicato" => 150,
      "tempeh" => 125,
      "burro" => 20,
      "tahina" => 20,
      "tamari" => 10
    }

    choices = alternatives(c, "riso-tofu", stock)
    assert length(Enum.uniq_by(choices, & &1["id"])) == 4

    for r <- choices do
      assert map_size(r["items"]) == 4
      text = Enum.join([r["name"] | r["steps"]], " ")

      for {id, name} <- [
            {"tempeh", "tempeh"},
            {"tofu-affumicato", "tofu"},
            {"tahina", "tahina"},
            {"burro", "arachidi"}
          ] do
        assert text =~ name == Map.has_key?(r["items"], id)
      end
    end

    all = Map.new(c.foods, fn {id, _} -> {id, 2000} end)
    dishes = DynamicRecipes.candidates(c.foods, kitchen(all), true)
    techniques = Templates.all() ++ Pantry.extras() ++ Composer.all()
    assert map_size(dishes) <= 12 * length(techniques)

    for {_, count} <- Enum.frequencies_by(Map.values(dishes), & &1["template"]),
        do: assert(count <= 12)
  end

  test "reheating advice keeps a previous bowl veto, archived meal and swap exclusion", c do
    stock = %{"quinoa" => 160, "ceci" => 140, "pomodorini" => 100, "hummus" => 50}
    [r] = alternatives(c, "bowl", stock)
    assert "auto-bowl-v2-" <> sha = r["id"]
    assert hd(r["steps"]) =~ "Scalda"
    assert r["total"] == 7
    previous = "auto-bowl-v1-" <> sha
    old = Map.merge(r, %{"id" => previous, "steps" => tl(r["steps"]), "total" => 5})
    b = put_in(kitchen(stock), ["recipes", previous], old)
    assert Kitchen.recipe(%{"id" => previous}, b["recipes"]) == old
    excluded = put_in(b, ["recipe_ratings", previous], 1)
    refute DynamicRecipes.candidates(c.foods, excluded, true)[r["id"]]
    opts = %{avoid: %{{1, "lunch"} => [previous]}}
    refute DynamicRecipes.candidates(c.foods, b, true, opts)[r["id"]]
  end

  test "fruit pulp preparation is versioned without losing older votes or directions", c do
    for {family, rest} <- [
          {"coppa-frutta", %{"sojasun" => 220, "mandorle" => 18}},
          {"saraceno", %{"grano" => 70, "nocciole" => 20}}
        ] do
      stock = Map.put(rest, "mela", 150)
      [meal] = alternatives(c, family, stock)
      assert meal["id"] =~ "auto-#{family}-v2-"
      directions = Enum.join(meal["steps"], " ")
      assert directions =~ "Grattugiane"
      refute directions =~ "Schiaccia"

      previous = String.replace_prefix(meal["id"], "auto-#{family}-v2-", "auto-#{family}-v1-")
      old = Map.merge(meal, %{"id" => previous, "steps" => ["Procedimento precedente"]})
      saved = put_in(kitchen(stock), ["recipes", previous], old)
      assert Kitchen.recipe(%{"id" => previous}, saved["recipes"]) == old
      veto = put_in(saved, ["recipe_ratings", previous], 1)
      refute DynamicRecipes.candidates(c.foods, veto, true)[meal["id"]]
      opts = %{avoid: %{{1, "breakfast"} => [previous]}}
      refute DynamicRecipes.candidates(c.foods, saved, true, opts)[meal["id"]]
      assert [_] = alternatives(c, family, Map.put(rest, "banana", 125))
    end
  end

  defp alternatives(c, family, stock) do
    for {_, r} <- DynamicRecipes.candidates(c.foods, kitchen(stock), true),
        r["template"] == family,
        do: r
  end

  test "an explicitly selected product is mandatory, including for whole packs with the same label",
       c do
    products =
      for n <- 1..18 do
        id = "sample-pasta-#{n}"
        {id, Map.merge(c.foods["pasta"], %{"id" => id, "source" => "https://example.org/#{n}"})}
      end

    stock =
      Map.merge(Map.new(products, fn {id, _} -> {id, 100} end), %{
        "ld-pesto-basilico" => 40,
        "pomodorini" => 90
      })

    c = %{c | foods: Map.merge(c.foods, Map.new(products))}
    input = kitchen(stock)

    for {id, _} <- products do
      filters = {{1, "lunch"}, "express", [], id}
      assert {:ok, meal, _} = plan(input, c, filters)
      assert meal.items[id] == 100
      assert {:error, :unavailable} = plan(put_in(input, ["ratings", id], 1), c, filters)
      assert {:error, :unavailable} = plan(put_in(input, ["stock", id], 55), c, filters)
    end

    core = {{1, "lunch"}, "express", [], "pomodorini"}
    assert {:ok, meal, _} = plan(put_in(input, ["ratings", "pomodorini"], 2), c, core)
    assert meal.items["pomodorini"]
    assert {:error, :unavailable} = plan(input, c, put_elem(core, 3, "my-personal"))
    assert {:error, :unavailable} = plan(input, c, put_elem(core, 3, "quinoa"))
    assert {:error, :invalid} = plan(input, c, put_elem(core, 3, %{}))
    from_recipe = kitchen(c.recipes["toscana"]["items"])
    assert {:error, :unavailable} = plan(from_recipe, c, core)
  end
end
