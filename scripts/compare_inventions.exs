# mix run --no-start scripts/compare_inventions.exs STEP DIR
#
# Four models invent dishes from the same kitchen and the same day. The numbers
# come from the labels, never from the models. No Repo, no user session.
#
#   prepare  read DIR/home.json, write one request for each situation and model
#   ask      send the OpenAI requests that have no answer yet: this step costs money
#            (a Claude answer is written by hand in DIR/answers: only {"piatti": []},
#            so its cost is an estimate that leaves out the reasoning)
#   check    write DIR/results.json, and DIR/dishes.json for a blind vote
#
# DIR holds what a person has at home: keep it outside the repository.
#
# home.json: {"plan": {"kcal", "protein", "carbs", "fat", "shares"},
#             "stock": {"product id": grams}, "foods": {"id": product},
#             "likes": [], "avoid": [], "use_whole": ["id"], "habits": ""}
defmodule CompareInventions do
  alias Dispensa.{Bands, Kitchen, Packs, Plan, Planner}

  # USD for a million tokens, input and output, on 2026-12-23.
  @models %{
    "gpt-6.2-sol" => {2, 10},
    "gpt-6.3-astra" => {8, 40},
    "claude-sonnet-5-6" => {2, 10},
    "claude-opus-5-6" => {4, 20}
  }
  @url "https://api.openai.com/v1/responses"
  @brand "vemondo"
  @slots ~w(breakfast lunch snack dinner)
  @names %{
    "breakfast" => "colazione",
    "lunch" => "pranzo",
    "snack" => "merenda",
    "dinner" => "cena"
  }

  @usual %{"avena" => 60, "ld-soia" => 200, "banana" => 120, "burro" => 15}
  @abundant %{"avena" => 90, "ld-soia" => 300, "banana" => 150, "burro" => 45, "pane" => 80}
  @plate %{"sedanini" => 60, "tofu-affumicato" => 180, "tg-bonduelle-ratatouille" => 375}
  @yogurt %{"sojasun" => 250, "mandorle" => 15}
  # A meal out has no label: these are estimates.
  @pizza %{kcal: 900, protein: 26, carbs: 136, fat: 28}

  @situations [
    %{
      id: "pranzo-normale",
      title: "Pranzo, dopo una colazione normale",
      slot: "lunch",
      minutes: 15,
      eaten: [{"breakfast", @usual}]
    },
    %{
      id: "pranzo-colazione-abbondante",
      title: "Pranzo, dopo una colazione abbondante",
      slot: "lunch",
      minutes: 15,
      eaten: [{"breakfast", @abundant}]
    },
    %{
      id: "cena-normale",
      title: "Cena, dopo una giornata regolare",
      slot: "dinner",
      minutes: 30,
      eaten: [{"breakfast", @usual}, {"lunch", @plate}, {"snack", @yogurt}]
    },
    %{
      id: "cena-dopo-pizza",
      title: "Cena, dopo una pizza a pranzo",
      slot: "dinner",
      minutes: 15,
      eaten: [{"breakfast", @usual}, {"lunch", @pizza}, {"snack", @yogurt}]
    }
  ]

  @instructions """
  Sei un cuoco di casa che conosce bene la nutrizione. Inventi piatti con quello che una persona ha in cucina.

  Ricevi i prodotti con i valori per 100 g o 100 ml, gli obiettivi della giornata, quello che la persona ha già mangiato e i pasti che mancano. Proponi due piatti diversi tra loro per il pasto richiesto.

  La giornata:
  - Parti da quello che resta: obiettivi meno pasti già mangiati.
  - Se dopo questo pasto ne mancano altri, lascia la loro parte. Dividi quello che resta tra i pasti ancora da fare, in proporzione alle quote indicate.
  - Se questo è l'ultimo pasto, usa tutto quello che resta.
  - Le proteine contano quanto le calorie. Poi bilancia carboidrati, grassi, verdura e fibre.

  Il piatto:
  - Deve essere buono, con sapori e consistenze che stanno bene insieme, e pratico: pochi ingredienti, gesti semplici.
  - Usa solo prodotti dell'elenco, con il loro codice. Olio, sale, pepe, aceto, limone, aglio, erbe e spezie sono sempre in casa: l'olio va contato negli ingredienti con il codice "olio", gli altri vanno in "aromi".
  - Preferisci quello che è in casa. Non superare la quantità disponibile. I prodotti con in_casa 0 vanno comprati: usali quando migliorano davvero il piatto.
  - Finisci la confezione dei prodotti freschi o che una volta aperti durano poco. Per pasta, riso e altri secchi pesa la porzione. I prodotti con usa_per_intero vanno sempre usati a confezioni intere.
  - Rispetta i minuti, dal frigorifero alla tavola.
  - Solo cibi vegani.

  Le quantità sono in grammi o millilitri del prodotto come viene venduto. In kcal e proteine scrivi il totale del piatto secondo i tuoi calcoli. Scrivi in italiano semplice.
  """

  def run([step, dir]) when step in ~w(prepare ask check) do
    Bands.start()
    home = dir |> Path.join("home.json") |> File.read!() |> Jason.decode!()
    foods = Map.merge(Kitchen.catalog("catalog"), home["foods"] || %{})
    unknown = Map.keys(home["stock"]) -- Map.keys(foods)
    if unknown != [], do: raise("Prodotti sconosciuti: #{Enum.join(unknown, ", ")}")

    context = %{dir: dir, home: home, foods: foods, offered: offered(home, foods)}
    apply(__MODULE__, String.to_existing_atom(step), [context])
  end

  def run(_), do: raise("Uso: scripts/compare_inventions.exs prepare|ask|check DIR")

  # What is at home, and every product of the brand, as long as the app could
  # suggest it.
  defp offered(home, foods) do
    for {id, food} <- foods,
        (home["stock"][id] || 0) > 0 or brand?(food) or id == "olio",
        id not in (home["never"] || []),
        vegan?(id, food, home),
        do: id
  end

  defp brand?(food),
    do: not is_binary(food["duplicate_of"]) and String.downcase("#{food["brand"]}") =~ @brand

  # A personal product is never suggested by the app: here it is used only if
  # the person's file says that it is vegan.
  defp vegan?(id, food, home) do
    if is_map_key(home["foods"] || %{}, id),
      do: food["vegan"] == true,
      else: Planner.suggestible_food?(id, food)
  end

  # ---------------------------------------------------------------- prepare

  def prepare(c) do
    File.mkdir_p!(Path.join(c.dir, "requests"))
    home = Enum.count(c.offered, &((c.home["stock"][&1] || 0) > 0))
    IO.puts("#{length(c.offered)} prodotti, #{home} in casa")

    left_out = for {id, q} <- c.home["stock"], q > 0, id not in c.offered, do: c.foods[id]["name"]
    if left_out != [], do: IO.puts("Esclusi dai suggerimenti: #{Enum.join(left_out, ", ")}")

    for s <- @situations do
      goal = goal(s, c)
      IO.puts("#{s.id}: obiettivo #{round(goal.kcal)} kcal, #{round(goal.protein)} g proteine")

      for {model, _} <- @models do
        File.write!(path(c, "requests", s, model), Jason.encode!(request(model, s, c)))
      end
    end
  end

  defp request(model, situation, c) do
    %{
      model: model,
      instructions: @instructions,
      input: [%{role: "user", content: Jason.encode!(facts(situation, c))}],
      text: %{format: %{type: "json_schema", name: "piatti", strict: true, schema: schema(c)}},
      reasoning: %{effort: "medium"},
      max_output_tokens: 12_000,
      store: false
    }
  end

  defp facts(s, c) do
    plan = c.home["plan"]

    %{
      obiettivi_del_giorno: Map.take(plan, ~w(kcal protein carbs fat)),
      quote_dei_pasti_percento: named(plan["shares"]),
      gia_mangiato:
        for {slot, meal} <- s.eaten do
          %{
            pasto: @names[slot],
            prodotti: if(is_map_key(meal, :kcal), do: ["pasto fuori casa"], else: names(meal, c)),
            totali: rounded(totals(meal, c))
          }
        end,
      pasto_da_inventare: @names[s.slot],
      pasti_dopo_questo: Enum.map(later(s), &@names[&1]),
      minuti: s.minutes,
      gusti: c.home["likes"] || [],
      da_evitare: c.home["avoid"] || [],
      abitudini: c.home["habits"] || "",
      prodotti: Enum.map(Enum.sort(c.offered), &line(&1, c))
    }
  end

  defp line(id, c) do
    food = c.foods[id]

    %{
      codice: id,
      nome: food["name"],
      marca: food["brand"],
      unita: food["unit"],
      confezione: food["pack"],
      pezzo: Packs.piece(food),
      in_casa: if(id == "olio", do: 500, else: c.home["stock"][id] || 0),
      dura_poco_aperto: Bands.info(food).perishable,
      usa_per_intero: id in (c.home["use_whole"] || []),
      per_100: Map.take(food, ~w(kcal protein carbs fat fiber salt))
    }
  end

  defp schema(c) do
    text = %{type: "string"}

    ingredient =
      Plan.object(%{
        "codice" => %{type: "string", enum: Enum.sort(c.offered)},
        "quantita" => %{type: "number"}
      })

    dish =
      Plan.object(%{
        "nome" => text,
        "perche" => %{type: "string", description: "una frase: perché è buono e adatto a oggi"},
        "ingredienti" => %{type: "array", items: ingredient},
        "aromi" => %{type: "array", items: text},
        "passi" => %{type: "array", items: text},
        "minuti" => %{type: "integer"},
        "kcal" => %{type: "integer"},
        "proteine" => %{type: "integer"}
      })

    Plan.object(%{"piatti" => %{type: "array", items: dish, minItems: 2, maxItems: 2}})
  end

  # -------------------------------------------------------------------- ask

  def ask(c) do
    File.mkdir_p!(Path.join(c.dir, "answers"))
    # Without a key the network can add it to the request.
    key = System.get_env("OPENAI_API_KEY") || "placeholder"

    for(s <- @situations, {model, _} <- @models, do: {s, model})
    |> Enum.filter(fn {_, model} -> String.starts_with?(model, "gpt-") end)
    |> Enum.reject(fn {s, model} -> File.exists?(path(c, "answers", s, model)) end)
    |> Task.async_stream(fn {s, model} -> send_one(c, s, model, key) end,
      max_concurrency: 4,
      timeout: :infinity
    )
    |> Stream.run()
  end

  # One attempt: a request that was charged is never sent twice by itself.
  defp send_one(c, s, model, key) do
    target = path(c, "answers", s, model)

    arguments =
      ~w(-sS --max-time 400 --variable %OPENAI_API_KEY -w %{http_code}) ++
        ["--expand-header", "Authorization: Bearer {{OPENAI_API_KEY}}"] ++
        ["-H", "Content-Type: application/json", "-o", target <> ".part"] ++
        ["--data-binary", "@" <> path(c, "requests", s, model), @url]

    {said, _} =
      System.cmd("curl", arguments, env: [{"OPENAI_API_KEY", key}], stderr_to_stdout: true)

    if String.ends_with?(said, "200"), do: File.rename!(target <> ".part", target)
    IO.puts("#{s.id} #{model}: #{said}")
  end

  # ------------------------------------------------------------------ check

  def check(c) do
    answers =
      for s <- @situations, {model, rates} <- @models do
        file = path(c, "answers", s, model)
        data = if File.exists?(file), do: file |> File.read!() |> Jason.decode!()

        %{
          situation: s,
          model: model,
          cost: cost(data, rates, path(c, "requests", s, model)),
          dishes: dishes(data, s, c)
        }
      end

    for {model, rows} <- Enum.group_by(answers, & &1.model), do: report(model, rows)

    all = for a <- answers, d <- a.dishes, do: Map.merge(d, %{model: a.model, at: a.situation.id})
    write(c, "results.json", all)

    # Nothing in this file says who wrote a dish. The code of a dish comes from
    # its content, so that it stays the same, and it decides the order.
    situations =
      for s <- @situations do
        dishes =
          for(d <- all, d.at == s.id, do: Map.drop(d, [:model, :at, :claimed, :problems]))
          |> Enum.sort_by(& &1.id)

        eaten =
          for {slot, meal} <- s.eaten do
            text = if is_map_key(meal, :kcal), do: ["Pizza fuori casa"], else: names(meal, c)
            %{meal: @names[slot], text: Enum.join(text, ", "), kcal: round(totals(meal, c).kcal)}
          end

        %{
          id: s.id,
          title: s.title,
          minutes: s.minutes,
          eaten: eaten,
          later: Enum.map(later(s), &@names[&1]),
          goal: rounded(goal(s, c)),
          dishes: dishes
        }
      end

    write(c, "dishes.json", situations)
  end

  defp write(c, name, data),
    do: File.write!(Path.join(c.dir, name), Jason.encode!(data, pretty: true))

  defp dishes(%{"status" => "completed"} = data, s, c) do
    case Dispensa.AiClient.json(data) do
      {:ok, %{"piatti" => list}} -> Enum.map(list, &dish(&1, s, c))
      _ -> []
    end
  end

  defp dishes(%{"piatti" => list}, s, c), do: Enum.map(list, &dish(&1, s, c))
  defp dishes(_, _, _), do: []

  defp dish(d, s, c) do
    items =
      for %{"codice" => id, "quantita" => q} <- d["ingredienti"], q > 0, reduce: %{} do
        items -> Map.update(items, id, q, &(&1 + q))
      end

    known = Map.take(items, c.offered)
    totals = Planner.totals(c.foods, known)
    goal = goal(s, c)

    %{
      id:
        :crypto.hash(:sha256, s.id <> Jason.encode!(d)) |> Base.encode16() |> String.slice(0, 8),
      name: d["nome"],
      why: d["perche"],
      items:
        for {id, q} <- known do
          food = c.foods[id]
          at_home = c.home["stock"][id] || 0

          %{
            name: food["name"],
            brand: food["brand"],
            quantity: q,
            unit: food["unit"],
            pack: food["pack"],
            buy: id != "olio" and at_home < q
          }
        end,
      seasoning: d["aromi"],
      steps: d["passi"],
      minutes: d["minuti"],
      totals: rounded(totals),
      claimed: %{kcal: d["kcal"], protein: d["proteine"]},
      problems: problems(d, items, known, totals, goal, s, c)
    }
  end

  defp problems(d, items, known, totals, goal, s, c) do
    too_much =
      for {id, q} <- known,
          at_home = c.home["stock"][id] || 0,
          at_home > 0 and q > at_home,
          do: "più di quanto c'è in casa: #{id}"

    # Opened, it does not wait: at least a quarter of a pack is left over.
    open =
      for {id, q} <- known,
          food = c.foods[id],
          Bands.info(food).perishable,
          size = Bands.info(food).piece,
          size <= 400,
          have = c.home["stock"][id] || 0,
          left =
            if(have > 0, do: min(have - q, size - rem(round(q), round(size))), else: size - q),
          left >= size / 4 and rem(round(q), round(size)) != 0,
          do: "confezione aperta: #{id}"

    whole =
      for {id, q} <- known,
          id in (c.home["use_whole"] || []),
          pack = c.foods[id]["pack"],
          rem(round(q), round(pack)) != 0,
          do: "non usato per intero: #{id}"

    unknown = for {id, _} <- items, not is_map_key(known, id), do: "prodotto inesistente: #{id}"

    [
      abs(totals.kcal - goal.kcal) > goal.kcal * 0.15 && "calorie lontane dall'obiettivo",
      totals.protein < goal.protein * 0.85 && "poche proteine",
      d["minuti"] > s.minutes && "troppo tempo",
      abs(d["kcal"] - totals.kcal) > totals.kcal * 0.1 && "calorie calcolate male dal modello"
    ]
    |> Enum.filter(&is_binary/1)
    |> Kernel.++(unknown ++ too_much ++ open ++ whole)
  end

  defp report(model, rows) do
    dishes = for r <- rows, d <- r.dishes, do: {d, goal_of(r)}
    IO.puts("\n#{model}: #{length(dishes)} piatti, #{Float.round(total(rows, & &1.cost), 3)} USD")

    if dishes != [] do
      gap = fn key -> fn {d, goal} -> abs(d.totals[key] - goal[key]) / goal[key] * 100 end end
      wrong = fn {d, _} -> abs(d.claimed.kcal - d.totals.kcal) / max(d.totals.kcal, 1) * 100 end
      count = length(dishes)

      IO.puts(
        "  scarto medio dalle calorie giuste: #{round(total(dishes, gap.(:kcal)) / count)}%"
      )

      IO.puts("  scarto medio dalle proteine: #{round(total(dishes, gap.(:protein)) / count)}%")
      IO.puts("  errore del modello nei suoi conti: #{round(total(dishes, wrong) / count)}%")

      problems = for {d, _} <- dishes, p <- d.problems, do: p |> String.split(":") |> hd()
      for {problem, n} <- Enum.frequencies(problems), do: IO.puts("  #{problem}: #{n}")
    end
  end

  defp goal_of(row), do: Process.get({:goal, row.situation.id})
  defp total(list, value), do: list |> Enum.map(value) |> Enum.sum() |> Kernel.*(1.0)

  defp cost(%{"usage" => %{"input_tokens" => input, "output_tokens" => output}}, {a, b}, _),
    do: (input * a + output * b) / 1_000_000

  # About three characters for a token.
  defp cost(%{"piatti" => _} = data, {a, b}, request) do
    (File.stat!(request).size * a + byte_size(Jason.encode!(data)) * b) / 3_000_000
  end

  defp cost(_, _, _), do: 0.0

  # ---------------------------------------------------------------- the day

  # What this meal should be: its part of what is left, among the meals still
  # to come. The last meal takes everything. Proteins stop at 40% of the energy:
  # one dish cannot make up for a whole day without them.
  defp goal(s, c) do
    plan = c.home["plan"]
    eaten = for {_, meal} <- s.eaten, do: totals(meal, c)
    open = [s.slot | later(s)]
    part = plan["shares"][s.slot] / Enum.sum(Enum.map(open, &plan["shares"][&1]))

    goal =
      for key <- ~w(kcal protein carbs fat)a, into: %{} do
        left = plan[Atom.to_string(key)] - Enum.sum(Enum.map(eaten, & &1[key]))
        {key, max(left * part, 1.0)}
      end

    goal = %{goal | protein: min(goal.protein, goal.kcal * 0.4 / 4)}
    Process.put({:goal, s.id}, goal)
    goal
  end

  defp later(s), do: @slots |> Enum.drop_while(&(&1 != s.slot)) |> tl()
  defp totals(%{kcal: _} = known, _), do: known
  defp totals(items, c), do: Planner.totals(c.foods, items)
  defp rounded(totals), do: Map.new(totals, fn {k, v} -> {k, round(v)} end)
  defp named(shares), do: Map.new(shares, fn {slot, share} -> {@names[slot], share} end)

  defp names(items, c) do
    for {id, q} <- items, food = c.foods[id], do: "#{food["name"]} #{q} #{food["unit"]}"
  end

  defp path(c, folder, s, model), do: Path.join([c.dir, folder, "#{s.id}.#{model}.json"])
end

CompareInventions.run(System.argv())
