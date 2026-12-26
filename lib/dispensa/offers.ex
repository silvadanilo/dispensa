defmodule Dispensa.Offers do
  @moduledoc """
  The dishes a person can choose for one meal, in five lists:

  * `saved`: the dishes that they saved for a meal like this, invented or composed;
  * `home`: everything is at home now, in the quantity that the dish needs;
  * `longer`: the same, but it takes more than the time of the meal;
  * `shop`: something has to be bought;
  * `book`: other dishes with the words that were written, from the reviewed
    recipes and from those of the person.

  Who wants only what is at home sees nothing to buy, in any list. Some products
  can be asked for, by touching them or by writing a few words. Then time is not
  a limit any more: the dish says how long it takes and the person decides. The
  lists follow the stock of the moment, and nothing is saved.
  """
  alias Dispensa.{
    Bands,
    Breakfasts,
    Costs,
    Finder,
    Ideas,
    Invention,
    Kitchen,
    Plan,
    Planner,
    Plates,
    Rules,
    Stock,
    Stores,
    Times,
    Trials
  }

  @main ~w(lunch dinner)
  # More than anyone reads, so that the length of a list is the real number.
  @all 150
  @shop 18
  @book 12
  # Words that join the names of two foods.
  @joining ~w(con alla alle allo agli del della delle dei degli per senza una uno sul sulla)

  @doc """
  `ask` holds `:home` (only what is at home), `:with` (products) and `:query`
  (words). Each dish is `%{meal: _, recipe: _}`, as in `Kitchen.ideas/7`.
  """
  def find(body, date, slot, foods, recipes, today, ask) do
    week = Kitchen.week_id(date)
    day = Date.day_of_week(date) - 1
    limit = Times.limit(Kitchen.meal_mode(body, week, {day, slot}))
    available = for_meal(body, foods, recipes, date, slot, today)
    stock = Stock.with_staples(available)
    words = words(ask.query)
    says = if words == [], do: %{}, else: said(foods)
    free? = ask.with != [] or words != []
    asked? = &asked?(&1, ask.with, words, says)

    shopping? = fn dish ->
      missing = lacking(dish.parts, stock)
      missing != [] and not Enum.any?(missing, &Stores.stock_only?(foods[&1], body["stores"]))
    end

    # A dish has at least one product for each word.
    groups =
      Enum.map(ask.with, &MapSet.new([&1])) ++
        for word <- words do
          for {id, text} <- says, Finder.has?(text, word), into: MapSet.new(), do: id
        end

    searches = [
      home: [home: true, count: @all],
      longer:
        if(is_integer(limit) and not free?,
          do: [home: true, count: @all, minutes: :any, only: &(&1.hands > limit)]
        ),
      shop:
        if(not ask.home,
          do: [count: @shop, only: &(asked?.(&1) and shopping?.(&1))]
        )
    ]

    offers =
      searches
      |> Enum.filter(&elem(&1, 1))
      |> Task.async_stream(
        fn {list, options} ->
          common = [with: groups, minutes: if(free?, do: :any), only: asked?, same: free?]
          options = Keyword.merge(common, options)

          key = Kitchen.key({day, slot})
          # A pantry search can size the serving to what is left. A search
          # with shopping already reserves the locked meals in Menu.
          body =
            if options[:home] && body["stores"]["strict"],
              do: %{body | "stock" => available},
              else: body

          {list, Kitchen.ideas(body, week, key, foods, recipes, today, options)}
        end,
        timeout: :infinity
      )
      |> Enum.into(%{home: [], longer: [], shop: [], book: []}, fn {:ok, list} -> list end)

    # What can be made now is not offered again with a little more of something to
    # buy, unless it takes less time with another product.
    ready = Map.new(offers.home, &{&1.recipe["name"], &1.recipe["total"]})
    again? = &(is_map_key(ready, &1["name"]) and ready[&1["name"]] <= &1["total"])
    offers = %{offers | shop: Enum.reject(offers.shop, &again?.(&1.recipe))}
    kitchen = %{body: body, foods: foods, stock: stock, home: ask.home, date: date, slot: slot}
    parts = &%{name: &1["name"], parts: Map.to_list(&1["items"])}

    # As on the page, with the minutes they took here.
    own = Invention.saved(body)
    own = own |> Map.merge(Map.take(recipes, Map.keys(own))) |> Trials.timed(body)

    saved =
      for dish <- Invention.saved_dishes(body, slot),
          asked?.(parts.(dish)),
          is_nil(Invention.obstacle(dish, kitchen)),
          recipe = own[dish["id"]],
          not Ideas.refused?(body, recipe),
          do: %{meal: saved_meal(dish, recipe), recipe: recipe}

    # A saved dish is among the proposals too: it stays in its own list, unless
    # only a smaller serving can be made now. The same name with other products is
    # that dish when it has to be bought, and another one when it is at home.
    ready =
      for %{recipe: r, meal: meal} <- saved,
          stocked?(meal["items"] || r["items"], stock),
          key <- [r["id"], named(r)],
          into: MapSet.new(),
          do: key

    kept = for %{recipe: r} <- saved, key <- [r["id"], r["name"]], into: MapSet.new(), do: key

    offers =
      Map.new(offers, fn {list, dishes} ->
        same? =
          if list in [:home, :longer],
            do: &(&1["id"] in ready or named(&1) in ready),
            else: &(&1["id"] in kept or &1["name"] in kept)

        {list, Enum.reject(dishes, &same?.(&1.recipe))}
      end)

    offers = Map.put(offers, :saved, saved)

    if words == [] do
      offers
    else
      known = for {_, list} <- offers, idea <- list, into: MapSet.new(), do: idea.recipe["name"]

      book =
        for {id, recipe} <- recipes,
            # A saved dish has its own list, with stricter rules.
            is_nil(recipe["saved"]),
            recipe["name"] not in known,
            servable?(recipe, %{body | "stock" => stock}, {date, slot}, foods),
            asked?.(parts.(recipe)),
            not ask.home or stocked?(recipe["items"], stock),
            do: %{meal: %{"id" => id}, recipe: recipe}

      votes = body["recipe_ratings"] || %{}
      book = Enum.sort_by(book, &{-(votes[&1.recipe["id"]] || 0), &1.recipe["name"]})
      %{offers | book: Enum.take(book, @book)}
    end
  end

  # A composed dish keeps in the calendar the servings it had when it was saved.
  defp saved_meal(dish, %{"template" => name}) when is_binary(name),
    do: %{"id" => dish["id"], "items" => dish["items"]}

  defp saved_meal(dish, _), do: %{"id" => dish["id"]}

  defp named(recipe), do: {recipe["name"], recipe["items"] |> Map.keys() |> Enum.sort()}

  # The rules of the proposals hold for the recipes the person looks for. Their
  # own dishes are free.
  defp servable?(%{"items" => items} = recipe, body, {_, slot} = place, foods)
       when map_size(items) > 0 do
    Enum.all?(items, fn {food, _} -> is_map_key(foods, food) end) and
      (recipe["mode"] == "manual" or
         (slot in (recipe["slots"] || []) and Planner.suggestible?(recipe, foods))) and
      Kitchen.available?(body, recipe, foods, place)
  end

  defp servable?(_, _, _, _), do: false

  @doc "Lowercase words without accents, except those that only join two names."
  def words(query) do
    for word <- Finder.words(query), String.length(word) > 2, word not in @joining, do: word
  end

  defp said(foods) do
    {base_foods, base_said} = base_said()

    if foods === base_foods do
      base_said
    else
      Map.new(foods, fn {id, food} ->
        case Map.fetch(base_foods, id) do
          {:ok, ^food} -> {id, Map.fetch!(base_said, id)}
          _ -> {id, text(food)}
        end
      end)
    end
  end

  defp base_said do
    key = {__MODULE__, :base_said}

    case :persistent_term.get(key, nil) do
      nil ->
        foods = Kitchen.catalog("catalog")
        said = Map.new(foods, fn {id, food} -> {id, text(food)} end)
        pair = {foods, said}
        :persistent_term.put(key, pair)
        pair

      pair ->
        pair
    end
  end

  defp plain(text), do: Finder.plain(text || "")

  # What a product can be called: name, brand, kind.
  defp text(food) do
    info = Bands.info(food)
    # "Per pizza" or a bakery brand like "La Pizza + 1" on focaccia describes
    # a possible use or producer, not a pizza dish.
    words = plain("#{food["name"]} #{food["brand"]}")

    words =
      if info.role in [:bread, :flatbread, :pan_bread, :flour, :ready_sauce, :sauce] and
           not String.contains?(plain(info.label), "pizz"),
         do: String.replace(words, ~r/\b(?:(?:per|pour|for) )?\p{L}*pizz\p{L}*\b/u, ""),
         else: words

    words <> " " <> plain("#{info.label} #{info.family}")
  end

  defp asked?(dish, ids, words, says) do
    name = if words == [], do: "", else: plain(dish.name)

    Enum.all?(ids, &List.keymember?(dish.parts, &1, 0)) and
      Enum.all?(words, fn word ->
        Finder.has?(name, word) or
          Enum.any?(dish.parts, fn {id, _} -> Finder.has?(says[id] || "", word) end)
      end)
  end

  @doc "The stock counted by the person for a meal of that date, without what expires before."
  def counted(body, foods, date, today) do
    hints = Costs.planning(body, foods, Kitchen.week_id(date), today)
    Stock.on_day(body["stock"], Date.day_of_week(date) - 1, hints)
  end

  @doc """
  Stock available per serving for a substitution. For products that cannot
  be bought, reserve the other meals and include a linked, unlogged lunch.
  """
  def for_meal(body, foods, recipes, date, slot, today) do
    stock = counted(body, foods, date, today)

    if body["stores"]["strict"] == true and slot != nil do
      double = Kitchen.replaces_lunch?(body, date, slot)
      selected = if double, do: [{date, slot}, Kitchen.follower(date)], else: [{date, slot}]
      reserved = Kitchen.reserved(body, recipes, today, selected)
      usable = if double, do: counted(body, foods, Date.add(date, 1), today), else: stock

      for {id, qty} <- usable,
          food = foods[id],
          Stores.stock_only?(food, body["stores"]),
          into: stock do
        left = max(qty - (reserved[id] || 0), 0)
        {id, if(double, do: Stock.quantity(left / 2), else: Stock.quantity(left))}
      end
    else
      stock
    end
  end

  @doc "What is at home for a meal of that date: the stock of `counted/4` and the staples."
  def at_home(body, foods, date, today),
    do: Stock.with_staples(counted(body, foods, date, today))

  @doc "Whether all of it is at home."
  def stocked?(items, stock), do: lacking(items, stock) == []

  @doc "The products of a dish that are not at home, or not enough."
  def lacking(items, stock),
    do: for({id, qty} <- items, Stock.quantity(stock[id] || 0) < Stock.quantity(qty), do: id)

  @doc """
  The products at home that can start a dish of this meal: the ones to finish
  first, then the others in the order of the plate.
  """
  def starters(body, foods, slot, soon \\ %{}) do
    stock = body["stock"] || %{}
    avoided = Plan.containing(Map.take(foods, Map.keys(stock)), body["plan"]["avoid"])

    for {id, qty} <- stock,
        qty > 0,
        food = foods[id],
        body["ratings"][id] != 1 and id not in avoided,
        info = Bands.info(food),
        info.eligible and starter?(info, slot) do
      {{not is_map_key(soon, id), Bands.order(info.band), Bands.name(food, info)}, id}
    end
    |> Enum.sort()
    |> Enum.map(&elem(&1, 1))
  end

  defp starter?(%{role: :small_pasta}, slot) when slot in @main, do: true

  defp starter?(info, slot) when slot in @main,
    do: info.band in ~w(P V B U) and Plates.role?(info.role)

  defp starter?(info, _), do: info.role in Breakfasts.roles()

  @doc """
  Why the pantry makes no dish for this meal: `:empty`, `:protein` or `:side` when
  a piece is missing, `:other` when they do not go together or take longer.
  """
  def why_none(body, foods, slot) do
    bands = for id <- starters(body, foods, slot), uniq: true, do: Bands.info(foods[id]).band

    cond do
      not Enum.any?(body["stock"] || %{}, fn {_, qty} -> qty > 0 end) -> :empty
      slot not in @main or "U" in bands -> :other
      "P" not in bands -> :protein
      "V" not in bands and "B" not in bands -> :side
      true -> :other
    end
  end

  @doc """
  The choice of the person that keeps the words of a search out of every dish:
  `:never` for a food they refused, also with a taste of that meal when there is a
  `place`, `{:shops, names}` for one sold only outside
  the shops they allow. Nil when there is no such reason.
  """
  def barred(body, foods, query, place \\ nil) do
    if words(query) != [], do: barring(body, foods, query, said(foods), place)
  end

  defp barring(body, foods, query, says, place) do
    avoided = Plan.containing(foods, body["plan"]["avoid"])
    avoided = if place, do: MapSet.union(avoided, Rules.barred(body, foods, place)), else: avoided
    shops = if body["stores"]["strict"] == true, do: body["stores"]["preferred"], else: []

    # A shop cannot explain an empty search when another word is unknown.
    Enum.reduce_while(words(query), nil, fn word, reason ->
      found =
        for {id, text} <- says,
            Finder.has?(text, word),
            food = foods[id],
            is_nil(food["duplicate_of"]) and Planner.suggestible_food?(id, food) do
          cond do
            body["ratings"][id] == 1 or id in avoided -> :never
            (body["stock"][id] || 0) > 0 -> :free
            Stores.outside?(food, shops) -> {:shops, Stores.outlets(food)}
            true -> :free
          end
        end

      sold =
        for {:shops, names} <- found,
            name <- names,
            name in Stores.retailers(),
            uniq: true,
            do: name

      cond do
        found == [] -> {:halt, nil}
        :free in found -> {:cont, reason}
        Enum.all?(found, &(&1 == :never)) -> {:cont, :never}
        sold == [] -> {:cont, reason}
        true -> {:cont, reason || {:shops, Enum.sort(sold)}}
      end
    end)
  end
end
