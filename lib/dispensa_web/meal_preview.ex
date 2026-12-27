defmodule DispensaWeb.MealPreview do
  @moduledoc "Edits to a single meal preview. No writes to the diary or pantry."
  alias Dispensa.{Extras, Finder, Happened, Packs, Product}
  alias DispensaWeb.{Board, Display}

  # Parser row numbers start at zero. Manual additions have stable negative
  # numbers even when the sentence gets longer.
  defstruct changes: %{}, added: [], removed: [], stock: true

  def put(draft, n, attrs) do
    changes = Map.update(draft.changes, n, attrs, &Map.merge(&1, attrs))
    %{draft | changes: changes}
  end

  def choose(draft, :new, choice) do
    n = -1 - length(draft.added)
    choose(%{draft | added: draft.added ++ [n]}, n, choice)
  end

  def choose(draft, n, choice) do
    %{draft | changes: Map.put(draft.changes, n, %{choice: choice})}
  end

  # Never transfer a correction to the next item merely because it took
  # the same position. Changed quantities and ambiguous duplicates start fresh.
  def reconcile(draft, swaps, old, new) do
    before = unique(old)
    after_edit = Map.new(unique(new))

    pairs = for {key, n} <- before, m = after_edit[key], into: %{}, do: {n, m}
    pairs = Map.merge(pairs, Map.new(draft.added, &{&1, &1}))
    move = fn map -> for {n, v} <- map, m = pairs[n], into: %{}, do: {m, v} end
    removed = for n <- draft.removed, m = pairs[n], do: m
    {%{draft | changes: move.(draft.changes), removed: removed}, move.(swaps)}
  end

  defp unique(rows) do
    rows
    |> Enum.group_by(
      &Map.take(&1, [
        :type,
        :mode,
        :clause,
        :text,
        :food,
        :product_id,
        :name,
        :amount,
        :factor,
        :source,
        :topping
      ])
    )
    |> Enum.flat_map(fn
      {key, [%{n: n}]} -> [{key, n}]
      _ -> []
    end)
  end

  def rows(items, draft, foods, away) do
    manual = if editable?(items), do: Enum.map(draft.added, &%{n: &1, type: :manual}), else: []

    for row <- items ++ manual,
        edit = Map.get(draft.changes, row.n, %{}),
        item = replace(row, edit[:choice], foods, away),
        item.type != :manual,
        not (item.type == :food and item.n in draft.removed) do
      if item.type == :food do
        item |> scale(edit) |> Map.put(:take_stock, draft.stock and Map.get(edit, :stock, true))
      else
        item
      end
    end
  end

  def editable?(items), do: Enum.all?(items, &(&1.type in [:food, :out] or resolvable?(&1)))
  def resolvable?(row), do: row.type == :unknown and !row[:refused] and is_nil(row[:mode])

  def restore(rows) do
    Enum.reduce(rows, %__MODULE__{}, fn row, draft ->
      n = -1 - length(draft.added)
      draft |> choose(:new, {:saved, row}) |> put(n, %{stock: row["take_stock"] != false})
    end)
  end

  defp replace(row, {:saved, entry}, foods, _),
    do: entry |> Dispensa.MealBook.restore(foods) |> Map.put(:n, row.n)

  defp replace(row, nil, _, _), do: row

  defp replace(row, {:common, entry}, _, _),
    do: Map.put(Happened.common_serving(entry), :n, row.n)

  defp replace(row, {:product, id, qty}, foods, away) do
    if food = foods[id] do
      item = Happened.from_label(food, nil, qty) |> Map.put(:n, row.n)
      if away, do: Map.put(%{item | food: nil, qty: nil}, :product_id, id), else: item
    else
      row
    end
  end

  defp scale(item, %{scale: factor} = edit) do
    amount =
      case edit[:measure] || measure(item) do
        {size, unit} -> "#{Display.fmt(size * factor)} #{unit}"
        nil when item.amount in [nil, ""] -> "#{Display.fmt(factor)} porzioni"
        nil when factor == 1 -> item.amount
        nil -> "#{Display.fmt(factor)} × #{item.amount}"
      end

    %{item | factor: item.factor * factor, amount: amount}
    |> Map.put(:adjusted, true)
    |> Map.put(:scale, factor)
  end

  defp scale(item, _), do: item

  defp measure(%{amount: amount}) when is_binary(amount) do
    case Float.parse(String.replace(amount, ",", ".")) do
      {size, " " <> unit} when size > 0 and unit in ["g", "ml"] -> {size, unit}
      _ -> nil
    end
  end

  defp measure(_), do: nil

  # Each unit carries its multiplier relative to the ORIGINAL row, not
  # relative to the last change. Switching units never compounds edits.
  def units(item, food) do
    scale = item[:scale] || 1
    portion = if item.factor > 0, do: [{"portion", "Porzioni", scale / item.factor}]

    cond do
      item.factor <= 0 or item[:serving_size] == 0 ->
        []

      food ->
        size = item.serving_size
        pack = if !food["pack_estimated"], do: food["pack"]
        piece = if pack, do: Packs.piece(food)

        [
          {food["unit"], Packs.weight_unit(food), 1 / size},
          {"portion", "Porzioni", Happened.serving("", food) / size}
        ] ++
          optional("pack", "Confezioni", pack, size) ++ optional("piece", "Pezzi", piece, size)

      item[:serving_unit] ->
        unit = item.serving_unit
        one = scale / item.factor

        [{unit, unit, one / item.serving_size}] ++
          portion ++ optional("piece", "Pezzi", one, item[:pieces])

      size = measure(item) ->
        {qty, unit} = size
        [{unit, unit, scale / qty}] ++ portion

      true ->
        portion
    end
  end

  defp optional(key, label, count, total)
       when is_number(count) and count > 0 and is_number(total) and total > 0,
       do: [{key, label, count / total}]

  defp optional(_, _, _, _), do: []

  def dose(units, unit, value) do
    with {_, _, ratio} <- List.keyfind(units, unit, 0),
         qty when is_number(qty) <- Product.number(value, 0.01, 100_000),
         factor = qty * ratio,
         {base, _, step} = hd(units),
         true <- factor / step <= 100_000 and factor / step >= 0.01 do
      measure = if base in ["g", "ml"], do: {1 / step, base}
      %{scale: factor, step: factor, measure: measure}
    else
      _ -> nil
    end
  end

  def preview(portion, unit, qty) do
    item = portion.item
    {_, _, ratio} = List.keyfind(portion.units, unit, 0)

    qty =
      if unit == portion.unit,
        do: qty,
        else: convert(portion, qty, ratio)

    values =
      if edit = dose(portion.units, unit, qty) do
        Happened.values(%{item | factor: item.factor * edit.scale / (item[:scale] || 1)})
      end

    Map.merge(portion, %{unit: unit, qty: qty, values: values, error: nil})
  end

  defp convert(portion, qty, ratio) do
    case dose(portion.units, portion.unit, qty) do
      nil -> ""
      edit -> Display.fmt(edit.scale / ratio) |> to_string()
    end
  end

  @ingredients %{
    "formagg" => "formaggi",
    "mozzarell" => "mozzarella",
    "gorgonzol" => "gorgonzola",
    "peperoncin" => "peperoncino",
    "pomodor" => "pomodoro",
    "basilic" => "basilico",
    "oli" => "olio",
    "agli" => "aglio",
    "origan" => "origano",
    "verdur" => "verdure",
    "pan" => "pane",
    "pest" => "pesto",
    "pinol" => "pinoli",
    "fagiol" => "fagioli",
    "cec" => "ceci",
    "lenticch" => "lenticchie",
    "legum" => "legumi",
    "ris" => "riso",
    "zucchin" => "zucchine",
    "peperon" => "peperoni",
    "melanzan" => "melanzane",
    "carot" => "carote",
    "broccol" => "broccoli",
    "zuccher" => "zucchero",
    "frutt" => "frutta",
    "banan" => "banana",
    "fragol" => "fragole",
    "mirtill" => "mirtilli",
    "lampon" => "lamponi",
    "mel" => "mela",
    "pesco" => "pesca",
    "kiw" => "kiwi",
    "mang" => "mango",
    "aranc" => "arancia",
    "fungh" => "funghi"
  }
  def included(item) do
    item.includes |> Enum.map(&Map.get(@ingredients, &1, &1)) |> Enum.uniq() |> Enum.join(", ")
  end

  def stock(items, body) do
    {rows, _} =
      Enum.map_reduce(items, body["stock"] || %{}, fn row, stock ->
        id = row[:food]

        if (row.type == :food and id) && (body["stock"][id] || 0) > 0 do
          before = stock[id]

          used =
            if row.take_stock, do: row[:debit] || Product.round_qty(row.qty * row.factor), else: 0

          left = Product.round_qty(max(0, before - used))
          {{row.n, {before, left}}, Map.put(stock, id, left)}
        else
          {nil, stock}
        end
      end)

    rows |> Enum.reject(&is_nil/1) |> Map.new()
  end

  def impact(a, items, date, slot) do
    rows = Enum.filter(items, &(&1.type == :food))

    if rows != [] do
      day = Board.day(a, date)
      total = rows |> Enum.map(&Happened.values/1) |> Extras.total()
      previous = Enum.find(day.meals, &(&1.slot == slot))
      old = if previous, do: previous.totals, else: Extras.total([])
      delta = Map.new(total, fn {key, value} -> {key, value - old[key]} end)

      %{
        total: total,
        previous: previous,
        delta: delta,
        target: day.target,
        planned: Board.plus(day.planned, delta),
        can_adjust:
          date == a.today and length(rows) == length(items) and
            abs(day.planned.kcal + delta.kcal - day.target.kcal) > 0.08 * day.target.kcal and
            Enum.any?(
              day.meals,
              &(&1.slot != slot and &1.state == :planned and not &1.pin and not &1.ready)
            ),
        simple: not Enum.any?(items, &(&1.type in [:eaten, :skip, :out, :time]))
      }
    end
  end

  def search(a, query) do
    query = String.trim(query)
    stock = a.body["stock"] || %{}

    if query == "" do
      recent =
        (a.body["extras"] || %{})
        |> Enum.sort(:desc)
        |> Stream.flat_map(fn {_, rows} -> Enum.reverse(rows) end)
        |> Stream.map(fn row ->
          cond do
            food = a.foods[row["food"]] -> {:product, food}
            row["source"] == "stima" -> common_by_name(row["name"])
            true -> nil
          end
        end)
        |> Stream.reject(&is_nil/1)
        |> Stream.uniq()
        |> Enum.take(6)

      home = for {id, qty} <- stock, qty > 0, food = a.foods[id], do: {:product, food}

      (recent ++ Enum.sort_by(home, fn {_, food} -> food["name"] end))
      |> Enum.uniq()
      |> Enum.take(16)
    else
      words = Finder.words(query)

      common =
        for entry <- Happened.common(),
            words != [],
            Enum.all?(words, &Finder.has?(Finder.plain(entry["name"]), &1)),
            do: {:common, entry}

      products =
        Finder.search(a.foods, query,
          stock: stock,
          preferred: a.body["stores"]["preferred"],
          exact_codes: true,
          limit: 18
        )

      Enum.take(common, 8) ++ Enum.map(products, &{:product, &1})
    end
  end

  defp common_by_name(name) do
    if entry = Enum.find(Happened.common(), &(&1["name"] == name)), do: {:common, entry}
  end
end
