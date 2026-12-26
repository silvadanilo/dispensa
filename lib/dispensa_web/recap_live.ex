defmodule DispensaWeb.RecapLive do
  @moduledoc """
  One week of the diary at a glance, reached from «Tu». It only reads: meals are
  completed on their own pages.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display
  import DispensaWeb.Parts
  import DispensaWeb.RecapParts
  alias Dispensa.Recap
  alias DispensaWeb.{Board, TodayLive}

  # As far back as the day pages go.
  @weeks 52

  @impl true
  def mount(_params, _session, socket),
    do: {:ok, Board.open(socket, page_title: "La tua settimana", asked: nil, recap: nil)}

  @impl true
  def handle_params(params, _uri, socket),
    do: {:noreply, socket |> assign(asked: params["settimana"]) |> Board.reload()}

  @impl true
  def load(socket) do
    a = socket.assigns
    this = Date.beginning_of_week(a.today)

    recap =
      case monday(a.asked, this) do
        nil ->
          Recap.latest(a.body, a.foods, a.recipes, a.today) ||
            Recap.week(a.body, a.foods, a.recipes, this, a.today)

        monday ->
          Recap.week(a.body, a.foods, a.recipes, monday, a.today)
      end

    assign(socket,
      recap: recap,
      previous?: Date.diff(this, recap.monday) < 7 * @weeks,
      gaps: gaps(recap)
    )
  end

  # The Monday of the week asked for. A date to come is this week; nonsense and
  # dates too far back are left to the default.
  defp monday(raw, this) when is_binary(raw) do
    with {:ok, date} <- Date.from_iso8601(raw),
         monday = Date.beginning_of_week(date),
         true <- Date.diff(this, monday) <= 7 * @weeks do
      Enum.min([monday, this], Date)
    else
      _ -> nil
    end
  end

  defp monday(_, _), do: nil

  # The meals without a mark of the days gone by.
  defp gaps(%{logged?: false}), do: []

  defp gaps(recap),
    do: for(d <- recap.days, Date.before?(d.date, recap.today), d.missing != [], do: d)

  # Advice is for next week: it makes no sense on an old one.
  defp advice(%{advice: advice, monday: monday, today: today}) do
    if Date.diff(Date.beginning_of_week(today), monday) <= 7, do: advice
  end

  defp stats(recap) do
    averages(recap.average) ++
      Enum.reject(
        [
          recap.weight && {signed(recap.weight), "di peso di fondo nella settimana"},
          recap.dishes > 0 && {to_string(recap.dishes), dishes_text(recap)},
          recap.extras.count > 0 &&
            {"#{n(recap.extras.kcal)} kcal",
             "di extra, #{count(recap.extras.count, "voce", "voci")}"},
          recap.spent && {Dispensa.Costs.euro(recap.spent), "di spesa, dagli scontrini"}
        ],
        &(!&1)
      )
  end

  defp averages(nil), do: []

  defp averages(a) do
    [
      {"#{n(a.kcal)} kcal", "al giorno, il piano ne prevede #{n(a.target_kcal)}"},
      {"#{n(a.protein)} g", "di proteine al giorno su #{n(a.target_protein)}"},
      {"#{n(a.fiber)} g", "di fibre al giorno, ne servono almeno #{n(a.target_fiber)}"},
      {"#{d(a.salt)} g", salt(a.salt)}
    ]
  end

  # Salt is a soft limit: a figure and its reference, not a fault.
  defp salt(value) when value <= 5, do: "di sale al giorno, il riferimento è 5"

  defp salt(_),
    do: "di sale al giorno. Il riferimento è 5, ma chi si allena può averne bisogno di più"

  defp signed(kg) do
    case d(abs(kg)) do
      0 -> "0 kg"
      value -> "#{if kg < 0, do: "−", else: "+"}#{value} kg"
    end
  end

  defp dishes_text(%{dishes: count, new_dishes: new}) do
    base =
      if count == 1,
        do: "piatto a pranzo e cena",
        else: "piatti diversi a pranzo e cena"

    case new do
      nil -> base
      0 -> "#{base}, tutti già fatti"
      1 -> "#{base}, 1 mai fatto prima"
      _ -> "#{base}, #{new} mai fatti prima"
    end
  end

  defp count(1, one, _), do: "1 #{one}"
  defp count(n, _, many), do: "#{n} #{many}"

  defp meal_text(gap) do
    name = mealname(gap.slot, %{"after_dinner" => gap.after_dinner?})
    if gap.out?, do: "#{name}, fuori", else: name
  end

  @impl true
  def handle_event(_, _, socket), do: {:noreply, socket}
end
