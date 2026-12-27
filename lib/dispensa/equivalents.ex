defmodule Dispensa.Equivalents do
  @moduledoc """
  Choose a pack within a culinary variant. Callers establish eligibility and
  priority (request, stock, votes and shops) before comparing alternatives.
  Public estimates are cached; purchase prices and habits never are.
  """

  # Keep the pairing vocabulary in Bands separate from interchangeable packs.
  def variant(nil, _, food), do: {nil, food["unit"], food["weight_basis"], nil}

  def variant(role, label, food) do
    {^role, flavour} = Dispensa.FoodIdentity.key(role, label, food)
    {role, food["unit"], food["weight_basis"], flavour}
  end

  def hummus_label({:hummus, _, _, :avocado}, _), do: "hummus all’avocado"
  def hummus_label({:hummus, _, _, :beet}, _), do: "hummus alla barbabietola"
  def hummus_label({:hummus, _, _, :hot}, _), do: "hummus piccante"
  def hummus_label({:hummus, _, _, {_, name}}, "hummus"), do: String.replace(name, " con ", " e ")
  def hummus_label(_, label), do: label

  # A slower preparation is still a possible substitution, but not an
  # interchangeable pack in a recipe with an established cooking time.
  def recipe_variant(info, food) do
    minutes = if Dispensa.Plates.role?(info.role), do: Dispensa.Plates.minutes(food, info)
    {info.identity, food["unit"], food["weight_basis"], minutes}
  end

  @doc """
  Where only one option is needed, compare just the eligible packs of
  the winning kind. The recipe decides which kinds fit and in what order.
  """
  def best([], _, _), do: nil

  def best(options, foods, opts) do
    first = Enum.min_by(options, & &1.rank)
    peers = Enum.filter(options, &(&1.priority == first.priority and &1.variant == first.variant))

    case peers do
      [only] -> only
      group -> hd(prefer(group, foods, opts, :book, target_density(opts[:targets])))
    end
  end

  # Sort only inside a priority tier. Keep each variant's original positions
  # relative to the others, including the backups needed for a veto or swap.
  def order(options, foods, opts, mode) do
    targets = target_density(opts[:targets])

    options
    |> Enum.group_by(&{&1.variant, &1.priority})
    |> Enum.flat_map(fn
      {_, [only]} ->
        [only]

      {_, group} ->
        ranked = Enum.sort_by(group, & &1.rank)
        choices = prefer(ranked, foods, opts, mode, targets)
        Enum.zip_with(choices, ranked, fn option, slot -> %{option | rank: slot.rank} end)
    end)
    |> Enum.sort_by(& &1.rank)
  end

  defp prefer(group, foods, opts, mode, targets) do
    familiar = opts[:familiar] || MapSet.new()
    prices = opts[:unit_prices] || opts[:prices] || %{}

    comparable = comparable_targets(targets, group, foods)

    choices =
      for o <- group do
        f = Map.fetch!(foods, o.id)
        price = prices[o.id]
        unit = if price && price.quantity > 0, do: price.paid / price.quantity
        # In a written dish the reference product and cooking time already
        # went through review. Personal signals still apply, a public score
        # alone should not replace it with e.g. slow-cooking polenta.
        profile = if mode != :book, do: profile(f)

        %{
          option: o,
          id: o.id,
          price: unit,
          tie: Map.get(o, :tie, o.id),
          kcal: f["kcal"],
          gap: target_gap(f, comparable),
          score: profile[mode],
          appeal: profile[:appeal],
          ease: profile[:ease]
        }
      end

    # A missing receipt is not evidence that a product costs more. A price
    # comparison needs at least two observations on the same measurement basis.
    priced? = Enum.count(choices, &is_number(&1.price)) >= 2
    # A new brand may not have a public culinary score yet. Do not treat
    # that as a score of zero when the labels themselves can be compared.
    scored? = Enum.all?(choices, &is_number(&1.score))
    sorted = Enum.sort_by(choices, &key(&1, priced?, scored?))
    usual = Enum.find(sorted, &(&1.id in familiar))

    if usual do
      {better, rest} = Enum.split_with(sorted, &improvement?(&1, usual))
      Enum.map(better ++ [usual | List.delete(rest, usual)], & &1.option)
    else
      Enum.map(sorted, & &1.option)
    end
  end

  defp key(x, true, scored?), do: {is_nil(x.price), x.price, key(x, false, scored?)}
  defp key(x, false, false), do: {x.gap, -(x.score || 0), x.tie}

  # A daily goal is not a specification for every individual ingredient.
  # Keep the adjustment below one point on a shared culinary scale.
  defp key(x, false, true), do: {x.gap / (1 + x.gap) - x.score, x.tie}

  # Compare the agreed proportions on an equal-energy basis. The planner will
  # assess the whole meal with the selected card's actual, rounded serving.
  defp target_density(%{"set" => true, "kcal" => kcal} = targets)
       when is_number(kcal) and kcal > 0 do
    targets
    |> Dispensa.FoodProfile.scale(10_000 / kcal)
    |> Map.take(~w(protein carbs fat fiber salt))
    |> Enum.filter(fn {_, density} -> density > 0 end)
  end

  defp target_density(_), do: []

  defp comparable_targets([], _, _), do: []

  defp comparable_targets(targets, group, foods) do
    cards = Enum.map(group, &Map.fetch!(foods, &1.id))

    if Enum.all?(cards, fn f -> is_number(f["kcal"]) and f["kcal"] > 0 end) do
      Enum.filter(targets, fn {key, _} -> Enum.all?(cards, &is_number(&1[key])) end)
    else
      []
    end
  end

  defp target_gap(_, []), do: 0.0

  defp target_gap(food, comparable) do
    per_energy = 100 / food["kcal"]

    Enum.reduce(comparable, 0.0, fn {key, target}, gap ->
      difference = food[key] * per_energy / target - 1

      gap +
        case key do
          key when key in ["protein", "fiber"] -> max(-difference, 0)
          "salt" -> max(difference, 0)
          _ -> abs(difference)
        end
    end)
  end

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

  @doc "How inviting the food looks, from the same estimate. Nil without one."
  def appeal(food), do: profile(food)[:appeal]

  defp profile(food) do
    {foods, scores} = index()
    id = food["id"]

    case Map.fetch(foods, id) do
      {:ok, ^food} -> Map.get(scores, id)
      _ -> nil
    end
  end

  defp index do
    Dispensa.Kitchen.catalog_index({__MODULE__, :scores}, fn foods ->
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
         %{
           direct: direct / 100,
           recipe: recipe / 100,
           appeal: row["invitante"],
           ease: row["praticita"]
         }}
      end
    end)
  end
end
