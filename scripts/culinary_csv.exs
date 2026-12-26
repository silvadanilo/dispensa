defmodule CulinaryCSV do
  @moduledoc "CSV exports of public catalogue audits only."

  defp escaped(value) do
    text = to_string(value) |> String.replace(~r/[\r\n]+/, " ") |> String.replace("\"", "\"\"")
    prefix = if text =~ ~r/^\s*[=+@-]/, do: "'", else: ""
    "\"" <> prefix <> text <> "\""
  end

  def line(values), do: [Enum.map_join(values, ";", &escaped/1), "\n"]

  @doc "One generated meal per public product, including basis, quantities and instructions."
  def meals(trials, foods) do
    header =
      line(
        ~w(id ean prodotto ruolo negozio_vincolante occasione piatto dose unita base_peso confezione_utilizzabile confezione_vendita stima note minuti_impegnati minuti_totali ingredienti_e_dosi istruzioni kcal_pasto proteine_g_pasto)
      )

    rows =
      for %{"id" => id, "dish" => dish} = trial <- trials, is_map(dish) do
        food = Map.fetch!(foods, id)

        ingredients =
          dish["items"]
          |> Enum.sort()
          |> Enum.map_join(" | ", fn {item, amount} ->
            f = Map.fetch!(foods, item)
            "#{f["name"]} (#{amount} #{Dispensa.Packs.weight_unit(f)})"
          end)

        line([
          id,
          food["barcode"],
          food["name"],
          trial["role"],
          trial["strict_store"],
          dish["slot"],
          dish["name"],
          Map.fetch!(dish["items"], id),
          food["unit"],
          food["weight_basis"],
          food["pack"],
          food["sale_pack"] || food["pack"],
          food["estimated"],
          food["nutrition_note"],
          dish["active"],
          dish["minutes"],
          ingredients,
          Enum.join(dish["steps"], " "),
          dish["kcal"],
          dish["protein"]
        ])
      end

    ["\uFEFF", header, rows]
  end

  def priorities(review, foods, meals) do
    rows =
      review
      |> Enum.reject(&(&1.neighbors == []))
      |> Enum.map(fn p ->
        # A conflicting reference is shown only when every comparison has
        # conflicts. Agreement is not itself a reason to admit a product.
        compatible = Enum.filter(p.neighbors, &(&1.conflicts == []))
        best = hd(if compatible == [], do: p.neighbors, else: compatible)
        agreement = Enum.count(compatible, &(&1.role == best.role))
        {p, best, agreement}
      end)
      |> Enum.sort_by(fn {p, best, agreement} ->
        {p.stores == [], best.conflicts != [], -agreement, -best.score, p.id}
      end)

    header =
      line(
        ~w(id ean prodotto supermercati fase gruppo id_riferimento prodotto_riferimento ruolo_riferimento concordi_senza_conflitti similarita evidenze conflitti piatto_riferimento)
      )

    data =
      for {p, best, agreement} <- rows do
        line([
          p.id,
          p.code,
          p.name,
          Enum.join(p.stores, " | "),
          p.stage,
          p.group,
          best.id,
          Map.fetch!(foods, best.id)["name"],
          best.role,
          agreement,
          best.score,
          Enum.join(best.evidence, " | "),
          Enum.join(best.conflicts, " | "),
          get_in(meals, [best.id, "dish", "name"])
        ])
      end

    ["\uFEFF", header, data]
  end
end
