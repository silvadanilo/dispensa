defmodule Dispensa.InventionFixtures do
  @moduledoc "Synthetic meals and replies shared by the invention tests."
  import ExUnit.Assertions
  import Dispensa.FakeAi, only: [invented: 1, invents: 1]
  alias Dispensa.{Invention, Kitchen, Kitchens, Stock, Talk}

  @today ~D[2026-12-23]
  @url "https://api.openai.com/v1/responses"

  def meal(changes \\ %{}, slot \\ "lunch") do
    body =
      Kitchen.initial()
      |> Kitchens.planned(%{}, @today)
      |> Map.put("stock", %{"tofu-affumicato" => 360, "sedanini" => 500})
      |> Map.merge(changes)

    %{
      body: body,
      foods: Map.merge(Kitchen.catalog("catalog"), body["foods"]),
      recipes: %{},
      today: @today,
      date: @today,
      slot: slot,
      meals: for(s <- Kitchen.slots(), do: %{slot: s, state: :empty, name: nil}),
      eaten: %{kcal: 0, protein: 0},
      target: %{kcal: 2000, protein: 120},
      stock: Stock.with_staples(body["stock"]),
      home: false,
      minutes: 15,
      soon: []
    }
  end

  @doc "The curated foods and any archived products already in the synthetic pantry."
  def curated_meal(changes \\ %{}, slot \\ "lunch") do
    meal = meal(changes, slot)

    foods =
      Map.reject(meal.foods, fn {id, food} ->
        food["archive"] == true and not is_map_key(meal.stock, id)
      end)

    %{meal | foods: foods}
  end

  def asked(text \\ "Proponimi tre piatti", slot \\ "lunch") do
    {:ok, body} =
      Invention.load(:home).body |> Invention.about(@today, slot) |> Talk.add_user(text)

    body
  end

  def last(body), do: List.last(body["messages"])

  def request do
    assert_receive {:request, @url, _, _, raw}
    Jason.decode!(raw)
  end

  def morning, do: %{"silken" => 400, "banana" => 260, "sedanini" => 500}

  def cream(changes) do
    invented(
      Map.merge(
        %{
          "nome" => "Crema di tofu vellutato al cacao",
          "stile" => "dolce",
          "perche" => "Cremosa e fresca.",
          "ingredienti" => [
            %{"codice" => "silken", "quantita" => 170},
            %{"codice" => "cacao", "quantita" => 8},
            %{"codice" => "banana", "quantita" => 100}
          ],
          "aromi" => ["cannella"],
          "passi" => ["Frulla il tofu vellutato con il cacao.", "Completa con la banana."],
          "minuti" => 5
        },
        changes
      )
    )
  end

  def creams(names \\ ~w(dolce salato proteico)),
    do: invents(for style <- names, do: cream(%{"stile" => style, "nome" => "Crema #{style}"}))
end
