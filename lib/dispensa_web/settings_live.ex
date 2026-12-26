defmodule DispensaWeb.SettingsLive do
  @moduledoc """
  What the person sets once: shops, two habits, the dishes already judged, the
  key of the assistant, invitations. Every tap is saved, menus change only on
  request.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display, only: [budget: 1]
  import DispensaWeb.Parts
  alias Dispensa.{AiAccess, AiClient, Cookbook, Discovery, Kitchen, Pairings, Plan, Stores}
  alias Dispensa.Discovery.Roles
  alias DispensaWeb.{Auth, Board, MeLive, ToolParts, TrialParts}

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     Board.open(socket,
       page_title: "Impostazioni",
       view: nil,
       first_shops: nil,
       all_shops: false,
       changed: false,
       dish: nil,
       ai: AiClient.available?(),
       waiting: [],
       judging: false,
       env_key: AiAccess.environment?(),
       real: length(Cookbook.all())
     )
     |> allow_upload(:cookbook,
       accept: ~w(.json),
       auto_upload: true,
       max_entries: 1,
       max_file_size: 4_000_000,
       progress: &upload/3
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    view = if params["apri"] in ~w(negozi cucina), do: params["apri"]
    socket = assign(socket, view: view, page_title: title(view))

    {:noreply,
     if(params["apri"] == "piatti",
       do: assign(socket, sheet: if(socket.assigns.judged != [], do: "dishes")),
       else: socket
     )}
  end

  defp title("negozi"), do: "I tuoi negozi"
  defp title("cucina"), do: "La tua cucina"
  defp title(_), do: "Impostazioni"

  # ------------------------------------------------------------------ load

  @impl true
  def load(socket) do
    a = socket.assigns
    prefs = a.body["stores"]
    counts = Stores.counts(a.foods)

    # Shops with products first: they are the ones that change a menu.
    {known, other} =
      Enum.split_with(Stores.retailers(), &(is_map_key(counts, &1) or &1 in prefs["preferred"]))

    # The chosen shops come first. The order is the one of the arrival, so that
    # a chip does not jump away under the finger.
    first = a[:first_shops] || prefs["preferred"]
    known = Enum.sort_by(known, &(&1 not in first))

    judged =
      for {id, vote} <- a.body["recipe_ratings"], recipe = a.recipes[id] do
        %{id: id, name: recipe["name"], vote: vote}
      end

    assign(socket,
      ready: Plan.ready?(a.body),
      prefs: prefs,
      first_shops: first,
      counts: counts,
      known: known,
      other: other,
      judged: Enum.sort_by(judged, &{-&1.vote, String.downcase(&1.name)})
    )
  end

  # ----------------------------------------------------------------- events

  @impl true
  def handle_event(event, params, socket),
    do: {:noreply, act(event, params, socket, socket.assigns)}

  defp act("shop", %{"name" => name}, s, a) do
    chosen = a.prefs["preferred"]
    chosen = if name in chosen, do: List.delete(chosen, name), else: [name | chosen]
    # The exclusive filter makes no sense without a shop.
    shops(s, a, chosen, a.prefs["strict"] and chosen != [])
  end

  defp act("only-shops", _, s, a),
    do: shops(s, a, a.prefs["preferred"], not a.prefs["strict"])

  defp act("all-shops", _, s, _), do: assign(s, all_shops: true)

  defp act("habit", %{"name" => name}, s, a) when name in ~w(pizza gluten) do
    targets = Map.put(a.body["targets"], name, not habit?(a.body, name))
    Board.save(s, Map.put(a.body, "targets", targets), assign: [changed: true])
  end

  defp act("trial-prompts", _, s, a), do: TrialParts.prompts(s, a)

  defp act("tool", params, s, _), do: ToolParts.answer(s, params)

  # The menus follow at once only if the person asks: a shopping list may be
  # half done already.
  defp act("compose", _, s, a) do
    s =
      Board.save(s, Kitchen.restart(a.body, a.today),
        message: "Fatto. Ricompongo i pasti ancora da mangiare, quelli fissati restano.",
        undo: true,
        assign: [changed: false]
      )

    if Board.saved?(s), do: Board.prepare(s, Enum.map(0..6, &Date.add(a.today, &1))), else: s
  end

  defp act("dish", %{"id" => id}, s, a),
    do: if(a.recipes[id], do: assign(s, sheet: "dish", dish: id), else: s)

  defp act("rate", %{"field" => "recipe_ratings", "id" => id, "vote" => vote}, s, a) do
    with %{} <- a.recipes[id], {vote, ""} when vote in 0..5 <- Integer.parse(to_string(vote)) do
      body = Kitchen.rating(a.body, "recipe_ratings", id, vote, a.recipes, a.today)
      s |> Board.save(body) |> Board.prepare([a.today])
    else
      _ -> s
    end
  end

  defp act("sheet", %{"name" => "key"}, s, %{scope: :home} = a),
    do: assign(s, sheet: "key", waiting: waiting(a.foods))

  # New products are studied at night. Whoever cannot wait asks now.
  defp act("judge", _, s, %{scope: :home, ai: true, judging: false}) do
    s |> assign(judging: true) |> start_async(:judge, &Pairings.Refresh.catch_up/0)
  end

  defp act("sheet", %{"name" => "cookbook"}, s, %{scope: :home}),
    do: assign(s, sheet: "cookbook")

  defp act("cookbook", _, s, a) do
    wrong =
      Enum.filter(a.uploads.cookbook.entries, &(upload_errors(a.uploads.cookbook, &1) != []))

    Enum.reduce(wrong, s, fn entry, s ->
      s
      |> cancel_upload(:cookbook, entry.ref)
      |> put_flash(:error, "Scegli un file .json di massimo 4 MB.")
    end)
  end

  defp act("sheet", %{"name" => name}, s, _) when name in ~w(dishes how key),
    do: assign(s, sheet: name)

  defp act(_, _, s, _), do: s

  # The list is shared by all the kitchens: only the owner changes it.
  defp upload(:cookbook, %{done?: false}, s), do: {:noreply, s}

  defp upload(:cookbook, entry, s) do
    if s.assigns.scope == :home and Auth.session_alive?(s.assigns.auth) do
      text = consume_uploaded_entry(s, entry, fn %{path: path} -> {:ok, File.read!(path)} end)

      case Cookbook.replace(text) do
        {:ok, count} ->
          {:noreply,
           s
           |> assign(real: length(Cookbook.all()), sheet: nil)
           |> put_flash(:info, "Elenco caricato: #{count(count, "ricetta", "ricette")}.")}

        {:error, message} ->
          {:noreply, put_flash(s, :error, message)}
      end
    else
      {:noreply, cancel_upload(s, :cookbook, entry.ref)}
    end
  end

  @impl true
  def handle_async(:judge, result, s) do
    s = assign(s, judging: false, waiting: waiting(Discovery.current().foods))

    {:noreply,
     case result do
       {:ok, {:ok, 0, 0}} ->
         put_flash(s, :info, "Nessuna novità da aggiungere.")

       {:ok, {:ok, products, pairs}} ->
         put_flash(s, :info, "#{learned(products, pairs)}. Valgono dal prossimo menù.")

       {:ok, :off} ->
         put_flash(s, :error, "Prima apri la consulenza e accetta l’uso di OpenAI.")

       {:ok, {:error, message}} ->
         put_flash(s, :error, message)

       {:exit, _} ->
         put_flash(s, :error, "Non ci sono riuscito. Riprova più tardi.")
     end}
  end

  # What the nightly job still has to study, in words.
  defp waiting(foods) do
    products = for food <- Roles.pending(foods), do: food["name"]
    kinds = for {family, _, _} <- Pairings.Refresh.pending(foods), do: family
    Enum.take(products ++ kinds, 12)
  end

  defp learned(products, pairs) do
    [
      products > 0 && count(products, "prodotto riconosciuto", "prodotti riconosciuti"),
      pairs > 0 && count(pairs, "abbinamento aggiunto", "abbinamenti aggiunti")
    ]
    |> Enum.filter(& &1)
    |> Enum.join(", ")
  end

  defp shops(s, a, chosen, strict) do
    params = %{"stores" => chosen, "strict" => if(strict, do: "yes")}

    case Stores.parse(params) do
      {:ok, prefs} ->
        body = a.body |> Map.put("stores", prefs) |> follow_plan(prefs)
        Board.save(s, body, assign: [changed: true])

      {:error, message} ->
        put_flash(s, :error, message)
    end
  end

  # The card of the plan shows the shops too: the two always say the same.
  defp follow_plan(%{"plan" => %{} = plan} = body, prefs) do
    plan = Map.merge(plan, %{"stores" => prefs["preferred"], "only_stores" => prefs["strict"]})
    Map.put(body, "plan", plan)
  end

  defp follow_plan(body, _), do: body

  # ------------------------------------------------------------------ view

  defp habit?(body, "gluten"), do: Map.get(body["targets"], "gluten", true) == true
  defp habit?(body, name), do: body["targets"][name] == true

  defp count(1, one, _), do: "1 #{one}"
  defp count(n, _, many), do: "#{n} #{many}"
end
