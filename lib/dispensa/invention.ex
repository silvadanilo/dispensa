defmodule Dispensa.Invention do
  @moduledoc """
  A short exchange that ends with a dish for one meal: lunch, dinner, breakfast,
  or a snack, which can be the sweet after dinner. The model proposes three at
  once, then the person corrects them in words.

  The model only chooses products from a list and says how to cook them. The list
  holds what the rules of the app allow: vegan, not refused, sold in the shops of
  the person. Energy, proteins and what has to be bought are read from the labels
  and from the pantry, never from the answer. Nothing enters the calendar until
  the person chooses a dish.

  There is one conversation for each kitchen. It is about one meal: another meal
  starts a new one and keeps only the consent. The first thing it holds is how
  long the person has. A dish they like can be saved for another meal: it is a
  recipe of their kitchen, and needs no new request. It remembers the meals it was
  made for, and the menus propose it only there. The dishes that the app composes
  by itself are saved in the same way, with `save_recipe/4`.
  """
  import Dispensa.Talk, only: [valid_text?: 2]

  alias Dispensa.{
    AiClient,
    Bands,
    Barcode,
    Consultation,
    Cookbook,
    Finder,
    Greens,
    Ideas,
    Kitchen,
    Offers,
    Packs,
    Plan,
    Planner,
    Plates,
    Product,
    Rules,
    Season,
    Stock,
    Stores,
    Talk,
    Times,
    Tools,
    Trials
  }

  alias Dispensa.DynamicRecipes.Pantry
  alias Dispensa.Invention.{Checks, Light, Prompt}

  @slots ~w(breakfast lunch snack dinner)
  @main ~w(lunch dinner)
  @light @slots -- @main
  @names %{
    "breakfast" => "colazione",
    "lunch" => "pranzo",
    "snack" => "merenda",
    "dinner" => "cena"
  }
  @history 12
  @max_output 8192
  # Products in a request. The kitchen comes first, then what is worth buying.
  @most 240
  @saved 60
  @unsuitable "Non ho ricevuto piatti adatti."
  # A new request is never automatic: it costs, and the person decides.
  @otherwise "Riprova cambiando la richiesta, oppure tocca «Cambia piatto»: i piatti di quell’elenco li compone l’app, senza AI."

  # The share of each band among the products to buy. Without it a long list of
  # burgers or soups leaves no place for chickpeas. A band with few products
  # leaves its places to the others.
  @share %{"P" => 32, "V" => 24, "B" => 18, "U" => 14, "T" => 12}
  # Longer than any dish of the model, such as beans to soak overnight.
  @longest 240
  # Every kitchen has one oil in the list, and a bottle is not an idea.
  @not_ideas ~w(oil capers mustard ketchup vinegar)a
  # Products for each word of the person, and words that name no food.
  @per_word 8
  @written 48
  @talk ~w(alla alle allo agli anche ancora altra altre altri altro avrei bello bene buona buono
           casa cena come cosa cose cucina della delle dello degli dammi dieci dopo ecco fare
           fresca fresche freschi fresco goloso golosa grammi grande idea idee invece leggera
           leggero magari meno mangiare manca minuti molta molto nella nello niente nuova nuovo
           ogni oggi parti pasto pero piatti piatto piccolo piacciono piace pochi poca poco
           posso pranzo prima primo pronta pronte pronti pronto proponi proponimi proteine
           quale qualche qualcosa quella quello questa questo ricetta saporito secondo semplice
           senza solo sono stasera tanta tanto terzo troppa troppo tutta tutti tutto usare uso
           vegana vegane vegani vegano vegetale vegetali veloce veloci vorrei voglia)

  # Pieces that share one tray: opening it opens all of them.
  @tray ~w(patty strips soy_burger microwave_burger falafel slices)a

  defdelegate available?(), to: AiClient
  def slots, do: @slots

  @doc "The meals that a dish invented for `slot` can be served at."
  def destination(slot) when slot in @main, do: @main
  def destination(slot) when slot in @light, do: [slot]

  @doc "Whether a product can be a piece of a dish for this meal."
  def suits?(_, slot) when slot in @main, do: true
  def suits?(food, _), do: food |> Bands.info() |> Light.usable?()

  # ---------------------------------------------------------------- storage

  defp key(scope), do: "piatto:" <> Consultation.key(scope)

  def load(scope),
    do: Talk.load(key(scope), %{"messages" => [], "for" => nil, "consent_on" => nil})

  def subscribe(scope), do: Talk.subscribe(key(scope))
  def delete(scope), do: Talk.delete(key(scope))

  @doc "The conversation about a meal: the saved one, or a new one for another meal."
  def about(body, date, slot) do
    meal = "#{Date.to_iso8601(date)}/#{slot}"

    if body["for"] == meal,
      do: body,
      else: %{"messages" => [], "for" => meal, "consent_on" => body["consent_on"]}
  end

  @doc "A proposed dish, from the conversation on the server and never from the browser."
  def dish(body, id) do
    Enum.find_value(body["messages"], fn m ->
      Enum.find(m["dishes"] || [], &(&1["id"] == id))
    end)
  end

  @doc "The dish as a recipe of this kitchen. The menus propose it when it is `liked/1`."
  def recipe(dish) do
    seasoning =
      if dish["seasoning"] == [],
        do: [],
        else: ["Ti servono anche: #{listed(dish["seasoning"])}."]

    %{
      "id" => dish["id"],
      "name" => dish["name"],
      "items" => dish["items"],
      "mode" => "manual",
      "invented" => true,
      "slots" => dish["slots"] || @main,
      "pizza" => false,
      "total" => dish["minutes"],
      "steps" => seasoning ++ dish["steps"]
    }
  end

  @doc "Write the dish among the recipes. One that is already there stays as it is."
  def remember(body, dish),
    do: update_in(body["recipes"], &Map.put_new(&1, dish["id"], recipe(dish)))

  @doc "Save a dish for another meal, or say why not."
  def save(body, dish, today) do
    mark(body, dish["id"], today, %{"style" => dish["style"], "why" => dish["why"]}, fn body ->
      remember(body, dish)
    end)
  end

  @doc """
  Save for another meal a recipe that the app composed, with its `"template"`, or
  say why not. The recipe is written with the products it has now: it stays there
  when the generator proposes others, and needs no request. `why` is the reason
  shown to the person, or nil. No meal changes.

  `"items"` are the quantities of the recipe, which the menus fit to the person.
  When the screen showed other ones, they go in `"serving"`: the dish is then
  offered again with those. Saving twice changes nothing.
  """
  def save_recipe(body, recipe, why, today) do
    if complete?(recipe) do
      kept = recipe |> Trials.untimed() |> Map.drop(~w(fit proposed saved why style))
      why = if valid_text?(why, 400), do: why

      mark(body, recipe["id"], today, %{"why" => why, "slots" => recipe["slots"]}, fn body ->
        # What a meal of the calendar already uses stays as it is.
        body
        |> Map.put_new("recipes", %{})
        |> update_in(["recipes", recipe["id"]], &Map.merge(kept, &1 || %{}))
        |> serving(recipe)
      end)
    else
      {:error, "Questo piatto non si può salvare. Aprilo di nuovo e riprova."}
    end
  end

  defp serving(body, %{"id" => id, "serving" => %{} = items}),
    do: put_in(body, ["recipes", id, "serving"], items)

  defp serving(body, _), do: body

  defp complete?(%{"id" => id, "name" => name, "items" => items, "slots" => slots} = recipe)
       when is_binary(id) and is_binary(name) and is_map(items) and is_list(slots) do
    quantities = Map.values(items) ++ Map.values(recipe["serving"] || items)

    map_size(items) > 0 and Enum.all?(quantities, &(is_number(&1) and &1 > 0)) and
      Map.keys(recipe["serving"] || items) == Map.keys(items) and
      slots != [] and slots -- @slots == [] and is_list(recipe["steps"])
  end

  defp complete?(_), do: false

  defp mark(body, id, today, about, write) do
    saved = saved(body)

    cond do
      is_map_key(saved, id) ->
        {:ok, body}

      map_size(saved) >= @saved ->
        {:error, "Hai già #{@saved} piatti salvati. Togline uno per fare posto."}

      true ->
        about = Map.put(about, "saved", Date.to_iso8601(today))
        {:ok, body |> write.() |> update_in(["recipes", id], &Map.merge(&1, about))}
    end
  end

  @doc "Take a dish away from the saved ones. A meal that has it, or a vote, keeps the recipe."
  def unsave(body, id) do
    used? =
      is_map_key(body["recipe_ratings"] || %{}, id) or
        Enum.any?(body["weeks"] || %{}, fn {_, week} ->
          Enum.any?(week["meals"] || %{}, fn {_, m} -> id in [m["id"], m["was"]["id"]] end)
        end)

    update_in(body["recipes"], fn recipes ->
      if used? and is_map_key(recipes, id),
        do: Map.update!(recipes, id, &Map.drop(&1, ~w(saved serving))),
        else: Map.delete(recipes, id)
    end)
  end

  @doc "The saved recipes, by id."
  def saved(body), do: Map.filter(body["recipes"] || %{}, fn {_, r} -> saved?(r) end)
  defp saved?(recipe), do: is_binary(recipe["saved"])

  @doc """
  The dishes that a menu can propose because the person likes them, by id, and the
  votes to weigh them. An invented dish is there when it is voted «Spesso» or
  «Preferito», or saved and not voted yet, which counts as «Spesso». A dish the
  person composed by hand is not: nobody checked it. A technique that also starts
  from the shop, such as a cream, needs only the vote, and so does a real recipe of
  `Dispensa.Cookbook`. The products are checked by
  the planner, as in every proposal, and a dish stays at the meals it is for.

  A saved dish of the generator comes back with its own id, so that the same one
  composed again takes its place and is not a second dish. A plate made of pieces
  gives only its vote: `Dispensa.Menu` composes it again.
  """
  def liked(body) do
    votes = body["recipe_ratings"] || %{}

    chosen =
      for {id, r} <- body["recipes"] || %{},
          invented?(r) or saved?(r) or Pantry.tied?(r) or Cookbook.real?(r),
          vote = votes[id] || if(saved?(r), do: 4),
          vote >= 4,
          not Ideas.refused?(body, r),
          do: {id, r, vote}

    recipes =
      for {id, r, _} <- chosen, r["template"] != "piatto", into: %{} do
        # An idea, a real recipe and an invented dish keep their servings, the
        # others follow the plan as when they are composed.
        own? = invented?(r) or Ideas.idea?(r) or Cookbook.real?(r)
        r = Cookbook.unhurried(r)
        {id, if(own?, do: Map.put(r, "proposed", true), else: r)}
      end

    {recipes, Map.new(chosen, fn {id, _, v} -> {id, v} end)}
  end

  @doc "Whether the assistant invented this dish for the person."
  def invented?(%{"invented" => true}), do: true

  # The dishes chosen before there was a mark have steps and both main meals,
  # those composed by hand have neither.
  def invented?(%{"mode" => "manual", "slots" => @main, "steps" => [_ | _]}), do: true
  def invented?(_), do: false

  @doc """
  The saved recipes as dishes to show, the last saved first. With a slot, only
  those that are for that meal. Each has the meals it is for, in `"slots"`, and
  the minutes that it took here, see `Dispensa.Trials.timed/2`.
  """
  def saved_dishes(body, slot \\ nil) do
    for {id, r} <- body |> saved() |> Trials.timed(body),
        slots = r["slots"] || @main,
        is_nil(slot) or slot in slots do
      dish = %{
        "id" => id,
        # A taste about an idea holds for all its brands.
        "template" => r["template"],
        "name" => r["name"],
        "style" => r["style"],
        "why" => r["why"],
        "items" => r["serving"] || r["items"],
        "seasoning" => [],
        "steps" => r["steps"],
        "minutes" => r["total"],
        "tools" => r["tools"],
        "slots" => slots,
        "at_least" => Cookbook.at_least?(r),
        "link" => r["link"],
        "site" => r["site"]
      }

      {r["saved"], dish}
    end
    |> Enum.sort_by(fn {day, dish} -> {day, dish["name"]} end, :desc)
    |> Enum.map(&elem(&1, 1))
  end

  @doc "The times a person can have for a dish, as in `Dispensa.Times`."
  def times, do: Enum.reject(Times.options(), fn {value, _, _} -> Times.closed?(value) end)

  defp listed(names), do: Enum.join(names, ", ")

  # ----------------------------------------------------------------- answer

  @doc "Ask for the next reply, save it and tell the open pages with `{:invention, version}`."
  def answer(scope, %Talk{} = doc, meal),
    do: Talk.answer(doc, :invention, fn -> reply(scope, doc.body, meal) end)

  @doc """
  The next reply. `meal` describes the kitchen around the meal:

  * `:body`, `:foods`, `:recipes`, `:today`, `:date`, `:slot`;
  * `:meals`: the meals of that day, as in `DispensaWeb.Board.day/2`, and `:eaten`, what
    was already eaten;
  * `:target`: energy and proteins of the day;
  * `:stock`: what is at home for that day, with the staples;
  * `:home`: only what is at home;
  * `:minutes`: how long the person has, or nil without a limit;
  * `:soon`: products to finish first.
  """
  def reply(scope, body, meal) do
    # A dish that is being corrected keeps its products, whatever the time is now.
    named = for m <- body["messages"], d <- m["dishes"] || [], {id, _} <- d["items"], do: id
    said = for %{"role" => "user", "text" => text} <- body["messages"], do: text
    offered = offered(Map.merge(meal, %{named: named, said: said}))
    first? = not Enum.any?(body["messages"], & &1["dishes"])

    with true <- Talk.waiting?(body),
         :ok <- enough(offered, meal.slot),
         {:ok, facts} <- Jason.encode(facts(meal, offered)),
         params = %{
           instructions: Prompt.instructions(meal.slot),
           input: [%{"role" => "user", "content" => facts} | history(body)],
           text: %{format: format(offered, first?, meal.slot)}
         },
         {:ok, data} <- AiClient.invent(scope, params, @max_output),
         {:ok, %{"risposta" => text, "piatti" => list} = answer} when is_list(list) <-
           AiClient.json(data),
         true <- valid_text?(text, 1000) do
      {dishes, reasons} = sort(list, offered, meal)

      cond do
        dishes == [] and (first? or list != []) ->
          {:error, none(reasons, meal)}

        true ->
          message = %{
            "role" => "assistant",
            "text" =>
              if(Checks.animal?(text, offered), do: "Ecco che cosa ti propongo.", else: text),
            "chips" => chips(answer["suggerimenti"], offered)
          }

          message =
            if dishes == [],
              do: message,
              else: Map.merge(message, %{"dishes" => dishes, "limit" => meal.minutes})

          {:ok, Talk.append(body, message)}
      end
    else
      {:error, message} when is_binary(message) -> {:error, message}
      _ -> {:error, @unsuitable}
    end
  end

  # The good dishes, and why the others were dropped.
  defp sort(list, offered, meal) do
    checked =
      for d <- Enum.take(list, 3) do
        with {:ok, dish} <- check(d, offered, meal),
             nil <- obstacle(dish, meal) do
          {:ok, dish}
        else
          {:error, reason} -> reason
          reason -> reason
        end
      end

    {for({:ok, dish} <- checked, do: dish), for(r <- checked, not match?({:ok, _}, r), do: r)}
  end

  # The reason of most dishes is the one to change.
  defp none([], _), do: "#{@unsuitable} #{@otherwise}"

  defp none(reasons, meal) do
    {reason, _} = reasons |> Enum.frequencies() |> Enum.max_by(&elem(&1, 1))
    "#{why(reason, meal)} #{@otherwise}"
  end

  defp why(:time, %{minutes: minutes}) when is_integer(minutes),
    do: "Nessuna delle idee ricevute stava davvero nei #{minutes} minuti che hai."

  defp why(:time, _), do: "Le idee ricevute avevano tempi di cottura impossibili."
  defp why(:amount, _), do: "Le idee ricevute avevano quantità non credibili."
  defp why(:missing, _), do: "Le idee ricevute usavano ingredienti fuori dall’elenco."

  defp why(:shopping, _),
    do: "Per le idee ricevute manca qualcosa in casa o nei tuoi negozi."

  defp why(:refused, _), do: "Le idee ricevute usavano prodotti che hai escluso."

  defp why({:taste, rule}, _),
    do: "Le idee ricevute avevano qualcosa che hai escluso: #{Rules.name(rule)}."

  defp why({:tools, tools}, _),
    do: "Per le idee ricevute serviva quello che non hai: #{Tools.names(tools)}."

  defp why(_, _), do: @unsuitable

  defp enough(offered, slot) do
    if Enum.any?(offered, fn {id, _} -> not Stock.staple?(id) end),
      do: :ok,
      else:
        {:error,
         if(slot in @main,
           do: "In casa non risulta niente da cucinare. Cerca anche cose da comprare.",
           else:
             "In casa non risulta niente di adatto a #{@names[slot]}. Cerca anche cose da comprare."
         )}
  end

  defp history(body) do
    for m <- Enum.take(body["messages"], -@history) do
      content =
        case m["dishes"] do
          [_ | _] = dishes ->
            Jason.encode!(%{
              risposta: m["text"],
              piatti:
                for d <- dishes do
                  %{
                    nome: d["name"],
                    stile: d["style"],
                    ingredienti: d["items"],
                    aromi: d["seasoning"],
                    minuti: d["minutes"]
                  }
                end
            })

          _ ->
            m["text"]
        end

      %{"role" => m["role"], "content" => content}
    end
  end

  defp chips(list, offered) when is_list(list) do
    for(
      text <- list,
      valid_text?(text, 60),
      not Checks.animal?(text, offered),
      do: String.trim(text)
    )
    |> Enum.uniq()
    |> Enum.take(4)
  end

  defp chips(_, _), do: []

  # ------------------------------------------------------------------ check

  # A dish with something wrong is dropped, not repaired: the name and the steps
  # would describe another one.
  defp check(
         %{
           "nome" => name,
           "stile" => style,
           "perche" => why,
           "ingredienti" => [_ | _] = ingredients,
           "aromi" => seasoning,
           "passi" => [_ | _] = steps,
           "minuti" => minutes
         },
         offered,
         meal
       )
       when is_list(seasoning) and minutes in 1..240 do
    items = Enum.reduce_while(ingredients, %{}, &ingredient(&1, &2, offered))
    words = [name | seasoning ++ steps]

    if is_map(items) and map_size(items) <= 12 and valid_text?(name, 100) and
         style in Prompt.styles(meal.slot) and
         length(steps) <= 12 and Enum.all?(words, &valid_text?(&1, 500)) do
      foods = Map.take(offered, Map.keys(items))
      animal? = &Checks.animal?(&1, foods)

      dish = %{
        "id" => Product.uid(),
        "name" => String.trim(name),
        "style" => style,
        "why" => if(valid_text?(why, 400) and not animal?.(why), do: why, else: ""),
        "items" => items,
        "seasoning" => Enum.take(seasoning, 10),
        "steps" => steps,
        "minutes" => minutes,
        "slots" => destination(meal.slot)
      }

      if Enum.any?(words, animal?),
        do: {:error, :other},
        else: with(nil <- Checks.problem(dish, offered, meal.minutes), do: {:ok, dish})
    else
      {:error, :other}
    end
  end

  defp check(_, _, _), do: {:error, :other}

  defp ingredient(%{"codice" => id, "quantita" => q}, items, offered)
       when is_map_key(offered, id) and is_number(q) and q > 0,
       do: {:cont, Map.update(items, id, Product.round_qty(q), &Product.round_qty(&1 + q))}

  defp ingredient(_, _, _), do: {:halt, nil}

  @doc """
  What stays open after the dish and has to be finished soon, as
  `{id, grams}`. Two cans sold together are opened one at a time, two cutlets in
  one tray are not.
  """
  def leftovers(items, foods, stock) do
    for {id, qty} <- items,
        food = foods[id],
        info = Bands.info(food),
        info.perishable,
        size = sealed(food, info),
        is_number(size) and size > 0,
        # A part of a pack may be all there is.
        have = stock[id] || 0,
        used = Stock.quantity(qty / size),
        whole = ceil(used) * size - qty,
        left = if(have >= qty, do: min(whole, have - qty), else: whole),
        left >= size / 10,
        do: {id, Product.round_qty(left)}
  end

  defp sealed(food, info), do: if(info.role in @tray, do: food["pack"], else: info.piece)

  @doc """
  Products opened by a meal of the last two days and not finished: the next dish
  should start from them.
  """
  def opened(body, foods, today) do
    for back <- 0..2,
        date = Date.add(today, -back),
        {key, %{"done" => true, "used" => used}} <- Kitchen.meals(body, Kitchen.week_id(date)),
        String.starts_with?(key, "#{Date.day_of_week(date) - 1}-"),
        {id, _} <- used,
        (body["stock"][id] || 0) > 0,
        food = foods[id],
        info = Bands.info(food),
        info.perishable,
        info.role != :mini_cake or back <= 1,
        size = sealed(food, info),
        is_number(size) and size > 0,
        packs = body["stock"][id] / size,
        abs(packs - round(packs)) > 0.05,
        uniq: true,
        do: id
  end

  # --------------------------------------------------------------- products

  @doc """
  Why a dish proposed some time ago cannot be chosen now, or nil: a vote, a shop
  or the pantry may have changed since. `:gone` when a product left the
  catalogue, `:never` for a dish voted «Mai», `:refused` when the person
  excluded it, `{:tools, ids}` for tools that this kitchen does not have,
  `:shopping` when a missing amount cannot be bought. With `:date` and `:slot` in the
  kitchen, `{:taste, rule}` for a dish that a taste of `Dispensa.Rules` excludes there.
  """
  def obstacle(dish, %{body: body, foods: foods, stock: stock, home: home} = kitchen) do
    known = Map.take(foods, Map.keys(dish["items"]))
    allowed = allowed(body, known)
    missing = Offers.lacking(dish["items"], stock)

    cond do
      body["recipe_ratings"][dish["id"]] == 1 ->
        :never

      map_size(known) < map_size(dish["items"]) ->
        :gone

      not Enum.all?(known, fn {id, food} -> allowed.(id, food, (stock[id] || 0) > 0) end) ->
        :refused

      rule = excluded(body, dish, known, kitchen) ->
        {:taste, rule}

      (tools = Tools.missing(body, dish)) != [] ->
        {:tools, tools}

      Enum.any?(missing, &(home or Stores.stock_only?(known[&1], body["stores"]))) ->
        :shopping

      true ->
        nil
    end
  end

  defp excluded(body, dish, foods, %{date: %Date{} = date, slot: slot}) do
    case Rules.verdict(Rules.active(body, date), dish, dish["items"], slot, foods) do
      {:out, rule} -> rule
      _ -> nil
    end
  end

  defp excluded(_, _, _, _), do: nil

  # The choices of the person, for the list of the model and for the final yes.
  defp allowed(body, foods) do
    avoid = Plan.excluded(foods, body["plan"])

    fn id, food, home? ->
      body["ratings"][id] != 1 and id not in avoid and usable?(id, food, home?) and
        (home? or not Stores.stock_only?(food, body["stores"]))
    end
  end

  @doc """
  The products the model can use, by id. First what is at home, then the dishes
  being corrected, what the person writes, what they love and the Vemondo line.
  The places left are shared among the bands of a plate, in the shops of the
  person: one product for each family, then other kinds of the same family, then
  other brands. Among equals the turn changes with the meal, so that no product
  is left out for good.

  A breakfast or a snack has its own products, see `Dispensa.Invention.Light`,
  shared among kinds such as creams, cereals, breads and fruit. The pasta at home
  is not offered, unless the person writes it.

  Who is in a hurry finds only prepared vegetables, who has time also the fresh
  ones of the month. What the person writes is looked for in every shop, unless
  they buy only in some.
  """
  def offered(%{body: body, foods: foods, stock: stock, home: home} = meal) do
    allowed = allowed(body, foods)
    barred = Rules.barred(body, foods, {meal.date, meal.slot})

    products =
      for {id, food} <- foods,
          {:home, home?} <- [home: (stock[id] || 0) > 0],
          home? or (not home and is_nil(food["duplicate_of"])),
          id not in barred,
          allowed.(id, food, home?),
          do: {id, food, Bands.info(food), home?}

    {at_home, others} =
      Enum.split_with(products, fn {_, _, info, home?} ->
        home? and (meal.slot in @main or Light.usable?(info))
      end)

    turn = &:erlang.phash2({meal.date, meal.slot, &1})
    first = MapSet.new((meal[:named] || []) ++ written(others, meal, turn))
    {asked, others} = Enum.split_with(others, fn {id, _, _, _} -> id in first end)

    {loved, others} =
      others
      |> Enum.filter(fn {_, food, info, home?} -> not home? and near?(food, info, meal) end)
      |> Enum.split_with(fn {id, food, _, _} ->
        (body["ratings"][id] || 0) >= 4 or (meal.slot in @main and vemondo?(food))
      end)

    others = Enum.filter(others, fn {_, food, info, _} -> idea?(food, info, meal) end)

    loved = Enum.sort_by(loved, fn {id, _, _, _} -> {-(body["ratings"][id] || 0), id} end)

    (Enum.sort_by(at_home, &elem(&1, 0)) ++ asked ++ loved ++ in_turn(others, turn, meal.slot))
    |> Enum.take(@most)
    |> Map.new(fn {id, food, _, _} -> {id, food} end)
  end

  # In the shops of the person, right for the meal, and no peeling in a hurry.
  defp near?(food, info, meal) do
    shops = meal.body["stores"]["preferred"] || []
    not Stores.outside?(food, shops) and right?(food, info, meal)
  end

  defp right?(food, info, %{slot: slot} = meal) when slot in @main do
    info.band != "C" and
      not (Greens.kind(food, info) == :fresh and Greens.hurry?(meal.minutes))
  end

  defp right?(_, info, meal), do: Light.suits?(info, meal.slot)

  # Whether a product nobody asked for is worth buying for this dish.
  defp idea?(food, info, meal) do
    info.eligible and piece?(info, meal.slot) and
      Season.in_season?(food, info, meal.date.month) and
      in_time?(food, meal.minutes)
  end

  defp piece?(info, slot) when slot in @main,
    do: Plates.role?(info.role) and info.role not in @not_ideas

  defp piece?(info, slot), do: Light.suits?(info, slot)

  # The minutes of a product are for its usual cut: a cook with less time dices
  # the potatoes. Farro in ten minutes or beans to soak are out of reach.
  @margin 10
  defp in_time?(food, minutes) do
    limit = if is_integer(minutes), do: max(minutes, 15) + @margin, else: @longest
    Checks.cooking_time(food) <= limit
  end

  defp vemondo?(food), do: String.downcase("#{food["brand"]}") =~ "vemondo"

  # The bands, or the kinds of a breakfast, take turns according to their share.
  defp in_turn(products, turn, slot) do
    products
    |> few_brands(turn, slot)
    |> Enum.group_by(fn {_, _, info, _} -> share(info, slot) end)
    |> Enum.flat_map(fn {{kind, share}, list} ->
      list
      |> varied(turn)
      |> Enum.with_index(1)
      |> Enum.map(fn {product, i} -> {i / share, kind, product} end)
    end)
    |> Enum.sort_by(fn {place, kind, _} -> {place, kind} end)
    |> Enum.map(&elem(&1, 2))
  end

  # A shop has ten packs of almonds and three are a choice: the others would only
  # make the request longer. They come in the next days.
  @brands 3
  defp few_brands(products, _, slot) when slot in @main, do: products

  defp few_brands(products, turn, _) do
    for {product, i} <-
          alternate(products, fn {_, _, info, _} -> {info.role, info.label} end, turn),
        i < @brands,
        do: product
  end

  defp share(info, slot) when slot in @main, do: {info.band, @share[info.band]}
  defp share(info, _), do: Light.group(info)

  # Keep loose produce in season available. The many commercial packs of
  # the same vegetable rotate with other families in their band, otherwise
  # potatoes alone can crowd out pasta and grains.
  defp varied(products, turn) do
    {fresh, others} =
      Enum.split_with(products, fn {_, food, info, _} ->
        Greens.kind(food, info) == :fresh and Season.loose?(food, info)
      end)

    {loose, bags} = Enum.split_with(fresh, fn {_, food, info, _} -> Season.loose?(food, info) end)
    family = fn {_, _, info, _} -> info.family end
    known = MapSet.new(loose, family)

    only =
      bags
      |> Enum.reject(&(family.(&1) in known))
      |> Enum.sort_by(fn {id, food, _, _} -> {food["estimated"] == true, turn.(id)} end)
      |> Enum.uniq_by(family)

    fresh = loose ++ only
    others = (bags -- only) ++ others

    others =
      others
      |> alternate(fn {_, _, info, _} -> {info.role, info.label} end, turn)
      |> Enum.group_by(fn {{_, _, info, _}, _} -> info.family end)
      |> Enum.flat_map(fn {family, list} ->
        list
        |> Enum.sort_by(fn {{id, food, _, _}, i} -> {i, food["estimated"] == true, turn.(id)} end)
        |> Enum.with_index(fn {product, _}, i -> {i, turn.(family), product} end)
      end)
      |> Enum.sort_by(fn {i, family, {id, _, _, _}} -> {i, family, id} end)
      |> Enum.map(&elem(&1, 2))

    # Keep a ready option for each type even when many fresh vegetables are in season.
    ready =
      others
      |> Enum.filter(fn {_, food, info, _} -> Greens.kind(food, info) == :prepared end)
      |> Enum.uniq_by(fn {_, _, info, _} -> info.role end)

    ready_ids = MapSet.new(ready, &elem(&1, 0))
    ready ++ Enum.sort_by(fresh, &elem(&1, 0)) ++ Enum.reject(others, &(elem(&1, 0) in ready_ids))
  end

  # Each product with its place among those of the same kind.
  defp alternate(products, kind, turn) do
    products
    |> Enum.group_by(kind)
    |> Enum.flat_map(fn {_, list} ->
      list
      |> Enum.sort_by(fn {id, food, _, _} -> {food["estimated"] == true, turn.(id)} end)
      |> Enum.with_index()
    end)
  end

  # The products named by the person, whatever their shop. The kind of a product
  # counts before its commercial name: «ceci» are chickpeas, then pasta with them.
  defp written(products, meal, turn) do
    shops = meal.body["stores"]["preferred"] || []

    words =
      for text <- Enum.take(meal[:said] || [], -6),
          word <- Finder.words(text),
          String.length(word) > 3,
          word not in @talk,
          uniq: true,
          do: word

    # The last words count more, in a long conversation.
    for word <- Enum.reverse(words),
        root = Finder.stem(word) || word,
        {_, id} <-
          products
          |> Enum.flat_map(fn {id, food, info, _} ->
            kind? = names?("#{info.label} #{info.family}", root)

            if kind? or names?("#{food["name"]} #{food["brand"]}", root),
              do: [{{not kind?, Stores.outside?(food, shops), turn.(id)}, id}],
              else: []
          end)
          |> Enum.sort()
          |> Enum.take(@per_word),
        uniq: true do
      id
    end
    |> Enum.take(@written)
  end

  defp names?(text, root),
    do: Enum.any?(Finder.words(text), &((Finder.stem(&1) || &1) == root))

  # What the person bought and described is in their kitchen, not in the shared
  # catalogue: it can be used, on their request, if the ingredients are written
  # and none is animal.
  defp usable?("my-" <> _, food, home?) do
    home? and food["vegan"] != false and food["verdict"] not in ["blocked", "review"] and
      is_binary(food["ingredients"]) and String.trim(food["ingredients"]) != "" and
      not Barcode.blocked?(food["name"]) and not Barcode.blocked?(food["ingredients"])
  end

  defp usable?(id, food, _), do: Planner.suggestible_food?(id, food)

  # ----------------------------------------------------------------- facts

  @doc """
  Energy and proteins left for this meal: the day without what was eaten, divided
  among the meals still to come. Never less than half of its usual part.
  """
  def goal(meal) do
    shares = shares(meal.body)
    left = for m <- others(meal), not eaten?(m), m.state != :skip, do: m.slot
    share = shares[meal.slot]
    part = share / Enum.sum(for slot <- [meal.slot | left], do: shares[slot])

    Map.new([:kcal, :protein], fn key ->
      rest = (meal.target[key] - meal.eaten[key]) * part
      {key, round(max(rest, meal.target[key] * share / 200))}
    end)
  end

  defp shares(body) do
    shares = body["plan"]["shares"] || %{}
    Map.new(Kitchen.slots(), &{&1, max(shares[&1] || 25, 1)})
  end

  defp others(meal), do: Enum.reject(meal.meals, &(&1.slot == meal.slot))
  defp eaten?(m), do: m.state in [:done, :free]

  defp facts(meal, offered) do
    %{body: body, foods: foods, stock: stock} = meal
    goal = goal(meal)
    first = meal.soon ++ opened(body, foods, meal.today)

    %{
      pasto: @names[meal.slot],
      mese: meal.date.month,
      minuti: meal.minutes || "senza limiti",
      tempo: if(Greens.hurry?(meal.minutes), do: "poco", else: "con calma"),
      obiettivo_del_pasto: %{kcal: goal.kcal, proteine: goal.protein},
      obiettivi_del_giorno: %{
        kcal: round(meal.target.kcal),
        proteine: round(meal.target.protein)
      },
      gia_mangiato:
        for m <- others(meal), eaten?(m) do
          %{pasto: @names[m.slot], che_cosa: m.name, kcal: round(m.totals.kcal)}
        end,
      altri_pasti_previsti:
        for(m <- others(meal), m.state == :planned, do: "#{@names[m.slot]}: #{m.name}"),
      gusti: body["plan"]["favour"] || [],
      da_evitare: body["plan"]["avoid"] || [],
      piatti_amati: loved(body, meal.recipes, meal.slot),
      piatti_recenti: recent(meal),
      piatti_salvati: for(d <- Enum.take(saved_dishes(body, meal.slot), 20), do: d["name"]),
      solo_cose_in_casa: meal.home,
      da_finire_prima: for(id <- Enum.uniq(first), is_map_key(offered, id), do: id),
      porzioni_in_grammi:
        for({id, food} <- offered, rule = Checks.portion(food), into: %{}, do: {id, rule}),
      cottura_obbligatoria:
        for(
          {id, %{"cooked_in_recipe" => true, "label_instructions" => text} = food} <- offered,
          into: %{},
          do: {id, "#{text} Prevedi almeno #{Checks.cooking_time(food)} minuti in tutto."}
        ),
      colonne_dei_prodotti:
        "codice | nome | marca | unità | confezione | pezzo | in casa | dura poco aperto | da usare per intero | verdura | kcal, proteine, carboidrati, grassi, sale per 100",
      prodotti:
        for {id, food} <- Enum.sort_by(offered, fn {id, _} -> {(stock[id] || 0) <= 0, id} end) do
          line(id, food, stock[id] || 0, body)
        end
    }
    |> Map.merge(without(body))
    |> Map.merge(tastes(meal))
  end

  # Only for a kitchen that has some: the words of the rules that hold at this meal.
  defp tastes(meal) do
    case Rules.told(meal.body, {meal.date, meal.slot}) do
      none when none == %{} -> %{}
      told -> %{gusti_di_questo_pasto: told}
    end
  end

  # Only for a kitchen that said so.
  defp without(body) do
    case for({id, false} <- Tools.get(body), do: Tools.name(id)) do
      [] -> %{}
      names -> %{strumenti_che_mancano: names}
    end
  end

  defp line(id, food, have, body) do
    info = Bands.info(food)
    values = for key <- ~w(kcal protein carbs fat salt), do: food[key] || "?"

    [
      id,
      food["name"],
      food["brand"] || "",
      Packs.weight_unit(food),
      food["pack"] || "?",
      Packs.piece(food) || "",
      have,
      if(info.perishable, do: "sì", else: ""),
      if(body["use_whole"][id], do: "sì", else: ""),
      case Greens.kind(food, info) do
        :fresh -> "fresca"
        :prepared -> "pronta"
        nil -> ""
      end,
      Enum.join(values, ", ")
    ]
    |> Enum.join(" | ")
  end

  defp loved(body, recipes, slot) do
    for {id, vote} <- body["recipe_ratings"] || %{},
        vote >= 4,
        recipe = recipes[id],
        slot in (recipe["slots"] || @slots) do
      recipe["name"]
    end
    |> Enum.sort()
    |> Enum.take(12)
  end

  # The yogurt of the morning is not a new idea in the afternoon.
  defp alike(slot), do: if(slot in @main, do: @main, else: @light)

  # What is on the table in the days around this one.
  defp recent(meal) do
    for by <- -4..2,
        date = Date.add(meal.date, by),
        slot <- alike(meal.slot),
        {by, slot} != {0, meal.slot},
        saved =
          Kitchen.meals(meal.body, Kitchen.week_id(date))[
            Kitchen.key({Date.day_of_week(date) - 1, slot})
          ],
        saved["done"] == true or Date.compare(date, meal.today) != :lt,
        name = Kitchen.recipe(saved, meal.recipes)["name"],
        uniq: true,
        do: name
  end

  defp format(offered, first?, slot) do
    text = %{type: "string"}
    texts = %{type: "array", items: text}

    ingredient =
      Plan.object(%{
        "codice" => %{type: "string", enum: Enum.sort(Map.keys(offered))},
        "quantita" => %{type: "number"}
      })

    dish =
      Plan.object(%{
        "nome" => text,
        "stile" => %{type: "string", enum: Prompt.styles(slot)},
        "perche" => text,
        "ingredienti" => %{type: "array", items: ingredient},
        "aromi" => texts,
        "passi" => texts,
        "minuti" => %{type: "integer"}
      })

    least = if first?, do: 3, else: 0

    %{
      type: "json_schema",
      name: "piatti_dispensa",
      strict: true,
      schema:
        Plan.object(%{
          "risposta" => text,
          "piatti" => %{type: "array", items: dish, minItems: least, maxItems: 3},
          "suggerimenti" => texts
        })
    }
  end
end
