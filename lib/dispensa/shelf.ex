defmodule Dispensa.Shelf do
  @moduledoc """
  «Lo compro?»: one product in the hand of a person in front of a shelf. Is it
  vegan, how does it fit the plan, and does the same shop sell a better one?

  A product is compared only with the ones of its kind, because no plan is made
  of the richest foods in protein alone: a passata competes with other passatas.
  The comparison uses the nutritional weights of `Discovery.Ranking` and only
  the values that both labels declare.

  What is suggested instead is always a vegan product of the shared catalogue
  known to be sold in that shop. For most products the shop is unknown, so an
  empty list never means that nothing better exists: `known` tells how many of
  that kind the shop is known to sell, and the page says so.
  """
  alias Dispensa.{Bands, Barcode, FoodProfile, Plan, Planner, Stores}
  alias Dispensa.Discovery.Ranking

  # Points out of 100. Below this two labels are practically the same.
  @margin Ranking.margin()
  # A position among fewer products than this says little.
  @enough 5
  @best 3

  # Too wide to compare two products, in the categories of Open Food Facts.
  @wide ~w(en:groceries en:snacks en:sweet-snacks en:salty-snacks en:beverages
    en:plant-based-foods en:plant-based-foods-and-beverages en:confectioneries en:condiments
    en:cereals-and-their-products en:cereals-and-potatoes en:canned-foods en:frozen-foods
    en:canned-plant-based-foods en:meals en:spreads en:sweet-spreads en:desserts en:appetizers
    en:fruits-and-vegetables-based-foods en:fruits-based-foods en:vegetables-based-foods
    en:sweetened-beverages en:unsweetened-beverages en:plant-based-beverages en:sauces
    en:dietary-supplements en:cooking-helpers en:dried-products en:fermented-foods)

  @doc """
  Everything the page says about a product. `kitchen` has the `:body` and the
  `:foods` of one kitchen, `shop` is where the person is, or nil, and `seen` the
  products looked at just before: they are certainly on the same shelf.
  """
  def judge(food, kitchen, shop, seen \\ []) do
    %{body: body, foods: foods} = kitchen
    kind = kind(food)
    targets = body["targets"]
    goal = body["profile"]["goal"]
    leads = leads(food, kind, foods, targets, goal)
    better = better(leads, food, kitchen, shop, seen)

    result = %{
      food: food,
      info: info(food),
      vegan: vegan(food, foods, personal?(food, body)),
      avoid: avoid(food, body["plan"]["avoid"] || []),
      vote: body["ratings"][food["id"]],
      kind: kind && elem(kind, 1),
      place: place(leads),
      known: known(leads, shop),
      better: better,
      points: points(food, targets)
    }

    Map.put(result, :answer, answer(result))
  end

  # ------------------------------------------------------------------- vegan

  @doc """
  `:yes`, `:no` or `:check`, with the reason. The shared catalogue only admits
  vegan products. For the others the list of ingredients is read, and what it
  leaves open stays open.
  """
  def vegan(food, foods, personal) do
    # The product of the person can stand in front of one of the catalogue.
    twin =
      cond do
        not personal -> food
        id = food["id"] -> Enum.find_value(foods, fn {_, f} -> f["duplicate_of"] == id && f end)
        true -> nil
      end

    if twin, do: catalogued(twin), else: read(food)
  end

  defp catalogued(%{"vegan" => false}), do: {:no, "La scheda dice che non è vegano."}

  defp catalogued(%{"vegan_mark" => mark}) when is_binary(mark),
    do: {:yes, "Ha il marchio #{mark}."}

  defp catalogued(%{"vegan_claim" => _}), do: {:yes, "Lo dice la confezione."}

  defp catalogued(%{"review_notes" => notes}) when notes not in [nil, ""],
    do: {:yes, "Dagli ingredienti risulta vegano. L’origine non è indicata per: #{notes}."}

  defp catalogued(%{"evidence" => evidence}) when evidence in ~w(label single),
    do: {:yes, "Open Food Facts lo indica come vegano. Manca la lista degli ingredienti."}

  defp catalogued(_), do: {:yes, "Dagli ingredienti della scheda risulta vegano."}

  defp read(food) do
    {verdict, reason} =
      if is_binary(food["verdict"]),
        do: {food["verdict"], food["reason"]},
        else: Barcode.classify(food["ingredients"])

    case verdict do
      "blocked" -> {:no, reason}
      "compatible" -> {:yes, reason}
      _ -> {:check, reason}
    end
  end

  # --------------------------------------------------------- what is avoided

  # The words of the plan found in the product. Without a list of ingredients
  # nobody can tell, unless the name already does.
  defp avoid(_, []), do: nil

  defp avoid(food, words) do
    listed = Map.delete(food, "evidence")
    found = Enum.filter(words, &("x" in Plan.containing(%{"x" => listed}, [&1])))

    cond do
      found != [] -> {:contains, found}
      food["ingredients"] in [nil, ""] -> {:unknown, words}
      true -> nil
    end
  end

  # -------------------------------------------------------------- comparison

  @doc """
  What a product can be compared with, as `{key, words}`: its culinary role and
  family or, for a product without a role, its narrowest category.
  """
  def kind(food) do
    info = info(food)

    cond do
      info.role && info.family -> {{info.role, info.family, food["unit"]}, info.family}
      category = category(food) -> {{category, food["unit"]}, nil}
      true -> nil
    end
  end

  # A product kept for manual use has no role in the menus. Here the role only
  # says what it is, it does not let the product into a proposal.
  defp info(food) do
    case Bands.info(food) do
      %{role: nil} -> Bands.info(Map.drop(food, ["archive", "manual_only"]))
      info -> info
    end
  end

  defp category(%{"off_categories" => [_ | _] = categories}) do
    last = List.last(categories)
    if is_binary(last) and String.downcase(last) not in @wide, do: last
  end

  defp category(_), do: nil

  # Every other product of the same kind with its lead over this one.
  defp leads(_, nil, _, _, _), do: []

  defp leads(food, {key, _}, foods, targets, goal) do
    for {id, other} <- foods,
        id != food["id"],
        is_nil(other["duplicate_of"]),
        same?(key, other),
        not twin?(food, other),
        lead = Ranking.lead(other, food, targets, goal),
        do: {other, lead}
  end

  defp same?({role, family, unit}, other) do
    other["unit"] == unit and match?(%{role: ^role, family: ^family}, Bands.info(other))
  end

  defp same?({category, unit}, other),
    do: other["unit"] == unit and List.last(other["off_categories"] || []) == category

  @doc "Whether two cards are the same product, such as another size of it."
  def twin?(a, b) do
    (is_binary(a["barcode"]) and a["barcode"] == b["barcode"]) or
      (plain(a["name"]) == plain(b["name"]) and plain(a["brand"]) == plain(b["brand"]))
  end

  defp plain(text), do: text |> to_string() |> String.trim() |> String.downcase()

  # Where it stands among its kind: how many are clearly ahead of it, and how
  # many behind. When most of them are alike, being first means nothing.
  defp place(leads) when length(leads) < @enough, do: nil

  defp place(leads) do
    count = length(leads)
    ahead = Enum.count(leads, fn {_, lead} -> lead >= @margin end) / count
    behind = Enum.count(leads, fn {_, lead} -> lead <= -@margin end) / count

    level =
      cond do
        ahead <= 0.25 and behind >= 0.35 -> :high
        ahead <= 0.5 -> :middle
        true -> :low
      end

    %{level: level, count: count}
  end

  defp known(_, nil), do: 0
  defp known(leads, shop), do: Enum.count(leads, fn {food, _} -> shop in Stores.outlets(food) end)

  # ------------------------------------------------------------ alternatives

  defp better(leads, food, %{body: body, foods: foods}, shop, seen) do
    avoided = Plan.excluded(foods, body["plan"])
    preferred = body["stores"]["preferred"] || []

    here = fn other ->
      cond do
        other["id"] in seen -> true
        shop -> shop in Stores.outlets(other)
        true -> Stores.preferred?(other, preferred)
      end
    end

    for {other, lead} <- leads,
        lead >= @margin,
        other["estimated"] != true,
        here.(other),
        id = other["id"],
        id not in avoided,
        vote = body["ratings"][id] || 3,
        vote >= 3,
        Planner.suggestible_food?(id, other) do
      %{
        food: other,
        info: Bands.info(other),
        seen: id in seen,
        home: (body["stock"][id] || 0) > 0,
        reasons: gains(other, food),
        order: {id not in seen, -lead - 5 * (vote - 3), id}
      }
    end
    |> Enum.sort_by(& &1.order)
    |> Enum.uniq_by(&{plain(&1.food["name"]), plain(&1.food["brand"])})
    |> Enum.take(@best)
  end

  @doc "What the other label has better, per 100 g or ml, as `{key, difference}`."
  def gains(other, food) do
    for {key, sign, least} <- [
          {"protein", 1, 1},
          {"fiber", 1, 1},
          {"salt", -1, 0.2},
          {"kcal", -1, 20}
        ],
        a = other[key],
        b = food[key],
        is_number(a) and is_number(b),
        sign * (a - b) >= least,
        do: {key, abs(a - b)}
  end

  # ------------------------------------------------------------- in the plan

  @doc """
  What a usual portion brings to an agreed day, as `{:good | :care, key, value}`.
  Protein is judged per kcal against the average of the plan, and its absence is
  mentioned only for what should carry a meal.
  """
  def points(food, targets) do
    info = info(food)
    complete = Enum.all?(~w(kcal protein carbs fat), &is_number(food[&1]))
    portion = if complete, do: FoodProfile.describe(food, info).portion
    # Without a usual portion the person still reads the values per 100 g.
    shares = FoodProfile.shares(targets, FoodProfile.scale(food, portion || 100))

    density = density(food["protein"], food["kcal"])
    needed = density(targets["protein"], targets["kcal"])

    protein =
      cond do
        is_nil(density) or is_nil(needed) or targets["set"] != true -> nil
        density >= needed * 1.25 and food["protein"] >= 3 -> {:good, :protein, {density, needed}}
        density < needed * 0.6 and info.band in ~w(P U) -> {:care, :protein, {density, needed}}
        true -> nil
      end

    fiber = if (shares["fiber"] || 0) >= 15, do: {:good, :fiber, shares["fiber"]}

    salt = if (shares["salt"] || 0) >= 40, do: {:care, :salt, shares["salt"]}
    kcal = if (shares["kcal"] || 0) >= 25, do: {:care, :kcal, shares["kcal"]}

    %{
      portion: portion,
      shares: shares,
      notes: Enum.reject([protein, fiber, salt, kcal], &is_nil/1),
      missing: for(key <- ~w(kcal protein fiber salt), not is_number(food[key]), do: key)
    }
  end

  defp density(protein, kcal) when is_number(protein) and is_number(kcal) and kcal > 0,
    do: protein / kcal * 100

  defp density(_, _), do: nil

  # ------------------------------------------------------------------ answer

  # What would stop the purchase comes first. A product the person likes is
  # never talked down because of its values.
  defp answer(%{vegan: {:no, _}}), do: :animal
  defp answer(%{avoid: {:contains, _}}), do: :avoid
  defp answer(%{vote: 1}), do: :never
  defp answer(%{vegan: {:check, _}}), do: :check
  defp answer(%{vote: vote}) when vote in [4, 5], do: :liked
  defp answer(%{better: [_ | _]}), do: :better
  defp answer(%{place: %{level: :high}}), do: :high
  defp answer(%{place: %{level: :middle}}), do: :middle
  defp answer(%{place: %{level: :low}}), do: :low
  # Nothing to compare it with: only the plan can say something.
  defp answer(%{points: %{notes: notes}}) do
    cond do
      Enum.any?(notes, &(elem(&1, 0) == :care)) -> :measured
      notes != [] -> :suits
      true -> :alone
    end
  end

  # Not in the shared catalogue: saved by the person, or just looked up.
  defp personal?(food, body),
    do: is_nil(food["id"]) or is_map_key(body["foods"] || %{}, food["id"])
end
