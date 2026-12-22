defmodule Dispensa.Plan do
  @moduledoc """
  The plan decided in the consultation, or by hand. Everything else follows
  from it: the menus aim at its energy and macros, respect its times and its
  tastes, and the shopping list and the trend are read against it.

  The model proposes a plan in the shape described by `schema/0`. The server
  keeps the last word: `build/3` brings every number inside the limits computed
  by `Dispensa.Wellness` for the same person, derives carbohydrates and fat, and
  says what it had to correct. Nothing changes until the person accepts.
  """
  alias Dispensa.{Bands, Costs, Menu, Product, Stores, Times, Wellness}

  @slots ~w(breakfast lunch snack dinner)
  @variety ~w(bassa media alta)
  @breakfasts ~w(dolce salata mista)
  @metrics ~w(age height weight sex goal activity)
  @words 12

  def slots, do: @slots

  # ----------------------------------------------------------------- limits

  @doc """
  The ranges a plan for this person must respect, or a message when the plan
  belongs to a professional. The energy range is wider than the starting
  estimate: the consultation chooses inside it.
  """
  def limits(fields) do
    with {:ok, estimate} <- Wellness.estimate(fields) do
      maintenance = estimate["maintenance"]
      kg = estimate["weight_kg"]

      {:ok,
       %{
         "kcal_min" => max(estimate["min_kcal"], ceil(maintenance * 0.85)),
         "kcal_max" => min(estimate["max_kcal"], floor(maintenance * 1.15)),
         "mantenimento" => maintenance,
         "proteine_min" => ceil(0.83 * kg),
         "proteine_max" => floor(2 * kg),
         "punto_di_partenza" => Map.take(estimate, ~w(kcal protein fat carbs)),
         "fibre" => estimate["fiber"],
         "sale_max" => estimate["salt"]
       }}
    end
  end

  # ----------------------------------------------------------------- schema

  @doc "The JSON schema of the plan the model may propose."
  def schema do
    times = %{type: "string", enum: Times.values()}
    words = %{type: "array", items: %{type: "string"}}
    slots = fn type -> object(Map.new(@slots, &{&1, type})) end

    object(%{
      "kcal" => %{type: "integer"},
      "protein" => %{type: "integer"},
      "days" => %{
        type: ["array", "null"],
        items: %{type: "integer"},
        description: "sette valori da lunedì a domenica, media uguale a kcal; null se uguali"
      },
      "shares" => slots.(%{type: "integer"}),
      "weekday_times" => slots.(times),
      "weekend_times" => slots.(times),
      "breakfast" => %{type: "string", enum: @breakfasts},
      "variety" => %{type: "string", enum: @variety},
      "double_dinner" => %{type: "boolean"},
      "avoid" => words,
      "favour" => words,
      "stores" => %{type: "array", items: %{type: "string", enum: Stores.retailers()}},
      "only_stores" => %{type: "boolean"},
      "budget" => %{type: ["integer", "null"]},
      "review_days" => %{type: "integer"},
      "why" => %{type: "string"},
      "tips" => words
    })
  end

  def object(properties) do
    %{
      type: "object",
      properties: properties,
      additionalProperties: false,
      required: Map.keys(properties)
    }
  end

  # ------------------------------------------------------------------ build

  @doc """
  Turn a proposal into a plan that respects the limits. Returns the plan and
  the corrections, as short sentences for the person.
  """
  def build(draft, fields, limits) when is_map(draft) do
    kg = fields["weight"]
    {kcal, moved} = clamp(number(draft["kcal"]), limits["kcal_min"], limits["kcal_max"])

    wanted = number(draft["protein"]) || limits["punto_di_partenza"]["protein"]
    # Leave room for at least 45% of energy from carbohydrates and 20% fat.
    most = min(limits["proteine_max"], floor(kcal * 0.35 / 4))
    {protein, adjusted} = clamp(wanted, limits["proteine_min"], most)
    {fat, carbs} = split(kcal, protein)
    days = days(draft["days"], kcal, limits)

    plan = %{
      "kcal" => kcal,
      "weekly_kcal" => Enum.sum(days),
      "days" => days,
      "protein" => protein,
      "fat" => fat,
      "carbs" => carbs,
      "fiber" => limits["fibre"],
      "salt" => limits["sale_max"],
      "maintenance" => limits["mantenimento"],
      "shares" => shares(draft["shares"]),
      "weekday_times" => times(draft["weekday_times"]),
      "weekend_times" => times(draft["weekend_times"]),
      "breakfast" => choice(draft["breakfast"], @breakfasts, "dolce"),
      "variety" => choice(draft["variety"], @variety, "media"),
      "double_dinner" => draft["double_dinner"] == true,
      "avoid" => words(draft["avoid"]),
      "favour" => words(draft["favour"]),
      "stores" => Enum.filter(Stores.retailers(), &(&1 in List.wrap(draft["stores"]))),
      "only_stores" => draft["only_stores"] == true and List.wrap(draft["stores"]) != [],
      "budget" => budget(draft["budget"]),
      "review_days" => draft["review_days"] |> number() |> Kernel.||(14) |> max(7) |> min(28),
      "why" => sentence(draft["why"], 600),
      "tips" =>
        draft["tips"] |> List.wrap() |> Enum.map(&sentence(&1, 160)) |> good() |> Enum.take(3)
    }

    notes =
      [
        moved &&
          "Ho portato le calorie dentro l’intervallo prudente per te, da #{limits["kcal_min"]} a #{limits["kcal_max"]} al giorno.",
        adjusted &&
          "Ho portato le proteine tra #{limits["proteine_min"]} e #{most} g al giorno#{if is_number(kg), do: ", in base al tuo peso"}."
      ]
      |> Enum.filter(&is_binary/1)

    {:ok, plan, notes}
  end

  def build(_, _, _), do: {:error, "Il piano proposto è incompleto. Riprova."}

  defp clamp(nil, low, _), do: {low, true}

  defp clamp(value, low, high),
    do: {value |> max(low) |> min(high) |> round(), value not in low..high//1}

  # About 28% of the energy from fat, always within the EFSA ranges for fat
  # (20-35%) and carbohydrates (45-60%).
  defp split(kcal, protein) do
    fat =
      round(kcal * 0.28 / 9)
      |> max(ceil((kcal * 0.4 - protein * 4 + 2) / 9))
      |> min(floor((kcal * 0.55 - protein * 4 - 2) / 9))
      |> max(ceil(kcal * 0.2 / 9))

    {fat, round((kcal - protein * 4 - fat * 9) / 4)}
  end

  # A day can differ from the average, for example when training, but it stays
  # within the same limits. The week keeps its total.
  defp days(list, kcal, limits) when is_list(list) and length(list) == 7 do
    if Enum.all?(list, &is_number/1) do
      shift = kcal - Enum.sum(list) / 7

      days =
        for day <- list, do: elem(clamp(day + shift, limits["kcal_min"], limits["kcal_max"]), 0)

      if abs(Enum.sum(days) / 7 - kcal) <= kcal * 0.02, do: days, else: List.duplicate(kcal, 7)
    else
      List.duplicate(kcal, 7)
    end
  end

  defp days(_, kcal, _), do: List.duplicate(kcal, 7)

  @default_shares %{"breakfast" => 25, "lunch" => 31, "snack" => 14, "dinner" => 30}
  @range %{
    "breakfast" => {10, 40},
    "lunch" => {20, 45},
    "snack" => {5, 25},
    "dinner" => {20, 45}
  }
  defp shares(map) when is_map(map) do
    shares = Map.new(@slots, &{&1, number(map[&1])})

    if Enum.all?(shares, fn {_, v} -> is_number(v) and v > 0 end) do
      total = shares |> Map.values() |> Enum.sum()

      Map.new(shares, fn {slot, value} ->
        {low, high} = @range[slot]
        {slot, elem(clamp(value * 100 / total, low, high), 0)}
      end)
    else
      @default_shares
    end
  end

  defp shares(_), do: @default_shares

  @default_times %{"breakfast" => "5", "lunch" => "15", "snack" => "5", "dinner" => "30"}
  defp times(map) when is_map(map) do
    Map.new(@slots, fn slot ->
      {slot, if(Times.valid?(map[slot]), do: map[slot], else: @default_times[slot])}
    end)
  end

  defp times(_), do: @default_times

  defp choice(value, allowed, default), do: if(value in allowed, do: value, else: default)

  defp budget(value) do
    case number(value) do
      nil -> nil
      euros when euros >= 10 and euros <= 1000 -> round(euros)
      _ -> nil
    end
  end

  defp words(list) when is_list(list) do
    list
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&(&1 |> String.trim() |> String.downcase() |> String.slice(0, 40)))
    |> Enum.reject(&(String.length(&1) < 3))
    |> Enum.uniq()
    |> Enum.take(@words)
  end

  defp words(_), do: []

  defp sentence(text, limit) when is_binary(text) do
    text = String.trim(text)
    if String.valid?(text) and String.length(text) <= limit, do: text, else: ""
  end

  defp sentence(_, _), do: ""
  defp good(list), do: Enum.reject(list, &(&1 == ""))

  defp number(n) when is_number(n), do: n
  defp number(_), do: nil

  # ------------------------------------------------------------- by hand

  @doc """
  The starting point without a model: the estimate of `Dispensa.Wellness` and
  the choices of the form. The same validation applies.
  """
  def from_form(params, fields) do
    with {:ok, limits} <- limits(fields) do
      start = limits["punto_di_partenza"]

      draft = %{
        "kcal" => Product.number(params["kcal"], 1, 10_000) || start["kcal"],
        "protein" => Product.number(params["protein"], 1, 500) || start["protein"],
        "shares" => nil,
        "days" => nil,
        "weekday_times" => params["weekday_times"],
        "weekend_times" => params["weekend_times"] || params["weekday_times"],
        "breakfast" => params["breakfast"],
        "variety" => params["variety"],
        "double_dinner" => params["double_dinner"] in ["true", "yes", "on"],
        "avoid" => split_words(params["avoid"]),
        "favour" => split_words(params["favour"]),
        "stores" => List.wrap(params["stores"]),
        "only_stores" => params["only_stores"] in ["true", "yes", "on"],
        "budget" => Product.number(params["budget"], 0, 100_000),
        "review_days" => 14,
        "why" => why(fields),
        "tips" => []
      }

      build(draft, fields, limits)
    end
  end

  defp split_words(text) when is_binary(text),
    do: String.split(text, [",", ";", "\n"], trim: true)

  defp split_words(list) when is_list(list), do: list
  defp split_words(_), do: []

  defp why(%{"goal" => "lose"}),
    do:
      "Si parte da una riduzione leggera rispetto al mantenimento, con più proteine per proteggere i muscoli. Il peso dei prossimi giorni dirà se correggerla."

  defp why(%{"goal" => "gain"}),
    do:
      "Si parte poco sopra il mantenimento, con più proteine per sostenere l’allenamento. Il peso dei prossimi giorni dirà se correggere."

  defp why(_),
    do:
      "Si parte dall’energia che dovrebbe mantenere il peso stabile. Il peso dei prossimi giorni dirà se correggerla."

  # ------------------------------------------------------------------ apply

  @doc """
  Make the plan effective. Meals already saved do not change here: the caller
  decides whether to generate the week again.
  """
  def accept(body, plan, fields, today, source) do
    targets =
      plan
      |> Map.take(~w(kcal protein carbs fat fiber salt))
      |> Map.merge(%{
        "set" => true,
        "pizza" => body["targets"]["pizza"] == true and source == "manuale",
        "gluten" => Map.get(body["targets"], "gluten", false) and source == "manuale"
      })

    plan =
      Map.merge(plan, %{"decided_on" => Date.to_iso8601(today), "source" => source})

    history =
      [Map.take(body["plan"] || %{}, ~w(decided_on source kcal protein)) | body["plans"] || []]
      |> Enum.reject(&(&1 == %{}))
      |> Enum.take(12)

    profile =
      fields
      |> Map.take(@metrics)
      |> Map.merge(%{
        "saved_on" => Date.to_iso8601(today),
        "estimate" => %{"kcal" => plan["kcal"], "maintenance" => plan["maintenance"]}
      })

    body
    |> Map.merge(%{
      "plan" => plan,
      "plans" => history,
      "targets" => targets,
      "profile" => profile,
      "weekly_modes" => weekly_modes(plan),
      "stores" => %{"preferred" => plan["stores"], "strict" => plan["only_stores"]}
    })
    |> budget_to_body(plan["budget"])
  end

  defp budget_to_body(body, nil), do: body

  defp budget_to_body(body, euros) do
    case Costs.set_budget(body, to_string(euros)) do
      {:ok, next} -> next
      :error -> body
    end
  end

  def weekly_modes(plan) do
    for day <- 0..6, slot <- @slots, into: %{} do
      times = if day < 5, do: plan["weekday_times"], else: plan["weekend_times"]
      {"#{day}-#{slot}", times[slot]}
    end
  end

  @doc "Correct the energy of the current plan by a small step, keeping its proteins."
  def adjust(body, kcal, today) do
    with %{} = plan <- body["plan"],
         %{} = fields <- body["profile"],
         {:ok, limits} <- limits(fields) do
      draft =
        plan
        |> Map.put("kcal", kcal)
        |> Map.put("days", Enum.map(plan["days"], &(&1 + kcal - plan["kcal"])))

      {:ok, next, _} = build(draft, fields, limits)
      next = Map.put(next, "why", plan["why"])
      {:ok, accept(body, next, fields, today, "andamento")}
    else
      {:error, _} = error -> error
      _ -> {:error, "Prima serve un piano."}
    end
  end

  def current(body), do: body["plan"]
  def ready?(body), do: body["targets"]["set"] == true

  # ------------------------------------------------------------------ menus

  @doc "What the plan asks of the menu engine, besides energy and macros."
  def options(body, foods) do
    case body["plan"] do
      %{} = plan ->
        average = Enum.sum(plan["days"]) / 7

        %{
          shares: Map.new(plan["shares"], fn {slot, share} -> {slot, share / 100} end),
          day_factor:
            plan["days"] |> Enum.with_index() |> Map.new(fn {k, i} -> {i, k / average} end),
          variety: plan["variety"],
          breakfast: plan["breakfast"],
          avoid_ids: matching(foods, plan["avoid"]),
          likes: matching(foods, plan["favour"])
        }

      _ ->
        %{shares: Menu.shares()}
    end
  end

  @doc """
  Products described by some words, such as "funghi" or "soia". Names, kinds and
  ingredients are read: an ingredient the person avoids excludes the product
  even when the name does not mention it.
  """
  def matching(_, words) when words in [nil, []], do: MapSet.new()

  def matching(foods, words) do
    patterns = Enum.map(words, &pattern/1)

    for {id, food} <- foods,
        info = Bands.info(food),
        text = plain("#{food["name"]} #{info.label} #{info.family} #{food["ingredients"]}"),
        Enum.any?(patterns, &Regex.match?(&1, text)),
        into: MapSet.new(),
        do: id
  end

  # Singular and plural share the beginning of the word: fungo and funghi.
  defp pattern(words) do
    source =
      words
      |> plain()
      |> String.split(~r/[^a-z0-9]+/, trim: true)
      |> Enum.map_join("[^a-z0-9]+(?:[a-z]{1,4}[^a-z0-9]+)?", fn word ->
        stem = if String.length(word) > 4, do: String.slice(word, 0..-2//1), else: word
        Regex.escape(stem) <> "[a-z]{0,2}"
      end)

    Regex.compile!("\\b(?:" <> source <> ")\\b")
  end

  defp plain(text) do
    text
    |> String.downcase()
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{M}/u, "")
  end
end
