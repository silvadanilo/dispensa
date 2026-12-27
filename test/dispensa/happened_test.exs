defmodule Dispensa.HappenedTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Happened, Kitchen}

  @today ~D[2027-01-11]

  setup_all do
    ctx = %{
      foods: Kitchen.catalog("catalog"),
      body: Kitchen.initial(),
      today: @today,
      hour: 18,
      listed: []
    }

    %{ctx: ctx}
  end

  defp read(text, ctx), do: Happened.read(text, ctx).items

  # The products actually selected by the full catalogue for the generic purchases.
  defp purchase_context(ctx) do
    foods =
      Map.take(
        ctx.foods,
        ~w(off-8001420010749 off-3017046007907 fr-zucchine off-8002411501581 off-31193153)
      )

    assert map_size(foods) == 5
    %{ctx | foods: foods}
  end

  test "an aperitivo described as dinner takes the place of dinner, even with small foods", %{
    ctx: ctx
  } do
    for line <- [
          "A cena fuori, tipo aperitivo con qualche oliva e un tè",
          "A cena, per aperitivo 2 olive e hummus",
          "Ieri cena fuori, un aperitivo con due olive",
          "ho cenato fuori, aperitivo, 3 olive e hummus",
          "Cena: per aperitivo 2 olive e una mela",
          "Per cena un aperitivo con una mela"
        ] do
      assert %{slot: "dinner", items: [_ | _] = items} = Happened.read(line, %{ctx | hour: 10}),
             line

      assert Enum.all?(items, &(&1.type == :food)), line
    end

    for line <- ["stasera aperitivo con pizza", "aperitivo prima di cena, una pizza"] do
      assert %{slot: nil} = Happened.read(line, ctx), line
    end

    assert [%{type: :out, slot: "dinner"}] = read("stasera mangio fuori", ctx)
    assert [%{type: :eaten, slot: "dinner"}] = read("ho mangiato la cena", ctx)

    assert [%{type: :eaten, slot: "dinner"}, %{type: :food}] =
             read("ho mangiato la cena, poi un gelato", ctx)
  end

  test "the meal is placed after a manual explanation, without a second change for eating out", %{
    ctx: ctx
  } do
    {:ok, item} = Happened.by_hand("Prova", %{"kcal" => "130"})

    assert %{slot: "dinner", date: date, items: [%{type: :food, name: "Prova"}]} =
             Happened.read("ieri a cena fuori, zurkaburka", %{ctx | foods: %{}},
               known: %{"zurkaburka" => item}
             )

    assert date == Date.add(@today, -1)
  end

  test "a meal out cannot consume the same food at home, whether named inline or after a heading",
       %{ctx: ctx} do
    ctx = put_in(ctx.body["stock"], %{"hummus" => 100, "tempeh" => 150})

    for text <- [
          "A cena fuori, hummus",
          "A cena fuori: tempeh",
          "A cena ho mangiato fuori una pizza"
        ] do
      assert %{slot: "dinner", items: [%{type: :food, qty: nil}]} = Happened.read(text, ctx), text
    end

    assert [%{type: :food, food: "hummus", qty: 30}] = read("30 g di hummus", ctx)
    assert [%{type: :out, slot: "dinner"}] = read("domani a cena mangio fuori", ctx)
  end

  test "a purchase adds every pack at the size that is written", %{ctx: ctx} do
    ctx = purchase_context(ctx)

    for {text, name, qty} <- [
          {"comprato 2 confezioni di riso da 500 g", "Riso", 1000},
          {"comprato due pacchi di riso da mezzo chilo", "Riso", 1000},
          {"comprato 2 x 500 g di riso", "Riso", 1000},
          {"comprato riso 500g x2", "Riso", 1000},
          {"comprato 2 tofu 180 g", "Tofu", 360},
          {"comprato mezza confezione di riso da 500 g", "Riso", 250},
          # What is weighed together is not multiplied.
          {"comprato 3 zucchine 500 g", "Zucchine", 500},
          {"comprato 500 g di riso", "Riso", 500},
          {"comprato un chilo e mezzo di patate", "Patate", 1500},
          {"comprato 1/2 kg di riso", "Riso", 500},
          {"comprato due etti di hummus", "Hummus", 200}
        ] do
      assert [%{type: :bought, qty: ^qty} = item] = read(text, ctx), text
      assert item.name =~ name, text
    end
  end

  test "a listed barcode with no pack weight uses the size in the purchase", %{ctx: ctx} do
    id = "off-8024985010153"
    assert is_nil(ctx.foods[id]["pack"])

    assert [%{type: :bought, food: ^id, qty: 360}] =
             read("comprato 2 tofu 180 g", %{ctx | listed: [id]})
  end

  test "a count without a yield cannot change the pantry", %{ctx: ctx} do
    for {id, text, weighed, grams} <- [
          {"off-8019730009469", "comprato due lattine di ceci",
           "comprato 235 g di ceci sgocciolati", 235},
          {"off-2017360001682", "comprato due avocado", "comprato due avocado 155 g di polpa",
           155}
        ] do
      ctx = %{ctx | listed: [id]}
      assert [%{type: :bought, food: ^id, qty: nil} = item] = read(text, ctx)
      assert {:error, _} = Happened.apply(ctx.body, [item], %{date: @today, slot: nil})
      assert [%{type: :bought, food: ^id, qty: ^grams}] = read(weighed, ctx)
    end

    dry = %{"id" => "dry", "name" => "Ceci secchi", "brand" => "", "pack" => 500}
    ctx = %{ctx | listed: ["dry"], foods: Map.put(ctx.foods, "dry", dry)}

    assert [%{type: :bought, food: id, qty: 145}] =
             read("comprato 145 g di ceci sgocciolati", ctx)

    refute id == "dry"
  end

  test "a percentage is not a number of packs", %{ctx: ctx} do
    assert [%{type: :bought, food: id, qty: qty}] = read("comprato cioccolato 85%", ctx)
    assert qty == ctx.foods[id]["pack"]
  end

  test "plant milk is a drink of the catalogue", %{ctx: ctx} do
    assert [%{type: :bought, food: id, qty: 2000}] =
             read("comprato due litri di latte di soia", ctx)

    assert ctx.foods[id]["name"] =~ "evanda"

    assert [%{food: "off-8003180000138", qty: 500}] =
             read("comprato latte di soia OraSì", ctx)

    assert [%{food: "off-8003180000138"}] =
             read("comprato latte di soia", %{ctx | listed: ["off-8003180000138"]})
  end

  test "potatoes and crisps stay distinct even with crisps in stock and on the list", %{ctx: ctx} do
    chips = "off-4056489634447"
    ctx = %{ctx | listed: [chips], body: put_in(ctx.body, ["stock", chips], 150)}
    assert [%{food: ^chips, qty: 150}] = read("comprato patatine", ctx)
    assert [%{food: id, qty: 1500}] = read("comprato un chilo e mezzo di patate", ctx)
    assert Dispensa.Bands.info(ctx.foods[id]).role == :potatoes
    assert [%{food: other, type: :gone}] = read("finite le patate", ctx)
    assert other == id
  end

  test "more servings with their size count all together", %{ctx: ctx} do
    ctx = purchase_context(ctx)
    kcal = fn text -> read(text, ctx) |> hd() |> Happened.values() |> Map.fetch!("kcal") end
    assert_in_delta kcal.("due birre da 33 cl"), 2 * kcal.("una birra da 33 cl"), 1
    assert_in_delta kcal.("due birre 33 cl"), kcal.("una birra da 66 cl"), 1
    assert_in_delta kcal.("3 fette di pane da 40 g"), kcal.("120 g di pane"), 1
    assert_in_delta kcal.("2 fette di pane 80 g"), kcal.("80 g di pane"), 1
    assert [%{amount: "2 × 33 cl"}] = read("due birre da 33 cl", ctx)
    # Half a pizza is not half a centilitre more.
    assert [%{amount: "2 × 33 cl"}, %{name: "Pizza" <> _, factor: 0.5}] =
             read("due birre da 33 cl e mezza pizza", ctx)

    assert [_, %{name: "Pizza" <> _}] = read("un litro di birra e mezza pizza", ctx)
    assert [%{name: "Pizza" <> _, factor: 1.5}] = read("una pizza e mezza", ctx)
    assert [_, _] = read("comprato un chilo di patate e mezzo chilo di riso", ctx)
  end

  test "the time for a meal can be said in words", %{ctx: ctx} do
    for {text, slot, minutes} <- [
          {"stasera ho 20 minuti", "dinner", 20},
          {"stasera ho mezz'ora", "dinner", 30},
          {"a pranzo un quarto d’ora", "lunch", 15},
          {"stasera ho un'ora e mezza", "dinner", 90}
        ] do
      assert [%{type: :time, slot: ^slot, minutes: ^minutes}] = read(text, ctx), text
    end
  end

  test "peaches are not a body weight", %{ctx: ctx} do
    assert [%{type: :weight, kg: 78.1}] = read("peso 78,1", ctx)
    assert [%{type: :weight, kg: 78.1}] = read("mi sono pesato: 78,1", ctx)
    assert [%{type: type}] = read("comprato pesche 35 pezzi", ctx)
    assert type != :weight
  end

  @focaccelle %{
    "id" => "my-focaccelle",
    "manual_only" => true,
    "name" => "Focaccelle con olio di oliva",
    "brand" => "Marca di prova",
    "store" => "Altro",
    "unit" => "g",
    "pack" => 33,
    "ingredients" => "farina",
    "kcal" => 346,
    "protein" => 7.5,
    "carbs" => 40.6,
    "fat" => 16.2,
    "barcode" => "80417927"
  }

  defp with_mine(ctx) do
    mine = %{@focaccelle["id"] => @focaccelle}
    %{ctx | foods: Map.merge(ctx.foods, mine), body: Map.put(ctx.body, "foods", mine)}
  end

  test "a product saved by the person beats a common serving with a similar name", %{ctx: ctx} do
    assert [%{name: "Focaccia", source: "stima"}] = read("2 focaccelle", ctx)
    mine = with_mine(ctx)

    for {line, qty} <- [
          {"2 focaccelle", 66},
          {"focaccelle", 33},
          {"ho mangiato 40 g di focaccelle", 40}
        ] do
      assert [%{food: "my-focaccelle", qty: ^qty, source: "scheda"}] = read(line, mine), line
    end

    # The generic name still means the generic food.
    assert [%{name: "Focaccia", source: "stima"}] = read("focaccia", mine)
  end

  test "a barcode in the sentence names its product and is never a quantity", %{ctx: ctx} do
    assert [%{type: :unknown, code: "80417927"}] = read("80417927", ctx)
    mine = with_mine(ctx)
    assert [%{food: "my-focaccelle", qty: 33}] = read("80417927", mine)
    assert [%{food: "my-focaccelle", qty: 66}] = read("2 x 80417927", mine)
    assert [%{type: :bought, food: "my-focaccelle", qty: 66}] = read("comprato 2 80417927", mine)

    assert [%{type: :food, food: "off-8001300610816"}] = read("8 001300 610816", ctx)

    # A number of packs beside the groups is not a part of the code.
    ctx = put_in(ctx.foods["off-8001300610816"]["pack"], 160)

    for line <- ["comprato 2 8 001300 610816", "comprato 8 001300 610816 x 2"] do
      assert [%{type: :bought, food: "off-8001300610816", qty: 320}] = read(line, ctx)
    end

    # A wrong check digit is not a barcode.
    assert [] = read("80417928", ctx)
  end

  test "the product chosen for one entry keeps the others", %{ctx: ctx} do
    mine = with_mine(ctx)
    swaps = %{0 => {"my-focaccelle", 66}}
    read = Happened.read("pizza e una birra", mine, swaps: swaps)
    assert [%{n: 0, food: "my-focaccelle", qty: 66}, %{n: 1, name: "Birra"}] = read.items
    assert read.slot == nil
  end

  test "a chosen product keeps what was done with it", %{ctx: ctx} do
    mine = with_mine(%{ctx | foods: %{}})
    swaps = %{0 => {"my-focaccelle", 66}}
    item = &hd(Happened.read(&1, &2, swaps: swaps).items)

    # The product was missing, then it has been saved and has a name.
    for ctx <- [mine, put_in(mine.foods["my-focaccelle"]["name"], "Altro nome")] do
      assert %{type: :bought, food: "my-focaccelle", qty: 66} =
               item.("comprato 2 focaccelle", ctx)

      assert %{type: :list, food: "my-focaccelle"} = item.("compra 80417927", ctx)
      assert %{type: :food, food: nil, qty: nil} = item.("a cena fuori, 2 focaccelle", ctx)
    end
  end

  test "a barcode goes on the shopping list or on a meal out like a name", %{ctx: ctx} do
    for word <- ["compra", "manca"] do
      assert [%{type: :list, food: "off-8001300610816"}] = read("#{word} 8001300610816", ctx)
    end

    assert [%{type: :unknown, mode: :list}] = read("compra 80417927", ctx)

    assert [%{type: :food, food: nil, qty: nil, base: base}] =
             read("a cena fuori, 8001300610816", ctx)

    assert base["kcal"] > 0
  end

  test "what is bought is counted in packs" do
    assert Happened.packs("comprato 2 tofu", %{"pack" => 180}) == 360
    assert Happened.packs("comprato 100 g di tofu", %{"pack" => 180}) == 100
    # With no weight on the pack a serving is not a guess to put in the pantry.
    assert Happened.packs("comprato 2 zurkaburka", %{"pack" => nil}) == nil
    boxed = %{"pack" => nil, "barcode" => "8001300610816"}
    assert Happened.packs("comprato 2 zurkaburka 150 g", boxed) == 300
    # The pulp is weighed all together.
    pulp = Map.put(boxed, "weight_basis", "pulp")
    assert Happened.packs("comprato due zurkaburka 155 g di polpa", pulp) == 155
    assert Happened.packs("comprato 2 zurkaburka 180 g", %{"pack" => 200}) == 360
  end

  test "a product chosen for a meal out replaces its description", %{ctx: ctx} do
    swaps = %{1 => {"off-8001300610816", 100}}
    line = "ieri a cena fuori, zurkaburka"
    assert [%{type: :out}, %{type: :unknown}] = Happened.read(line, ctx).items

    ctx = %{ctx | foods: Map.take(ctx.foods, ["off-8001300610816"])}
    assert [%{type: :food, n: 1, food: nil}] = Happened.read(line, ctx, swaps: swaps).items

    # The first product, once saved, is known by its name. The second stays.
    saved = %{"name" => "Zurkaburka", "unit" => "g", "kcal" => 200, "protein" => 5}
    saved = Map.merge(saved, %{"id" => "my-z", "carbs" => 30, "fat" => 5, "pack" => nil})
    ctx = put_in(ctx.foods["my-z"], saved)
    two = "ieri a cena fuori, zurkaburka e gurraburka"

    assert [%{type: :food, n: 1, name: "Zurkaburka"}, %{type: :unknown, n: 2}] =
             Happened.read(two, ctx, swaps: %{1 => {"my-z", 50}}).items
  end

  test "every entry keeps its own amount", %{ctx: ctx} do
    assert [%{type: :unknown, clause: clause}, _] =
             read("2 zurkaburka e una birra", %{ctx | foods: %{}})

    assert Happened.serving(clause, %{"unit" => "g", "pack" => 33}) == 66
  end

  test "a weekday is the next one for a plan and the last one for what already happened", %{
    ctx: ctx
  } do
    # The eleventh of January 2027 is a Monday. The pizza is a common portion.
    ctx = %{ctx | foods: %{}}

    for {line, days} <- [
          {"sabato mangio fuori", 5},
          {"sabato sera pizza", 5},
          {"sabato ho mangiato fuori", -2},
          {"domenica ho saltato la cena", -1},
          {"mercoledì scorso a pranzo pizza", -5},
          {"lunedì a cena mangio fuori", 0},
          {"lunedì prossimo a cena mangio fuori", 7},
          {"sabato prossimo non ho tempo, mangio fuori", 5},
          {"sabato non ho tempo, mangio fuori", 5},
          {"l'altro ieri a cena pizza", -2},
          {"dopodomani a pranzo mangio fuori", 2}
        ] do
      assert %{date: date, items: [_ | _]} = Happened.read(line, ctx), line
      assert Date.diff(date, @today) == days, line
    end
  end

  test "what was not eaten is never logged as food", %{ctx: ctx} do
    for {line, slot} <- [
          {"non ho fatto colazione", "breakfast"},
          {"stasera non mangio", "dinner"},
          {"oggi non pranzo", "lunch"},
          {"non ceno", "dinner"}
        ],
        do: assert([%{type: :skip, slot: ^slot}] = read(line, ctx), line)

    assert [%{type: :unknown}] = read("non ho mangiato il pane", ctx)
    assert [%{type: :unknown}] = read("non mangio", ctx)
  end

  test "a part is not the whole, of a meal, of a pizza or of what is at home", %{ctx: ctx} do
    assert [%{type: :eaten, slot: "lunch", part: 0.5}] = read("mangiato metà del pranzo", ctx)
    assert [%{type: :eaten, part: 0.25}] = read("ho mangiato un quarto della cena", ctx)
    assert [%{type: :eaten, part: 1}] = read("mangiato il pranzo", ctx)
    assert [%{name: "Pizza margherita", factor: 0.25}] = read("un quarto di pizza", ctx)
    assert [%{type: :time, minutes: 15}] = read("stasera ho un quarto d'ora", ctx)
    assert [%{name: "Gelato", factor: two}] = read("un gelato due palline", ctx)
    assert [%{name: "Gelato", factor: three}] = read("gelato tre palline", ctx)
    assert {two, three} == {1, 1.5}

    ctx = put_in(ctx.body["stock"], %{"tempeh" => 300, "fr-zucchine" => 900, "funghi" => 400})

    for {line, id, left} <- [
          {"finito il tempeh", "tempeh", 0},
          {"buttato metà del tempeh", "tempeh", 150},
          {"finito un pacco di tempeh", "tempeh", 150},
          {"finito 2 tempeh", "tempeh", 0},
          {"buttati 100 g di funghi", "funghi", 300},
          {"scaduti i funghi", "funghi", 0},
          {"buttate 3 zucchine 500 g", "fr-zucchine", 400},
          {"buttati 900 g di funghi", "funghi", 0}
        ] do
      assert [%{type: :gone, food: ^id, left: ^left} = item] = read(line, ctx), line
      at = %{date: @today, slot: nil, today: @today, foods: ctx.foods, recipes: %{}}
      assert {:ok, %{"stock" => %{^id => ^left}}, _} = Happened.apply(ctx.body, [item], at)
    end
  end

  test "the same product thrown away or bought twice in a sentence is counted twice", %{ctx: ctx} do
    ctx = put_in(ctx.body["stock"], %{"funghi" => 1000, "tempeh" => 300})
    at = %{date: @today, slot: nil, today: @today, foods: ctx.foods, recipes: %{}}

    for {line, id, left} <- [
          {"buttati 100 g di funghi, buttati 200 g di funghi", "funghi", 700},
          {"comprato 2 tempeh, buttato un pacco di tempeh", "tempeh", 450}
        ] do
      items = read(line, ctx)
      assert length(items) == 2, line
      assert {:ok, %{"stock" => %{^id => ^left}}, _} = Happened.apply(ctx.body, items, at)
    end
  end

  test "a product pointed at by its code loses only the part that was written", %{ctx: ctx} do
    ctx = %{ctx | foods: Map.take(ctx.foods, ["tempeh"])}
    ctx = put_in(ctx.body["stock"], %{"tempeh" => 600})
    swaps = [swaps: %{0 => {"tempeh", nil}}]

    for {line, left} <- [
          {"buttato 100 g di sconosciutone", 500},
          {"buttato metà dello sconosciutone", 300},
          {"finito lo sconosciutone", 0}
        ] do
      assert %{items: [%{type: :gone, food: "tempeh", left: ^left} = item]} =
               Happened.read(line, ctx, swaps)

      at = %{date: @today, slot: nil, today: @today, foods: ctx.foods, recipes: %{}}
      assert {:ok, %{"stock" => %{"tempeh" => ^left}}, _} = Happened.apply(ctx.body, [item], at)
    end
  end

  test "the digits of a barcode are not a quantity thrown away", %{ctx: ctx} do
    food = Map.merge(ctx.foods["tempeh"], %{"id" => "coded", "barcode" => "8001300610816"})
    ctx = put_in(ctx.foods["coded"], food)
    ctx = put_in(ctx.body["stock"], %{"coded" => 1000})

    assert [%{type: :gone, food: "coded", left: 900}] =
             read("buttati 100 g di 8 001300 610816", ctx)
  end

  test "yesterday's meal can be told as skipped, and half a lunch counts for half", %{ctx: ctx} do
    sunday = Date.add(@today, -1)
    meal = %{"id" => "x", "items" => %{"tempeh" => 150, "riso" => 80}}

    body =
      Map.merge(ctx.body, %{
        "stock" => %{"tempeh" => 150},
        "weeks" => %{
          "2027-01-04" => %{
            "modes" => %{},
            "seed" => 1,
            "meals" => %{"6-lunch" => meal, "6-dinner" => Map.put(meal, "done", true)}
          }
        }
      })

    at = %{date: sunday, slot: nil, today: @today, foods: ctx.foods, recipes: %{}}

    [half] = read("ieri ho mangiato metà del pranzo", ctx)
    assert {:ok, next, _} = Happened.apply(body, [half], at)
    assert %{"done" => true, "items" => items} = Kitchen.meals(next, "2027-01-04")["6-lunch"]
    assert items == %{"tempeh" => 75, "riso" => 40}
    assert next["stock"]["tempeh"] == 75

    [skip] = read("ieri ho saltato il pranzo", ctx)
    assert {:ok, next, _} = Happened.apply(body, [skip], at)
    refute is_map_key(Kitchen.meals(next, "2027-01-04"), "6-lunch")
    assert Kitchen.meal_mode(next, "2027-01-04", {6, "lunch"}) == "skip"
    assert next["stock"] == body["stock"]

    # What was logged stays, and says why.
    [skip] = read("ieri ho saltato la cena", ctx)
    assert {:error, message} = Happened.apply(body, [skip], at)
    assert message =~ "già segnato"
  end

  test "a measured ingredient has its own dose without duplicating a complete dish", %{ctx: ctx} do
    for {line, amount} <- [
          {"pasta con 100 g di pomodoro", "100 g"},
          {"pasta con 150 g di ceci", "150 g"},
          {"riso con 200 g di lenticchie", "200 g"},
          {"pasta con 20 g di pesto", "20 g"}
        ] do
      assert [%{name: base}, %{amount: ^amount}] = read(line, ctx)
      assert base in ["Pasta cotta", "Riso bianco"]
    end

    assert [%{amount: "100 g"}, %{amount: "100 g"}] =
             read("frullato con 100 g di fragole e 100 g di banana", ctx)
  end

  test "toppings share a portion while sides and weighed vegetables stay separate", %{ctx: ctx} do
    assert [_, %{amount: "40 g"}, %{amount: "40 g"}] = read("pizza con broccoli e funghi", ctx)
    assert [_, %{amount: "150 g"}] = read("pizza con 150 g di funghi", ctx)
    assert [_, %{amount: "1 porzione"}] = read("pizza, un contorno di funghi", ctx)
  end

  test "components keep their quantities, including catalogue foods", %{ctx: ctx} do
    assert [%{name: "Tofu", qty: 100}, %{name: "Verdure condite", amount: "200 g"}] =
             read("a pranzo 100 g di tofu con 200 g di zucchine", ctx)

    assert [%{name: "Yogurt"}, %{name: "Avena", qty: 40}] =
             read("a merenda uno yogurt con 40 g di avena", ctx)

    assert [%{name: "Riso bianco"}, %{name: "Tofu"}, %{name: "Verdure condite"}] =
             read("a pranzo riso basmati con tofu e broccoli", ctx)

    assert [%{name: "Pizza margherita", factor: 1}, %{amount: "100 g"}, %{amount: "10 g"}] =
             read("pizza con 100 g di broccoli e 10 g di olio", ctx)

    assert [%{name: "Pasta al pesto", factor: 0.5}, %{name: "Verdure condite"}] =
             read("mezza pasta al pesto con zucchine", ctx)

    assert [%{name: "Pane"}, %{name: "Olio"}] = read("pane con olio di oliva", ctx)
    assert [%{name: "Pane"}, %{name: "Marmellata"}] = read("pane con marmellata", ctx)

    assert [%{name: "Risotto"}, %{name: "Verdure condite"}] = read("risotto ai funghi", ctx)

    assert [%{food: "my-focaccelle"}] = read("focaccelle con olio di oliva", with_mine(ctx))
  end

  test "known dishes include standard ingredients only once", %{ctx: ctx} do
    for {line, name} <- [
          {"pizza con pomodoro e mozzarella", "Pizza margherita"},
          {"pizza alle verdure", "Pizza vegana"},
          {"pizza con verdure e broccoli", "Pizza vegana"},
          {"pizza con olio extra vergine di oliva", "Pizza margherita"},
          {"pasta al pesto", "Pasta al pesto"},
          {"pasta e fagioli", "Pasta e legumi"},
          {"riso con lenticchie", "Riso e legumi"},
          {"curry con riso", "Curry con riso"},
          {"caffè con zucchero", "Caffè zuccherato"},
          {"pizza ai quattro formaggi", "Pizza ai quattro formaggi"},
          {"pizza 4 formaggi", "Pizza ai quattro formaggi"},
          {"spaghetti aglio olio e peperoncino", "Pasta aglio e olio"},
          {"frullato con banana e fragole", "Frullato di frutta"}
        ] do
      assert [%{name: ^name, factor: 1}] = read(line, ctx), line
    end

    assert [%{name: "Pizza margherita"}, %{name: "Mozzarella"}] =
             read("pizza con pomodoro e mozzarella a parte", ctx)

    assert [%{name: "Pizza margherita"}, %{name: "Mozzarella"}] =
             read("pizza con mozzarella extra", ctx)

    assert [%{name: "Pizza margherita"}, %{name: "Birra"}] =
             read("pizza con pomodoro e mozzarella e una birra", ctx)
  end

  test "exclusions preserve the food that was actually eaten", %{ctx: ctx} do
    assert [%{name: "Caffè"}] = read("a colazione un caffè senza zucchero", ctx)
    assert [%{name: "Bibita senza zucchero"}] = read("cola senza zucchero", ctx)

    for line <- [
          "a cena ho mangiato una pizza ma non le patatine",
          "a cena una pizza, non le patatine",
          "a cena una pizza tranne le patatine"
        ] do
      assert [%{name: "Pizza margherita"}] = read(line, ctx)
    end

    assert [%{name: "Pizza margherita"}, %{name: "Verdure condite"}] =
             read("pizza con broccoli senza olio", ctx)

    assert [%{name: "Pizza vegana"}, %{name: "Verdure condite"}] =
             read("pizza senza mozzarella con funghi", ctx)

    assert [%{type: :unknown, refused: true}] = read("non ho mangiato pizza e birra", ctx)
  end

  test "explicit snacks replace the planned snack even for a small food", %{ctx: ctx} do
    for line <- ["A merenda ho mangiato una mela", "Spuntino: un gelato"] do
      assert %{slot: "snack", items: [%{type: :food}]} = Happened.read(line, ctx)
    end

    assert %{slot: nil} = Happened.read("un gelato", ctx)
  end

  test "the whole pack overrides a single serving, including multipacks", %{ctx: ctx} do
    id = "off-8003180000138"

    food =
      Map.merge(ctx.foods[id], %{
        "pack" => 500,
        "serving_g" => 125,
        "name" => "Bevanda di soia 4 x 125",
        "kcal" => 40
      })

    ctx = %{ctx | foods: %{id => food}}

    for text <- [
          "una confezione intera di bevanda di soia",
          "l’intera confezione di bevanda di soia",
          "tutto il pacco di 8003180000138"
        ] do
      assert [%{food: ^id, qty: 500} = item] = read(text, ctx)
      assert Happened.values(item)["kcal"] == 200
      assert Happened.serving(text, food) == 500
    end

    assert [%{qty: 125}] = read("8003180000138", ctx)
    assert [%{qty: 75}] = read("una confezione intera di 8003180000138 da 75 ml", ctx)

    assert [%{qty: 125, estimated_pack: true}] =
             read("una confezione di 8003180000138", %{
               ctx
               | foods: %{id => Map.delete(food, "pack")}
             })
  end

  test "after dinner is the snack of that day, and never the dinner", %{ctx: ctx} do
    week = Kitchen.week_id(@today)
    meals = %{"0-snack" => %{"id" => "yogurt-cacao", "after_dinner" => true}}
    late = put_in(ctx.body, ["weeks", week], %{"meals" => meals, "modes" => %{}})

    for line <- [
          "dopo cena ho mangiato un gelato",
          "stasera dopo cena una pizza",
          "Dopo cena: gelato"
        ] do
      assert %{slot: "snack", items: [%{type: :food}]} = Happened.read(line, %{ctx | body: late}),
             line

      # A snack of the afternoon is another one, and nothing takes the place of the dinner.
      assert %{slot: nil} = Happened.read(line, ctx), line
    end

    assert %{slot: "dinner"} = Happened.read("a cena pizza e dopo cena un gelato", ctx)
    assert %{slot: "snack"} = Happened.read("a merenda un gelato", %{ctx | body: late})
  end
end
