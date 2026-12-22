defmodule DispensaWeb.InterviewLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Interview, Kitchen, Repo}
  alias Ecto.Adapters.SQL.Sandbox

  @endpoint DispensaWeb.Endpoint
  @consent %{"share" => "yes", "adult" => "yes"}
  @changes %{
    "age" => 44,
    "weight" => 82.4,
    "height" => 172,
    "sex" => "male",
    "activity" => "light",
    "goal" => "maintain",
    "mode" => "express",
    "stores" => ["KoRo", "Lidl"],
    "gluten" => true,
    "pizza" => false
  }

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

    transport = fn
      "https://api.openai.com/v1/responses/input_tokens", _, _, _ ->
        {:ok, 200, ~s({"input_tokens":1000})}

      "https://api.openai.com/v1/responses", _, _, raw ->
        params = Jason.decode!(raw)
        input = params["input"]

        if params["text"]["format"]["name"] == "revisione_dispensa" do
          send(pid, {:review, params})
          message = Enum.at(input, 1)["content"]

          result(%{
            caution: message == "Avviso",
            assumptions: "Attività già inclusa nella stima.",
            uncertainty: "Durata degli spostamenti da verificare.",
            follow_up: "Osserva come varia la fame.",
            fields: %{weight: 99}
          })
        else
          send(pid, {:chat, input})

          case List.last(input)["content"] do
            "Correzione" ->
              ai_reply(%{"weight" => 79}, false)

            "Aiuto" ->
              ai_reply(%{"age" => 35}, true)

            "Riprova" ->
              {:ok, 429, ""}

            "Perché?" ->
              ai_reply(%{}, false)

            "Aspetta" ->
              send(pid, {:waiting, self()})

              receive do
                :continue -> ai_reply(@changes, false)
              after
                3_000 -> {:error, :timeout}
              end

            _ ->
              ai_reply(@changes, false)
          end
        end

      "https://api.openai.com/v1/audio/transcriptions", _, _, raw ->
        send(pid, {:audio, raw})
        {:ok, 200, Jason.encode!(%{text: "Faccio yoga."})}
    end

    Application.put_env(:dispensa, Interview, api_key: "mock", transport: transport)

    conn =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    {:ok, view, _} = live(recycle(conn), "/profilo")
    %{view: view, conn: conn, initial: Kitchen.load(:home).body}
  end

  defp ai_reply(fields, caution) do
    result(%{reply: "Controlla la scheda.", fields: fields, caution: caution})
  end

  defp result(data) do
    text = Jason.encode!(data)

    {:ok, 200,
     Jason.encode!(%{
       status: "completed",
       usage: %{input_tokens: 1000, output_tokens: 100},
       output: [
         %{type: "message", content: [%{type: "output_text", text: text}]}
       ]
     })}
  end

  defp enter(view) do
    render_click(view, "chat")
    view |> form("#ai-consent", @consent) |> render_submit()
    assert has_element?(view, "#message-form")
  end

  defp ask(view, text) do
    view |> form("#message-form", %{"message" => text}) |> render_submit()
    render_async(view, 2000)
  end

  test "an active key alone or partial consent never sends a request", %{view: view} do
    render_submit(view, "consent", @consent)
    render_submit(view, "ask", %{"message" => "Test"})
    render_click(view, "chat")

    for choice <- ["share", "adult"] do
      render_submit(view, "consent", %{choice => "yes"})
      render_submit(view, "ask", %{"message" => "Test"})
      assert has_element?(view, "#ai-consent")
    end

    render_async(view, 2000)
    refute_received {:chat, _}
    refute_received {:audio, _}
    refute Repo.get(Kitchen, "integration.openai.usage")
  end

  test "chat fields reach the form, an explanation uses the local estimate and only confirmation saves",
       %{view: view, initial: initial} do
    enter(view)
    assert has_element?(view, "#ai-budget", "10,000 USD")
    assert ask(view, "La mia giornata") =~ "Controlla la scheda."
    assert has_element?(view, "#ai-budget", "9,988 USD")
    assert_receive {:chat, [context, %{"content" => "La mia giornata"}]}
    assert Jason.decode!(context["content"])["proposta"] == nil
    assert has_element?(view, ".profile-chips", "44 anni")

    render_click(view, "edit")
    assert has_element?(view, "#profile-form input[name=weight][value='82.4']")
    assert has_element?(view, "select[name=mode] option[value=express][selected]")
    assert has_element?(view, "input[value=KoRo][checked]")
    refute has_element?(view, "input[value=Tigros][checked]")
    refute has_element?(view, "input[name=pizza][checked]")
    view |> form("#profile-form", %{"eligible" => "yes"}) |> render_submit()
    assert has_element?(view, "#profile-targets[phx-submit=confirm]")

    render_click(view, "chat")
    ask(view, "Perché?")
    assert_receive {:chat, [updated | _]}
    proposal = Jason.decode!(updated["content"])["proposta"]
    assert is_number(proposal["kcal"])
    assert proposal["salt"] == 5
    render_click(view, "proposal")
    render_submit(view, "confirm", %{})
    assert Kitchen.load(:home).body == initial

    view |> form("#profile-targets", %{"confirm" => "yes"}) |> render_submit()
    assert_redirect(view, "/")
    saved = Kitchen.load(:home).body
    assert saved["profile"]["weight"] == 82.4
    assert saved["targets"]["kcal"] == proposal["kcal"]
    assert saved["stores"]["preferred"] == ["KoRo", "Lidl"]
    refute Jason.encode!(saved) =~ "La mia giornata"
  end

  test "review requires consent and an estimate, runs once and never edits or saves the draft", %{
    view: view,
    initial: initial
  } do
    render_click(view, "review")
    enter(view)
    render_click(view, "review")
    ask(view, "La mia giornata")
    render_click(view, "edit")
    view |> form("#profile-form", %{"eligible" => "yes"}) |> render_submit()
    refute_received {:review, _}
    view |> element("#estimate-review button") |> render_click()
    render_async(view, 2000)
    assert_receive {:review, params}
    assert params["model"] == "gpt-6.3-astra"
    assert params["reasoning"]["effort"] == "high"
    assert params["text"]["format"]["strict"]
    refute Map.has_key?(params["text"]["format"]["schema"]["properties"], "fields")
    [context, %{"content" => "La mia giornata"}, _] = params["input"]
    kcal = Jason.decode!(context["content"])["proposta"]["kcal"]
    assert is_number(kcal)
    assert has_element?(view, "#estimate-review", "Durata degli spostamenti")
    assert has_element?(view, "#estimate-review", "Osserva come varia la fame")
    render_click(view, "review")
    render_async(view, 2000)
    refute_received {:review, _}
    assert Kitchen.load(:home).body == initial
    view |> form("#profile-targets", %{"confirm" => "yes"}) |> render_submit()
    assert_redirect(view, "/")
    saved = Kitchen.load(:home).body
    assert saved["profile"]["weight"] == 82.4
    assert saved["targets"]["kcal"] == kcal
    refute Jason.encode!(saved) =~ "Durata degli spostamenti"
  end

  test "a warning during review invalidates the proposal", %{view: view, initial: initial} do
    enter(view)
    ask(view, "Avviso")
    render_click(view, "edit")
    view |> form("#profile-form", %{"eligible" => "yes"}) |> render_submit()
    render_click(view, "review")
    render_async(view, 2000)
    assert has_element?(view, "#conversation", "professionista")
    refute has_element?(view, "#profile-targets")
    refute has_element?(view, "#message-form")
    render_click(view, "proposal")
    render_submit(view, "confirm", %{"confirm" => "yes"})
    assert Kitchen.load(:home).body == initial
    render_click(view, "manual")
    assert has_element?(view, "#profile-targets[phx-submit=manual-targets]")
  end

  test "correcting a profile invalidates a previous estimate", %{view: view, initial: initial} do
    enter(view)
    ask(view, "La mia giornata")
    render_click(view, "edit")
    view |> form("#profile-form", %{"eligible" => "yes"}) |> render_submit()
    assert has_element?(view, "#profile-targets[phx-submit=confirm]")
    render_click(view, "review")
    render_async(view, 2000)
    assert has_element?(view, "#estimate-review [role=status]")
    render_click(view, "chat")
    ask(view, "Correzione")
    assert has_element?(view, ".profile-chips", "79 kg")
    refute has_element?(view, "[phx-click=proposal]")
    render_click(view, "proposal")
    refute has_element?(view, "#profile-targets")
    render_click(view, "edit")
    view |> form("#profile-form", %{"eligible" => "yes"}) |> render_submit()
    refute has_element?(view, "#estimate-review [role=status]")
    assert Kitchen.load(:home).body == initial
  end

  test "progress summary uses observed days only and shares just the edited message", %{
    conn: conn
  } do
    today = DispensaWeb.Display.today_in_rome()
    day = fn offset -> Date.to_iso8601(Date.add(today, offset)) end
    doc = Kitchen.load(:home)
    profile = Map.put(@changes, "saved_on", day.(-30))

    progress = %{
      day.(-20) => %{"weight" => 88.9},
      day.(-3) => %{"hunger" => "high"},
      day.(-2) => %{"energy" => "low"},
      day.(-1) => %{"energy" => "medium"}
    }

    {:ok, _} =
      Kitchen.save(doc, Map.merge(doc.body, %{"profile" => profile, "progress" => progress}))

    {:ok, view, _} = live(recycle(conn), "/profilo")
    render_click(view, "follow-up")
    view |> form("#ai-consent", @consent) |> render_submit()
    assert has_element?(view, "#message-form textarea", "Pesate insufficienti")
    assert has_element?(view, "#message-form textarea", "Fame alta: 1 su 1")
    assert has_element?(view, "#message-form textarea", "Energia bassa: 1 su 2")
    refute has_element?(view, "#message-form textarea", "Ultimo peso")
    refute_received {:chat, _}
    ask(view, "Vorrei rivedere gli orari.")
    assert_receive {:chat, [context, %{"content" => "Vorrei rivedere gli orari."}]}
    refute context["content"] =~ "progress"
    refute context["content"] =~ "Fame alta"
  end

  test "exhausting the account allowance prevents further API calls without blocking manual entry",
       %{view: view} do
    enter(view)

    for _ <- 1..24,
        do: assert(:ok == Dispensa.AiAccess.metered(:home, "text", 1..1, fn n -> {:ok, n} end))

    assert ask(view, "Nuovo messaggio") =~ "Limite giornaliero"
    refute_received {:chat, _}
    render_click(view, "manual")
    assert has_element?(view, "#profile-targets[phx-submit=manual-targets]")
  end

  test "a safety flag blocks further chat and automatic estimates while keeping manual input", %{
    view: view,
    initial: initial
  } do
    enter(view)
    assert ask(view, "Aiuto") =~ "professionista"
    assert_receive {:chat, _}
    refute has_element?(view, "#message-form")
    render_click(view, "edit")
    refute has_element?(view, "#profile-form")
    render_submit(view, "ask", %{"message" => "Ancora"})
    render_async(view, 2000)
    refute_received {:chat, _}
    render_click(view, "manual")
    assert has_element?(view, "#profile-targets[phx-submit=manual-targets]")
    assert Kitchen.load(:home).body == initial
  end

  test "clear discards unsaved fields and conversation, cancels work and requires new consent", %{
    view: view,
    initial: initial
  } do
    enter(view)
    ask(view, "Bozza privata")
    assert_receive {:chat, _}
    render_submit(view, "ask", %{"message" => "Aspetta"})
    assert_receive {:chat, _}, 2000
    assert_receive {:waiting, worker}, 2000
    render_click(view, "clear-chat")
    send(worker, :continue)
    refute render_async(view, 2000) =~ "Bozza privata"
    render_click(view, "chat")
    assert has_element?(view, "#ai-consent")
    render_submit(view, "consent", @consent)
    refute has_element?(view, ".profile-chips", "44 anni")
    ask(view, "Perché?")
    assert_receive {:chat, [context, %{"content" => "Perché?"}]}
    refute Jason.decode!(context["content"])["profilo"]["age"]
    assert Kitchen.load(:home).body == initial
  end

  test "a failed response restores the draft and is excluded from subsequent context", %{
    view: view
  } do
    enter(view)
    ask(view, "Riprova")
    assert_receive {:chat, _}
    assert has_element?(view, "textarea[name=message]", "Riprova")
    refute has_element?(view, "#conversation", "Riprova")
    ask(view, "Perché?")
    assert_receive {:chat, [_, %{"content" => "Perché?"}]}
  end

  test "voice upload produces an editable draft before the user explicitly sends it", %{
    view: view,
    initial: initial
  } do
    enter(view)
    render_change(view, "compose", %{"message" => "La sera"})

    bytes =
      <<"RIFF", 40::little-32, "WAVEfmt ", 16::little-32, 1::little-16, 1::little-16,
        16_000::little-32, 32_000::little-32, 2::little-16, 16::little-16, "data", 4::little-32,
        20, 255, 1, 2>>

    sample =
      file_input(view, "#audio-upload", :voice, [
        %{name: "voce.wav", type: "audio/wav", content: bytes}
      ])

    render_upload(sample, "voce.wav")
    render_async(view, 2000)
    assert_receive {:audio, multipart}
    assert :binary.match(multipart, bytes) != :nomatch
    refute_received {:chat, _}
    assert has_element?(view, "textarea[name=message]", "La sera Faccio yoga.")
    ask(view, "La sera faccio acroyoga.")
    assert_receive {:chat, [_, %{"content" => "La sera faccio acroyoga."}]}
    assert Kitchen.load(:home).body == initial
  end

  test "total spending cap preserves the draft and allows manual completion", %{view: view} do
    assert :ok =
             Dispensa.AiAccess.metered(:home, "text", 10_000_000_000..10_000_000_000, fn n ->
               {:ok, n}
             end)

    enter(view)
    assert ask(view, "Nuovo messaggio") =~ "10 USD non basta"
    assert has_element?(view, "textarea[name=message]", "Nuovo messaggio")
    refute_received {:chat, _}
    render_click(view, "edit")
    assert has_element?(view, "#profile-form")
  end
end
