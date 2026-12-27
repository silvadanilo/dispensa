defmodule Dispensa.Culinary do
  @moduledoc """
  Offline review of public cards. Import decisions, possible uses and actual
  kitchen trials are separate. A model or a neighbour cannot unlock a card.
  """
  alias Dispensa.{
    Bands,
    Barcode,
    Breakfasts,
    FoodProfile,
    MenuForms,
    Packs,
    Planner,
    Plates,
    Stores
  }

  alias Dispensa.Discovery.Screen
  alias Dispensa.DynamicRecipes.Templates

  def reasons(decision, eligible, trial) do
    cond do
      decision.reasons != [] -> decision.reasons
      not eligible -> [:eligibility]
      trial == :failed -> [:no_meal]
      true -> []
    end
  end

  def profile(raw, food, info, trial \\ :untested) do
    d = MenuForms.decision(raw)
    id = food["id"]

    true =
      Map.drop(Dispensa.Catalog.enriched(d.food), ["added_at"]) == Map.drop(food, ["added_at"])

    eligible = info.eligible and Planner.suggestible_food?(id, food)
    reasons = reasons(d, eligible, trial)
    if trial == :passed and reasons != [], do: raise("Prova incompatibile con la scheda #{id}")

    %{
      id: id,
      code: food["barcode"],
      name: food["name"],
      stores: Enum.filter(Stores.outlets(food), &(&1 in Stores.retailers())),
      stage: d.stage,
      route: d.route,
      attempted: d.attempted,
      reasons: reasons,
      eligible: eligible,
      trial: trial,
      family: info.family,
      unit: food["unit"],
      inferred_unit: food["unit_inferred"] == true,
      state: state(food, info),
      basis: food["weight_basis"],
      pack: food["pack"],
      sale_pack: food["sale_pack"],
      drained: food["drained_g"],
      piece: Packs.piece(food),
      requires_cooking:
        Screen.requires_cooking?(food) or Dispensa.DynamicRecipes.Ingredients.cooking_label?(food),
      estimated: food["estimated"] == true,
      evidence: food["evidence"],
      roles: if(eligible, do: uses(food, info), else: [])
    }
  end

  defp state(f, info) do
    cond do
      "en:frozen-foods" in (f["off_categories"] || []) or
          f["name"] =~ ~r/\b(?:surgelat\w*|congelat\w*|frozen)\b/iu ->
        :frozen

      info.role in [
        :dry_noodles,
        :dry_grain,
        :dry_lentils,
        :dry_beans,
        :dry_soup,
        :frittata_mix,
        :egg_mix,
        :starch,
        :dry_chunks,
        :dried_mushrooms,
        :dried_fruit,
        :dry_ragu
      ] ->
        :dry

      info.role == :cooked_edamame or Screen.requires_cooking?(f) or f["cooked_in_recipe"] == true ->
        :requires_cooking

      info.role in [
        :oil_preserve,
        :drained_preserve,
        :hot_relish,
        :dressed_salad,
        :ready_soup,
        :ready_meal,
        :ready_tofu,
        :ready_sauce,
        :ready_vegetable
      ] ->
        :ready

      true ->
        :unknown
    end
  end

  # These are potential uses, not promises of a dish in any specific kitchen.
  defp uses(f, info) do
    for {role, label} <- info.roles do
      single = %{
        info
        | role: role,
          label: label,
          roles: [{role, label}],
          family: Bands.family(role, label)
      }

      profile = FoodProfile.describe(f, single)

      techniques =
        for r <- Templates.all(),
            q = r.roles[role],
            Templates.accepts?(r.id, role, label),
            do: %{recipe: r.id, amount: q, active: r.minutes, total: r.total}

      light = for {id, q} <- Breakfasts.uses(role, f), do: %{recipe: id, amount: q}

      %{
        role: role,
        label: label,
        basis: profile.basis,
        portion: profile.portion,
        preparation:
          if(profile.practice,
            do: Map.take(profile.practice, [:method, :active, :total, :equipment])
          ),
        sizes: if(Plates.role?(role), do: Plates.sizes(f, single), else: []),
        techniques: techniques ++ light
      }
    end
  end

  def nutrition_code(%{reasons: reasons, code: code}) do
    if :nutrition in reasons and is_binary(code) and Barcode.normalize(code) == code, do: code
  end

  # Recompute directly from the newly written file, even when the calling
  # importer already cached a previous catalog in this VM.
  def audit_batch!(path, dir \\ "tmp/culinary") do
    File.mkdir_p!(dir)

    rows =
      for raw <- Jason.decode!(File.read!(path)) do
        d = MenuForms.decision(raw)
        food = d.food
        info = Bands.info(food)
        eligible = info.eligible and Planner.suggestible_food?(raw["id"], food)

        %{
          id: raw["id"],
          reasons: reasons(d, eligible, :untested),
          stage: d.stage,
          route: d.route,
          role: info.role,
          eligible: eligible
        }
      end

    stem = Path.join(dir, Path.basename(path, ".json"))
    File.write!(stem <> ".jsonl", Enum.map(rows, &[Jason.encode!(&1), "\n"]))
    File.write!(stem <> "-ids.json", Jason.encode!(Enum.map(rows, & &1.id)))

    IO.inspect(Enum.frequencies_by(rows, & &1.reasons),
      label: "Esiti prima della prova dei pasti"
    )

    :ok
  end
end
