defmodule Dispensa.Discovery.RolesTest do
  use ExUnit.Case, async: false
  import Dispensa.FakeAi

  alias Dispensa.{
    AiAccess,
    Bands,
    Breakfasts,
    Consultation,
    Discovery,
    Kitchen,
    Menu,
    Pairings,
    Plates,
    Repo
  }

  alias Dispensa.Discovery.Roles
  alias Dispensa.Pairings.Refresh
  alias Ecto.Adapters.SQL.Sandbox

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)

    on_exit(fn ->
      Sandbox.stop_owner(owner)
      :persistent_term.erase(Pairings)
    end)

    Pairings.reload()
    :ok
  end

  # Invented products, as the shop crawler would store them.
  defp product(id, name, changes \\ %{}) do
    {id,
     Map.merge(
       %{
         "id" => id,
         "name" => name,
         "brand" => "Prova",
         "store" => "KoRo",
         "unit" => "g",
         "pack" => 180,
         "kcal" => 170,
         "protein" => 17,
         "carbs" => 6,
         "fat" => 8,
         "ingredients" => "Acqua, proteine di pisello, olio di girasole, sale",
         "source" => "https://example.test/" <> id,
         "estimated" => false,
         "gluten" => false,
         "vegan_label" => true,
         "added_at" => 1_800_000_000
       },
       changes
     )}
  end

  defp discover(products) do
    Repo.insert!(%Kitchen{key: "catalog.v1.koro", body: %{"added" => Map.new(products)}})
  end

  defp consent do
    doc = Consultation.load(:home)
    {:ok, _} = Consultation.save(doc, Map.put(doc.body, "consent_on", "2026-12-23"))
  end

  defp row(id, role, label), do: %{"id" => id, "role" => role, "label" => label}

  test "every role offered to the model exists and can enter a meal" do
    usable = Plates.roles() ++ Breakfasts.roles()

    for name <- Roles.names() do
      role = Bands.role(name)
      assert role, "#{name} is not a role"
      assert role in usable, "#{name} is never used"
    end
  end

  test "a new product with an unusual name finds its place, then its pairings, then a menu" do
    discover([
      product("kr-1", "Magic Bites"),
      product("kr-2", "Tofu affumicato bio", %{"ingredients" => "Tofu (acqua, soia), sale"})
    ])

    foods = Discovery.current().foods
    assert Bands.info(foods["kr-1"]).role == nil
    assert Bands.info(foods["kr-2"]).family == "tofu affumicato"
    # What is recognised by name is not asked about.
    assert ["kr-1"] = for(food <- Roles.pending(), do: food["id"])

    simulate(answer(%{"products" => [row("kr-1", "strips", "Straccetti di piselli")]}))
    # Without the consent of the owner nothing leaves the server.
    assert Refresh.catch_up() == :off
    refute_received {:request, _, _, _, _}

    consent()
    before = AiAccess.remaining(:home)
    assert Refresh.catch_up() == {:ok, 1, 0}
    assert AiAccess.remaining(:home) < before
    assert_received {:request, _, _, _, payload}
    assert %{"model" => "gpt-5.4-mini", "input" => input} = Jason.decode!(payload)
    assert input =~ "Magic Bites"
    refute input =~ "Tofu affumicato"

    foods = Discovery.current().foods
    assert %{role: :strips, family: "straccetti", eligible: true} = Bands.info(foods["kr-1"])
    assert Roles.pending() == []

    # The same night again: nothing to ask, nothing to spend.
    left = AiAccess.remaining(:home)
    assert Refresh.catch_up() == {:ok, 0, 0}
    assert AiAccess.remaining(:home) == left

    # Loved and alone in its band, it is what the menus use.
    few = Map.take(foods, ~w(kr-1 tg-bonduelle-ratatouille riso yeast lievito))

    menu =
      Menu.plan(few, %{}, %{
        requested: [{0, "lunch"}],
        ratings: %{"kr-1" => 5},
        kcal: 2100,
        protein: 120,
        seed: 1
      })

    assert %{items: %{"kr-1" => _}} = menu.meals[{0, "lunch"}]
  end

  test "an answer that the label contradicts is not believed" do
    discover([
      product("kr-1", "Magic Bites", %{"protein" => 2}),
      product("kr-2", "Green Moment"),
      product("kr-3", "Sunday Special"),
      product("kr-4", "Crispy Dream"),
      product("kr-5", "Never Mentioned")
    ])

    consent()

    simulate(
      answer(%{
        "products" => [
          row("kr-1", "strips", "straccetti di piselli"),
          row("kr-2", "drink", "bevanda di soia"),
          row("kr-3", "patty", "burger di manzo"),
          row("kr-4", "nessuno", ""),
          row("inventato", "tofu", "tofu")
        ]
      })
    )

    assert Refresh.catch_up() == {:ok, 0, 0}
    foods = Discovery.current().foods
    for {id, _} <- foods, id =~ ~r/^kr-[1-5]$/, do: assert(Bands.info(foods[id]).role == nil)
    refute is_map_key(foods, "inventato")
    # Refused or without a role, they are not asked about again. What the answer forgot is.
    assert ["kr-5"] = for(food <- Roles.pending(), do: food["id"])
  end

  test "labels that cannot enter a menu are never sent" do
    discover([
      product("kr-1", "Magic Bites", %{"ingredients" => "Acqua, latte, sale"}),
      product("kr-2", "Green Moment", %{"ingredients" => "Glutine di frumento, seitan"}),
      product("kr-3", "Sunday Special", %{"ingredients" => "Ceci. Consumare previa cottura"})
    ])

    assert Roles.pending() == []
  end

  test "a broken answer changes nothing and can be tried again" do
    discover([product("kr-1", "Magic Bites")])
    consent()
    simulate({:ok, 200, Jason.encode!(%{status: "incomplete", output: [], usage: %{}})})
    assert {:error, message} = Refresh.catch_up()
    assert message =~ "restano come sono"
    assert [_] = Roles.pending()
    assert Roles.given() == %{}
  end
end
