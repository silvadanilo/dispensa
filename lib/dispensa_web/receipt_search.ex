defmodule DispensaWeb.ReceiptSearch do
  @moduledoc """
  Short-lived receipt lookups, independent of the stock form. The only
  persistent state is an explicit per-kitchen preference. A result can
  never change the batch, attach an item, or replace an open form.
  """
  import Phoenix.Component, only: [assign: 2, assign: 3]
  import Phoenix.LiveView, only: [start_async: 3, cancel_async: 2]
  alias Dispensa.Stores
  alias Dispensa.Imports.Recovery
  alias DispensaWeb.Auth

  def clear(s) do
    s = if s.assigns[:looking], do: cancel_async(s, s.assigns.looking), else: s
    assign(s, search_id: nil, leads: %{}, looking: nil, failed: false)
  end

  def refresh(s) do
    a = s.assigns

    if a.receipt_scan && a.store in Stores.retailers() do
      search_id = {a.ref, a.store, a.doc.body["receipt_search"] == true}
      s = if a.search_id != search_id, do: clear(s), else: s

      seen = for {_, f} <- a.foods, f["barcode"], into: MapSet.new(), do: f["barcode"]

      leads =
        for {key, info} <- Recovery.plan(a.rows, a.known, a.store, a.public_index, seen),
            into: %{} do
          state = if info.query == [] or elem(search_id, 2) == false, do: :offline, else: :queued
          current = s.assigns.leads[key] || Map.put(info, :state, state)

          {key,
           %{current | drafts: Enum.reject(current.drafts, &MapSet.member?(seen, &1["barcode"]))}}
        end

      s |> assign(search_id: search_id, leads: leads) |> next()
    else
      clear(s)
    end
  end

  def manual(s, key, words) do
    a = s.assigns

    if a.leads[key] && a.doc.body["receipt_search"] == true && words != [] && !a.looking &&
         !a.failed do
      lead = %{a.leads[key] | query: words, terms: words, drafts: [], state: :queued}
      s |> assign(:leads, Map.put(a.leads, key, lead)) |> next()
    else
      s
    end
  end

  defp next(s) do
    a = s.assigns
    row = Enum.find(a.rows, &(get_in(a.leads, [&1.key, :state]) == :queued))

    if !a.looking && !a.failed && row do
      key = row.key
      tag = {:receipt_search, make_ref(), key}
      query = a.leads[key].query
      store = a.store
      scope = a.scope

      s
      |> assign(:looking, tag)
      |> start_async(tag, fn ->
        # A second device might have revoked consent since mount.
        if Dispensa.Kitchen.load(scope).body["receipt_search"] == true,
          do: Recovery.search(store, query),
          else: :disabled
      end)
    else
      s
    end
  end

  def finish(s, {_, _, key} = tag, outcome) do
    a = s.assigns

    cond do
      a.looking != tag ->
        s

      outcome == {:ok, :disabled} || Auth.kitchen(a.session) != {:ok, a.scope} ->
        clear(s)

      true ->
        info = a.leads[key]

        {hits, state} =
          case outcome do
            {:ok, {:ok, results}} -> {results, :done}
            {:ok, {:error, :busy}} -> {[], :queued}
            {:ok, {:error, :rate_limit}} -> {[], :paused}
            _ -> {[], :unavailable}
          end

        leads =
          if info do
            drafts = Recovery.merge(info, a.store, hits, a.foods)
            Map.put(a.leads, key, %{info | drafts: drafts, state: state})
          else
            a.leads
          end

        # No background job or receipt data in a queue. Delay the next
        # search only while this particular preview is still open.
        if state != :paused && Enum.any?(leads, fn {_, i} -> i.state == :queued end) do
          Process.send_after(self(), {:next_search, tag}, 6600)
          assign(s, leads: leads)
        else
          assign(s, leads: leads, looking: nil, failed: state == :paused)
        end
    end
  end

  def resume(s, tag) do
    a = s.assigns

    cond do
      a.looking != tag ->
        s

      Auth.kitchen(a.session) != {:ok, a.scope} ->
        clear(s)

      true ->
        s |> assign(:looking, nil) |> next()
    end
  end
end
