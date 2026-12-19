defmodule DispensaWeb.Screens do
  use Phoenix.Component
  alias Dispensa.{Kitchen, Planner, Product}
  import DispensaWeb.Display

  embed_templates "screens/*"

  defp food_macro(f),
    do: %{kcal: f["kcal"], protein: f["protein"], carbs: f["carbs"], fat: f["fat"]}

  defp week_avg(t), do: Map.new(t, fn {k, v} -> {k, v / 7} end)

  defp ideas(a, id) do
    a.recipes
    |> Map.values()
    |> Enum.filter(fn r ->
      r["items"][id] && a.b["recipe_ratings"][r["id"]] != 1 &&
        not Enum.any?(r["items"], fn {key, _} -> a.b["ratings"][key] == 1 end)
    end)
    |> Enum.sort_by(&{&1["minutes"], &1["name"]})
  end

  # Score only untried, store-linked items with a quick dish to hand.
  # Use protein per actual serving instead of per 100 g (e.g. condiments).
  defp discover(list, a) do
    for f <- list,
        f["store"] != "Base",
        !a.b["ratings"][f["id"]],
        Map.get(a.b["stock"], f["id"], 0) == 0,
        r = List.first(ideas(a, f["id"])),
        r["mode"] in ~w(instant express) do
      protein = f["protein"] * r["items"][f["id"]] / 100
      score = protein + if(r["mode"] == "instant", do: 4, else: 0)
      {score, f, r, protein}
    end
    |> Enum.sort_by(fn {score, f, _, _} -> {-score, f["id"]} end)
    |> Enum.take(10)
  end

  defp options(a) do
    a.recipes
    |> Map.values()
    |> Enum.filter(fn r ->
      (a.slot in r["slots"] or r["mode"] == "manual") and a.b["recipe_ratings"][r["id"]] != 1 and
        not Enum.any?(r["items"], fn {id, _} -> a.b["ratings"][id] == 1 end)
    end)
    |> sorted()
  end
end
