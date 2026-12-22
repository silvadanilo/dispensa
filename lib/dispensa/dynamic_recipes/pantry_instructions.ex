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

  def tomatoes(%{tomato: _}),
    do: "Lava i pomodorini, affettali e lasciali scolare prima di disporli sul pane."

  def tomatoes(_), do: nil

  def season(%{oil: _, lemon: _}),
    do: "Emulsiona l’olio con il succo di limone e mescola il condimento al resto."

  def season(%{oil: _}), do: "Condisci con l’olio e mescola."
  def season(%{lemon: _}), do: "Insaporisci con il succo di limone e mescola."
  def season(_), do: nil
end
