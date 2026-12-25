defmodule Dispensa.Trials do
  @moduledoc """
  How a dish came out, said by the person who cooked it. Every answer is
  optional and one tap is enough.

  An answer belongs to one logged meal, by date and slot, and stays in the
  kitchen document under `"trials"`: the result, the texture, the minutes, the
  amount, what was changed and whether they would make it again. With it goes
  the dish as it was that day, its products, doses and steps, so that a later
  change of the catalogue does not rewrite what was tried. Nothing here reaches
  a model, a log or another kitchen, the free text least of all.

  An answer counts only while its meal is logged with that dish. Taking
  «Mangiato» back sets it aside, logging the same dish again finds it.

  No answer excludes a dish: that is what the votes are for.
  """
  alias Dispensa.{Bands, Extras, Ideas, Invention, Kitchen}

  @keep 200
  @text 200
  @longest 1440
  # A dish assembled or warmed up in this time has nothing to tell.
  @quick 5
  # After these questions in a row without an answer, the app stops asking.
  @patience 3
  @slots %{"breakfast" => 0, "lunch" => 1, "snack" => 2, "dinner" => 3}

  @choices [
    {"result", "Com’è andata?",
     [{"good", "Venuto bene"}, {"soso", "Così così"}, {"bad", "Non riuscito"}]},
    {"texture", "Consistenza",
     [
       {"right", "Giusta"},
       {"wet", "Troppo liquida"},
       {"thick", "Troppo densa"},
       {"dry", "Asciutta"},
       {"hard", "Dura"},
       {"soft", "Molle"}
     ]},
    {"time", "Tempo", [{"said", "Come detto"}, {"more", "Di più"}]},
    {"amount", "Quantità", [{"right", "Giusta"}, {"little", "Poca"}, {"much", "Troppa"}]},
    {"again", "Lo rifaresti?", [{"yes", "Sì"}, {"no", "No"}, {"changed", "Con una modifica"}]}
  ]
  @values Map.new(@choices, fn {field, _, options} -> {field, Enum.map(options, &elem(&1, 0))} end)
  @answers Map.keys(@values) ++ ~w(minutes changes)

  @doc "The questions with a closed answer, as `{field, title, [{value, text}]}`."
  def choices, do: @choices

  def text(field, value) do
    with {_, _, options} <- List.keyfind(@choices, field, 0),
         {_, text} <- List.keyfind(options, value, 0),
         do: text
  end

  # ---------------------------------------------------------------- one meal

  @doc """
  Whether somebody cooked for this logged meal, so that it makes sense to ask how
  it came out. A fruit with nuts, a cup or a pack to open are ready in five
  minutes; a second portion was cooked the day before; a meal out has no recipe.
  """
  def prepared?(meal, recipe), do: logged?(meal, recipe) and (stated(recipe) || 0) > @quick

  @doc "Whether the person can still say something about it, even if the app does not ask."
  def open?(meal, recipe) do
    logged?(meal, recipe) and
      ((stated(recipe) || 0) > @quick or map_size(items(meal, recipe)) > 1)
  end

  defp logged?(%{"done" => true} = meal, %{} = recipe),
    do: not Extras.free?(meal) and is_nil(meal["ready"]) and map_size(items(meal, recipe)) > 0

  defp logged?(_, _), do: false

  defp items(meal, recipe), do: meal["items"] || recipe["items"] || %{}

  @doc "What was said about a logged meal, or nil."
  def get(body, date, slot) do
    {_, _, meal} = place(body, date, slot)

    Enum.find(all(body), &(&1["date"] == Date.to_iso8601(date) and &1["slot"] == slot)) ||
      former(meal)
  end

  # The card of an earlier version was written inside the meal.
  @textures %{
    "right" => "right",
    "dry" => "dry",
    "wet" => "wet",
    "firm" => "hard",
    "soft" => "soft"
  }
  defp former(%{"done" => true, "trial" => %{} = card}) do
    texture = if t = @textures[card["texture"]], do: %{"texture" => t}, else: %{}
    minutes = card["total"]

    if is_integer(minutes),
      do: Map.merge(texture, %{"time" => "more", "minutes" => minutes}),
      else: if(texture != %{}, do: texture)
  end

  defp former(_), do: nil

  @doc """
  Write the answers about a logged meal in the place of those before, or say why
  not. No answer at all takes the card away. The same answers change nothing.
  """
  def put(body, date, slot, answers, recipes) when is_map(answers) do
    {week, key, meal} = place(body, date, slot)
    recipe = if is_map(meal), do: Kitchen.recipe(meal, recipes)

    with true <- open?(meal, recipe),
         {:ok, answers} <- clean(answers, stated(recipe)) do
      iso = Date.to_iso8601(date)
      known = Enum.find(all(body), &(&1["date"] == iso and &1["slot"] == slot))
      rest = Enum.reject(stored(body), &(&1["date"] == iso and &1["slot"] == slot))

      # What was tried does not change with a correction.
      dish =
        if known,
          do: Map.drop(known, @answers),
          else: Map.merge(snapshot(meal, recipe), %{"date" => iso, "slot" => slot})

      trials = if answers == %{}, do: rest, else: bounded([Map.merge(dish, answers) | rest])
      body = if is_map(meal["trial"]), do: without_card(body, week, key), else: body

      {:ok,
       body
       |> write(trials)
       |> then(&if(answers == %{}, do: &1, else: listened(&1)))}
    else
      {:error, message} -> {:error, message}
      _ -> {:error, "Questo pasto non è più segnato come mangiato."}
    end
  end

  @doc "Forget what was said about a meal."
  def remove(body, date, slot, recipes), do: put(body, date, slot, %{}, recipes)

  defp without_card(body, week, key),
    do: update_in(body, ["weeks", week, "meals", key], &Map.delete(&1, "trial"))

  defp write(body, []), do: Map.delete(body, "trials")
  defp write(body, trials), do: Map.put(body, "trials", trials)

  defp bounded(trials), do: trials |> Enum.sort_by(&order/1, :desc) |> Enum.take(@keep)
  defp order(trial), do: {trial["date"], @slots[trial["slot"]]}

  defp place(body, date, slot) do
    week = Kitchen.week_id(date)
    key = Kitchen.key({Date.day_of_week(date) - 1, slot})
    {week, key, Kitchen.meals(body, week)[key]}
  end

  defp snapshot(meal, recipe) do
    items = items(meal, recipe)
    steps = recipe["steps"] || []

    %{
      "dish" => meal["id"],
      "template" => recipe["template"],
      "name" => recipe["name"],
      "items" => items,
      "steps" => steps,
      "total" => stated(recipe),
      "version" => version(items, steps)
    }
    |> Map.reject(fn {_, value} -> is_nil(value) end)
  end

  @doc "The same products, doses and steps always give the same mark, whatever their order or format."
  def version(items, steps) do
    doses = items |> Enum.map(fn {id, qty} -> {id, Float.round(qty * 1.0, 2)} end) |> Enum.sort()
    text = Enum.map_join(doses, "|", fn {id, qty} -> "#{id}=#{qty}" end)
    digest = :crypto.hash(:sha256, Enum.join([text | steps || []], "\n"))
    digest |> binary_part(0, 12) |> Base.url_encode64(padding: false)
  end

  defp clean(answers, stated) do
    chosen = for {field, values} <- @values, answers[field] in values, do: {field, answers[field]}
    chosen = Map.new(chosen)
    changes = tidy(answers["changes"])
    chosen = if changes == "", do: chosen, else: Map.put(chosen, "changes", changes)

    case chosen["time"] == "more" && minutes(answers["minutes"]) do
      none when none in [false, nil] ->
        {:ok, chosen}

      :error ->
        {:error, "Scrivi i minuti con un numero intero, per esempio 35."}

      minutes when is_number(stated) and minutes <= stated ->
        {:error,
         "La ricetta dice già #{round(stated)} minuti: scrivine di più o scegli «Come detto»."}

      minutes ->
        {:ok, Map.put(chosen, "minutes", minutes)}
    end
  end

  defp minutes(value) when is_integer(value) and value in 1..@longest, do: value

  defp minutes(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {minutes, ""} when minutes in 1..@longest -> minutes
      :error -> if String.trim(value) == "", do: nil, else: :error
      _ -> :error
    end
  end

  defp minutes(nil), do: nil
  defp minutes(_), do: :error

  defp tidy(text) when is_binary(text) do
    if String.valid?(text),
      do:
        text |> String.replace(~r/[\s\p{Cc}]+/u, " ") |> String.trim() |> String.slice(0, @text),
      else: ""
  end

  defp tidy(_), do: ""

  # ------------------------------------------------------------ the same dish

  defp stored(body) do
    for %{"date" => date, "slot" => slot} = trial <- List.wrap(body["trials"]),
        is_binary(date) and is_map_key(@slots, slot),
        do: trial
  end

  @doc "The answers that count: those whose meal is still logged with the dish they are about."
  def all(body), do: Enum.filter(stored(body), &counts?(body, &1))

  defp counts?(body, %{"date" => iso, "slot" => slot} = trial) do
    with {:ok, date} <- Date.from_iso8601(iso) do
      {week, _, meal} = place(body, date, slot)

      cond do
        is_nil(body["weeks"][week]) -> true
        is_nil(meal) or meal["done"] != true or meal["id"] != trial["dish"] -> false
        # The doses of a dish of the book can change with the book, not the diary.
        true -> is_nil(meal["items"]) or meal["items"] == trial["items"]
      end
    else
      _ -> false
    end
  end

  @doc "The last answer about a dish before that meal, or nil."
  def last(body, dish, date, slot) do
    now = {Date.to_iso8601(date), @slots[slot]}

    body
    |> all()
    |> Enum.filter(&(&1["dish"] == dish and order(&1) < now))
    |> Enum.max_by(&order/1, fn -> nil end)
  end

  @doc "The last answer about every dish, by the id of its recipe."
  def latest(body),
    do: body |> all() |> Enum.sort_by(&order/1) |> Map.new(&{&1["dish"], &1})

  @doc """
  The doses of the last time, when it is worth making them again: they differ
  from those of now, and the person did not say that something was wrong.
  """
  def doses(nil, _), do: nil

  def doses(%{"items" => items} = trial, now) do
    fine? =
      trial["result"] != "bad" and trial["again"] != "no" and
        trial["amount"] in [nil, "right"] and trial["texture"] in [nil, "right"]

    if fine? and items != now and Enum.sort(Map.keys(items)) == Enum.sort(Map.keys(now)),
      do: items
  end

  @doc "Whether the steps are not the ones that were tried."
  def reworded?(trial, recipe), do: trial["steps"] != (recipe["steps"] || [])

  # -------------------------------------------------------------------- time

  @doc """
  The recipes with the minutes that they really took in this kitchen. Only the
  last answer about time counts, only when it is longer, and only for the dish
  with the steps that were tried. The minutes in more are work: nobody said that
  they were waiting. `"stated"` keeps the number of the recipe.
  """
  def timed(recipes, body) do
    slower =
      for trial <- Enum.sort_by(all(body), &order/1),
          trial["time"] == "said" or is_integer(trial["minutes"]),
          into: %{} do
        {trial["dish"], trial}
      end

    for {id, %{"minutes" => minutes, "steps" => steps}} <- slower,
        %{"total" => total} = recipe when is_number(total) <- [recipes[id]],
        minutes > total and (recipe["steps"] || []) == steps,
        reduce: recipes do
      recipes ->
        longer = Map.merge(recipe, %{"total" => minutes, "stated" => total})

        longer =
          if is_number(recipe["hands"]),
            do: Map.put(longer, "hands", recipe["hands"] + minutes - total),
            else: longer

        Map.put(recipes, id, longer)
    end
  end

  @doc "The recipe as it is written, before saving it among those of the kitchen."
  def untimed(%{"stated" => stated, "total" => total} = recipe) do
    recipe = recipe |> Map.delete("stated") |> Map.put("total", stated)

    if is_number(recipe["hands"]),
      do: Map.update!(recipe, "hands", &(&1 - total + stated)),
      else: recipe
  end

  def untimed(recipe), do: recipe

  @doc "The minutes written in the recipe."
  def stated(recipe), do: recipe["stated"] || recipe["total"]

  # -------------------------------------------------------------- the origin

  @doc """
  Who wrote a dish: `:book`, the recipes and the ideas written for the app; `:app`,
  a technique of the app with the products of the moment; `:ai`, invented by the
  assistant; `:own`, put together by the person.
  """
  def origin(recipe) do
    cond do
      Invention.invented?(recipe) -> :ai
      recipe["mode"] == "manual" -> :own
      is_nil(recipe["template"]) -> :book
      Ideas.idea?(recipe) and not Dispensa.Schemes.scheme?(recipe["template"]) -> :book
      true -> :app
    end
  end

  @doc "How many times this kitchen logged a dish, and the last date: `{0, nil}` when never."
  def made(body, dish) do
    for {week, %{"meals" => meals}} <- body["weeks"] || %{},
        {key, %{"id" => ^dish, "done" => true} = meal} <- meals,
        is_nil(meal["ready"]),
        date = Date.add(Date.from_iso8601!(week), String.to_integer(String.first(key))),
        reduce: {0, nil} do
      {times, last} -> {times + 1, if(last && Date.after?(last, date), do: last, else: date)}
    end
  end

  # ------------------------------------------------------------- the question

  @doc """
  Whether to ask after this meal: never twice, never when the person turned it
  off, and not any more after a few questions left without an answer.
  """
  def ask?(body, date, slot) do
    asking(body) == :on and mark(date, slot) not in (body["trial_prompts"]["asked"] || []) and
      is_nil(get(body, date, slot))
  end

  defp mark(date, slot), do: "#{date}/#{slot}"

  @doc "`:on`, `:off` for the choice of the person, `:quiet` when nobody answered."
  def asking(body) do
    prompts = body["trial_prompts"] || %{}

    cond do
      prompts["off"] == true -> :off
      (prompts["ignored"] || 0) >= @patience -> :quiet
      true -> :on
    end
  end

  @doc "Whether this is the last question before the app stops asking."
  def last_call?(body), do: (body["trial_prompts"]["ignored"] || 0) >= @patience

  @doc "Remember that the question is on the page: without an answer it counts as ignored."
  def asked(body, date, slot) do
    prompts = body["trial_prompts"] || %{}

    Map.put(body, "trial_prompts", %{
      "asked" => Enum.take([mark(date, slot) | prompts["asked"] || []], 20),
      "ignored" => (prompts["ignored"] || 0) + 1
    })
  end

  @doc "Turn the question on or off."
  def prompts(body, on?) when is_boolean(on?) do
    asked = Map.take(body["trial_prompts"] || %{}, ["asked"])
    prompts = if on?, do: asked, else: Map.put(asked, "off", true)

    if prompts == %{},
      do: Map.delete(body, "trial_prompts"),
      else: Map.put(body, "trial_prompts", prompts)
  end

  # An answer says that the question is welcome. A choice of the person stays.
  defp listened(%{"trial_prompts" => %{} = prompts} = body),
    do: Map.put(body, "trial_prompts", Map.delete(prompts, "ignored"))

  defp listened(body), do: body

  # -------------------------------------------------------------- suggestions

  @least 2
  @most 3
  # How tofu is worked, from the sentence of the steps that names it. The words
  # are the forms of `Dispensa.Rules`: other foods have none a dish can tell apart.
  @tofu ~w(tofu smoked_tofu)a
  @forms [
    {"cubetti", "a cubetti", ~r/cubett|dadin|dadol|pezzett/u},
    {"sbriciolato", "sbriciolato", ~r/sbriciol|strapazz/u},
    {"fette", "a fette", ~r/\bfett[ae]\b|affett/u},
    {"crema", "in crema", ~r/\bfrull|crema di tofu/u}
  ]
  @wrong %{
    "wet" => "troppo liquida",
    "thick" => "troppo densa",
    "dry" => "asciutta",
    "hard" => "dura",
    "soft" => "molle"
  }

  @doc """
  What the answers could mean for the taste of the person, as guesses to confirm.
  Nothing is a guess after one dish: the same food in the same form must have gone
  wrong in at least two meals, and never well. Of the foods that went wrong
  together only the first of the plate is named, because the answers cannot tell
  them apart. The free text is not read.
  """
  def suggestions(body, foods) do
    facts =
      for trial <- all(body),
          outcome = outcome(trial),
          {food, order} <- main_foods(trial, foods),
          do: {food, order, order(trial), outcome}

    facts
    |> Enum.group_by(&elem(&1, 0))
    |> Enum.filter(fn {_, facts} ->
      length(facts) >= @least and Enum.all?(facts, &(elem(&1, 3) != :good))
    end)
    |> Enum.sort_by(fn {food, facts} -> {-length(facts), elem(hd(facts), 1), food} end)
    |> Enum.uniq_by(fn {_, facts} -> facts |> Enum.map(&elem(&1, 2)) |> Enum.sort() end)
    |> Enum.take(@most)
    |> Enum.map(fn {{word, form}, facts} ->
      %{
        "about" => word,
        "form" => form,
        "slot" => nil,
        "feel" => "less",
        "from" => "guess",
        "because" => because(word, form, Enum.map(facts, &elem(&1, 3)))
      }
    end)
  end

  defp outcome(%{"texture" => texture}) when is_map_key(@wrong, texture), do: {:wrong, texture}
  defp outcome(%{"result" => "bad"}), do: {:wrong, nil}
  defp outcome(%{"result" => "good"}), do: :good
  defp outcome(%{"result" => _}), do: nil
  defp outcome(%{"texture" => "right"}), do: :good
  defp outcome(_), do: nil

  # Proteins, vegetables and bases: a pinch of something is nobody's fault.
  defp main_foods(trial, foods) do
    for {id, _} <- trial["items"] || %{},
        food = foods[id],
        info = Bands.info(food),
        info.band in ~w(P V B) and is_binary(info.family),
        uniq: true,
        do: {{info.family, form(info.role, trial["steps"])}, Bands.order(info.band)}
  end

  defp form(role, steps) when role in @tofu do
    sentences =
      for step <- steps || [],
          sentence <- String.split(String.downcase(step), ~r/[.;]\s*/u),
          sentence =~ "tofu",
          do: sentence

    Enum.find_value(@forms, fn {form, _, words} ->
      if Enum.any?(sentences, &(&1 =~ words)), do: form
    end)
  end

  defp form(_, _), do: nil

  defp because(word, form, outcomes) do
    said = with {_, said, _} <- List.keyfind(@forms, form, 0), do: said
    food = if said, do: "#{word} #{said}", else: word

    textures =
      for {:wrong, texture} <- outcomes, texture, uniq: true, do: @wrong[texture]

    what =
      if textures == [],
        do: "piatto non riuscito",
        else: "consistenza #{textures |> Enum.sort() |> Enum.join(" o ")}"

    "In #{length(outcomes)} pasti con #{food} hai segnato: #{what}."
  end
end
