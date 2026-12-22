defmodule Dispensa.Wellness do
  @moduledoc """
  General adult planning estimates, independent of the model and of persistent
  state. The caller must first check eligibility and obtain consent. This
  module cannot infer health status from age, weight or activity.

  References:
  * Mifflin et al. (1990), simplified resting energy expenditure (REE)
    equations, https://pubmed.ncbi.nlm.nih.gov/2305711/
  * EFSA DRV Summary (2017), whole-day PAL, fat and carbohydrate ranges,
    protein reference intake and fibre, https://www.efsa.europa.eu/sites/default/files/2017_09_DRVs_summary_report.pdf
  * NIH ODS, exercise and protein, https://ods.od.nih.gov/factsheets/ExerciseAndAthleticPerformance-HealthProfessional/
  * WHO, less than 5 g/day salt, https://www.who.int/news-room/fact-sheets/detail/sodium-reduction

  EFSA uses Henry for its own population-level energy tables. Combining PAL
  with Mifflin here, choosing starting protein factors, the goal offsets and
  the scope/validation limits are Dispensa's planning assumptions. They are
  not diagnostic cutoffs or individual prescriptions.
  """

  @pal %{"sedentary" => 1.4, "light" => 1.6, "moderate" => 1.8, "high" => 2.0}
  @offset %{"male" => 5, "female" => -161}
  @protein %{"sedentary" => 1.0, "light" => 1.2, "moderate" => 1.4, "high" => 1.6}
  @review "Per questo profilo serve una valutazione con un professionista della nutrizione. Dispensa non propone obiettivi automatici."
  @incomplete "Controlla età, statura in centimetri, peso in chili, sesso per la formula, attività e obiettivo."
  @flags ~w(caution clinical pregnant pregnancy breastfeeding eating_disorder)
  @macros ~w(kcal protein fat carbs)

  @doc "Estimate daily values from six explicit inputs. The basal key holds predicted REE."
  @spec estimate(map()) :: {:ok, map()} | {:error, String.t()}
  def estimate(p) when is_map(p) do
    age = number(p["age"])
    height = number(p["height"])
    weight = number(p["weight"])
    offset = @offset[p["sex"]]
    pal = @pal[p["activity"]]
    goal = p["goal"]

    cond do
      Enum.any?(@flags, &(p[&1] not in [nil, false, "false", "no", 0])) ->
        {:error, @review}

      is_nil(age) or not is_integer(age) or is_nil(height) or is_nil(weight) or
        is_nil(offset) or is_nil(pal) or goal not in ~w(maintain lose gain) ->
        {:error, @incomplete}

      age < 19 or age > 64 ->
        {:error, "La stima automatica è prevista per adulti dai 19 ai 64 anni. " <> @review}

      height < 130 or height > 220 or weight < 40 or weight > 200 ->
        {:error,
         "Controlla le unità di statura e peso. Se sono corrette, chiedi una valutazione professionale."}

      true ->
        bmi = weight / (height / 100 * (height / 100))
        ree = 10 * weight + 6.25 * height - 5 * age + offset

        if bmi < 18.5 or bmi >= 35 or (goal == "lose" and bmi < 22) or
             (goal == "gain" and bmi >= 30) do
          {:error, @review}
        else
          proposal(ree, pal, weight, @protein[p["activity"]], goal, bmi)
        end
    end
  end

  def estimate(_), do: {:error, @incomplete}

  defp proposal(ree, pal, weight, factor, goal, bmi) do
    maintenance = ree * pal

    {adjustment, reason} =
      case goal do
        "lose" -> {-min(maintenance * 0.1, 300), "una riduzione del 10% fino a 300 kcal"}
        "gain" -> {min(maintenance * 0.05, 200), "un aumento del 5% fino a 200 kcal"}
        "maintain" -> {0, "il mantenimento del peso"}
      end

    kcal = round(maintenance + adjustment)

    if kcal in 1500..4500 do
      factor = if goal == "maintain", do: factor, else: min(1.6, factor + 0.2)
      protein = round(weight * factor)
      # Prefer 30% from fat, leaving 45–60% for carbohydrate. Allow up
      # to two kcal of rounding when converting the remainder to whole g.
      fat =
        round(kcal * 0.30 / 9)
        |> max(ceil((kcal * 0.4 - protein * 4 + 2) / 9))
        |> min(floor((kcal * 0.55 - protein * 4 - 2) / 9))

      carbs = round((kcal - protein * 4 - fat * 9) / 4)

      {:ok,
       %{
         "basal" => round(ree),
         "maintenance" => round(maintenance),
         "weight_kg" => weight,
         "min_kcal" => if(bmi < 22, do: round(maintenance), else: 1500),
         "max_kcal" => if(bmi >= 30, do: round(maintenance), else: 4500),
         "kcal" => kcal,
         "protein" => protein,
         "fat" => fat,
         "carbs" => carbs,
         "fiber" => 25,
         "salt" => 5,
         "explanation" =>
           "Mifflin–St Jeor stima #{round(ree)} kcal a riposo. Con un fattore di attività " <>
             "di #{decimal(pal)}, sport incluso, il mantenimento è circa #{round(maintenance)} kcal al giorno. " <>
             "Per iniziare proponiamo #{reason}, #{decimal(Float.round(factor, 1))} g/kg di proteine, " <>
             "circa il 30% dell’energia dai grassi e il resto dai carboidrati. " <>
             "Come riferimento per gli adulti usiamo 25 g di fibre (EFSA) e meno di 5 g di sale (OMS) al giorno."
       }}
    else
      {:error, @review}
    end
  end

  @doc """
  Validate edits against the server-side result of estimate/1. Returns only
  the four editable targets. Salt and fibre retain their separate meanings.
  """
  @spec validate_targets(map(), map()) :: {:ok, map()} | {:error, String.t()}
  def validate_targets(
        t,
        %{"kcal" => initial, "maintenance" => maintenance, "weight_kg" => kg} = estimate
      )
      when is_map(t) and is_integer(initial) and is_integer(maintenance) and is_number(kg) do
    parsed = Map.new(@macros, fn k -> {k, number(t[k])} end)
    %{"kcal" => energy, "protein" => p, "fat" => f, "carbs" => c} = parsed

    cond do
      Enum.any?(Map.values(parsed), &(is_nil(&1) or &1 <= 0)) ->
        {:error, "Inserisci calorie, proteine, grassi e carboidrati con valori positivi."}

      energy < Map.get(estimate, "min_kcal", 1500) or energy > Map.get(estimate, "max_kcal", 4500) or
        abs(energy - initial) > initial * 0.1 or
          abs(energy - maintenance) > maintenance * 0.15 ->
        {:error,
         "La modifica delle calorie è fuori dall’intervallo della stima. Rivedi il profilo."}

      p < 0.83 * kg or p > 2 * kg ->
        {:error, "Controlla le proteine. La proposta consente da 0,83 a 2 g per kg di peso."}

      abs(4 * (p + c) + 9 * f - energy) > energy * 0.03 ->
        {:error,
         "Le calorie non corrispondono ai macro. Conta 4 kcal/g per proteine e carboidrati e 9 kcal/g per grassi."}

      9 * f < 0.20 * energy or 9 * f > 0.35 * energy or
        4 * c < 0.45 * energy or 4 * c > 0.60 * energy ->
        {:error, "Verifica le quote di energia da grassi (20–35%) e carboidrati (45–60%)."}

      true ->
        {:ok, parsed}
    end
  end

  def validate_targets(_, _), do: {:error, @incomplete}

  defp decimal(v), do: v |> Float.to_string() |> String.replace(".", ",")

  defp number(n) when is_number(n) and n >= 0 and n <= 10_000, do: n

  defp number(raw) when is_binary(raw) and byte_size(raw) <= 24 do
    v = raw |> String.trim() |> String.replace(",", ".")

    if Regex.match?(~r/\A[0-9]+(?:\.[0-9]+)?\z/, v) do
      case Float.parse(v) do
        {n, ""} when n <= 10_000 -> if(trunc(n) == n, do: trunc(n), else: n)
        _ -> nil
      end
    end
  end

  defp number(_), do: nil
end
