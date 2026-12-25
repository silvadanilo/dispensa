defmodule DispensaWeb.ToolParts do
  @moduledoc """
  The equipment of the kitchen, said once: the question under a dish that needs a
  tool nobody spoke about, and the three answers in the settings.
  """
  use Phoenix.Component
  alias Dispensa.{Kitchen, Tools}
  alias DispensaWeb.Board

  @states [{"yes", true, "Ce l’ho"}, {"no", false, "Non ce l’ho"}, {"unknown", nil, "Non so"}]

  @doc """
  Save an answer: "yes", "no" or "unknown". Without a tool, the meals still to eat
  that need it are composed again, as after a «Mai».
  """
  def answer(s, %{"id" => id, "has" => has}) do
    a = s.assigns

    with {_, has, _} <- List.keyfind(@states, has, 0),
         true <- is_binary(Tools.name(id)) and has != Tools.get(a.body)[id] do
      put(s, a, Tools.put(a.body, id, has), id)
    else
      _ -> s
    end
  end

  def answer(s, _), do: s

  defp put(s, a, body, id) do
    next = Kitchen.drop_unusable(body, a.recipes, a.today)

    if next["weeks"] == body["weeks"] do
      Board.save(s, body)
    else
      message = "Cambio i prossimi piatti che chiedono #{Tools.the(id)}."
      s = Board.save(s, next, message: message, undo: true)
      if Board.saved?(s), do: Board.prepare(s, for(i <- 0..6, do: Date.add(a.today, i))), else: s
    end
  end

  attr :tool, :string, required: true
  attr :id, :string, default: "proposta", doc: "of the dish that needs it"

  def tool_question(assigns) do
    ~H"""
    <div class="tool-question" role="group" aria-labelledby={"#{@id}-serve"}>
      <p id={"#{@id}-serve"}><b>Ti serve {Tools.the(@tool)}.</b> Ce l’hai?</p>
      <div class="pair">
        <button
          :for={{has, text} <- [{"yes", "Sì"}, {"no", "No"}]}
          type="button"
          class="secondary"
          phx-click="tool"
          phx-value-id={@tool}
          phx-value-has={has}
        >
          {text}
        </button>
      </div>
    </div>
    """
  end

  attr :body, :map, required: true

  def tool_settings(assigns) do
    assigns = assign(assigns, has: Tools.get(assigns.body), states: @states)

    ~H"""
    <section class="block" aria-labelledby="attrezzatura">
      <h2 id="attrezzatura">Attrezzatura</h2>
      <div :for={{id, name, note} <- Tools.all()} class="tool">
        <p id={"tool-#{id}"}><b>{name}</b> <small class="muted">{note}</small></p>
        <div class="toggle full" role="group" aria-labelledby={"tool-#{id}"}>
          <button
            :for={{state, value, text} <- @states}
            type="button"
            phx-click="tool"
            phx-value-id={id}
            phx-value-has={state}
            aria-pressed={to_string(@has[id] == value)}
          >
            {text}
          </button>
        </div>
      </div>
    </section>
    """
  end
end
