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
  alias Dispensa.{Bands, Costs, ExclusionIndex, Greens, Menu, Product, Stores, Times, Wellness}

  @slots ~w(breakfast lunch snack dinner)
  @variety ~w(bassa media alta)
  @breakfasts ~w(dolce salata mista)
  @metrics ~w(age height weight sex goal activity)
  @words 12

  def slots, do: @slots

  # ----------------------------------------------------------------- limits

  @doc """
  The ranges a plan for this person must respect, or a message when the plan
  belongs to a professional. A first decision stays within 10% of the starting
  estimate and 15% of the energy that keeps the weight. A correction based on
  the weight actually measured (`measured: true`) follows the second rule only,
  because the estimate itself can be wrong for one person.
  """
  def limits(fields, opts \\ []) do
    with {:ok, estimate} <- Wellness.estimate(fields) do
      maintenance = estimate["maintenance"]
      start = estimate["kcal"]
      kg = estimate["weight_kg"]
      {least, most} = if opts[:measured], do: {0, 9999}, else: {start * 0.9, start * 1.1}

      {:ok,
       %{
         # Below 1,500 kcal nobody gets a plan from an app.
         "kcal_min" =>
           Enum.max([1500, estimate["min_kcal"], ceil(maintenance * 0.85), ceil(least)]),
         "kcal_max" => Enum.min([estimate["max_kcal"], floor(maintenance * 1.15), floor(most)]),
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
      "excluded_greens" => Greens.exclusions(draft["excluded_greens"]),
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
          "Ho portato le calorie dentro l’intervallo prudente per te, da #{thousands(limits["kcal_min"])} a #{thousands(limits["kcal_max"])} al giorno.",
        adjusted &&
          "Ho portato le proteine tra #{limits["proteine_min"]} e #{most} g al giorno#{if is_number(kg), do: ", in base al tuo peso"}."
      ]
      |> Enum.filter(&is_binary/1)

    {:ok, plan, notes}
  end

  def build(_, _, _), do: {:error, "Il piano proposto è incompleto. Riprova."}

  defp thousands(n),
    do: n |> Integer.to_string() |> String.replace(~r/(?<=\d)(?=(\d{3})+$)/, ".")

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
      |> whole_day()
    else
      @default_shares
    end
  end

  defp shares(_), do: @default_shares

  # Four rounded shares, each in its range, still have to make the whole day:
  # the meal with the most room takes the difference, a point at a time.
  defp whole_day(shares) do
    case 100 - Enum.sum(Map.values(shares)) do
      0 ->
        shares

      gap ->
        step = if gap > 0, do: 1, else: -1

        slot =
          Enum.max_by(@slots, fn slot ->
            {low, high} = @range[slot]
            if gap > 0, do: high - shares[slot], else: shares[slot] - low
          end)

        shares |> Map.update!(slot, &(&1 + step)) |> whole_day()
    end
  end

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

  @main %{
    "pranzo" => %{"breakfast" => 24, "lunch" => 37, "snack" => 13, "dinner" => 26},
    "cena" => %{"breakfast" => 22, "lunch" => 27, "snack" => 14, "dinner" => 37},
    "uguali" => @default_shares
  }

  @doc """
  The starting point without a model: the estimate of `Dispensa.Wellness` and
  the choices of the form. The same validation applies. Editing keeps what the
  form does not show, such as the days with more energy.
  """
  def from_form(params, fields, previous \\ nil) do
    with {:ok, limits} <- limits(fields) do
      start = limits["punto_di_partenza"]
      kcal = Product.number(params["kcal"], 1, 10_000) || start["kcal"]

      draft =
        params
        |> choices()
        |> Map.merge(%{
          "kcal" => kcal,
          "protein" => Product.number(params["protein"], 1, 500) || start["protein"],
          "shares" => @main[params["main"]] || previous["shares"],
          "days" => previous && Enum.map(previous["days"], &(&1 + kcal - previous["kcal"])),
          "why" => why(fields),
          "tips" => []
        })

      build(draft, fields, limits)
    end
  end

  @doc """
  Values agreed with a professional, or already in use. They are not compared
  with the estimate, which may not apply to this person.
  """
  def agreed(params, previous \\ nil) do
    values =
      for {key, low, high} <- [
            {"kcal", 800, 6000},
            {"protein", 20, 400},
            {"carbs", 20, 1000},
            {"fat", 10, 400}
          ],
          into: %{},
          do: {key, Product.number(params[key], low, high)}

    energy = &(4 * (&1["protein"] + &1["carbs"]) + 9 * &1["fat"])

    cond do
      params["agreed"] != "yes" ->
        {:error, "Conferma che sono valori concordati o che usi già."}

      Enum.any?(values, fn {_, value} -> is_nil(value) end) ->
        {:error, "Controlla i quattro valori: ne manca uno o è fuori scala."}

      abs(energy.(values) - values["kcal"]) > values["kcal"] * 0.08 ->
        {:error,
         "Calorie e grammi non tornano: proteine e carboidrati valgono 4 kcal al grammo, i grassi 9."}

      true ->
        values = Map.new(values, fn {key, value} -> {key, round(value)} end)
        choices = choices(params)

        {:ok,
         Map.merge(values, %{
           "weekly_kcal" => values["kcal"] * 7,
           "days" => List.duplicate(values["kcal"], 7),
           "fiber" => 25,
           "salt" => 5,
           "maintenance" => nil,
           "shares" => shares(@main[params["main"]] || previous["shares"]),
           "weekday_times" => times(choices["weekday_times"]),
           "weekend_times" => times(choices["weekend_times"]),
           "breakfast" => choice(choices["breakfast"], @breakfasts, "dolce"),
           "variety" => choice(choices["variety"], @variety, "media"),
           "double_dinner" => choices["double_dinner"],
           "excluded_greens" => choices["excluded_greens"],
           "avoid" => words(choices["avoid"]),
           "favour" => words(choices["favour"]),
           "stores" => Enum.filter(Stores.retailers(), &(&1 in choices["stores"])),
           "only_stores" => choices["only_stores"] and choices["stores"] != [],
           "budget" => budget(choices["budget"]),
           "review_days" => 28,
           "why" => "",
           "tips" => []
         }), []}
    end
  end

  defp choices(params) do
    %{
      "weekday_times" => params["weekday_times"],
      "weekend_times" => params["weekend_times"] || params["weekday_times"],
      "breakfast" => params["breakfast"],
      "variety" => params["variety"],
      "double_dinner" => params["double_dinner"] in ["true", "yes", "on"],
      "excluded_greens" => Greens.exclusions(params["excluded_greens"]),
      "avoid" => split_words(params["avoid"]),
      "favour" => split_words(params["favour"]),
      "stores" => List.wrap(params["stores"]),
      "only_stores" => params["only_stores"] in ["true", "yes", "on"],
      "budget" => Product.number(params["budget"], 0, 100_000),
      "review_days" => 14
    }
  end

  @doc "The choices as typed, to show the form again after an error."
  def typed(params) do
    params
    |> choices()
    |> Map.merge(Map.take(params, ~w(kcal protein carbs fat)))
  end

  @doc "The four body measures and the two choices typed in a form, when valid."
  def fields(params) do
    %{
      "age" => params["age"] |> Product.number(1, 120) |> whole(),
      "height" => Product.number(params["height"], 100, 250),
      "weight" => Product.number(params["weight"], 30, 300),
      "sex" => params["sex"],
      "activity" => params["activity"],
      "goal" => params["goal"]
    }
    |> Map.reject(fn {_, value} -> value in [nil, ""] end)
  end

  # Rounding 18.9 would let in somebody the estimate is not meant for.
  defp whole(n) when is_number(n) and n == trunc(n), do: trunc(n)
  defp whole(_), do: nil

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
  Make the plan effective, with its times, its shops and its budget. Meals
  already saved do not change here: the caller decides whether to generate the
  week again.
  """
  def accept(body, plan, fields, today, source) do
    body
    |> decide(plan, fields, today, source)
    |> Map.merge(%{
      "weekly_modes" => weekly_modes(plan),
      "stores" => %{"preferred" => plan["stores"], "strict" => plan["only_stores"]}
    })
    |> Dispensa.Kitchen.keep_past_times(body, today)
    |> budget_to_body(plan["budget"])
  end

  # The daily values and what they come from.
  defp decide(body, plan, fields, today, source) do
    body = Dispensa.WeeklyDishes.migrate(body)
    # The gluten preference belongs to the person.
    habit = &(body["targets"]["set"] == true and body["targets"][&1] == true)

    targets =
      plan
      |> Map.take(~w(kcal protein carbs fat fiber salt))
      |> Map.merge(%{
        "set" => true,
        "gluten" => habit.("gluten")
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

    Map.merge(body, %{
      "plan" => plan,
      "plans" => history,
      "targets" => targets,
      "profile" => profile
    })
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

  @doc """
  Correct the energy of the current plan by a small step, keeping its proteins.
  The times, the shops and the budget chosen since then are not touched, and the
  energy that keeps the weight moves by the same step: the distance between the
  two is what was agreed, so the same weeks never ask for the same step twice.
  Values that come from a professional are not corrected here.
  """
  def adjust(%{"plan" => %{"source" => "concordato"}}, _, _),
    do: {:error, "Questi valori sono concordati: si cambiano solo dalla pagina del piano."}

  def adjust(body, kcal, today) do
    with %{} = plan <- body["plan"],
         %{} = fields <- body["profile"],
         {:ok, limits} <- limits(fields, measured: true) do
      draft =
        plan
        |> Map.put("kcal", kcal)
        |> Map.put("days", Enum.map(plan["days"], &(&1 + kcal - plan["kcal"])))

      {:ok, next, _} = build(draft, fields, limits)
      maintenance = plan["maintenance"] || limits["mantenimento"]

      next =
        Map.merge(next, %{
          "why" => plan["why"],
          "maintenance" => maintenance + next["kcal"] - plan["kcal"]
        })

      {:ok, decide(body, next, fields, today, "andamento")}
    else
      {:error, _} = error -> error
      _ -> {:error, "Prima serve un piano."}
    end
  end

  def current(body), do: body["plan"]

  # Everything starts from the plan. A kitchen that only has the daily values of
  # an earlier version goes through the consultation, or keeps them in two taps.
  def ready?(body), do: is_map(body["plan"])

  @doc "The daily values a kitchen without a plan already follows, as a form."
  def kept(%{"plan" => %{}}), do: nil

  def kept(%{"targets" => %{"set" => true} = targets} = body) do
    cents = Costs.budget(body)

    targets
    |> Map.take(~w(kcal protein carbs fat))
    |> Map.merge(%{
      "stores" => body["stores"]["preferred"] || [],
      "only_stores" => body["stores"]["strict"] == true,
      "budget" => cents && div(cents, 100)
    })
  end

  def kept(_), do: nil

  # ------------------------------------------------------------------ menus

  @doc "What the plan asks of the menu engine, besides energy and macros."
  def options(body, foods, index \\ nil) do
    case body["plan"] do
      %{} = plan ->
        average = Enum.sum(plan["days"]) / 7
        wishes = wishes(foods, plan["favour"], index)

        %{
          shares: Map.new(plan["shares"], fn {slot, share} -> {slot, share / 100} end),
          day_factor:
            plan["days"] |> Enum.with_index() |> Map.new(fn {k, i} -> {i, k / average} end),
          variety: plan["variety"],
          breakfast: plan["breakfast"],
          avoid_ids: excluded(foods, plan),
          likes: Enum.reduce(wishes, MapSet.new(), &MapSet.union/2),
          wishes: wishes
        }

      _ ->
        %{shares: Menu.shares()}
    end
  end

  def excluded(foods, plan) do
    barred = containing(foods, plan["avoid"])

    case plan["excluded_greens"] do
      [_ | _] = formats ->
        for {id, food} <- foods,
            Greens.format(food, Bands.info(food)) in formats,
            into: barred,
            do: id

      _ ->
        barred
    end
  end

  @doc """
  Products to leave out for some words, such as "funghi" or "soia". Names, kinds
  and ingredients are read: an ingredient the person avoids excludes the product
  even when the name does not mention it.
  """
  def containing(_, words) when words in [nil, []], do: MapSet.new()

  # One label, a plate or a small pantry should not load the public index.
  def containing(foods, words) when map_size(foods) <= 32 do
    direct(foods, Enum.map(words, &pattern(&1, "\\b")))
  end

  def containing(foods, words) do
    queries =
      Enum.map(words, fn word ->
        parts = stems(word)
        {parts, expression(parts, "\\b")}
      end)

    {base, {index, label_only}} = base_containing()

    excluded =
      Enum.reduce(queries, label_only, fn
        {[], pattern}, ids ->
          MapSet.union(ids, direct(base, [pattern]))

        {parts, pattern}, ids ->
          MapSet.union(ids, ExclusionIndex.matches(index, parts, &Regex.match?(pattern, &1)))
      end)

    if foods === base do
      excluded
    else
      present = MapSet.filter(excluded, &is_map_key(foods, &1))
      patterns = Enum.map(queries, &elem(&1, 1))

      for {id, food} <- foods,
          not Dispensa.Catalog.same_label?(food, base[id]),
          reduce: present do
        ids ->
          if matches?(food, patterns), do: MapSet.put(ids, id), else: MapSet.delete(ids, id)
      end
    end
  end

  defp direct(foods, patterns) do
    for {id, food} <- foods, matches?(food, patterns), into: MapSet.new(), do: id
  end

  # A vegan mark alone cannot rule out an explicitly avoided ingredient.
  defp matches?(%{"evidence" => "label", "ingredients" => ""}, _), do: true

  defp matches?(food, patterns) do
    text = containing_text(food, Bands.info(food))
    Enum.any?(patterns, &Regex.match?(&1, text))
  end

  @doc "Whether some directions mention one of the words to avoid, such as a spice that is no product."
  def mentions?(_, words) when words in [nil, []], do: false

  def mentions?(texts, words) do
    text = plain(Enum.join(texts, " "))
    Enum.any?(words, &Regex.match?(pattern(&1, "\\b"), text))
  end

  @doc "The keys of the `{key, text}` whose text, already in plain letters, has one of the words."
  def mentioning(texts, words) do
    patterns = Enum.map(words, &pattern(&1, "\\b"))

    for {key, text} <- texts,
        Enum.any?(patterns, &Regex.match?(&1, text)),
        into: MapSet.new(),
        do: key
  end

  defp containing_text(food, info) do
    # OFF uses underscores to emphasise allergens, e.g. _frumento_.
    ingredients =
      String.replace(food["retail_ingredients"] || food["ingredients"] || "", "_", " ")

    allergens = String.replace("#{food["allergens"]} #{food["traces"]}", "_", " ")

    plain(
      "#{food["name"]} #{info.label} #{info.family} #{ingredients} #{allergens} #{aliases(allergens)} #{if food["gluten"], do: "glutine"} #{ingredient_names(food, ingredients)}"
    )
  end

  @doc false
  def base_containing do
    Dispensa.Kitchen.catalog_index({__MODULE__, :base_containing}, fn foods ->
      index = Bands.index(foods)

      texts =
        Map.new(foods, fn {id, food} ->
          {id, containing_text(food, Map.fetch!(index, id))}
        end)

      label_only =
        for {id, %{"evidence" => "label", "ingredients" => ""}} <- foods,
            into: MapSet.new(),
            do: id

      {ExclusionIndex.build(texts), label_only}
    end)
  end

  # Alternative spellings on the OFF panels. Use them only for exclusions:
  # never change the source text or treat a translation as vegan evidence.
  @ingredient_names [
    {"frumento grano",
     ~w(frumento farro spelta kamut khorasan timilia wheat ble trigo psenice weizenmehl weizenvollkornmehl weizenvollkornflocken weizengluten hartweizengriess hartweizengrieß hartweizenvollkorngrieß tarwegriesmeel froment)},
    {"segale", ~w(seigle rye)},
    {"orzo", ~w(orge gerste gerstenvollkornflocken barley)},
    {"avena", ~w(avoine oats oat hafer haferflocken hafervoll овес)},
    {"riso", ~w(riz rice reis rismel reisextrudat vollkornreismehl)},
    {"mais", ~w(maismel)},
    {"grano saraceno", ~w(sarrasin buckwheat)},
    {"soia", ~w(soy soya soja soybeans sojabonen sojamehl sojabohnen соя)},
    {"ceci", ~w(chickpea chickpeas kichererbsen cizrna)},
    {"fagioli", ~w(beans haricots borlotti cannellini)},
    {"lenticchie", ~w(lentilles lentils lentejas)},
    {"piselli", ~w(pois pea peas)},
    {"fave", ~w(feves)},
    {"sesamo", ~w(sesam sesame)},
    {"senape", ~w(mustard moutarde)},
    {"sedano", ~w(celery celeri)},
    {"arachidi", ~w(peanuts peanut arachides erdnusse)},
    {"anacardi", ~w(acagiu cashews)},
    {"mandorle", ~w(almonds almond amandes)},
    {"nocciole", ~w(hazelnuts noisettes)},
    {"pinoli", ~w(pinienkerne pinones)},
    {"canapa", ~w(chanvre)},
    {"girasole", ~w(sunflower tournesol girasol sonnenblumenlecithin)},
    {"olio di girasole", ~w(sonnenblumenol)},
    {"basilico", ~w(albahaca basilikum)},
    {"patate", ~w(patatas)},
    {"limone", ~w(limon)},
    {"olio di colza", ~w(rapsol рапично)},
    {"olio di palma", ~w(palmol)},
    {"olio di oliva", ~w(olivenol olijfolie neitsytoliivioljy)},
    {"olio", ~w(oil huile huiles aceite)},
    {"pomodori", ~w(tomato tomatoes tomates tomaten tomatenmark)},
    {"peperoni", ~w(paprikaschoten)},
    {"peperoncino", ~w(chilischoten)},
    {"prezzemolo", ~w(petersilie)},
    {"spinaci", ~w(spinach epinards)},
    {"aglio", ~w(knoblauch garlic)},
    {"lievito", ~w(hefe bierhefe levure yeast)},
    {"zucchero", ~w(zucker sucre sugar rohrohrzucker)},
    {"cacao", ~w(cocoa kakao kakaobutter kakaopulver kakaomasse)},
    {"datteri", ~w(dattelsaftkonzentrat)},
    {"cioccolato", ~w(schokolade schokoladenstucke)},
    {"cocco", ~w(kokosras)},
    {"vaniglia", ~w(vanilla vanillepulver)},
    {"sale", ~w(salt sel salz speisesalz steinsalz meersalz сол)},
    {"amido", ~w(starch starke)},
    {"aceto", ~w(branntweinessig vinegar)}
  ]
  @translations for {name, tokens} <- @ingredient_names,
                    token <- tokens,
                    into: %{},
                    do: {token, name}

  defp ingredient_names(%{"archive" => true, "evidence" => "single", "name" => name}, ""),
    do: aliases(name)

  defp ingredient_names(%{"archive" => true}, ingredients), do: aliases(ingredients)
  defp ingredient_names(%{"off_checked" => true}, ingredients), do: aliases(ingredients)
  defp ingredient_names(_, _), do: ""

  defp aliases(text) do
    # Split off footnote markers (grano duro¹) without turning buckwheat
    # into wheat, even when the panel calls it blé noir or trigo sarraceno.
    text =
      plain(text)
      |> String.replace(~r/[^\p{L}]+/u, " ")
      |> String.replace(~r/\b(?:ble noir|trigo sarraceno)\b/u, "sarrasin")
      |> String.replace(~r/\bgrano\b(?! saraceno\b)/u, "frumento")

    names =
      for token <- String.split(text, " ", trim: true),
          name = @translations[token],
          uniq: true,
          do: name

    Enum.join(names, " ")
  end

  # Words that stand for a drawer of the kitchen and not for one kind.
  @groups %{
    "yogurt" => ~w(yogurt coffee_yogurt)a,
    "frutta" => ~w(banana fruit fresh_fruit)a,
    "legumi" =>
      ~w(legume pulse split_lentils dry_lentils dry_split_pulses dry_beans edamame lupini stewed_legume)a,
    "verdura" =>
      ~w(vegetable fresh_vegetable raw_vegetable frozen_vegetable frozen_spinach frozen_mushrooms
         ready_vegetable vegetable_stew green_beans artichokes salad leaves tomato carrot)a
  }
  @groups Map.put(@groups, "verdure", @groups["verdura"])

  @doc "The roles behind a word that stands for a whole drawer, such as «verdura», or nil."
  def group(word), do: @groups[word]

  @doc """
  Products a person means when saying what they like. "Riso" is the rice and not
  a drink or a cake of rice: kinds that begin with those words come first, names
  that contain them only when there is no such kind.
  """
  def named(foods, words, index \\ nil) do
    wishes(foods, words, index) |> Enum.reduce(MapSet.new(), &MapSet.union/2)
  end

  defp wishes(_, words, _) when words in [nil, []], do: []

  # A separate set for each preference, but only one classification and
  # grouping for all preferences in this kitchen.
  defp wishes(foods, words, index) do
    index = index || Bands.index(foods)
    families = Enum.group_by(index, fn {_, info} -> info.family end, &elem(&1, 0))

    for word <- words do
      case @groups[plain(word)] do
        nil -> by_family(foods, index, families, word)
        roles -> for {id, info} <- index, info.role in roles, into: MapSet.new(), do: id
      end
    end
  end

  defp by_family(foods, index, families, word) do
    prefix = pattern(word, "\\A")

    kinds =
      for {family, ids} <- families,
          Regex.match?(prefix, plain(to_string(family))),
          id <- ids,
          into: MapSet.new(),
          do: id

    if MapSet.size(kinds) > 0 do
      kinds
    else
      expression = pattern(word, "\\b")

      for {id, food} <- foods,
          Regex.match?(expression, plain("#{food["name"]} #{index[id].label}")),
          into: MapSet.new(),
          do: id
    end
  end

  @doc """
  What the person likes and the menus cannot serve, in words to read before
  accepting the plan: nothing in the catalogue has that name, or the chosen
  shops do not sell it.
  """
  def ungranted(plan, foods) do
    shops = if plan["only_stores"], do: plan["stores"], else: []

    {unknown, known} =
      for word <- plan["favour"] do
        {word, for(id <- named(foods, [word]), Bands.info(foods[id]).eligible, do: foods[id])}
      end
      |> Enum.split_with(fn {_, found} -> found == [] end)

    elsewhere =
      Enum.filter(known, fn {_, found} -> Enum.all?(found, &Stores.outside?(&1, shops)) end)

    Enum.filter(
      [
        unknown != [] &&
          "Nel catalogo non trovo #{spoken(unknown)}: per ora non cambia i menù.",
        elsewhere != [] &&
          "Nei negozi che hai scelto non trovo #{spoken(elsewhere)}. Entra nei menù se ne aggiungi un altro."
      ],
      & &1
    )
  end

  defp spoken(words), do: Enum.map_join(words, " o ", fn {word, _} -> "«#{word}»" end)

  # Singular and plural share the beginning of the word: fungo and funghi.
  defp stems(words) do
    words
    |> plain()
    |> String.split(~r/[^a-z0-9]+/, trim: true)
    |> Enum.map(fn word ->
      if byte_size(word) > 4, do: binary_part(word, 0, byte_size(word) - 1), else: word
    end)
  end

  defp pattern(words, from), do: expression(stems(words), from)

  defp expression(parts, from) do
    source =
      parts
      |> Enum.map_join("[^a-z0-9]+(?:[a-z]{1,4}[^a-z0-9]+)?", &(Regex.escape(&1) <> "[a-z]{0,2}"))

    Regex.compile!(from <> "(?:" <> source <> ")\\b")
  end

  defp plain(text) do
    text
    |> String.downcase()
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{M}/u, "")
  end

  @doc "The energy and protein the plan sets for a day, which can differ from the average."
  def target(body, %Date{} = date) do
    t = body["targets"]
    kcal = Enum.at(body["plan"]["days"] || [], Date.day_of_week(date) - 1) || t["kcal"]
    %{kcal: kcal, protein: t["protein"], salt: t["salt"] || 5, fiber: t["fiber"] || 25}
  end
end
