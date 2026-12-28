defmodule Dispensa.FoodIdentity.Table do
  @moduledoc """
  Local, per-100-g composition data. The first Italian name is the default key. The explicit identities retain
  the existing culinary keys of the reviewed profiles.
  Neither the nutrient database identifiers nor shop codes define culinary roles.
  """
  @table Path.expand("../../../priv/simple_foods.tsv", __DIR__)
  @external_resource @table
  @rows File.read!(@table) |> String.split("\n", trim: true) |> tl()

  @profiles (for row <- @rows, into: %{} do
               [
                 source,
                 form,
                 aliases,
                 identity,
                 label,
                 url,
                 trace,
                 density_note,
                 density,
                 kcal,
                 protein,
                 carbs,
                 fat,
                 fiber
               ] =
                 String.split(row, "\t")

               [kind | flags] = String.split(form, ":")
               names = String.split(aliases, "|", trim: true)
               # Explicit keys are read only at compile time from our versioned data.
               key = if identity == "", do: hd(names), else: String.to_atom(identity)

               {label, url} =
                 case {source, label, url} do
                   {"ch-" <> id, "", ""} ->
                     {"#{key} · USAV 7.1, ID #{id}", "https://valorinutritivi.ch/it/downloads/"}

                   {"us-" <> id, "", ""} ->
                     {"#{key} · USDA SR Legacy, FDC #{id}",
                      "https://fdc.nal.usda.gov/food-details/#{id}/nutrients"}

                   {_, label, url} when label != "" and url != "" ->
                     {label, url}
                 end

               values =
                 for raw <- [kcal, protein, carbs, fat, fiber] do
                   {value, ""} = Float.parse(raw)
                   if value == round(value), do: round(value), else: value
                 end

               {key,
                %{
                  source: source,
                  label: label,
                  url: url,
                  trace: trace,
                  density_note: density_note,
                  form: kind,
                  pulp: "pulp" in flags,
                  names: names,
                  values: values,
                  density: if(density != "", do: String.to_float(density))
                }}
             end)
  @names (for {key, profile} <- @profiles, name <- profile.names, into: %{} do
            normalized = name |> String.normalize(:nfd) |> String.replace(~r/\p{Mn}/u, "")
            {normalized, key}
          end)

  if map_size(@profiles) != length(@rows) or
       map_size(@names) != Enum.sum(for {_, p} <- @profiles, do: length(p.names)) do
    raise "Nomi duplicati nella tabella degli alimenti semplici"
  end

  # Use the same words and cooking instructions as the reviewed fresh foods.
  # A nutritional match alone does not make an onion a side dish.
  @fresh Path.expand("../../../priv/products/fresco.json", __DIR__)
  @external_resource @fresh
  @fresh_roles (for %{"roles" => [[role, label]]} <- Jason.decode!(File.read!(@fresh)),
                    into: %{} do
                  {label, [{String.to_atom(role), label}]}
                end)

  @roles (for {key, p} <- @profiles, is_binary(key), p.form in ["fruit", "produce"], into: %{} do
            roles =
              case key do
                "banana" -> [fruit: "banana", banana: "banana"]
                "pomodori" -> [tomato: "pomodori"]
                "pomodori gialli" -> [tomato: "pomodori"]
                "germogli di soia" -> [fresh_vegetable: "germogli"]
                "aglio" -> [spice: "aglio fresco"]
                "zenzero fresco" -> [spice: "zenzero fresco"]
                "cicoria" -> [fresh_vegetable: "cicoria"]
                "cavolfiore verde" -> [fresh_vegetable: "cavolfiore verde"]
                "scarola" -> [salad: "scarola"]
                "noce di cocco" -> [nuts: "cocco fresco"]
                "topinambur" -> [fresh_vegetable: "topinambur"]
                "pak choi" -> [fresh_vegetable: "pak choi"]
                "scalogno" -> [soffritto: "scalogno"]
                "cipollotto" -> [soffritto: "cipollotto"]
                "indivia belga" -> [salad: "indivia belga"]
                _ -> @fresh_roles[key] || if(p.form == "fruit", do: [fruit: key])
              end

            {key, roles}
          end)

  def profiles, do: @profiles
  def key(name), do: @names[name]
  def form(key), do: get_in(@profiles, [key, :form])
  def roles(key), do: @roles[key]
  def pulp?(key), do: get_in(@profiles, [key, :pulp]) == true
  def nutrition(key), do: Map.fetch!(@profiles, key)
end
