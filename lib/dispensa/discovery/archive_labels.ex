defmodule Dispensa.Discovery.ArchiveLabels do
  @moduledoc """
  Label readings for the 22 December OFF extract. Apply only after matching
  the two source records and checking for conflicts. Another revision needs
  a fresh comparison. Photo numbers refer to the product page in `source`.
  """

  @sandwich """
  47% pane all’avena (farina di grano tenero tipo “0”, acqua, 7% farina di avena, 4% crusca di frumento, zucchero, lievito di birra, sale, olio di semi di girasole, emulsionante: esteri mono- e diacetiltartarici di mono- e digliceridi degli acidi grassi, conservante: propionato di calcio),
  26% salsa al basilico (olio di semi di girasole, bevanda vegetale a base di soia (acqua, semi di soia), pasta di basilico (1,7% basilico sul tramezzino, olio di semi di girasole, sale, acidificante: acido ascorbico), aceto di vino, sale, succo di limone, zucchero, addensante: gomma di xantano, aromi naturali (contengono senape), conservante: sorbato di potassio, correttore di acidità: acido lattico),
  11% tofu (preparazione alimentare a base di soia (50% soia, acqua, agente antiagglomerante: cloruro di magnesio)), 8% zucchine grigliate (zucchine, olio di semi di girasole, sale, zucchero, piante aromatiche, correttore di acidità: acido citrico, antiossidante: acido ascorbico), 8% pomodori parzialmente disidratati (pomodoro, sciroppo di glucosio, sale).
  """

  @curry """
  54% ceci, olio di colza, acqua, 8% semi di sesamo, aceto d’alcol, 2% fiocchi di cocco, zucchero, 1% salsa al mango (zucchero, 46% mango, aceto d’alcol, aglio, sale, spezie), sale, amido, amido modificato, 0,7% semi di sesamo nero, aglio, 0,5% curry (contiene senape), spezie, succo concentrato di limone, peperone rosso, peperoncino piccante, pomodoro in polvere, addensante: gomma di guar, correttore di acidità: acetati di sodio.
  """

  # Barcode, OFF revision and product identity. The explicitly identified
  # shops on the original card are never overwritten by a brand on the box.
  @labels %{
    "4056289451893" => {1_774_912_820, "Falafel", "Lidl, Vemondo"},
    "4335619023314" => {1_774_922_791, "Mini cake", "Lidl Vemondo"},
    "8015944006423" => {1_774_899_424, "Le zuppe", "Cottintavola, Riverfrut"},
    "8030582509570" => {1_779_354_629, "Minestrone senza patate", "Tigros"},
    "4056489466581" => {1_774_478_939, "Soya classic", "Vemondo, Lidl"},
    "4056489633969" => {1_774_920_826, "Barista Oat Drink", "Vemondo, Lidl"},
    "8003440136744" => {1_774_920_291, "Fruittella", ""},
    "8002330113087" => {1_775_754_024, "Verdure grigliate", "Esselunga"},
    "8002330175672" => {1_774_920_656, "bevanda vegetale soia", "Esselunga"},
    "8056450920131" =>
      {1_792_656_649, "Cioccolato fondente senza zucchero", "Icam, Otto Chocolates"},
    "20968588" => {1_786_972_830, "Tramezzini con tofu, zucchine e pomodori", "Vemondo, Lidl"},
    "13508654" => {1_774_914_274, "Hummus al curry", "Lidl"},
    "4056489545798" => {1_774_914_896, "Hummus light", "Chef Select"},
    "4056489228561" => {1_774_886_533, "Ceci", "Campolargo, Lidl"},
    "8001120666826" => {1_774_920_856, "Ceci", "Coop, Spesotti"},
    "8019730009483" =>
      {1_792_172_743, "Fagioli cannellini lessati", "Feger, Gustato, La Doria, MD"},
    "4335619145306" => {1_774_923_974, "Bastoncini di tofu con carote", ""},
    "8002330112080" => {1_791_914_413, "Patate rustiche", "Esselunga"},
    "8017104008537" =>
      {1_782_316_121, "Patate,zucchine e cipolla rossa di tropea",
       "Gias, Il Mediterraneo a tavola"}
  }

  @soya "water, 13,4% soybeans, sugar, modified starch, calcium salts of orthophosphoric acid, natural flavor, sea salt, acidity regulator: citric acid, vitamin b12, vitamin d, yogurt cultures,"
  @minestrone "Ortaggi 58,6% (zucca 10,8%, carota 9,7%, verza 7,2%, zucchina 5,8%, pomodoro 5,0%, SEDANO 5,0%, cipolla 5,0%, porro 3,6%, spinacio 3,6%, lattuga trocadero 2,9%, aglio 0,01%), acqua, legumi 7,2% (fagiolini verdi 5,0%, piselli 2,2%), funghi champignon (Agaricus bisporus) 3,6%, olio extravergine di oliva 0,7%, sale, prezzemolo 0,1%, basilico 0,08%, alloro. Può contenere: CEREALI CONTENENTI GLUTINE, LATTE, SEMI DI SESAMO, SENAPE e SOIA."

  # The compact card keeps spaces where OFF marked the allergens.
  @minestrone_card String.replace(
                     @minestrone,
                     "LATTE, SEMI DI SESAMO, SENAPE e SOIA.",
                     "LATTE , SEMI DI SESAMO , SENAPE e SOIA ."
                   )

  # Only the exact warnings seen on the two photographed panels. Check the
  # other language, name, labels and all other allergens independently.
  def resolves?(item, raw) do
    @labels[item["code"]] == {raw["last_modified_t"], item["name"], item["brand"]} and
      "en:vegan" in List.wrap(raw["labels_tags"]) and
      not Dispensa.Discovery.Screen.conflicting?(
        Map.drop(raw, ~w(ingredients_analysis_tags allergens_tags ingredients_text))
      ) and
      resolved_panel?(item, raw)
  end

  defp resolved_panel?(
         %{
           "code" => "4056489466581",
           "reason" =>
             "Origine dei fermenti «yogurt cultures» da verificare. Open Food Facts segnala anche il latte.",
           "allergens" => "latte, soia",
           "ingredients" => @soya,
           "unit" => "g",
           "pack" => size,
           "kcal" => kcal
         },
         %{
           "ingredients_text" => @soya,
           "allergens_tags" => ~w(en:milk en:soybeans),
           "ingredients_analysis_tags" => ~w(en:palm-oil-free en:vegan en:vegetarian)
         } = raw
       ),
       do:
         size == 500 and kcal == 53 and raw["ingredients_text_it"] in [nil, ""] and
           raw["traces_tags"] in [nil, []]

  defp resolved_panel?(
         %{
           "code" => "8030582509570",
           "ingredients" => @minestrone_card,
           "reason" =>
             "Open Food Facts indica sia vegan sia non vegano. Il latte compare tra le possibili tracce. Verifica la ricetta e la cottura.",
           "allergens" => "sedano, glutine, latte, senape, semi di sesamo",
           "traces" => "latte, senape, semi di sesamo, soia",
           "unit" => "g",
           "pack" => size,
           "kcal" => kcal
         },
         %{
           "ingredients_text" => @minestrone,
           "allergens_tags" => ~w(en:celery en:gluten en:milk en:mustard en:sesame-seeds),
           "ingredients_analysis_tags" =>
             ~w(en:palm-oil-free en:non-vegan en:vegetarian-status-unknown),
           "traces_tags" => ~w(en:milk en:mustard en:sesame-seeds en:soybeans)
         } = raw
       ),
       do:
         size == 350 and kcal == 16 and "en:100-vegetable" in raw["labels_tags"] and
           String.replace(raw["ingredients_text_it"] || "", ~r/<[^>]*>/, "")
           |> String.replace(~r/\s+/, " ") == @minestrone

  defp resolved_panel?(_, _), do: false

  # Older readings predate the revision field on the exported product.
  def reviewed?(%{"label_revision" => revision}) when is_integer(revision), do: true

  # A table read on a photo, or a wrong OFF detail left out by the recovery.
  def reviewed?(%{"nutrition_revision" => revision}) when is_integer(revision), do: true

  def reviewed?(%{"archive" => true, "barcode" => code, "nutrition_note" => _}),
    do: is_map_key(@labels, code)

  def reviewed?(_), do: false

  def review(food, raw) do
    identity = {raw["last_modified_t"], food["name"], food["brand"]}

    if @labels[food["barcode"]] == identity do
      read(food["barcode"], food)
    end
  end

  defp read(
         "4056289451893",
         %{
           "ingredients" => "",
           "vegan_label" => true,
           "pack" => nil,
           "unit_inferred" => true,
           "kcal" => kcal
         } = food
       )
       when kcal == 180 do
    food =
      food
      |> from_pack(
        nil,
        "V-Label Vegan, preparazione di ceci. In forno circa 10–12 minuti. Valori per 100 g, peso della confezione tagliato nella foto (1 e 2)."
      )
      |> Map.merge(%{
        "vegan_mark" => "V-Label Vegan",
        "evidence" => "label",
        "saturated" => 1.1,
        "label_instructions" =>
          "Cuoci i falafel prima del consumo. In forno circa 10–12 minuti, seguendo la confezione.",
        "label_revision" => 1_774_912_820
      })

    {food, :falafel, "falafel"}
  end

  defp read(
         "4335619023314",
         %{"ingredients" => "", "vegan_mark" => "V-Label Vegan", "pack" => size, "kcal" => kcal} =
           food
       )
       when size == 150 and kcal == 347 do
    food =
      food
      |> note(
        "Cacao, cocco e avena. Due porzioni da 75 g. Da consumarsi previa cottura, 10 minuti in padella. Lista tagliata nella foto 3. Dopo l’apertura consumare entro 24 ore."
      )
      |> Map.merge(%{
        "allergens" => "soia, grano, avena, mandorle",
        "serving_g" => 75,
        "gluten" => true,
        "traces" => "senape, lupini, nocciole",
        "label_revision" => 1_774_922_791,
        "label_instructions" =>
          "Da cuocere prima del consumo, 10 minuti in padella a fuoco lento."
      })

    {food, :mini_cake, "mini cake"}
  end

  defp read(
         "8015944006423",
         %{
           "pack" => size,
           "kcal" => kcal,
           "ingredients" =>
             "Ortaggi 60% (zucchine, carote, lenticchie 9%, piselli 7%, porri, pomodori semi dry, cipolla), acqua, passata di pomodoro, quinoa 4%, olio extra vergine di oliva, sale, origano, menta, paprika, pepe"
         } = food
       )
       when size == 350 and kcal == 47 do
    food =
      food
      |> note(
        "La Super, 100% vegetale. Foto 8 e produttore: 47 kcal per 100 g. Scaldare in pentola a fuoco basso o, tolta la pellicola, 2 minuti a 800 W, mescolare e scaldare ancora 1 minuto."
      )
      |> Map.put(
        "manufacturer_source",
        "https://www.riverfrut.com/en/products/cottintavola/vegetable-soups/la-super-soup/"
      )

    {food, :ready_soup, "zuppa di quinoa con lenticchie e piselli"}
  end

  defp read("8030582509570", %{"pack" => size, "ingredients" => @minestrone_card} = food)
       when size == 350 do
    food =
      food
      |> note(
        "100% vegetale. Sulla foto 6 il latte compare solo fra le possibili tracce. Far bollire per almeno 3 minuti, mescolando."
      )
      |> Map.merge(%{
        "allergens" => "sedano",
        "traces" => "glutine, latte, semi di sesamo, senape, soia",
        "label_instructions" =>
          "Togli la pellicola e fai bollire il minestrone per almeno 3 minuti, mescolando."
      })

    {food, :ready_soup, "minestrone senza patate"}
  end

  defp read("4056489466581", %{"ingredients" => @soya, "pack" => size} = food) when size == 500 do
    food =
      food
      |> note(
        "Soia fermentata. «Yogurt cultures» corrisponde a «Joghurtkulturen» (foto 6). La lista non riporta latte come ingrediente. Rimane l’avviso di OFF sul latte: controlla la confezione."
      )
      |> Map.delete("fiber")
      |> Map.put("label_revision", 1_774_478_939)
      |> Map.put(
        "ingredients",
        "Wasser, 13,4% Sojabohnen, Zucker, modifizierte Stärke, Stärke, Calciumsalze der Orthophosphorsäure, natürliches Aroma, Meersalz, Säureregulator: Citronensäure; Vitamin B12, Vitamin D, Joghurtkulturen."
      )

    {food, :yogurt, "yogurt di soia"}
  end

  defp read(
         "8003440136744",
         %{"ingredients" => "", "vegan_mark" => "V-Label Vegan", "pack" => nil, "kcal" => kcal} =
           food
       )
       when kcal == 338 do
    food =
      food
      |> note(
        "Fruit-tella Intrecci+ Allegri alla fragola. Foto 1, 2 e 3: 4 g per caramella, peso della busta da verificare."
      )
      |> Map.merge(%{
        "ingredients" =>
          "Sciroppo di glucosio, farina di frumento, zucchero, sciroppo di glucosio-fruttosio, succo di fragola (3%), acidificante (acido citrico), olio di cocco, aroma naturale, concentrati vegetali (patata dolce, carota nera), burro di cacao, agente di rivestimento (cera carnauba).",
        "evidence" => "ingredients",
        "allergens" => "frumento",
        "serving_g" => 4,
        "gluten" => true,
        "traces" => "senape",
        "label_revision" => 1_774_920_291
      })

    {food, :catalog, nil}
  end

  defp read("4056489633969", %{"unit" => "ml", "pack" => size, "kcal" => kcal} = food)
       when size == 1000 and kcal == 53 do
    {food
     |> Map.merge(%{"estimated" => false, "label_revision" => 1_774_920_826})
     |> note("La tabella in foto indica 100 ml. Ignorata la porzione in grammi di OFF."), :drink,
     "avena"}
  end

  defp read(
         "8002330113087",
         %{
           "pack" => size,
           "ingredients" =>
             "verdure grigliate (patate, melanzane, zucchine, peperoni in proporzione variabile)."
         } = food
       )
       when size == 450 do
    food =
      food
      |> note(
        "Per 100 g di prodotto surgelato, foto 7 e 3. Altre foto riportano valori diversi: controlla la busta. In padella 9 minuti."
      )
      |> Map.merge(%{
        "minutes" => 9,
        "kcal" => 62,
        "protein" => 2.2,
        "carbs" => 11.4,
        "fat" => 0.3,
        "fiber" => 2.6,
        "salt" => 0.02,
        "saturated" => 0.1,
        "sugars" => 3.1
      })

    {food, :frozen_vegetable, "verdure grigliate con patate"}
  end

  defp read(
         "8002330175672",
         %{
           "unit_inferred" => true,
           "ingredients" => "Acqua, semi di soia decorticati 9%***. ***Biologico."
         } = food
       ) do
    food =
      food
      |> Map.delete("unit_inferred")
      |> note("Brick da 1 litro. Valori per 100 ml sul retro (foto 2). Agitare prima dell’uso.")
      |> Map.merge(%{
        "unit" => "ml",
        "pack" => 1000,
        "estimated" => false,
        "kcal" => 41,
        "protein" => 3.9,
        "carbs" => 0.9,
        "fat" => 2.3,
        "fiber" => 0.6,
        "salt" => 0.03,
        "saturated" => 0.3,
        "sugars" => 0.8
      })

    {food, :drink, "soia"}
  end

  defp read(
         "8056450920131",
         %{
           "ingredients" =>
             "Pasta di cacao, Maltitolo (38,8%), Burro di cacao, Lecitina di soia , Estratto di vaniglia."
         } = food
       ) do
    food =
      food
      |> note(
        "I carboidrati comprendono 38,8 g di polioli per 100 g (foto 6). Un consumo eccessivo può avere effetti lassativi."
      )
      |> Map.merge(%{"polyols" => 38.8, "protein" => 7.61})

    {food, :chocolate, "cioccolato fondente"}
  end

  defp read(
         "20968588",
         %{"ingredients" => "", "vegan_label" => true, "vegan_mark" => "V-Label Vegan"} = food
       ) do
    food
    |> from_pack(
      150,
      "V-Label Vegan e 150 g sul fronte; ingredienti e valori sul retro di agosto 2026. Dopo l’apertura consumare in giornata."
    )
    |> Map.merge(%{
      "ingredients" => String.trim(@sandwich),
      "evidence" => "ingredients",
      "gluten" => true,
      "allergens" => "glutine (frumento, avena), soia, senape",
      "traces" =>
        "uova, crostacei, pesce, latte, sedano, semi di sesamo, lupini e frutta a guscio",
      "kcal" => 274,
      "salt" => 1.18,
      "carbs" => 26.8,
      "protein" => 6.4,
      "fat" => 15,
      "fiber" => 3,
      "saturated" => 1.7,
      "sugars" => 3.5
    })
    |> then(&{&1, :sandwich, "tramezzini al tofu"})
  end

  defp read("13508654", %{"ingredients" => "", "vegan_label" => true} = food) do
    food
    |> from_pack(200, "V-Label Vegan, ingredienti e valori per 100 g (foto 1 e 2).")
    |> Map.merge(%{
      "vegan_mark" => "V-Label Vegan",
      "ingredients" => String.trim(@curry),
      "evidence" => "ingredients",
      "allergens" => "sesamo, senape"
    })
    |> then(&{&1, :hummus, "hummus al curry"})
  end

  defp read("4056489545798", %{"ingredients" => "", "vegan_label" => true} = food) do
    food
    |> from_pack(200, "V-Label Vegan e valori per 100 g (foto 1 e 2). Ingredienti da verificare.")
    |> Map.merge(%{"vegan_mark" => "V-Label Vegan", "evidence" => "label"})
    |> then(&{&1, :hummus, "hummus light"})
  end

  defp read("4056489228561", %{"ingredients" => "Ceci, acqua, sale."} = food) do
    # Fibre is not on this label. Do not retain it from a different recipe.
    food
    |> Map.delete("fiber")
    |> Map.merge(%{
      "kcal" => 103,
      "protein" => 6.7,
      "carbs" => 14.5,
      "fat" => 0.6,
      "saturated" => 0.1,
      "sugars" => 0.6,
      "salt" => 0.82,
      "traces" => "sedano, anidride solforosa e senape"
    })
    |> drained(360, 230, "ceci", "5 e 6")
  end

  defp read(
         "8001120666826",
         %{"pack" => 400.0, "ingredients" => "Ceci secchi reidratati, acqua, sale."} = food
       ),
       do: drained(food, 400, 240, "ceci", "5, 6 e 7")

  defp read(
         "8019730009483",
         %{"pack" => 400.0, "ingredients" => "Acqua, fagioli cannellini secchi reidratati," <> _} =
           food
       ),
       do: drained(food, 400, 240, "fagioli cannellini", "2, 5 e 6")

  defp read("4335619145306", %{"ingredients" => "22% carote, 16% tofu" <> _} = food) do
    food
    |> from_pack(160, "Quantità, tracce, porzione da 80 g e 5 minuti in padella (foto 1, 2 e 3).")
    |> Map.merge(%{"brand" => "Vemondo", "minutes" => 5, "traces" => "latte, uova e senape"})
    |> then(&{&1, :patty, "bastoncini di tofu e carote"})
  end

  defp read(
         "8002330112080",
         %{"pack" => 450.0, "ingredients" => "Patate grigliate (92%)," <> _} = food
       ) do
    {note(food, "Surgelate, 10 minuti in padella (foto 1 e 2).") |> Map.put("minutes", 10),
     :oven_potatoes, "patate rustiche al rosmarino"}
  end

  defp read(
         "8017104008537",
         %{
           "pack" => 450.0,
           "ingredients" =>
             "Patate grigliate (patate, sale) 45%, zucchine grigliate 40%, cipolle 15%."
         } = food
       ) do
    {note(food, "Contorno surgelato, 5 minuti in padella (fronte).") |> Map.put("minutes", 5),
     :frozen_vegetable, "verdure miste grigliate"}
  end

  defp read(_, _), do: nil

  defp drained(food, net, weight, label, photos) do
    food = note(food, "Peso e valori per 100 g di prodotto sgocciolato (foto #{photos}).")
    {Map.merge(food, %{"pack" => weight, "drained_g" => weight, "net_g" => net}), :legume, label}
  end

  defp from_pack(food, weight, text) do
    food
    |> Map.delete("unit_inferred")
    |> Map.merge(%{"pack" => weight, "unit" => "g", "estimated" => false})
    |> note(text)
  end

  defp note(food, text),
    do:
      Map.put(
        food,
        "nutrition_note",
        "Etichetta su Open Food Facts, letta il 24/12/2026. " <> text
      )
end
