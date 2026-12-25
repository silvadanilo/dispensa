defmodule Dispensa.Discovery.Added do
  @moduledoc """
  Products that a person brings to the shared catalogue from the link of their
  page. What enters must be vegan: a recognised ingredient list, a name that
  says so, or the owner who has read it on the pack. The owner may correct the
  values; for the other accounts only an unchanged, coherent label of Open Food
  Facts counts, so nobody can write invented values for everybody.

  A product with incoherent values, or with no way to check them, stays usable by
  hand and out of the automatic meals.
  """
  alias Dispensa.{Barcode, Discovery, Kitchen, Nutrients, Repo}
  alias Dispensa.Discovery.Screen
  import Ecto.Query

  @key "catalog.v1.links"
  @macros ~w(kcal protein carbs fat)

  @doc """
  Save a product for everybody. `draft` is what the page said, `food` what the
  person confirmed. Returns the id in the catalogue, new or already there, or
  `{:personal, reason}` when the product can only stay among the personal ones.
  """
  def put(food, draft, opts) do
    owner? = opts[:owner] == true
    claim = claim(food, owner? and opts[:claim] == true)
    {verdict, _} = Barcode.classify(food["ingredients"])
    same_list? = food["ingredients"] in ["", String.trim(draft["ingredients"] || "")]

    cond do
      verdict == "blocked" or Barcode.blocked?(food["name"]) or
          (same_list? and draft["verdict"] == "blocked") ->
        {:personal, "Nel catalogo entrano solo prodotti vegani."}

      is_nil(claim) and (verdict != "compatible" or (same_list? and draft["verdict"] == "review")) ->
        {:personal, "Gli ingredienti letti non bastano a dire che è vegano."}

      not owner? and not (same?(food, draft) and Screen.valid_macros?(food)) ->
        {:personal,
         "Per ora nel catalogo entrano solo schede di Open Food Facts, complete e senza modifiche."}

      true ->
        food |> entry(claim, draft) |> commit(draft["id"])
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

  # Every field that is saved must be the one of the page. Its page may not
  # know the shop: then nobody can name one for everybody. A form rounds to two
  # decimals.
  defp same?(food, draft) do
    draft["structured"] == true and Enum.all?(@macros, &is_number(draft[&1])) and
      Enum.all?(["pack" | @macros] ++ Nutrients.keys(), &near?(food[&1], draft[&1])) and
      food["store"] == (draft["store"] || "Altro") and
      (food["brand"] || "") == String.trim(draft["brand"] || "") and
      food["barcode"] == draft["barcode"] and
      food["gluten"] == true == (draft["gluten"] == true) and
      food["unit"] == (draft["unit"] || "g") and food["name"] == draft["name"] and
      food["ingredients"] == String.trim(draft["ingredients"] || "")
  end

  defp near?(a, b) when is_number(a) and is_number(b), do: abs(a - b) <= 0.006
  defp near?(a, b), do: is_nil(a) and is_nil(b)

  defp entry(food, claim, draft) do
    food =
      food
      |> Map.merge(Map.take(draft, ~w(allergens traces off_source)))
      |> Map.merge(%{"id" => draft["id"] || id(food), "linked" => true})
      |> Map.delete("manual_only")
      |> then(&if(claim, do: Map.put(&1, "vegan_claim", claim), else: &1))

    evidence = if food["ingredients"] == "", do: "label", else: "ingredients"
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
  defp commit(food, editing) do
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

          true ->
            stamp = get_in(added, [food["id"], "added_at"]) || System.system_time(:second)
            food = Map.put(food, "added_at", stamp)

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

      _ ->
        {:error, "Impossibile aggiornare il catalogo. Riprova."}
    end
  end
end
