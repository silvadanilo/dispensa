defmodule Dispensa.Kitchens do
  @moduledoc """
  Synthetic kitchens shared by the tests: a made-up person, a plan accepted in
  the consultation and a signed-in browser. Never real data.
  """
  import Phoenix.ConnTest
  alias Dispensa.{Accounts, Discovery, Dishes, Kitchen, Plan, Repo}
  alias DispensaWeb.{Auth, Display}
  alias Ecto.Adapters.SQL.Sandbox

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

  @doc "The curated catalogue for tests of page interactions, with the archived products left out."
  def curated_catalog do
    snapshot = Discovery.current()
    foods = Map.reject(snapshot.foods, fn {_, food} -> food["archive"] == true end)
    fixture = %{snapshot | foods: foods, candidates: %{}}
    owner = self()
    Mimic.verify_on_exit!()

    Mimic.stub(Discovery, :current, fn ->
      send(owner, {:curated_catalog, self()})
      fixture
    end)

    :ok
  end

  @doc "The browser of the owner, already signed in."
  def sign_in do
    password = Application.fetch_env!(:dispensa, :password)
    build_conn() |> post("/login", %{"password" => password}) |> recycle()
  end

  @doc "A distinct synthetic member and an authenticated browser in the caller's transaction."
  def member do
    # Avoid the small hard-coded kitchen IDs used by the domain tests and
    # avoid collisions between concurrently running LiveView tests.
    id = 1_000_000_000 + System.unique_integer([:positive, :monotonic])
    username = "live-#{id}"
    password = "password sintetica di prova"
    salt = :crypto.strong_rand_bytes(16)
    iterations = Application.get_env(:dispensa, :pbkdf2_iterations, Accounts.default_iterations())

    Repo.insert!(%Accounts{
      id: id,
      username: username,
      password_salt: salt,
      password_hash: :crypto.pbkdf2_hmac(:sha256, password, salt, iterations, 32),
      iterations: iterations
    })

    # Authentication also writes rate-limit rows. Give each test browser its
    # own synthetic address so a concurrent login never locks the same row.
    ip = {10, rem(div(id, 65_536), 256), rem(div(id, 256), 256), rem(id, 256)}

    conn =
      %{build_conn() | remote_ip: ip}
      |> post("/login", %{"username" => username, "password" => password})

    scope = {:user, id}
    {:ok, ^scope} = Auth.kitchen(Plug.Conn.get_session(conn))
    %{conn: recycle(conn), scope: scope}
  end

  @doc "An isolated LiveView test with the usual synthetic kitchen and its own SQL owner."
  def isolated_live do
    # LiveViewTest and Task propagate their callers, so Ecto can resolve the
    # test's owner without putting the entire pool into shared mode.
    owner = Sandbox.start_owner!(Repo, shared: false)
    ExUnit.Callbacks.on_exit(fn -> Sandbox.stop_owner(owner) end)

    %{scope: scope} = browser = member()
    # These tests used the owner kitchen's starting preferences. Keep those
    # same fixture values while using a real member's isolated scope.
    {:ok, _} = Kitchen.save(Kitchen.load(scope), Kitchen.initial())
    Map.put(browser, :today, Display.today_in_rome())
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
