defmodule DispensaWeb.Reasons do
  @moduledoc """
  Why a dish is there, in a sentence or two. Every statement comes from data of
  this kitchen: stock, diary, votes, nutrition. When there is nothing worth
  saying, nothing is said.
  """
  import DispensaWeb.Display
  alias Dispensa.{Bands, Intake, Pairings, Stock}
  alias DispensaWeb.Board

  # A few grams less do not send anyone to the shop.
  @enough 0.9

  def about(_, %{state: state}) when state not in [:planned], do: []

  def about(a, meal) do
    [
      ready(meal),
      expiring(a, meal),
      house(a, meal),
      finishes(a, meal),
      missing(a, meal),
      salty(a, meal),
      match(meal),
      leaves(a, meal)
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.take(2)
  end

  defp ready(%{ready: true}), do: "È già pronto: basta scaldarlo."
  defp ready(_), do: nil

  # In time for this meal: what expires before is something to buy again.
  defp expiring(a, meal) do
    hints = Board.hints(a, meal.week)
    [today, date] = for d <- [a.today, a.date], do: Date.diff(d, Date.from_iso8601!(meal.week))

    meal.pieces
    |> Enum.map(&{&1, hints[:expiries][&1.id]})
    |> Enum.filter(fn {_, day} -> is_integer(day) and (day - today) in 0..4 and day >= date end)
    |> Enum.min_by(&elem(&1, 1), fn -> nil end)
    |> case do
      nil -> nil
      {piece, day} when day == today -> "#{name(piece)}: scade oggi."
      {piece, day} when day == today + 1 -> "#{name(piece)}: scade domani."
      {piece, day} -> "#{name(piece)}: scade tra #{day - today} giorni."
    end
  end

  defp house(a, meal) do
    times =
      for {_, %{"meals" => meals}} <- a.body["weeks"],
          {_, %{"done" => true, "id" => id}} <- meals,
          id == meal.meal["id"],
          reduce: 0 do
        n -> n + 1
      end

    vote = a.body["recipe_ratings"][meal.meal["id"]]

    cond do
      times >= 2 -> "Un tuo piatto di casa, già fatto #{times} volte."
      vote == 5 -> "È tra i tuoi preferiti."
      times == 1 -> "L’hai già fatto una volta."
      true -> nil
    end
  end

  # An open pack used up is the kindest thing a menu can do. One that is not
  # enough is something to buy.
  defp finishes(a, meal) do
    open =
      for piece <- meal.pieces,
          stock = a.pantry[piece.id] || 0,
          size = piece.info.piece,
          is_number(size) and stock > 0 and stock < size * 0.95,
          stock <= piece.qty * 1.05 and stock >= piece.qty * @enough,
          do: name(piece)

    case open do
      [] -> nil
      [one] -> "Finisce la confezione aperta: #{String.downcase(one)}."
      _ -> "Finisce #{length(open)} confezioni aperte."
    end
  end

  @doc "The products of a dish that will not be at home that day, or are far too little."
  def gone(a, meal) do
    stock = Stock.with_staples(a.pantry)

    for piece <- meal.pieces,
        (stock[piece.id] || 0) < piece.qty * @enough,
        do: String.downcase(name(piece))
  end

  defp missing(a, meal) do
    case gone(a, meal) do
      [] -> if meal.pieces != [], do: "Hai già tutto in casa."
      # The page says it already, beside the switch.
      _ when a.home -> nil
      [one] -> "Ti manca: #{one}."
      [one, two] -> "Ti mancano: #{one} e #{two}."
      _ -> nil
    end
  end

  defp salty(a, meal) do
    %{value: salt} = Intake.totals(a.foods, meal.items, ["salt"])["salt"]

    if is_number(salt) and salt > 2.5 do
      worst = Enum.max_by(meal.pieces, &((&1.food["salt"] || 0) * &1.qty))
      "Il sale è alto, circa #{d(salt)} g, soprattutto per #{String.downcase(name(worst))}."
    end
  end

  defp match(meal) do
    families =
      for %{info: %{family: family, band: band}} <- meal.pieces,
          band in ~w(P V B) and is_binary(family),
          do: family

    case Pairings.comment(Pairings.table(), families) do
      {:good, a, b} -> "#{capital(a)} e #{b}: un abbinamento riuscito."
      _ -> nil
    end
  end

  defp leaves(a, meal) do
    day = Board.day(a, meal.date)
    rest = day.target.protein - day.eaten.protein - meal.totals.protein

    if rest > 5 and meal.totals.protein >= 0.28 * day.target.protein,
      do: "Porta #{round(meal.totals.protein)} g di proteine: è il pasto che pesa di più."
  end

  defp name(piece), do: label(piece.food, Bands.info(piece.food))
  defp capital(word), do: String.upcase(String.first(word)) <> String.slice(word, 1..-1//1)
end
