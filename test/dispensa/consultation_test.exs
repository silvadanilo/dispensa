defmodule Dispensa.ConsultationTest do
  use ExUnit.Case, async: true, group: :owner_ai
  import Dispensa.FakeAi
  alias Dispensa.{AiAccess, Consultation, Kitchen, Kitchens, Plan, Repo}
  alias Ecto.Adapters.SQL.Sandbox

  @today ~D[2026-12-23]
  @url "https://api.openai.com/v1/responses"

  setup do
    owner = Sandbox.start_owner!(Repo, shared: false)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    :ok
  end

  defp said(text, fields \\ %{}) do
    body = Map.merge(Consultation.empty(), %{"fields" => fields, "consent_on" => "2026-12-23"})
    {:ok, body} = Consultation.add_user(body, text)
    body
  end

  defp reply(body, kitchen \\ Kitchen.initial()),
    do: Consultation.reply(:home, body, kitchen, Kitchen.catalog("catalog"), @today)

  defp last(body), do: List.last(body["messages"])

  test "the conversation starts with a question and keeps what the person confirms" do
    simulate(says(%{"fields" => %{"age" => 44, "weight" => 81.2, "goal" => nil}}))
    assert [%{"role" => "assistant", "chips" => [_ | _]}] = Consultation.empty()["messages"]

    {:ok, body} = reply(said("Ho 44 anni e peso 81,2 kg", %{"height" => 172}))
    assert body["fields"] == %{"age" => 44, "weight" => 81.2, "height" => 172}

    assert %{"text" => "Qual è il tuo obiettivo?", "chips" => ["Dimagrire", "Mantenere"]} =
             last(body)

    refute body["caution"]
    refute Consultation.waiting?(body)
    assert Consultation.missing(body["fields"]) == ~w(sex activity goal)
  end

  test "the model receives the limits of the server, the dialogue and nothing else" do
    simulate(says())
    kitchen = Kitchens.planned(Kitchen.initial())
    kitchen = Map.merge(kitchen, %{"stock" => %{"private-food" => 1}, "imports" => "private"})
    kitchen = put_in(kitchen, ["ratings", "tempeh"], 5)
    {:ok, _} = reply(said("Come va?", Kitchens.fields()), kitchen)

    assert_receive {:request, @url, _, _, raw}
    refute raw =~ "private"
    data = Jason.decode!(raw)
    [context | dialogue] = data["input"]
    context = Jason.decode!(context["content"])
    {:ok, limits} = Plan.limits(Kitchens.fields())
    assert context["limiti"]["kcal_min"] == limits["kcal_min"]
    assert context["limiti"]["kcal_max"] == limits["kcal_max"]
    assert context["persona"] == Kitchens.fields()
    assert context["piano_attuale"]["kcal"] == 2450
    assert [%{"role" => "assistant"}, %{"role" => "user", "content" => "Come va?"}] = dialogue

    schema = data["text"]["format"]["schema"]
    assert data["text"]["format"]["strict"]
    assert schema["additionalProperties"] == false
    fields = schema["properties"]["fields"]
    assert fields["additionalProperties"] == false
    assert Enum.sort(fields["required"]) == Enum.sort(Map.keys(fields["properties"]))
    refute Map.has_key?(fields["properties"], "vegan")
  end

  test "coming back, the model knows how it is going, or that nothing can be said yet" do
    simulate(says())
    kitchen = Kitchens.planned(Kitchen.initial(), %{}, @today)

    weigh = fn count ->
      for i <- 0..(count - 1), into: %{} do
        {Date.to_iso8601(Date.add(@today, -2 * i)), %{"weight" => 79.0 + i * 0.1}}
      end
    end

    trend = fn kitchen ->
      {:ok, _} = reply(said("Come sta andando?", Kitchens.fields()), kitchen)
      assert_receive {:request, @url, _, _, raw}
      [context | _] = Jason.decode!(raw)["input"]
      Jason.decode!(context["content"])["andamento"]
    end

    refute trend.(kitchen)
    one = trend.(Map.put(kitchen, "progress", weigh.(1)))
    assert %{"ultimo_peso" => 79.0, "tendenza" => "poche misure" <> _} = one
    refute one["variazione_a_settimana"]
    month = trend.(Map.put(kitchen, "progress", weigh.(12)))
    assert %{"peso_di_fondo" => 79.0, "variazione_a_settimana" => -0.35, "misure" => 12} = month
  end

  test "a plan is checked by the server and changes nothing until it is accepted" do
    # 1,200 kcal and 400 g of protein are not acceptable for anyone.
    draft = Kitchens.draft(%{"kcal" => 1200, "protein" => 400, "why" => "Bastano 1200 kcal."})
    simulate(says(%{"reply" => "Guarda la scheda.", "plan" => draft}))
    kitchen = Kitchen.load(:home)
    {:ok, body} = reply(said("Va bene", Kitchens.fields()), kitchen.body)

    {:ok, limits} = Plan.limits(Kitchens.fields())
    %{"plan" => plan, "notes" => notes} = Consultation.proposal(body)
    assert plan["kcal"] == limits["kcal_min"]
    assert plan["protein"] <= limits["proteine_max"]
    assert length(notes) == 2
    # The numbers on the card are the checked ones: the text cannot repeat others.
    assert plan["why"] == ""
    assert Kitchen.load(:home).body == kitchen.body

    body = Consultation.accepted(body, @today)
    assert Consultation.proposal(body)["accepted_on"] == "2026-12-23"
    assert last(body)["text"] =~ "Il piano è in uso"
  end

  test "a plan without the six measures becomes a question" do
    simulate(says(%{"plan" => Kitchens.draft()}))
    {:ok, body} = reply(said("Decidi tu", Map.drop(Kitchens.fields(), ~w(age sex))))
    refute Consultation.proposal(body)
    assert last(body)["text"] =~ "quanti anni hai"
    assert last(body)["text"] =~ "valori maschili o femminili"
  end

  test "situations for a professional stop the plan, whatever the model says" do
    for {answer, fields} <- [
          {%{"caution" => true, "plan" => Kitchens.draft()}, Kitchens.fields()},
          {%{"fields" => %{"age" => 17}}, %{}},
          {%{"fields" => %{"age" => 65}}, %{}},
          {%{"plan" => Kitchens.draft()}, %{Kitchens.fields() | "weight" => 48}}
        ] do
      simulate(says(answer))
      {:ok, body} = reply(said("Eccomi", fields))
      assert body["caution"]
      refute Consultation.proposal(body)
      assert last(body)["text"] =~ "professionista"
    end
  end

  test "animal products are never suggested, but a sentence about the rule stays" do
    simulate(says(%{"reply" => "Aggiungi due uova al pasto.", "suggestions" => ["Uova", "Tofu"]}))
    {:ok, body} = reply(said("Vorrei piatti con uova"))
    assert last(body)["text"] =~ "solo piatti vegani"
    refute last(body)["text"] =~ "due uova"
    assert last(body)["chips"] == ["Tofu"]

    draft = Kitchens.draft(%{"tips" => ["Prova la bistecca.", "Tieni del tofu in casa."]})
    simulate(says(%{"plan" => draft}))
    {:ok, body} = reply(said("Ok", Kitchens.fields()))
    assert Consultation.proposal(body)["plan"]["tips"] == ["Tieni del tofu in casa."]

    text = "Le proposte non includono prodotti di origine animale. Quanti anni hai?"
    simulate(says(%{"reply" => text}))
    {:ok, body} = reply(said("Ciao"))
    assert last(body)["text"] == text
  end

  test "incomplete answers keep the conversation as it was" do
    for broken <- [
          answer(%{"reply" => "Ciao"}),
          answer(%{"reply" => " ", "caution" => false}),
          answer("solo testo"),
          {:ok, 200, Jason.encode!(%{status: "incomplete"})}
        ] do
      simulate(broken)
      assert {:error, message} = reply(said("Ciao"))
      assert message =~ "Riprova"
    end

    # Values out of scale or invented are ignored, the rest is used.
    simulate(
      says(%{"fields" => %{"height" => "180", "sex" => "x", "weight" => 900, "age" => 30}})
    )

    {:ok, body} = reply(said("Ciao"))
    assert body["fields"] == %{"age" => 30}
  end

  test "the answer is saved even when nobody is looking, once and in the right kitchen" do
    simulate(says())
    Consultation.subscribe({:user, 7})
    {:ok, body} = Consultation.add_user(Consultation.empty(), "Ciao")
    {:ok, doc} = Consultation.save(Consultation.load({:user, 7}), body)
    assert Consultation.waiting?(doc.body)
    assert Consultation.pending?(doc.body, System.system_time(:second))

    assert {:ok, saved} =
             Consultation.answer({:user, 7}, doc, Kitchen.initial(), %{}, @today)

    version = saved.version
    assert_receive {:consultation, ^version}
    assert Consultation.load({:user, 7}).body == saved.body
    refute Consultation.pending?(saved.body, System.system_time(:second))
    assert Consultation.load(:home).body == Consultation.empty()

    # Another tab answered in the meantime: nothing is overwritten.
    assert {:error, message} =
             Consultation.answer({:user, 7}, doc, Kitchen.initial(), %{}, @today)

    assert message =~ "altra scheda"
    assert Consultation.load({:user, 7}).body == saved.body
    assert Consultation.save(doc, Consultation.empty()) == :stale

    assert Consultation.delete({:user, 7}) == :ok
    assert Consultation.load({:user, 7}).body == Consultation.empty()
    assert Consultation.delete({:user, 7}) == :ok
  end

  test "a new conversation in two tabs is created once" do
    first = Consultation.load(:home)
    second = Consultation.load(:home)
    {:ok, body} = Consultation.add_user(Consultation.empty(), "Uno")
    assert {:ok, _} = Consultation.save(first, body)
    {:ok, other} = Consultation.add_user(Consultation.empty(), "Due")
    assert Consultation.save(second, other) == :stale
    assert last(Consultation.load(:home).body)["text"] == "Uno"
  end

  test "messages that cannot be sent are refused before spending anything" do
    simulate(says())
    assert {:error, _} = Consultation.add_user(Consultation.empty(), "   ")

    assert {:error, _} =
             Consultation.add_user(Consultation.empty(), String.duplicate("x", 2001))

    assert {:error, _} = reply(Consultation.empty())
    refute_received {:request, _, _, _, _}
    assert AiAccess.remaining(:home) == 10_000_000_000
  end

  test "a long conversation keeps the latest messages" do
    body =
      Enum.reduce(1..120, Consultation.empty(), fn i, body ->
        {:ok, body} = Consultation.add_user(body, "Messaggio #{i}")
        body
      end)

    assert length(body["messages"]) == 80
    assert last(body)["text"] == "Messaggio 120"
    simulate(says())
    {:ok, _} = reply(body)
    assert_receive {:request, @url, _, _, raw}
    # The data of the kitchen and the last forty messages.
    assert length(Jason.decode!(raw)["input"]) == 41
  end
end
