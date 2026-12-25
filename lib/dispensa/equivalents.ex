defmodule Dispensa.Equivalents do
  @moduledoc """
  Choose a pack within a culinary variant. Callers establish eligibility and
  priority (request, stock, votes and shops) before comparing alternatives.
  Public estimates are cached; purchase prices and habits never are.
  """

  # Keep the pairing vocabulary in Bands separate from interchangeable packs.
  def variant(role, label, food) do
    name = String.downcase(food["name"] || "")
    {role, food["unit"], food["weight_basis"], flavour(role, label, name)}
  end

  def hummus_label({:hummus, _, _, :avocado}, _), do: "hummus all’avocado"
  def hummus_label({:hummus, _, _, :beet}, _), do: "hummus alla barbabietola"
  def hummus_label({:hummus, _, _, :hot}, _), do: "hummus piccante"
  def hummus_label({:hummus, _, _, {_, name}}, "hummus"), do: String.replace(name, " con ", " e ")
  def hummus_label(_, label), do: label

  defp flavour(:hummus, label, name) do
    cond do
      name =~ ~r/guacamole|avocado/u ->
        :avocado

      name =~ ~r/barbabiet|rapa rossa/u ->
        :beet

      name =~ ~r/piccante|peperoncino/u ->
        :hot

      name =~ ~r/^hummus(?: cremoso)?(?: classico| di ceci)?(?: bio| gourmet| senza glutine)*$/u ->
        :classic

      true ->
        {label, name}
    end
  end

  defp flavour(role, label, name) when role in [:tofu, :ready_tofu, :herb_tofu, :tempeh] do
    cond do
      name =~ ~r/affumicat|smoked/u or label =~ "affumicat" -> :smoked
      name =~ "basilico" -> :basil
      name =~ "erbe" -> :herbs
      name =~ ~r/marinat|speziat|piastra|olive|pepe|ross[oia]|curry|pomodor|silken/u -> name
      true -> label
    end
  end

  defp flavour(role, label, name) when role in [:legume, :pulse] do
    if name =~ ~r/olio|condit|aromat|sugo|pomodor/u, do: {label, name}, else: label
  end

  defp flavour(:falafel, label, name) do
    cond do
      name =~ ~r/spinac|spinat/u -> :spinach
      name =~ ~r/lenticch|lentil/u -> :lentils
      name =~ ~r/barbabiet|beetroot/u -> :beet
      true -> label
    end
  end

  defp flavour(_, label, _), do: label

  # Sort only inside a priority tier. Keep each variant's original positions
  # relative to the others, including the backups needed for a veto or swap.
  def order(options, foods, opts, mode) do
    options
    |> Enum.group_by(&{&1.variant, &1.priority})
    |> Enum.flat_map(fn
      {_, [only]} ->
        [only]

      {_, group} ->
        ranked = Enum.sort_by(group, & &1.rank)
        choices = prefer(ranked, foods, opts, mode)
        Enum.zip_with(choices, ranked, fn option, slot -> %{option | rank: slot.rank} end)
    end)
    |> Enum.sort_by(& &1.rank)
  end

  defp prefer(group, foods, opts, mode) do
    familiar = opts[:familiar] || MapSet.new()
    prices = opts[:unit_prices] || opts[:prices] || %{}

    choices =
      for o <- group do
        f = Map.fetch!(foods, o.id)
        price = prices[o.id]
        unit = if price && price.quantity > 0, do: price.paid / price.quantity
        profile = profile(f)

        %{
          option: o,
          id: o.id,
          price: unit,
          kcal: f["kcal"],
          score: profile[mode],
          appeal: profile[:appeal],
          ease: profile[:ease]
        }
      end

    # A missing receipt is not evidence that a product costs more. A price
    # comparison needs at least two observations on the same measurement basis.
    priced? = Enum.count(choices, &is_number(&1.price)) >= 2
    sorted = Enum.sort_by(choices, &key(&1, priced?))
    usual = Enum.find(sorted, &(&1.id in familiar))

    if usual do
      {better, rest} = Enum.split_with(sorted, &improvement?(&1, usual))
      Enum.map(better ++ [usual | List.delete(rest, usual)], & &1.option)
    else
      Enum.map(sorted, & &1.option)
    end
  end

  defp key(x, true), do: {is_nil(x.price), x.price, -(x.score || 0), x.id}
  defp key(x, false), do: {-(x.score || 0), x.id}

  defp improvement?(x, old) do
    comparable =
      (is_nil(x.score) and is_nil(old.score)) or
        (is_number(x.score) and
           (is_nil(old.score) or
              (x.appeal >= old.appeal and x.ease >= old.ease)))

    x.id != old.id and comparable and
      ((is_number(x.price) and is_number(old.price) and old.price > 0 and
          x.price <= old.price * 0.85) or
         (is_number(x.kcal) and is_number(old.kcal) and old.kcal > 0 and
            x.kcal <= old.kcal * 0.85 and
            (is_nil(old.price) or (is_number(x.price) and x.price <= old.price))))
  end

  # Same ordered input as scripts/sol.py. A revised or private card must
  # never inherit a score merely by sharing an identifier with a public card.
  @fields ~w(name brand ingredients unit kcal protein carbs fat saturated sugars fiber salt
             estimated requires_cooking weight_basis unit_inferred)
  @prompt_v1 "44cbc62ffe59e062db8ef23cab14075ba9b0b10b01f26933561b4ff99658be0e"
  def estimate(food, mode), do: profile(food)[mode]

  defp profile(food) do
    case Map.get(index(), food["id"]) do
      {^food, scores} -> scores
      _ -> nil
    end
  end

  defp index do
    key = {__MODULE__, :scores}

    case :persistent_term.get(key, nil) do
      nil ->
        foods = Dispensa.Kitchen.catalog("catalog")

        scores =
          for file <- Path.wildcard(Application.app_dir(:dispensa, "priv/sol/*.json")),
              batch = Jason.decode!(File.read!(file)),
              batch["model"] == "openai/gpt-6.2-sol" and batch["prompt"] == @prompt_v1,
              row <- batch["rows"],
              row["confidenza"] != "bassa",
              id = row["id"],
              food = foods[id],
              input = Jason.encode!([id, Enum.map(@fields, &food[&1])]),
              Base.encode16(:crypto.hash(:sha256, input), case: :lower) == row["input"],
              into: %{} do
            direct =
              40 * row["invitante"] + 25 * row["praticita"] + 20 * row["salute"] +
                15 * row["nutrizione"]

            recipe =
              35 * row["potenziale"] + 20 * row["salute"] + 20 * row["nutrizione"] +
                15 * row["versatilita"] + 10 * row["praticita"]

            {id,
             {food,
              %{
                direct: direct / 100,
                recipe: recipe / 100,
                appeal: row["invitante"],
                ease: row["praticita"]
              }}}
          end

        :persistent_term.put(key, scores)
        scores

      scores ->
        scores
    end
  end
end
