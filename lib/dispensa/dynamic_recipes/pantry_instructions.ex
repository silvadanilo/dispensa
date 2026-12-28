defmodule Dispensa.DynamicRecipes.PantryInstructions do
  @moduledoc """
  Compose directions from just the selected roles. The only assumed
  ingredient is water. Dishes that cross meal types share one method.
  """
  alias __MODULE__.{BreakfastAndSnacks, Mains}
  alias Dispensa.DynamicRecipes.Composer

  def build(%{structure: _} = template, p), do: Composer.directions(template, p)

  def build(%{id: "tartine"}, p) when is_map_key(p, :cakes) or is_map_key(p, :savory_spread) do
    spread = p[:hummus] || p[:savory_spread]

    dish(["Tartine di #{p[:cakes] || p[:bread]}", spread, p[:tomato]], [
      p[:cakes] && "Distribuisci le gallette sul piatto senza sovrapporle.",
      p[:bread] && "Taglia il pane in fette sottili.",
      "Mescola la crema e stendila in modo uniforme sulla base.",
      p[:tomato] && "Lava e taglia i pomodorini. Lasciali scolare e disponili sulla crema.",
      "Servi subito per evitare che la base si ammorbidisca."
    ])
  end

  def build(%{id: id}, p) when id in ["panino-hummus", "tartine"] do
    base = if id == "tartine", do: "Tartine di #{p.bread}", else: "Panino di #{p.bread}"

    dish([base, p.hummus, p[:tomato], p[:carrot], p[:leaves]], [
      "Taglia il pane e distribuisci l’hummus in uno strato uniforme.",
      p[:leaves] && "Stendi le foglie di insalata già lavata sulla crema.",
      p[:carrot] &&
        "Lava e spunta le carote. Ricava dei nastri con un pelapatate e ripiegali sul pane.",
      tomatoes(p),
      if(id == "tartine",
        do: "Taglia in piccoli triangoli e servi subito.",
        else: "Chiudi il panino, premi leggermente e taglialo in due."
      )
    ])
  end

  def build(%{id: id, slots: [slot]}, p) when slot in ~w(breakfast snack),
    do: BreakfastAndSnacks.build(id, p)

  def build(%{id: id}, p), do: Mains.build(id, p)

  def dish(parts, steps), do: {String.capitalize(list(parts)), Enum.reject(steps, &is_nil/1)}

  def list(parts) do
    case Enum.reject(parts, &is_nil/1) do
      [one] ->
        one

      many ->
        {last, rest} = List.pop_at(many, -1)
        Enum.join(rest, ", ") <> " e " <> last
    end
  end

  @berries ["fragole", "mirtilli", "lamponi"]

  @doc "How to get one fruit ready to eat, fresh or from the freezer."
  def fruit(nil), do: nil
  def fruit("mela"), do: "Lava la mela, elimina il torsolo e tagliala a dadini."
  def fruit("banana"), do: "Sbuccia la banana e tagliala a rondelle."
  def fruit("lamponi freschi"), do: "Sciacqua i lamponi e asciugali delicatamente."
  def fruit("per" <> _), do: "Lava la pera, elimina il torsolo e tagliala a dadini."
  def fruit("kiwi"), do: "Sbuccia il kiwi e taglialo a rondelle."
  def fruit("uva"), do: "Lava l’uva e taglia a metà gli acini più grandi."
  def fruit("ananas"), do: "Sgocciola l’ananas e taglialo a pezzetti."

  def fruit("mango pronto"),
    do:
      "Pesa il mango già lavato e tagliato. Se la confezione include lime, spremilo sulla frutta."

  def fruit("frutta allo sciroppo"),
    do:
      "Pesa la frutta con il suo sciroppo nelle proporzioni della confezione, elimina eventuali noccioli e tagliala se serve."

  def fruit("macedonia fresca"),
    do: "Mescola la frutta già tagliata e servi la porzione indicata."

  def fruit("frutta sgocciolata"),
    do: "Sgocciola la frutta, pesa la parte edibile e tagliala se serve."

  def fruit("ananas fresco"),
    do: "Sbuccia l’ananas, elimina la parte centrale dura e taglia la polpa a pezzetti."

  def fruit("mango"), do: "Sbuccia il mango e taglia a dadini la polpa intorno al nocciolo."

  def fruit("melagrana"),
    do: "Taglia a metà la melagrana e sgranala, senza la pellicina bianca."

  def fruit("anguria"), do: "Elimina la scorza e i semi dell’anguria e tagliala a cubetti."
  def fruit("fichi"), do: "Lava i fichi, elimina il picciolo e tagliali a spicchi."
  def fruit("pompelmo"), do: "Sbuccia il pompelmo, elimina la parte bianca e taglialo a pezzi."

  def fruit(label) when label in @berries,
    do:
      "Pesa #{article(label)}. Se la frutta è surgelata, lasciala ammorbidire qualche minuto o scaldala brevemente in un pentolino."

  def fruit(label), do: "Prepara la frutta (#{label}): lavala o sbucciala e tagliala a pezzi."

  @doc "The same fruit softened in a pan, for a porridge or a warm toast."
  def warm_fruit("banana"),
    do:
      "Taglia la banana sbucciata a rondelle. Falle dorare su entrambi i lati in una padella antiaderente calda."

  def warm_fruit(label) when label in ["mela", "pera", "pere"] do
    one = if label == "mela", do: "la mela", else: "la pera"

    "Taglia #{one} senza torsolo a dadini. Falli ammorbidire in padella con poca acqua, poi alza la fiamma per dorarli."
  end

  def warm_fruit("frutta allo sciroppo"),
    do: "Pesa la frutta con lo sciroppo e scaldala brevemente in un pentolino."

  def warm_fruit("frutta sgocciolata"),
    do: "Sgocciola la frutta, pesala e scaldala in un pentolino per un paio di minuti."

  def warm_fruit(label),
    do:
      "Scalda #{article(label)} in un pentolino per un paio di minuti, finché esce un po’ di succo."

  @doc "Half of the fruit becomes the base of a bowl, the rest goes on top."
  def fruit_base("mela"),
    do:
      "Lava la mela e togli il torsolo. Grattugiane metà raccogliendo il succo nella ciotola, poi taglia il resto a dadini."

  def fruit_base("banana"),
    do: "Sbuccia la banana. Schiacciane metà sul fondo della ciotola e affetta il resto."

  def fruit_base("lamponi freschi"),
    do:
      "Sciacqua i lamponi e asciugali delicatamente. Schiacciane metà nella ciotola per ottenere una salsa."

  def fruit_base(label),
    do: fruit(label) <> " Schiaccia una parte della frutta sul fondo della ciotola."

  defp article("mirtilli"), do: "i mirtilli"
  defp article("lamponi" <> _ = label), do: "i " <> label
  defp article("fragole"), do: "le fragole"
  defp article("pesche"), do: "le pesche"
  defp article(label) when label in ["uva", "ananas"], do: "l’" <> label
  defp article("kiwi"), do: "il kiwi"
  defp article(_), do: "la frutta"

  def tomatoes(%{tomato: _}),
    do: "Lava i pomodorini, affettali e lasciali scolare prima di disporli sul pane."

  def tomatoes(_), do: nil

  def season(%{oil: _, lemon: _}),
    do: "Emulsiona l’olio con il succo di limone e mescola il condimento al resto."

  def season(%{oil: _}), do: "Condisci con l’olio e mescola."
  def season(%{lemon: _}), do: "Insaporisci con il succo di limone e mescola."
  def season(_), do: nil
end
