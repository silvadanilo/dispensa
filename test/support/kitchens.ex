defmodule Dispensa.Kitchens do
  @moduledoc """
  Synthetic kitchens shared by the tests: a made-up person, a plan accepted in
  the consultation and a signed-in browser. Never real data.
  """
  import Phoenix.ConnTest
  alias Dispensa.{Discovery, Dishes, Kitchen, Plan}
  alias DispensaWeb.Display

  @endpoint DispensaWeb.Endpoint

  @fields %{
    "age" => 38,
    "height" => 178,
    "weight" => 79.6,
    "sex" => "male",
    "activity" => "light",
    "goal" => "lose"
  }

  @draft %{
    "kcal" => 2450,
    "protein" => 145,
    "days" => nil,
    "shares" => %{"breakfast" => 24, "lunch" => 31, "snack" => 13, "dinner" => 32},
    "weekday_times" => %{
      "breakfast" => "5",
      "lunch" => "15",
      "snack" => "5",
      "dinner" => "30"
    },
    "weekend_times" => %{
      "breakfast" => "15",
      "lunch" => "30",
      "snack" => "5",
      "dinner" => "free"
    },
    "breakfast" => "dolce",
    "variety" => "media",
    "double_dinner" => false,
    "avoid" => [],
    "favour" => ["tofu affumicato"],
    "stores" => ["Esselunga", "Tigros"],
    "only_stores" => false,
    "budget" => nil,
    "review_days" => 14,
    "why" => "Pranzi veloci nei giorni di lavoro e cene con più calma.",
    "tips" => ["Tieni in casa un piatto pronto per le sere storte."]
  }

  def fields, do: @fields

  @doc "A plan as the model would propose it, with some values changed."
  def draft(changes \\ %{}), do: Map.merge(@draft, changes)

  @doc "The same plan after the checks of the server."
  def plan(changes \\ %{}, fields \\ @fields) do
    {:ok, limits} = Plan.limits(fields)
    {:ok, plan, _} = Plan.build(draft(changes), fields, limits)
    plan
  end

  @doc "A kitchen that accepted a plan."
  def planned(body, changes \\ %{}, date \\ Display.today_in_rome(), fields \\ @fields),
    do: Plan.accept(body, plan(changes, fields), fields, date, "consulenza")

  @doc """
  Save a kitchen ready to use and return its document. The function receives the
  planned body, to add stock, foods or a week before saving.
  """
  def ready(scope \\ :home, change \\ & &1) do
    doc = Kitchen.load(scope)
    {:ok, doc} = Kitchen.save(doc, change.(planned(doc.body)))
    doc
  end

  @plates %{
    "lunch" => %{"tofu-affumicato" => 180, "tg-bonduelle-ratatouille" => 375, "sedanini" => 60},
    "dinner" => %{"tempeh" => 150, "funghi" => 150, "riso" => 70}
  }
  @small %{"breakfast" => "avena-arachidi", "snack" => "banana-arachidi"}

  @doc "The products `with_menu/2` serves at lunch or at dinner."
  def plate(slot), do: @plates[slot]

  @doc """
  The same four meals every day for the week of `date`, the one before and the
  two after. Nothing is searched, so a test does not wait for a menu.
  """
  def with_menu(body, date \\ Display.today_in_rome()) do
    foods = Discovery.current().foods
    recipes = Kitchen.catalog("recipes")
    monday = Date.beginning_of_week(date)

    body =
      for weeks <- -1..2, week = Kitchen.week_id(Date.add(monday, 7 * weeks)), reduce: body do
        body -> put_in(body, ["weeks", week], %{"meals" => %{}, "modes" => %{}, "seed" => 1})
      end

    for offset <- -7..20, slot <- Kitchen.slots(), reduce: body do
      body ->
        date = Date.add(monday, offset)
        known = Map.merge(recipes, body["recipes"])

        if items = @plates[slot],
          do: Dishes.put(body, date, slot, items, foods, known, pin: false),
          else: Kitchen.put_meal(body, date, slot, %{"id" => @small[slot]}, known)
    end
  end

  @doc "A meal as it is saved in the calendar."
  def meal(body, date, slot) do
    key = Kitchen.key({Date.day_of_week(date) - 1, slot})
    Kitchen.meals(body, Kitchen.week_id(date))[key]
  end

  @doc "The browser of the owner, already signed in."
  def sign_in do
    password = Application.fetch_env!(:dispensa, :password)
    build_conn() |> post("/login", %{"password" => password}) |> recycle()
  end

  @doc "A complete personal food, with some values changed."
  def food(id, changes \\ %{}) do
    Map.merge(
      %{
        "id" => id,
        "name" => "Prova #{id}",
        "brand" => "Campione",
        "store" => "Lidl",
        "unit" => "g",
        "pack" => 250,
        "kcal" => 100,
        "protein" => 5,
        "carbs" => 10,
        "fat" => 1,
        "ingredients" => "Ceci",
        "source" => "https://example.org/#{id}"
      },
      changes
    )
  end
end
