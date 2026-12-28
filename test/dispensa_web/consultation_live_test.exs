defmodule DispensaWeb.ConsultationLiveTest do
  use ExUnit.Case, async: true, group: :owner_ai
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  import Dispensa.FakeAi
  alias Dispensa.{AiAccess, Consultation, Kitchen, Kitchens, Plan, Repo}
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Sandbox.start_owner!(Repo, shared: false)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    %{conn: Kitchens.sign_in()}
  end

  defp body, do: Kitchen.load(:home).body
  defp talk, do: Consultation.load(:home).body

  defp open(conn) do
    {:ok, view, _} = live(conn, "/consulenza")
    view
  end

  # The first page asks four figures, the conversation finds out the rest.
  @rest %{"activity" => "light", "goal" => "lose"}
  defp fields do
    for {key, value} <- Kitchens.fields(), not is_map_key(@rest, key), into: %{} do
      {key, to_string(value)}
    end
  end

  defp start(view, fields \\ fields()) do
    view |> form("#consenso", Map.put(fields, "share", "yes")) |> render_submit()
    view
  end

  defp say(view, text) do
    view |> form("#message-form", text: text) |> render_submit()
    render_async(view, 5_000)
  end

  test "everything starts from here, and nothing leaves before the consent", %{conn: conn} do
    simulate(says())

    for path <- ~w(/ /settimana /spesa /casa /prodotti /andamento /registra),
        do: assert({:error, {:redirect, %{to: "/consulenza"}}} = live(conn, path))

    view = open(conn)
    assert has_element?(view, "#consenso input[name=share][required]")
    # A menu to use the app without the model is always there.
    assert has_element?(view, "a[href='/piano?modifica=mano']")
    render_submit(view, "start", fields())
    assert render(view) =~ "serve il consenso"
    render_submit(view, "say", %{"text" => "Ciao"})
    assert talk()["messages"] == Consultation.empty()["messages"]
    refute_received {:request, _, _, _, _}

    start(view)
    assert talk()["consent_on"]
    assert talk()["fields"]["age"] == 38
    refute_received {:request, _, _, _, _}
    assert body()["plan"] == nil
  end

  # The key is typed in the settings: they cannot ask for a plan first.
  test "the settings open before there is a plan", %{conn: conn} do
    {:ok, view, _} = live(conn, "/impostazioni")
    assert has_element?(view, "a.back[href='/consulenza']")
    assert has_element?(view, "a[href='/piano']", "Ancora da decidere")

    # Without «Tu», what the other views hold is reached from here too.
    for path <- ~w(/consulenza /importa /preparazioni
                   /impostazioni?apri=negozi /impostazioni?apri=cucina),
        do: assert(has_element?(view, "nav.menu a[href='#{path}']"), path)

    {:ok, shops, _} = live(conn, "/impostazioni?apri=negozi")
    assert has_element?(shops, "a.back[href='/impostazioni']")
    assert has_element?(shops, "button[phx-click=shop]")
    view |> element("button[phx-value-name=key]") |> render_click()
    assert has_element?(view, "form[action='/configura-ai'] input[name=secret]")
  end

  test "a kitchen of the earlier version starts here too, or keeps its values", %{conn: conn} do
    doc = Kitchen.load(:home)

    values = %{"kcal" => 2300, "protein" => 140, "carbs" => 270, "fat" => 73}
    targets = Map.merge(doc.body["targets"], Map.merge(values, %{"set" => true, "pizza" => true}))
    stock = %{"b-riso" => 500}
    {:ok, _} = Kitchen.save(doc, Map.merge(doc.body, %{"targets" => targets, "stock" => stock}))

    assert {:error, {:redirect, %{to: "/consulenza"}}} = live(conn, "/")
    assert has_element?(open(conn), "#tieni-valori", "2.300 kcal e 140 g")

    {:ok, view, _} = live(conn, "/piano?modifica=concordati")

    for {key, value} <- values,
        do: assert(has_element?(view, "input[name=#{key}][value='#{value}']"))

    view |> form("#piano-form", agreed: "yes") |> render_submit()
    view |> element("button[phx-click=accept]") |> render_click()

    assert %{"kcal" => 2300, "source" => "concordato"} = body()["plan"]
    assert body()["weekly_dishes"]["2-dinner"]["id"]
    refute body()["targets"]["pizza"]
    assert body()["targets"]["fat"] == 73
    assert body()["stock"] == stock
    assert {:ok, _, _} = live(conn, "/")
    refute has_element?(open(conn), "#tieni-valori")
  end

  test "the conversation ends with a plan, and only a yes makes the menus follow it", %{
    conn: conn
  } do
    simulate(
      says(%{
        "reply" => "Quanto tempo hai a pranzo?",
        "suggestions" => ["15 minuti"],
        "fields" => @rest
      })
    )

    view = conn |> open() |> start()
    say(view, "Vorrei perdere qualche chilo, vado in palestra due volte")
    assert has_element?(view, "#conversazione .mine", "Vorrei perdere qualche chilo")
    assert has_element?(view, "#conversazione .theirs", "Quanto tempo hai a pranzo?")

    simulate(says(%{"reply" => "Guarda la scheda.", "plan" => Kitchens.draft()}))
    view |> element(".chips button", "15 minuti") |> render_click()
    render_async(view, 5_000)
    assert %{"plan" => %{"kcal" => 2450}} = Consultation.proposal(talk())
    assert has_element?(view, "[id^=piano-]", "2.450")
    assert body()["plan"] == nil

    assert {:error, {:live_redirect, %{to: "/settimana?piano=nuovo"}}} =
             view |> element("[id^=piano-] button[phx-click=accept]") |> render_click()

    assert %{"kcal" => 2450, "source" => "consulenza"} = body()["plan"]
    assert body()["targets"]["kcal"] == 2450
    assert body()["profile"]["weight"] == 79.6
    assert List.last(talk()["messages"])["text"] =~ "Il piano è in uso"
    assert Plan.ready?(body())
  end

  test "coming back keeps the conversation, and a new plan spares what was eaten", %{conn: conn} do
    today = DispensaWeb.Display.today_in_rome()

    Kitchens.ready(:home, fn body ->
      body = Kitchens.with_menu(body)
      key = Kitchen.key({Date.day_of_week(today) - 1, "breakfast"})
      put_in(body, ["weeks", Kitchen.week_id(today), "meals", key, "done"], true)
    end)

    eaten = Kitchens.meal(body(), today, "breakfast")
    past = Kitchen.meals(body(), Kitchen.week_id(Date.add(today, -7)))
    simulate(says(%{"fields" => @rest, "plan" => Kitchens.draft(%{"kcal" => 2350})}))
    view = conn |> open() |> start()
    say(view, "Ho sempre un po’ di fame la sera")
    view = open(conn)
    assert has_element?(view, "#conversazione .mine", "fame la sera")
    view |> element("[id^=piano-] button[phx-click=accept]") |> render_click()
    assert body()["plan"]["kcal"] == 2350
    assert [%{"kcal" => 2450} | _] = body()["plans"]
    assert Kitchens.meal(body(), today, "breakfast") == eaten
    assert Kitchen.meals(body(), Kitchen.week_id(Date.add(today, -7))) == past
    refute Kitchens.meal(body(), Date.add(today, 7), "lunch")
  end

  test "a failed answer keeps the message and can be asked again", %{conn: conn} do
    simulate({:ok, 500, "{}"})
    view = conn |> open() |> start()
    say(view, "Non mi piace il seitan")
    assert has_element?(view, "#m-errore")
    assert has_element?(view, "#conversazione .mine", "Non mi piace il seitan")

    # The page was closed in the meantime: the message is safe.
    view = open(conn)
    assert has_element?(view, "#m-errore", "Il tuo messaggio è salvo")
    simulate(says())
    view |> element("#m-errore button[phx-click=retry]") |> render_click()
    render_async(view, 5_000)
    refute has_element?(view, "#m-errore")
    assert Enum.count(talk()["messages"], &(&1["role"] == "user")) == 1
  end

  test "a caution stops the conversation and leaves the values agreed elsewhere", %{conn: conn} do
    simulate(says(%{"caution" => true, "reply" => "Meglio parlarne con un professionista."}))
    view = conn |> open() |> start()
    say(view, "Ho una patologia ai reni")
    refute has_element?(view, "#message-form")
    assert has_element?(view, "a[href='/piano?modifica=concordati']")
    render_submit(view, "say", %{"text" => "Dai, fammi un piano"})
    render_click(view, "accept")
    assert body()["plan"] == nil
    assert Enum.count(talk()["messages"], &(&1["role"] == "user")) == 1
  end

  test "a caution also takes back the plan proposed before it", %{conn: conn} do
    simulate(says(%{"fields" => @rest, "reply" => "Ecco.", "plan" => Kitchens.draft()}))
    view = conn |> open() |> start()
    say(view, "Vorrei un piano")
    assert has_element?(view, "[id^=piano-] button[phx-click=accept]")

    simulate(says(%{"caution" => true, "reply" => "Meglio parlarne con un professionista."}))
    say(view, "Aspetto un bambino")
    refute has_element?(view, "button[phx-click=accept]")
    render_click(view, "accept")
    refute conn |> open() |> has_element?("button[phx-click=accept]")
    assert body()["plan"] == nil
  end

  test "a page left behind cannot accept what it still shows", %{conn: conn} do
    simulate(says(%{"fields" => @rest, "reply" => "Ecco.", "plan" => Kitchens.draft()}))
    view = conn |> open() |> start()
    say(view, "Vorrei un piano")

    # The answer of another tab, before this page hears about it.
    saved = Consultation.load(:home)
    {:ok, _} = Consultation.save(saved, Map.put(saved.body, "caution", true))
    view |> element("[id^=piano-] button[phx-click=accept]") |> render_click()
    assert has_element?(view, "[data-toast=error]", "un’altra scheda")
    refute has_element?(view, "button[phx-click=accept]")
    assert body()["plan"] == nil
  end

  test "deleting forgets the words and the consent, the plan stays", %{conn: conn} do
    Kitchens.ready()
    simulate(says())
    view = conn |> open() |> start()
    say(view, "Una cosa privata")
    plan = body()["plan"]
    view |> element("button[phx-value-name=options]") |> render_click()
    view |> element("#opzioni button[phx-click=delete]") |> render_click()
    refute inspect(talk()) =~ "privata"
    refute talk()["consent_on"]
    assert has_element?(view, "#consenso")
    assert body()["plan"] == plan
  end

  test "a voice message becomes text to read before it is sent", %{conn: conn} do
    simulate({:ok, 200, Jason.encode!(%{text: "Vorrei cene veloci"})})
    view = conn |> open() |> start()

    view
    |> file_input("#audio-upload", :voice, [
      %{name: "vocale.wav", content: wav(32_000), type: "audio/wav"}
    ])
    |> render_upload("vocale.wav")

    render_async(view, 5_000)
    assert_received {:request, "https://api.openai.com/v1/audio/transcriptions", _, _, _}
    assert has_element?(view, "#message-form textarea", "Vorrei cene veloci")
    assert Enum.count(talk()["messages"], &(&1["role"] == "user")) == 0
  end

  test "without a key the app works by hand and says how to connect it", %{conn: conn} do
    view = open(conn)
    refute has_element?(view, "#consenso")
    assert has_element?(view, "a[href='/piano?modifica=mano']", "Compila il piano")
    assert render(view) =~ "Il consulente non è ancora collegato"
  end

  test "the credit of the account is a hard limit", %{conn: conn} do
    simulate(says())
    view = conn |> open() |> start()
    spent = 9_990_000_000
    :ok = AiAccess.metered(:home, "text", 1..spent, fn _ -> {:ok, spent} end)
    say(view, "Ciao")
    refute_received {:request, "https://api.openai.com/v1/responses", _, _, _}
    assert has_element?(view, "#m-errore")
    assert has_element?(view, "#conversazione .mine", "Ciao")
  end
end
