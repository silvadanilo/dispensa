defmodule Dispensa.ZzProbeTest do
  use ExUnit.Case, async: false

  alias Dispensa.{Bands, Kitchen, Kitchens, Menu}

  # Temporary: prints how often the weeks have two proteins. Removed before merge.
  @today ~D[2027-01-11]

  test "probe" do
    short = Application.get_env(:dispensa, Menu)
    Application.put_env(:dispensa, Menu, [])
    on_exit(fn -> Application.put_env(:dispensa, Menu, short) end)
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")

    home = %{
      "tg-kioene-cotolette-vegetali" => 400,
      "tg-bonduelle-ratatouille" => 750,
      "edamame" => 520
    }

    for week <- ~w(2027-01-11 2027-01-18 2027-01-25), stock <- [%{}, home] do
      body = Kitchen.initial() |> Kitchens.planned(%{}, @today) |> Map.put("stock", stock)
      body = Kitchen.compose(body, week, foods, recipes, @today)
      known = Map.merge(recipes, body["recipes"])

      mains =
        for {key, meal} <- Kitchen.meals(body, week), key =~ ~r/lunch|dinner/ do
          {key, Kitchen.items(meal, known), known[meal["id"]]["name"]}
        end

      two =
        for {key, items, name} <- mains,
            Enum.count(items, fn {id, _} -> Bands.info(foods[id]).band == "P" end) > 1 do
          {key, name, items["edamame"]}
        end

      products = mains |> Enum.flat_map(fn {_, items, _} -> Map.keys(items) end) |> Enum.uniq()

      IO.puts(
        "PROBE #{week} #{map_size(stock)}: #{length(two)}/#{length(mains)} " <>
          "products=#{length(products)} #{inspect(two, limit: :infinity)}"
      )
    end
  end
end
