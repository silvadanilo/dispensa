defmodule Dispensa.Discovery.Added do
  @moduledoc """
  Products that a person brings to the shared catalogue from the link of their
  page. What enters must be vegan: a recognised ingredient list, a name that
  says so, or the owner who has read it on the pack. Only the owner may add and
  correct them: what the other accounts add stays among their own products.

  A product with incoherent values, or with no way to check them, stays usable by
  hand and out of the automatic meals.
  """
  alias Dispensa.{Barcode, Discovery, Kitchen, Repo}
  alias Dispensa.Discovery.{PublicProduct, Screen}
  alias Dispensa.Culinary.Label
  import Ecto.Query

  @key "catalog.v1.links"

  @doc """
  Save a product for everybody. `draft` is what the page said, `food` what the
  person confirmed. Returns the id in the catalogue, new or already there, or
  `{:personal, reason}` when the product can only stay among the personal ones.
  """
  def put(food, draft, opts) do
    claim = claim(food, opts[:claim] == true)
    {verdict, _} = Barcode.classify(food["ingredients"])
    same_list? = food["ingredients"] in ["", String.trim(draft["ingredients"] || "")]

    food = Map.merge(food, Map.take(draft, ["sales_name", "sales_name_conflict"]))
    simple = Label.staple(food)

    from_page =
      simple != [] and Label.title(food) == Label.title(draft) and simple == Label.staple(draft) and
        draft["verdict"] != "blocked" and
        not (is_binary(draft["allergens"]) and PublicProduct.animal_allergen?(draft["allergens"]))

    cond do
      opts[:owner] != true ->
        {:personal, "Nel catalogo aggiunge solo il proprietario."}

      Label.issue(food) != nil or verdict == "blocked" or Barcode.blocked?(food["name"]) or
          (same_list? and draft["verdict"] == "blocked") ->
        {:personal, "Nel catalogo entrano solo prodotti vegani."}

      is_nil(claim) and not from_page and
          (verdict != "compatible" or draft["verdict"] != "compatible") ->
        {:personal, "Gli ingredienti letti non bastano a dire che è vegano."}

      true ->
        food |> entry(claim, draft) |> commit(draft)
    end
  end

  @doc "Whether the product came from a link, so that the owner may correct it."
  def linked?(food), do: is_map(food) and food["linked"] == true

  defp claim(food, ticked?) do
    cond do
      food["name"] =~ ~r/(?<!non )\bvegan[oaie]?\b/iu -> "nome"
      ticked? -> "confezione"
      true -> nil
    end
  end

  defp entry(food, claim, draft) do
    food =
      food
      |> Map.merge(Map.take(draft, ~w(allergens traces off_source storage)))
      |> Map.merge(%{"id" => draft["id"] || id(food), "linked" => true})
      |> Map.delete("manual_only")
      |> then(&if(claim, do: Map.put(&1, "vegan_claim", claim), else: &1))

    evidence =
      cond do
        Label.staple(food) != [] -> "single"
        food["ingredients"] == "" -> "label"
        true -> "ingredients"
      end

    food = Map.put(food, "evidence", evidence)

    case Screen.admit_link(food, evidence) do
      {:ok, food} -> Map.delete(food, "discovered")
      _ -> Map.put(food, "manual_only", true)
    end
  end

  # The same id that a later check on Open Food Facts would give.
  defp id(%{"barcode" => code}) when is_binary(code), do: "off-" <> code

  defp id(%{"source" => source}) do
    "link-" <>
      (:crypto.hash(:sha256, source) |> Base.encode16(case: :lower) |> binary_part(0, 16))
  end

  # Two people may add the same product together: the second finds the first.
  # A correction counts only on the version that was open while writing it.
  defp commit(food, draft) do
    editing = draft["id"]
    Repo.insert!(%Kitchen{key: @key, body: %{}}, on_conflict: :nothing)

    result =
      Repo.transaction(fn ->
        doc = Repo.one!(from k in Kitchen, where: k.key == @key, lock: "FOR UPDATE")
        added = doc.body["added"] || %{}
        tokens = Screen.tokens(food)

        existing =
          Enum.find_value(Discovery.snapshot().foods, fn {id, item} ->
            if id != editing and is_nil(item["duplicate_of"]) and
                 Enum.any?(Screen.tokens(item), &(&1 in tokens)),
               do: id
          end)

        cond do
          existing ->
            {:known, existing}

          editing != nil and not is_map_key(added, editing) ->
            Repo.rollback(:missing)

          editing != nil and added[editing]["rev"] != draft["rev"] ->
            Repo.rollback(:stale)

          true ->
            stamp = get_in(added, [food["id"], "added_at"]) || System.system_time(:second)
            rev = (get_in(added, [food["id"], "rev"]) || 0) + 1
            food = Map.merge(food, %{"added_at" => stamp, "rev" => rev})

            case Kitchen.save(doc, Map.put(doc.body, "added", Map.put(added, food["id"], food))) do
              {:ok, _} -> {:added, food["id"]}
              _ -> Repo.rollback(:database)
            end
        end
      end)

    case result do
      {:ok, {:added, id}} ->
        Discovery.notify()
        {:ok, id}

      {:ok, {:known, id}} ->
        {:known, id}

      {:error, :stale} ->
        {:error, "La scheda è cambiata nel frattempo. Riaprila e ripeti la correzione."}

      _ ->
        {:error, "Impossibile aggiornare il catalogo. Riprova."}
    end
  end
end
