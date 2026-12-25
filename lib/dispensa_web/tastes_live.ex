defmodule DispensaWeb.TastesLive do
  @moduledoc """
  «I tuoi gusti»: the tastes with a context of `Dispensa.Rules`, the questions that come
  from votes and diary, the sweets and the novelties. Votes and foods to avoid have their own
  pages, and here only a link.

  «Mai» and the pauses change the meals still to eat at once, as a vote of «Mai»
  does. What only weighs waits for the next menus, or for who asks to compose them again.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display, only: [slotname: 1]
  import DispensaWeb.Parts
  alias Dispensa.{Habits, Kitchen, Novelty, Rules, Sweets}
  alias DispensaWeb.{Board, TasteParts}

  # What most people name, before the whole list.
  @common ~w(tofu tempeh verdura legumi zuppa pasta riso frutta yogurt burger)

  @feels [
    {"never", "Mai"},
    {"less", "Meno spesso"},
    {"more", "Più spesso"},
    {"curious", "Mi incuriosisce"},
    {"14", "Pausa 2 settimane"},
    {"30", "Pausa un mese"}
  ]

  @days [
    {"", "Come viene"},
    {"0", "Mai"},
    {"1-2", "1-2 giorni"},
    {"3-4", "3-4 giorni"},
    {"5-7", "Quasi ogni giorno"}
  ]

  @levels [
    {"", "Come viene"},
    {"none", "Nessuna"},
    {"few", "Poche"},
    {"usual", "Un po’ ogni settimana"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    {:ok, Board.open(socket, page_title: "I tuoi gusti", changed: false, draft: %{}, rule: nil)}
  end

  @impl true
  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  @impl true
  def load(socket) do
    %{body: body, recipes: recipes, foods: foods, today: today} = socket.assigns
    votes = body["ratings"] || %{}

    assign(socket,
      rules: Rules.list(body, today),
      refused: Rules.refused(body),
      guesses: Rules.guesses(body, recipes, foods, today),
      sweets: Sweets.get(body),
      novelty: Novelty.get(body),
      judged: Enum.count(body["recipe_ratings"] || %{}, fn {id, _} -> recipes[id] end),
      out: Enum.count(votes, fn {_, vote} -> vote == 1 end),
      liked: Enum.count(votes, fn {_, vote} -> vote >= 4 end),
      avoid: body["plan"]["avoid"] || [],
      told?: told?(body, recipes, foods, today)
    )
  end

  # Without a vote or a logged meal nobody can say what is new.
  defp told?(body, recipes, foods, today) do
    Novelty.get(body) == nil or
      Enum.any?(
        ~w(breakfast dinner),
        &(Habits.build(body, recipes, foods, &1, today).liked != [])
      )
  end

  # ----------------------------------------------------------------- events

  @impl true
  def handle_event(event, params, socket),
    do: {:noreply, act(event, params, socket, socket.assigns)}

  defp act("guess", %{"id" => id, "answer" => answer}, s, a) do
    guess = Enum.find(a.guesses, &(&1["id"] == id))

    cond do
      is_nil(guess) -> s
      answer == "no" -> Board.save(s, Rules.refuse(a.body, guess, a.today))
      true -> s |> write(a, Rules.confirm(a.body, guess, a.today))
    end
  end

  defp act("add", _, s, _), do: assign(s, sheet: "add", draft: %{})

  # The common kinds and the long list are two ways to say one thing: the last touched wins.
  defp act("draft", params, s, a) do
    about =
      case params["_target"] do
        ["other"] -> params["other"]
        ["about"] -> params["about"]
        _ -> a.draft["about"]
      end

    # An input called "form" would hide the property of the page that LiveView reads.
    draft = %{"about" => about, "form" => params["shape"], "slot" => params["slot"]}
    form? = draft["form"] in Rules.forms(about)
    assign(s, draft: if(form?, do: draft, else: Map.delete(draft, "form")))
  end

  defp act("save", %{"feel" => feel}, s, a),
    do: write(s, a, Rules.add(a.body, Map.merge(a.draft, feel(feel)), a.today))

  defp act("rule", %{"id" => id}, s, a) do
    if rule = Enum.find(a.rules, &(&1["id"] == id)),
      do: assign(s, sheet: "rule", rule: rule),
      else: s
  end

  defp act("change", %{"feel" => feel}, s, %{rule: %{} = rule} = a) do
    if Enum.any?(a.rules, &(&1["id"] == rule["id"])) do
      about = Map.take(rule, ~w(about form slot name foods))
      body = Rules.revoke(a.body, rule["id"])
      write(s, a, Rules.add(body, Map.merge(about, feel(feel)), a.today))
    else
      assign(s, sheet: nil)
    end
  end

  defp act("revoke", %{"id" => id}, s, a) do
    Board.save(s, Rules.revoke(a.body, id),
      message: "Tolto. Vale da subito.",
      undo: true,
      assign: [sheet: nil, changed: true]
    )
  end

  # Then the question can come back.
  defp act("again", %{"id" => id}, s, a), do: Board.save(s, Rules.revoke(a.body, id))

  defp act("sweets", params, s, a) do
    body = Sweets.put(a.body, Map.take(params, ~w(days place made)))
    if body == a.body, do: s, else: Board.save(s, body, assign: [changed: true])
  end

  defp act("novelty", %{"level" => level}, s, a) do
    body = Novelty.put(a.body, level)
    if body == a.body, do: s, else: Board.save(s, body, assign: [changed: true])
  end

  defp act("compose", _, s, a) do
    s =
      Board.save(s, Kitchen.restart(a.body, a.today),
        message: "Fatto. Ricompongo i pasti ancora da mangiare, quelli fissati restano.",
        undo: true,
        assign: [changed: false]
      )

    if Board.saved?(s), do: Board.prepare(s, Enum.map(0..6, &Date.add(a.today, &1))), else: s
  end

  defp act(_, _, s, _), do: s

  defp feel(days) when days in ~w(14 30),
    do: %{"feel" => "pause", "days" => String.to_integer(days)}

  defp feel(feel), do: %{"feel" => feel}

  defp write(s, a, {:ok, body}) do
    [rule | _] = body["rules"]
    next = Kitchen.drop_refused(body, a.recipes, a.foods, a.today)
    moved? = next["weeks"] != a.body["weeks"]
    said = "Segnato: #{Rules.name(rule)}, #{TasteParts.feeling(rule)}."

    TasteParts.apply(s, next, if(moved?, do: said <> " Cambio i prossimi piatti.", else: said),
      assign: [sheet: nil, changed: a.changed or not moved?]
    )
  end

  defp write(s, _, {:error, message}), do: put_flash(s, :error, message)

  # ------------------------------------------------------------------ view

  defp kinds, do: Rules.catalogue() |> Map.keys() |> Enum.sort()
  defp others, do: kinds() -- @common
  defp common, do: @common
  defp feels, do: @feels
  defp days, do: @days
  defp levels, do: @levels

  defp now(%{"feel" => "pause"}, _), do: false
  defp now(rule, value), do: rule["feel"] == value

  defp count(1, one, _), do: "1 #{one}"
  defp count(n, _, many), do: "#{n} #{many}"

  defp level_note(nil, _),
    do: "Il menù varia i piatti come sempre, senza contare quanti ne conosci."

  defp level_note(_, false),
    do: "Servono un voto o un pasto segnato: per ora non so che cosa conosci."

  defp level_note("none", _), do: "Solo piatti come quelli che voti bene o segni come mangiati."
  defp level_note("few", _), do: "Circa otto piatti noti su dieci. Gli altri cambiano poco."

  defp level_note("usual", _),
    do: "Circa sei piatti noti su dieci, tre con una variante, uno tutto da scoprire."
end
