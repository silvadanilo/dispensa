defmodule DispensaWeb.ChangesLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{AiAccess, Interview, Kitchen, MealChanges, Planner, Repo}
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    previous = Application.fetch_env(:dispensa, Interview)

    on_exit(fn ->
      Sandbox.stop_owner(owner)

      case previous do
        {:ok, config} -> Application.put_env(:dispensa, Interview, config)
        :error -> Application.delete_env(:dispensa, Interview)
      end
    end)

    pid = self()

    transport = fn url, _, _, _ ->
      send(pid, {:request, url})
      {:ok, 200, Jason.encode!(%{text: "Scambia pranzo e cena."})}
    end

    Application.put_env(:dispensa, Interview, api_key: "mock", transport: transport)
    date = DispensaWeb.Display.today_in_rome()
    week = Kitchen.week_id(date)
    day = Date.day_of_week(date) - 1
    [lunch, dinner, snack] = for slot <- ~w(lunch dinner snack), do: Kitchen.key({day, slot})

    foods =
      for {id, name} <- [{"my-a", "Risofinto"}, {"my-b", "Zuccafinta"}, {"my-c", "Acquafinta"}],
          into: %{} do
        {id,
         %{
           "id" => id,
           "name" => name,
           "manual_only" => true,
           "unit" => if(id == "my-c", do: "ml", else: "g"),
           "pack" => 250,
           "kcal" => 100,
           "protein" => 8,
           "fat" => 4,
           "carbs" => 8
         }}
      end

    recipe = fn id, name, food ->
      %{"id" => id, "name" => name, "mode" => "manual", "slots" => [], "items" => %{food => 100}}
    end

    recipes = %{
      "my-l" => recipe.("my-l", "Prima ricetta", "my-a"),
      "my-d" => recipe.("my-d", "Seconda ricetta", "my-b")
    }

    meals = %{
      lunch => %{"id" => "my-l", "pin" => true},
      dinner => %{"id" => "my-d", "pin" => true, "items" => %{"my-b" => 60}},
      snack => %{"id" => "my-d", "done" => true, "used" => %{"my-b" => 100}}
    }

    doc = Kitchen.load(:home)

    body =
      Map.merge(doc.body, %{
        "weeks" => %{week => %{"meals" => meals}},
        "foods" => foods,
        "recipes" => recipes,
        "stock" => %{"my-a" => 190},
        "ratings" => %{"my-a" => 5}
      })

    {:ok, _} = Kitchen.save(doc, body)

    conn =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    {:ok, view, _} = live(recycle(conn), "/correzioni")

    %{
      view: view,
      initial: body,
      week: week,
      date: date,
      lunch: lunch,
      dinner: dinner,
      snack: snack
    }
  end

  defp type_command(view, text),
    do: view |> form("#message-form", %{"message" => text}) |> render_submit()

  defp confirm(view, opts \\ %{}), do: view |> form("#changes-confirm", opts) |> render_submit()

  test "swap is a cancellable preview and preserves serving snapshots, stocks and manual meals",
       c do
    type_command(c.view, "Inverti il pranzo con la cena.")
    assert has_element?(c.view, "#changes-preview", "Prima ricetta")
    assert has_element?(c.view, "#changes-preview", "60 g")
    assert Kitchen.load(:home).body == c.initial
    render_click(c.view, "cancel")
    render_submit(c.view, "confirm", %{"apply" => "yes"})
    assert Kitchen.load(:home).body == c.initial
    c.view |> form("#meal-swap", %{"swap" => "dinner"}) |> render_submit()
    confirm(c.view)
    saved = Kitchen.load(:home).body
    meals = Kitchen.meals(saved, c.week)
    assert meals[c.lunch]["items"] == %{"my-b" => 60}
    assert meals[c.dinner]["id"] == "my-l"
    assert meals[c.snack] == Kitchen.meals(c.initial, c.week)[c.snack]
    assert Map.delete(saved, "weeks") == Map.delete(c.initial, "weeks")
    refute Planner.suggestible?(saved["recipes"]["my-l"], saved["foods"])
  end

  test "an explicit personal amount is reusable, never repackages products or changes future portions",
       c do
    type_command(c.view, "Porta il risofinto a 80,5 grammi")
    confirm(c.view, %{"remember" => "yes"})
    first = Kitchen.load(:home).body
    assert MealChanges.usual(first, "my-a", first["foods"]) == 80.5
    assert first["foods"] == c.initial["foods"]
    assert first["ratings"] == c.initial["ratings"]
    assert Kitchen.load({:user, 123}).body["habitual_portions"] == nil
    type_command(c.view, "A pranzo usa 55 g di risofinto")
    confirm(c.view)
    second = Kitchen.load(:home).body
    assert Kitchen.meals(second, c.week)[c.lunch]["items"] == %{"my-a" => 55}
    assert second["habitual_portions"] == first["habitual_portions"]
    c.view |> element("button[phx-value-qty=usual]") |> render_click()
    confirm(c.view)
    third = Kitchen.load(:home).body
    assert Kitchen.meals(third, c.week)[c.lunch]["items"] == %{"my-a" => 80.5}
    assert third["recipes"] == c.initial["recipes"]
    render_click(c.view, "forget", %{"id" => "my-a"})
    assert Kitchen.load(:home).body["habitual_portions"] == %{}
  end

  test "substitutions require unambiguous foods and units, refuse consumed slots or malformed quantities",
       c do
    for cmd <- [
          "Sostituisci risofinto con acquafinta",
          "Porta risofinto a 10 ml",
          "Scambia merenda e cena",
          "Scambia cena e cena",
          "Sostituisci risofinto con ceci",
          "Comando ignoto"
        ] do
      type_command(c.view, cmd)
      refute has_element?(c.view, "#changes-preview")
      assert has_element?(c.view, "[role=alert]")
    end

    for qty <- [nil, %{}, -1, "10001", "0"] do
      render_submit(c.view, "preview", %{"from" => "my-a", "qty" => qty})
      refute has_element?(c.view, "#changes-preview")
    end

    assert Kitchen.load(:home).body == c.initial
    type_command(c.view, "Sostituisci risofinto con 90 ml di acquafinta")
    confirm(c.view)
    saved = Kitchen.load(:home).body
    assert Kitchen.meals(saved, c.week)[c.lunch]["items"] == %{"my-c" => 90}
    assert saved["stock"] == c.initial["stock"]
    assert saved["habitual_portions"] == nil
  end

  test "the guided form switches units and an empty day stays empty", c do
    c.view |> form("#food-change", %{"from" => "my-a", "to" => "my-c"}) |> render_change()
    assert has_element?(c.view, "#food-change input[name=unit][value=ml]")
    c.view |> form("#food-change", %{"qty" => "120"}) |> render_submit()
    assert has_element?(c.view, "#changes-preview", "120 ml")
    render_click(c.view, "cancel")
    another = Integer.to_string(rem(Date.day_of_week(c.date), 7))
    c.view |> form("#meal-choice", %{"day" => another}) |> render_change()
    refute has_element?(c.view, "#food-change")
    assert has_element?(c.view, "small", "Nessun pasto")
    render_submit(c.view, "preview", %{"slot" => "lunch", "swap" => "dinner"})
    refute has_element?(c.view, "#changes-preview")
    assert Kitchen.load(:home).body == c.initial
  end

  test "an excluded or duplicate product cannot silently replace an ingredient", c do
    attrs = %{"slot" => "lunch", "from" => "my-a", "to" => "my-b", "qty" => "100"}
    excluded = put_in(c.initial, ["ratings", "my-b"], 1)
    duplicate = put_in(c.initial, ["foods", "my-b", "duplicate_of"], "my-a")

    for body <- [excluded, duplicate] do
      assert {:error, _} =
               MealChanges.preview(body, c.date, body["foods"], body["recipes"], attrs)
    end
  end

  test "stale confirmation never overwrites a concurrent kitchen update", c do
    type_command(c.view, "scambia pranzo e cena")
    {:ok, _} = Kitchen.save(Kitchen.load(:home), put_in(c.initial, ["stock", "my-a"], 50))
    confirm(c.view)
    {path, flash} = assert_redirect(c.view)
    assert path == "/correzioni?day=#{Date.day_of_week(c.date) - 1}"
    assert flash["error"] =~ "Menù modificato altrove"
    next = Kitchen.load(:home).body
    assert next["stock"]["my-a"] == 50
    assert next["weeks"] == c.initial["weeks"]
  end

  test "only consented audio reaches the metered transcriber and the transcript stays editable",
       c do
    refute has_element?(c.view, "#audio-upload")
    render_submit(c.view, "consent", %{})
    refute has_element?(c.view, "#audio-upload")
    c.view |> form("#voice-consent", %{"share" => "yes"}) |> render_submit()

    bytes =
      <<"RIFF", 40::little-32, "WAVEfmt ", 16::little-32, 1::little-16, 1::little-16,
        16_000::little-32, 32_000::little-32, 2::little-16, 16::little-16, "data", 4::little-32,
        20, 255, 1, 2>>

    sample =
      file_input(c.view, "#audio-upload", :voice, [
        %{name: "voce.wav", type: "audio/wav", content: bytes}
      ])

    render_upload(sample, "voce.wav")
    render_async(c.view, 2000)
    assert_received {:request, "https://api.openai.com/v1/audio/transcriptions"}
    assert AiAccess.remaining(:home) < 10_000_000_000
    assert has_element?(c.view, "textarea", "Scambia pranzo e cena.")
    refute has_element?(c.view, "#changes-preview")
    type_command(c.view, "Porta risofinto a 10 g")
    assert has_element?(c.view, "#changes-preview", "10 g")
    refute_received {:request, _}
    assert Kitchen.load(:home).body == c.initial
  end

  test "commands handle elided Italian articles and ignore archived duplicate foods", c do
    foods =
      Map.put(c.initial["foods"], "my-dup", %{
        "id" => "my-dup",
        "name" => "Acquafinta",
        "duplicate_of" => "my-c",
        "unit" => "ml",
        "kcal" => 100,
        "protein" => 8,
        "fat" => 4,
        "carbs" => 8
      })

    assert {:ok, preview} =
             MealChanges.preview(
               c.initial,
               c.date,
               foods,
               c.initial["recipes"],
               %{
                 "slot" => "lunch",
                 "message" => "Sostituisci risofinto con 90 ml di l'acquafinta"
               }
             )

    assert [%{after: %{"items" => %{"my-c" => 90}}}] = preview.rows
  end

  test "substitute food search narrows select options while keeping matches accessible", c do
    c.view
    |> form("#food-change", %{"from" => "my-a", "to" => "", "food_search" => "acqua"})
    |> render_change()

    assert has_element?(c.view, "#food-change select[name=to] option[value=my-c]")
    refute has_element?(c.view, "#food-change select[name=to] option[value=my-b]")
  end
end
