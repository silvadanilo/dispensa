defmodule DispensaWeb.MealParts do
  @moduledoc "What the day and the week say about a meal in the same words."
  use Phoenix.Component
  import DispensaWeb.Display, only: [dayname: 1, said: 2]
  import DispensaWeb.Parts
  alias Dispensa.{Cookbook, Times}

  def meal_text(%{state: :out}), do: "Mangi fuori"
  def meal_text(%{state: :skip}), do: "Non lo fai"
  def meal_text(%{state: :empty}), do: "Da scegliere"
  def meal_text(%{state: :free, name: name}), do: "Al suo posto: #{name || "altro"}"
  def meal_text(%{name: name}), do: name

  @doc "Whether the minutes of a meal are only the least it takes, as for a real recipe."
  def at_least?(%{ready: true}), do: false
  def at_least?(%{recipe: %{} = recipe}), do: Cookbook.at_least?(recipe)
  def at_least?(_), do: false

  def time_text("free"), do: "Ho tempo"
  def time_text("out"), do: "Mangio fuori"
  def time_text("skip"), do: "Lo salto"
  def time_text(minutes), do: "Ho #{minutes} minuti"

  attr :pieces, :list, required: true

  @doc "Cooking required by the label, even when a personal recipe has no directions."
  def cooking_notes(assigns) do
    ~H"""
    <p
      :for={piece <- @pieces}
      :if={Dispensa.Discovery.Screen.requires_cooking?(piece.food)}
      class="note"
    >
      <b>{piece.food["name"]}:</b> {piece.food["label_instructions"] ||
        "Da cuocere prima del consumo."}
    </p>
    """
  end

  attr :recipe, :map, required: true, doc: "a recipe, or a saved dish with its link"

  @doc "The page of the site that a real recipe comes from."
  def original(assigns) do
    ~H"""
    <p :if={match?("https://" <> _, @recipe["link"])} class="original">
      Ricetta originale:
      <a href={@recipe["link"]} target="_blank" rel="noopener noreferrer">{@recipe["site"]}</a>
    </p>
    """
  end

  attr :on, :boolean, required: true

  @doc "On the page of the day and above the dishes to choose: the same setting."
  def home_switch(assigns) do
    ~H"""
    <button
      type="button"
      class="switch"
      role="switch"
      phx-click="home-only"
      aria-checked={to_string(@on)}
    >
      <span><b>Solo quello che ho in casa</b></span><i></i>
    </button>
    """
  end

  attr :date, :any, required: true, doc: "nil to change a whole column of the week"
  attr :today, :any, required: true
  attr :value, :string, default: nil
  attr :scope, :string, required: true
  attr :title, :string, default: "Quanto tempo hai?"

  @doc "The same choice from every screen: how long, and for which days."
  def time_sheet(assigns) do
    ~H"""
    <.sheet id="tempo" title={@title}>
      <div :if={@date} class="toggle full" role="group" aria-label="Per quali giorni">
        <button
          :for={{scope, text} <- scopes(@date, @today)}
          type="button"
          phx-click="time-scope"
          phx-value-scope={scope}
          aria-pressed={to_string(@scope == scope)}
        >
          {text}
        </button>
      </div>
      <div class="options">
        <button
          :for={{value, text, detail} <- Times.options()}
          type="button"
          phx-click="time"
          phx-value-time={value}
          aria-pressed={to_string(@value == value)}
          phx-disable-with="Cerco un piatto…"
        >
          <b>{text}</b><small>{detail}</small>
        </button>
      </div>
      <p class="muted">
        Se il piatto di adesso ci sta, rimane. Altrimenti ne trovo un altro.
      </p>
    </.sheet>
    """
  end

  defp scopes(date, today) do
    once =
      if date == today, do: "Solo oggi", else: date |> said(today) |> String.capitalize()

    [{"once", once}, {"weekday", "Ogni #{String.downcase(dayname(date))}"}, {"always", "Sempre"}]
  end
end
