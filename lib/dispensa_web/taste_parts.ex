defmodule DispensaWeb.TasteParts do
  @moduledoc """
  «Non mi va così», under a dish: what the person does not feel like, at which
  meal and for how long. The answer is a rule of `Dispensa.Rules`. When it is about the
  dish itself, for good and at every meal, it is the vote the dish already has: there is
  one place for each thing.
  """
  use Phoenix.Component
  import DispensaWeb.Display, only: [slotname: 1]
  alias Dispensa.{DynamicRecipes, Kitchen, Rules}
  alias DispensaWeb.Board

  @times [
    {"14", "Pausa 2 settimane"},
    {"30", "Pausa un mese"},
    {"less", "Meno spesso"},
    {"never", "Mai più"}
  ]

  attr :recipe, :map, required: true
  attr :items, :map, required: true
  attr :foods, :map, required: true
  attr :slot, :string, required: true

  def dislike(assigns) do
    assigns =
      assign(assigns,
        times: @times,
        topics: Rules.topics(assigns.recipe, assigns.items, assigns.foods)
      )

    ~H"""
    <form class="dislike" id={"non-va-#{@recipe["id"]}"} phx-submit="dislike">
      <.no_default />
      <input type="hidden" name="dish" value={@recipe["id"]} />
      <fieldset>
        <legend>Che cosa?</legend>
        <div class="chips">
          <label class="chip">
            <input type="radio" name="what" value="dish" checked />Questo piatto
          </label>
          <label :for={{topic, i} <- Enum.with_index(@topics)} class="chip">
            <input type="radio" name="what" value={i} />{Rules.subject(topic)}
          </label>
        </div>
      </fieldset>
      <label class="check">
        <input type="checkbox" name="here" value="yes" /> Solo a {String.downcase(slotname(@slot))}
      </label>
      <fieldset>
        <legend>Per quanto?</legend>
        <div class="answers">
          <button :for={{value, text} <- @times} class="secondary small" name="feel" value={value}>
            {text}
          </button>
        </div>
      </fieldset>
      <p class="muted">
        Lo ritrovi in <.link navigate="/gusti">I tuoi gusti</.link>. Per le allergie usa «Da evitare» nel piano.
      </p>
    </form>
    """
  end

  @doc """
  Goes first in a form where every button is an answer. Enter in a field presses the first
  button that is not disabled: this one, which carries no answer, so nothing is written.
  """
  def no_default(assigns) do
    ~H|<button type="submit" hidden></button>|
  end

  @doc """
  Save the answer about a dish on the page. `dish` holds `:recipe`, `:items`, `:slot`, `:date` and, for a
  meal that is in the calendar, `:pin`. A pause lasts from that day on, so that it always
  covers the dish it was asked for. Nothing happens for a form of another dish.
  """
  def answer(s, %{"dish" => id, "feel" => feel} = params, %{recipe: %{"id" => id}} = dish) do
    a = s.assigns
    slot = if params["here"] == "yes", do: dish.slot
    topic = topic(params["what"], dish, a.foods)

    cond do
      is_nil(topic) or not List.keymember?(@times, feel, 0) -> s
      topic == :dish and is_nil(slot) and feel in ~w(less never) -> vote(s, a, dish, feel)
      true -> rule(s, a, dish, topic, slot, feel)
    end
  end

  def answer(s, _, _), do: s

  defp topic("dish", _, _), do: :dish

  defp topic(index, dish, foods) do
    with true <- is_binary(index),
         {i, ""} when i >= 0 <- Integer.parse(index),
         do: Enum.at(Rules.topics(dish.recipe, dish.items, foods), i),
         else: (_ -> nil)
  end

  defp vote(s, a, %{recipe: recipe} = dish, feel) do
    value = if feel == "never", do: 1, else: 2

    body =
      a.body
      |> DynamicRecipes.remember(recipe)
      |> Kitchen.rating("recipe_ratings", recipe["id"], value, a.recipes, a.today)

    word = if value == 1, do: "Mai", else: "Solo se serve"
    save(s, a, body, "Voto segnato: «#{word}».", dish)
  end

  defp rule(s, a, dish, topic, slot, feel) do
    about = if topic == :dish, do: Rules.dish(dish.recipe, dish.items), else: topic

    timing =
      case feel do
        days when days in ~w(14 30) -> %{"feel" => "pause", "until" => until(a, dish, days)}
        feel -> %{"feel" => feel}
      end

    case Rules.add(a.body, about |> Map.put("slot", slot) |> Map.merge(timing), a.today) do
      {:ok, body} ->
        [rule | _] = body["rules"]
        next = Kitchen.drop_refused(body, a.recipes, a.foods, a.today)
        said = "Segnato: #{Rules.name(rule)}, #{feeling(rule)}."
        save(s, a, next, said, dish)

      {:error, message} ->
        Phoenix.LiveView.put_flash(s, :error, message)
    end
  end

  defp until(%{today: today}, %{date: date}, days) do
    [today, date] |> Enum.max(Date) |> Date.add(String.to_integer(days)) |> Date.to_iso8601()
  end

  @doc "What the person feels, inside a sentence."
  def feeling(rule) do
    <<first::utf8, rest::binary>> = Rules.feeling(rule)
    String.downcase(<<first::utf8>>) <> rest
  end

  defp save(s, a, body, said, dish) do
    note =
      cond do
        body["weeks"] != a.body["weeks"] -> " Cambio i prossimi piatti."
        dish[:pin] -> " Questo pasto l’hai scelto tu, e resta."
        true -> " Vale dai prossimi menù."
      end

    apply(s, body, said <> note, assign: assigns(s))
  end

  # The search of a proposal goes on in its sheet, the one of a meal closes.
  defp assigns(%{assigns: %{found: %{}}}), do: []
  defp assigns(_), do: [sheet: nil]

  @doc """
  Save a kitchen whose tastes changed, and compose the meals that left. `body` comes from
  `Kitchen.drop_refused/4`.
  """
  def apply(s, body, message, options \\ []) do
    changed? = body["weeks"] != s.assigns.body["weeks"]
    s = Board.save(s, body, [message: message, undo: true] ++ options)
    # Only the weeks that have a menu already: the others wait for who opens them.
    weeks = for {week, _} <- s.assigns.body["weeks"], do: Date.from_iso8601!(week)

    if changed? and Board.saved?(s), do: Board.prepare(s, weeks), else: s
  end
end
