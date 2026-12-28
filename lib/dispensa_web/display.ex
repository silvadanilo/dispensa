defmodule DispensaWeb.Display do
  @moduledoc "Words, dates and numbers written the same way on every screen."
  use Phoenix.Component
  alias Dispensa.{Kitchen, Packs}

  @days ~w(Lunedì Martedì Mercoledì Giovedì Venerdì Sabato Domenica)
  @months ~w(gennaio febbraio marzo aprile maggio giugno luglio agosto settembre ottobre novembre dicembre)
  @slots %{
    "breakfast" => "Colazione",
    "lunch" => "Pranzo",
    "snack" => "Merenda",
    "dinner" => "Cena"
  }
  def to_rome(%DateTime{} = utc) do
    boundary = fn month ->
      last = Date.new!(utc.year, month, 31)
      DateTime.new!(Date.add(last, -rem(Date.day_of_week(last), 7)), ~T[01:00:00])
    end

    offset =
      if DateTime.compare(utc, boundary.(3)) != :lt and
           DateTime.compare(utc, boundary.(10)) == :lt,
         do: 7200,
         else: 3600

    DateTime.add(utc, offset)
  end

  def today_in_rome, do: DateTime.utc_now() |> to_rome() |> DateTime.to_date()

  def format_rome(seconds),
    do: seconds |> DateTime.from_unix!() |> to_rome() |> Calendar.strftime("%d/%m/%Y alle %H:%M")

  @doc "Whole numbers the way they are written in Italian: 2.100."
  def n(value) when is_number(value) do
    value
    |> round()
    |> Integer.to_string()
    |> String.replace(~r/(?<=\d)(?=(\d{3})+$)/, ".")
  end

  def n(_), do: "?"

  @doc "One decimal at most, with a comma: 4,7."
  def d(value, places \\ 1)

  def d(value, places) when is_number(value) do
    value |> Kernel.*(1.0) |> Float.round(places) |> fmt()
  end

  def d(_, _), do: "?"

  @doc "A date as it is said: oggi, domani, giovedì 24 dicembre."
  def said(date, today) do
    case Date.diff(date, today) do
      0 -> "oggi"
      1 -> "domani"
      -1 -> "ieri"
      _ -> "#{String.downcase(dayname(date))} #{date.day}"
    end
  end

  def minutes(nil), do: "?"
  def minutes(total), do: to_string(max(round(total), 1))

  @shares [
    {1 / 6, "un sesto"},
    {1 / 5, "un quinto"},
    {1 / 4, "un quarto"},
    {1 / 3, "un terzo"},
    {1 / 2, :half},
    {2 / 3, "due terzi"},
    {3 / 4, "tre quarti"},
    {3 / 2, :one_and_half}
  ]
  @dry ~w(lasagne cannelloni egg_mix dry_soup soak_soup risotto cornmeal noodle_soup patty_mix popping pasta small_pasta rice slow_grain dry_grain buckwheat couscous dry_split_pulses
          dry_beans dry_lentils split_lentils textured_protein dry_chunks dry_ragu)a
  # A pack of pasta lasts for weeks: its fraction says nothing.
  @weighed @dry ++
             ~w(polenta mash pan_bread oats flakes porridge_mix cereal yeast oil seeds
                      savory_seeds protein_powder peanut nut_spread nuts bread sweet_bread soy_sauce
                      tahini jam cocoa ketchup mustard spice salt dip vinegar syrup coffee infusion)a

  @doc "How much of a product a dish needs: a share of the pack when it helps, always the weight."
  def serving(food, info, qty) do
    weight = stock_weight(tidy(qty), food)
    size = info.piece

    share =
      if is_number(size) and size > 0 and info.role not in @weighed do
        ratio = qty / size
        whole = round(ratio)

        cond do
          whole >= 1 and abs(ratio - whole) < 0.03 ->
            "#{whole} #{piece_word(food, size, whole)}"

          found = Enum.find(@shares, fn {part, _} -> abs(ratio - part) < 0.02 end) ->
            share_words(elem(found, 1), piece_word(food, size, 1))

          true ->
            nil
        end
      end

    cond do
      share ->
        "#{share}, #{weight}"

      info.role in @dry ->
        "#{weight} a secco"

      true ->
        weight
    end
  end

  defp share_words(:half, "pezzo"), do: "mezzo pezzo"
  defp share_words(:half, pack), do: "mezza #{pack}"
  defp share_words(:one_and_half, "pezzo"), do: "un pezzo e mezzo"
  defp share_words(:one_and_half, pack), do: "una #{pack} e mezza"
  defp share_words(words, _), do: words

  defp tidy(q) when q >= 20, do: round(q)
  defp tidy(q), do: Float.round(q * 1.0, 1)

  defp piece_word(food, size, count) do
    {one, many} =
      if food["pack_estimated"] == true or food["pack"] != size,
        do: {"pezzo", "pezzi"},
        else: {"confezione", "confezioni"}

    if count == 1, do: one, else: many
  end

  @doc "Packs counted in halves for the pantry: ½, 1, 1½."
  def halves(quantity, size) when is_number(size) and size > 0 do
    halves = round(quantity / size * 2)

    cond do
      quantity <= 0 -> "0"
      halves == 0 -> "¼"
      rem(halves, 2) == 0 -> to_string(div(halves, 2))
      halves == 1 -> "½"
      true -> "#{div(halves, 2)}½"
    end
  end

  def halves(_, _), do: nil

  @doc "What is left of the ten dollars every account has for the paid requests."
  def budget(scope) do
    case Dispensa.AiAccess.remaining(scope) do
      n when n < 10_000_000 ->
        "quasi 0"

      n ->
        cents = rem(n, 1_000_000_000) |> div(10_000_000) |> to_string()
        "#{div(n, 1_000_000_000)},#{String.pad_leading(cents, 2, "0")}"
    end
  end

  @doc "The name of a shop as it is written in a list."
  def shop_name("Amazon"), do: "Amazon.it"
  def shop_name("Base"), do: "Ovunque"
  def shop_name("Altro"), do: "Altro negozio"
  def shop_name(name), do: name

  @doc "Brand and shops without repetitions: «Bio, Esselunga» sold by Esselunga."
  def brand_and_shops(brand, shops) do
    [brand | shops]
    |> Enum.flat_map(&String.split(&1 || "", ","))
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 in ["", "Generico", "Altro"]))
    |> Enum.uniq_by(&String.downcase/1)
  end

  @pack_suffix ~r/(?:,\s*|\s*\(\s*)(?:\d+\s*[×x]\s*)?\d+(?:[.,]\d+)?\s*(?:g|kg|ml|cl|l|pz|pezzi)(?:\s+sgocciolat[io])?\s*\)?$/iu

  @doc "The product's own name without trailing pack-size details; falls back to Bands.name."
  def label(%{"name" => raw} = food, info) when is_binary(raw) do
    cleaned =
      raw
      |> String.trim()
      |> String.replace(@pack_suffix, "")
      |> String.trim()

    if cleaned == "", do: Dispensa.Bands.name(food, info), else: cleaned
  end

  def label(food, info), do: Dispensa.Bands.name(food, info)

  def dayname(day) when day in 0..6, do: Enum.at(@days, day)
  def dayname(date), do: dayname(Date.day_of_week(date) - 1)
  def short(date), do: String.slice(dayname(date), 0, 3)
  def datelabel(date), do: "#{date.day} #{Enum.at(@months, date.month - 1)}"
  def slotname(slot), do: @slots[slot]

  @doc "The name of a meal of the calendar: a snack can be for after dinner."
  def mealname(slot, meal),
    do: if(Kitchen.after_dinner?(meal), do: "Dopo cena", else: slotname(slot))

  @doc "What to do with an opened pack: an advice, because the catalogue has no date for it."
  def leftover_advice,
    do: "Se riesci usa il resto entro due giorni e controlla sulla confezione quanto dura."

  def fmt(v) when is_number(v) and v == round(v), do: round(v)
  def fmt(v) when is_float(v), do: Float.round(v, 2) |> to_string() |> String.replace(".", ",")
  def fmt(_), do: ""

  @doc "Name of a stock unit in a form. Pieces need their weight to be told apart."
  def stock_unit("base", _, food), do: Packs.weight_unit(food, :long)
  def stock_unit("pack", _, food), do: unit_name("pack", 2, food)

  def stock_unit(unit, size, food),
    do: "#{unit_name(unit, 2, food)} da #{fmt(size)} #{food["unit"]}"

  @doc "Stock counted in packs or pieces when it divides well, always with its weight."
  def stock_text(quantity, food),
    do:
      [stock_count(quantity, food), stock_weight(quantity, food)]
      |> Enum.filter(& &1)
      |> Enum.join(" · ")

  def stock_weight(quantity, food), do: "#{fmt(quantity)} #{Packs.weight_unit(food)}"

  defp stock_count(quantity, food) do
    case Packs.natural(quantity, food) do
      "base" ->
        nil

      unit ->
        count = Packs.count(quantity, unit, food)
        "#{fmt(count)} #{unit_name(unit, count, food)}"
    end
  end

  defp unit_name("pack", n, %{"pack_estimated" => true}), do: unit_name("piece", n, %{})
  defp unit_name("pack", 1, _), do: "confezione"
  defp unit_name("pack", _, _), do: "confezioni"
  defp unit_name("piece", 1, _), do: "pezzo"
  defp unit_name("piece", _, _), do: "pezzi"

  def matches_text?(_, ""), do: true

  def matches_text?(food, query) do
    ingredients = food["ingredients"] || food["preview"]["ingredients"]

    String.contains?(
      String.downcase(
        Enum.join(
          [
            food["name"],
            food["brand"],
            ingredients,
            food["barcode"] | food["article_codes"] || []
          ],
          " "
        )
      ),
      String.downcase(String.trim(query))
    )
  end

  def receipt_details(assigns) do
    ~H"""
    <details class="receipt-details">
      <summary>Formato, valori e fonti</summary>
      <small :if={@item["pack"]}>Formato indicato · {fmt(@item["pack"])} {@item["unit"]}</small>
      <small :if={@item["article_codes"]}>
        Codici articolo {@item["store"]} · {Enum.join(@item["article_codes"], " o ")}
      </small>
      <p :if={@item["preview"]["kcal"]}>
        Per 100 {@item["unit"]} · {fmt(@item["preview"]["kcal"])} kcal
        <small
          :for={
            {k, label, unit} <- [
              {"protein", "Proteine", "g"},
              {"carbs", "Carboidrati", "g"},
              {"fat", "Grassi", "g"} | Dispensa.Nutrients.fields()
            ]
          }
          :if={is_number(@item["preview"][k])}
        >
          {label} · {Dispensa.Nutrients.format(@item["preview"][k])} {unit}
        </small>
      </p>
      <small :for={{name, url} <- @item["sources"] || %{}}>
        <a href={url} target="_blank" rel="noopener noreferrer">{name} ↗</a>
      </small>
    </details>
    """
  end

  def leave_message, do: "Uscire dalla pagina? Le modifiche non salvate andranno perse."
end
