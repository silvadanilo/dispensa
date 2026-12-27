defmodule DispensaWeb.ShopExtras do
  @moduledoc """
  Two sections of the shopping page: the one product worth trying this week, from
  `Dispensa.Alternatives` or else `Dispensa.Swaps`, and the single foods that
  open the most real recipes, from `Dispensa.Cookbook.unlocks/5`.
  """
  use Phoenix.Component

  import DispensaWeb.Display
  import DispensaWeb.Parts
  alias Dispensa.{Bands, Stores}

  @fields %{
    "protein" => {"proteine", "g"},
    "fiber" => {"fibre", "g"},
    "salt" => {"sale", "g"},
    "kcal" => {"calorie", "kcal"}
  }
  # How many recipes are listed under a food.
  @listed 5

  attr :offer, :map, default: nil
  attr :foods, :map, required: true
  attr :preferred, :list, default: []

  def weekly(%{offer: nil} = assigns), do: ~H""

  def weekly(assigns) do
    ~H"""
    <section class="block colour swap" data-band="T">
      <%= if @offer.kind in [:better, :change] do %>
        <p><b>{title(@offer, @foods)}</b></p>
        <h2>{name(@foods, @offer.new)}</h2>
        <p>{origin(@foods[@offer.new], @preferred)}</p>
        <p :if={@offer.gains != []}>{sentence(@offer.gains, @foods[@offer.new]["unit"])}</p>
        <p :if={@offer.losses != []}>
          In cambio: {changes(@offer.losses, @foods[@offer.new]["unit"])}.
        </p>
        <p :if={@offer.dish}>Per esempio in: {@offer.dish}.</p>
      <% else %>
        <p><b>Lo scambio della settimana</b></p>
        <h2>{swap_title(@offer, @foods)}</h2>
        <p>{reason(@offer)}</p>
      <% end %>
      <div class="pair">
        <button
          type="button"
          class="primary small"
          phx-click="swap"
          phx-value-answer="yes"
          phx-disable-with="Un momento…"
        >
          Provo
        </button>
        <button type="button" class="secondary small" phx-click="swap" phx-value-answer="no">
          No, grazie
        </button>
      </div>
    </section>
    """
  end

  attr :rows, :list, default: []

  def unlocks(assigns) do
    ~H"""
    <section :if={@rows != []} id="sblocca" aria-label="Ti manca una cosa sola">
      <h2 class="section-title plain">Ti manca una cosa sola</h2>
      <div :for={row <- @rows} id={"sblocca-#{row.food["id"]}"}>
        <div class="row">
          <.pack info={Bands.info(row.food)} />
          <span class="text">
            <b>{label(row.food, Bands.info(row.food))}</b>
            <small>{unlocked(row)}</small>
          </span>
          <button
            type="button"
            class="round"
            phx-click="list-add"
            phx-value-id={row.food["id"]}
            aria-label={"Aggiungi #{label(row.food, Bands.info(row.food))} alla lista"}
          >
            <.icon name="plus" />
          </button>
        </div>
        <details class="pad">
          <summary>Vedi le ricette</summary>
          <p :for={recipe <- Enum.take(row.recipes, listed())}>
            <a href={recipe.url} target="_blank" rel="noopener noreferrer">{recipe.title}</a>
            <small class="muted">{recipe.site}</small>
          </p>
        </details>
      </div>
    </section>
    """
  end

  defp listed, do: @listed

  defp unlocked(row) do
    titles = row.recipes |> Enum.take(2) |> Enum.map_join(", ", & &1.title)
    count = if row.count == 1, do: "una ricetta", else: "#{row.count} ricette"
    "Sblocca #{count}: #{titles}"
  end

  # -------------------------------------------------------------- the offer

  defp name(foods, id), do: label(foods[id], Bands.info(foods[id]))

  defp title(%{kind: :better, old: old}, foods),
    do: "Da provare al posto di #{String.downcase(name(foods, old))}"

  defp title(_, _), do: "Per cambiare, ogni tanto"

  defp origin(food, preferred) do
    shop = Stores.shop(food, preferred)
    shops = if shop in [nil, "Altro"], do: [], else: [shop_name(shop)]
    Enum.join(brand_and_shops(food["brand"], shops) ++ kept(Dispensa.Storage.of(food)), ", ")
  end

  defp kept(:frozen), do: ["surgelato"]
  defp kept(:fridge), do: ["si conserva in frigo"]
  defp kept(_), do: []

  # «Sale da 0,61 a 0,37 g, fibre da 0,7 a 3 g per 100 g.»
  defp sentence(values, unit) do
    <<first::utf8, rest::binary>> = changes(values, unit)
    String.upcase(<<first::utf8>>) <> rest <> "."
  end

  defp changes(values, unit) do
    list =
      Enum.map_join(values, ", ", fn {key, before, now} ->
        {word, measure} = @fields[key]
        "#{word} da #{figure(before)} a #{figure(now)} #{measure}"
      end)

    "#{list} per 100 #{unit}"
  end

  defp figure(value), do: d(value, 2)

  # -------------------------------------------------------------- the swap

  # Two brands of the same thing are told apart by the brand.
  defp swap_title(swap, foods) do
    [new, old] = for id <- [swap.new, swap.old], do: name(foods, id)

    if String.downcase(new) == String.downcase(old),
      do: "#{new} #{foods[swap.new]["brand"]} al posto di #{foods[swap.old]["brand"]}",
      else: "#{new} al posto di #{String.downcase(old)}"
  end

  defp reason(%{kind: :salt} = swap) do
    under = if swap.before >= 5 and swap.after < 5, do: ", sotto i 5 consigliati", else: ""
    "Il sale scende da #{d(swap.before)} a #{d(swap.after)} g al giorno#{under}."
  end

  defp reason(%{kind: :fiber} = swap),
    do: "Le fibre salgono da #{n(swap.before)} a #{n(swap.after)} g al giorno."

  defp reason(%{kind: :protein} = swap),
    do: "Le proteine salgono da #{n(swap.before)} a #{n(swap.after)} g al giorno."
end
