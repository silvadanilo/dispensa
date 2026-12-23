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

  def review(food, raw) do
    identity = {raw["last_modified_t"], food["name"], food["brand"]}

    if @labels[food["barcode"]] == identity do
      read(food["barcode"], food)
    end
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
