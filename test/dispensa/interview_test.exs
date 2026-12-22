defmodule Dispensa.InterviewTest do
  use ExUnit.Case, async: false
  alias Dispensa.{AiAccess, Interview, Repo}
  alias Ecto.Adapters.SQL.Sandbox
  @message %{"role" => "user", "content" => "Ho 44 anni."}
  @ceiling 1500 * 8000 + 8192 * 40_000
  @cost 1500 * 8000 + 100 * 40_000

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

    :ok
  end

  defp simulate(response, opts \\ []) do
    Application.put_env(:dispensa, Interview,
      api_key: Keyword.get(opts, :key, "test"),
      transport: fn url, headers, content_type, payload ->
        send(self(), {:request, url, headers, content_type, payload})

        if String.ends_with?(url, "/input_tokens"),
          do: Keyword.get(opts, :count, {:ok, 200, ~s({"input_tokens":1500})}),
          else: response
      end
    )
  end

  defp response(fields, caution \\ false) do
    json =
      Jason.encode!(%{
        "reply" => "Qual è il tuo obiettivo?",
        "fields" => fields,
        "caution" => caution
      })

    {:ok, 200,
     Jason.encode!(%{
       status: "completed",
       usage: %{
         input_tokens: 1500,
         input_tokens_details: %{cached_tokens: 0},
         output_tokens: 100
       },
       output: [
         %{type: "reasoning"},
         %{type: "message", content: [%{type: "output_text", text: json}]}
       ]
     })}
  end

  test "only sends recent dialogue and selected fields, extracting confirmed changes" do
    changes = %{"age" => 44, "weight" => 81.2, "pizza" => false, "stores" => ["KoRo", "Lidl"]}
    simulate(response(Map.merge(changes, %{"kcal" => 1, "token" => "private", "goal" => nil})))
    profile = %{"weight" => 80, "email" => "private"}

    history =
      [%{@message | "content" => "private"}] ++
        List.duplicate(Map.put(@message, "name", "private"), 48)

    assert Interview.available?()

    assert {:ok, %{"fields" => ^changes, "caution" => false}} =
             Interview.chat(:home, history, profile, %{"kcal" => 2000, "notes" => "private"})

    assert_receive {:request, "https://api.openai.com/v1/responses/input_tokens", _, _, count}

    assert_receive {:request, "https://api.openai.com/v1/responses", headers, "application/json",
                    raw}

    assert {"authorization", "Bearer test"} in headers
    refute raw =~ "private"
    data = Jason.decode!(raw)
    assert data["store"] == false
    assert data["service_tier"] == "default"
    assert data["model"] == "gpt-6.3-astra"
    assert data["reasoning"] == %{"effort" => "high"}
    assert data["prompt_cache_options"] == %{"mode" => "explicit"}
    refute raw =~ "prompt_cache_breakpoint"
    assert data["max_output_tokens"] == 8192
    assert Jason.decode!(count) == Map.take(data, ~w(model instructions input text reasoning))
    assert AiAccess.remaining(:home) == 10_000_000_000 - @cost
    assert data["text"]["format"]["strict"]
    assert data["text"]["format"]["type"] == "json_schema"
    schema = data["text"]["format"]["schema"]
    assert schema["additionalProperties"] == false
    fields = schema["properties"]["fields"]
    assert fields["additionalProperties"] == false
    assert Enum.sort(fields["required"]) == Enum.sort(Map.keys(fields["properties"]))
    assert fields["properties"]["stores"]["items"]["enum"] == Dispensa.Stores.retailers()
    assert length(data["input"]) == 49

    assert Jason.decode!(hd(data["input"])["content"]) ==
             %{"profilo" => %{"weight" => 80}, "proposta" => %{"kcal" => 2000}}

    assert List.last(data["input"]) == @message
  end

  test "unsafe situations and underage users get a fixed answer and no automated changes" do
    for result <- [
          response(%{"age" => 17}),
          response(%{"age" => 65}),
          response(%{"age" => 27}, true)
        ] do
      simulate(result)

      assert {:ok, %{"caution" => true, "reply" => reply, "fields" => fields}} =
               Interview.chat(:home, [@message], %{}, nil)

      assert fields == %{}
      assert reply =~ "professionista"
    end
  end

  test "review rejects invalid sections and never exposes new targets or unsafe suggestions" do
    for text <- ["Prova con 1600 kcal.", "Mangia una bistecca.", " ", nil] do
      data = %{
        assumptions: "Attività.",
        uncertainty: text,
        follow_up: "Rivedi gli orari.",
        caution: false
      }

      item = %{type: "message", content: [%{type: "output_text", text: Jason.encode!(data)}]}
      simulate({:ok, 200, Jason.encode!(%{status: "completed", output: [item]})})

      assert {:error, "Risposta incompleta" <> _} =
               Interview.review(:home, [], %{"age" => 32}, %{"kcal" => 2000})
    end
  end

  test "model prices cannot cross between photos and interviews" do
    assert {:error, _} = Dispensa.AiPricing.rates(:photo, "gpt-6.3-astra")
    assert {:error, _} = Dispensa.AiPricing.rates(:interview, "gpt-5.4-mini")
    assert {:ok, rates} = Dispensa.AiPricing.rates(:interview, "gpt-6.3-astra")
    assert Dispensa.AiPricing.text(rates, 8192).last == 589_824_000
  end

  test "handles unknown values, malformed and refused responses without exposing raw output" do
    for invalid <- [
          response(%{"mode" => "bad"}),
          response(%{"height" => "180"}),
          response(%{"stores" => ["private"]}),
          {:ok, 200, "not-json"},
          {:ok, 200,
           Jason.encode!(%{
             status: "completed",
             usage: %{
               input_tokens: 1500,
               input_tokens_details: %{cached_tokens: 1000},
               output_tokens: 100
             },
             output: [%{type: "message", content: [%{type: "refusal", refusal: "private"}]}]
           })},
          {:ok, 200, Jason.encode!(%{status: "incomplete"})},
          {:ok, 401, "private"},
          {:error, :timeout}
        ] do
      simulate(invalid)
      assert {:error, message} = Interview.chat(:home, [@message], %{}, nil)
      refute message =~ "private"
    end

    simulate({:ok, 429, "private"})
    assert {:error, "Limite" <> _} = Interview.chat(:home, [@message], %{}, nil)
  end

  test "refuses invalid roles, long messages, excessive audio and missing credentials locally" do
    simulate(response(%{}))

    assert {:error, _} =
             Interview.chat(:home, [%{@message | "role" => "system"}, @message], %{}, nil)

    assert {:error, _} =
             Interview.chat(
               :home,
               [%{@message | "content" => String.duplicate("x", 2001)}],
               %{},
               nil
             )

    assert {:error, _} = Interview.transcribe(:home, "a", "text/plain")
    assert {:error, _} = Interview.transcribe(:home, :binary.copy(<<0>>, 4_000_001), "audio/webm")
    simulate(response(%{}), key: "")
    refute Interview.available?()
    assert {:error, _} = Interview.chat(:home, [@message], %{}, nil)
    assert {:error, _} = Interview.transcribe(:home, "a", "audio/webm")
    refute_received {:request, _, _, _, _}
  end

  test "transcription returns the draft and sends exactly one multipart request" do
    simulate({:ok, 200, Jason.encode!(%{"text" => "  Faccio yoga. "})})
    audio = wav(32_002)
    assert {:ok, "Faccio yoga."} = Interview.transcribe(:home, audio, "audio/wav")

    assert_receive {:request, "https://api.openai.com/v1/audio/transcriptions", _,
                    "multipart/form-data; boundary=" <> boundary, body}

    assert String.starts_with?(body, "--#{boundary}\r\n")
    assert body =~ "name=\"model\""
    assert body =~ "filename=\"voce.wav\"\r\nContent-Type: audio/wav\r\n\r\n"
    assert AiAccess.remaining(:home) == 10_000_000_000 - 2 * 75_000
    assert String.ends_with?(body, audio <> "\r\n--#{boundary}--\r\n")
    refute_received {:request, _, _, _, _}
  end

  defp wav(size) do
    pcm = :binary.copy(<<42>>, size)

    <<"RIFF", size + 36::little-32, "WAVEfmt ", 16::little-32, 1::little-16, 1::little-16,
      16_000::little-32, 32_000::little-32, 2::little-16, 16::little-16, "data", size::little-32,
      pcm::binary>>
  end

  defp leave(n) do
    used = 10_000_000_000 - n
    assert :ok = AiAccess.metered(:home, "text", used..used, fn held -> {:ok, held} end)
  end

  test "rejects compressed, oversized and mislabelled audio before spending anything" do
    simulate({:ok, 200, Jason.encode!(%{text: "Ok"})})

    for invalid <- ["OggS", wav(0), wav(3), wav(32) <> "extra", wav(1_920_002)] do
      assert {:error, _} = Interview.transcribe(:home, invalid, "audio/wav")
    end

    refute_received {:request, _, _, _, _}
    assert {:ok, "Ok"} = Interview.transcribe(:home, wav(1_920_000), "audio/wav")
    assert AiAccess.remaining(:home) == 10_000_000_000 - 4_500_000
  end

  test "the last fraction of a dollar cannot be spent twice or borrowed across accounts" do
    simulate({:ok, 200, Jason.encode!(%{text: "Ok"})})
    leave(75_000)
    assert {:error, _} = Interview.transcribe(:home, wav(32_002), "audio/wav")
    assert {:error, _} = Interview.chat(:home, [@message], %{}, nil)
    refute_received {:request, _, _, _, _}

    assert {:ok, "Ok"} = Interview.transcribe(:home, wav(32_000), "audio/wav")
    assert_receive {:request, _, _, _, _}
    assert AiAccess.remaining(:home) == 0
    assert {:error, _} = Interview.transcribe(:home, wav(2), "audio/wav")
    refute_received {:request, _, _, _, _}
    assert {:ok, "Ok"} = Interview.transcribe({:user, 1}, wav(32_000), "audio/wav")
    assert AiAccess.remaining({:user, 1}) == 9_999_925_000
  end

  test "near the cap, preflight includes instructions and schema and reserves all output tokens" do
    leave(@ceiling)
    simulate(response(%{}), count: {:ok, 200, ~s({"input_tokens":1501})})
    assert {:error, msg} = Interview.chat(:home, [@message], %{}, nil)
    assert msg =~ "10 USD"
    assert_receive {:request, "https://api.openai.com/v1/responses/input_tokens", _, _, _}
    refute_received {:request, _, _, _, _}
    assert AiAccess.remaining(:home) == @ceiling

    Application.put_env(:dispensa, Interview,
      api_key: "mock",
      transport: fn url, _, _, raw ->
        send(self(), {:api, Jason.decode!(raw)})

        if String.ends_with?(url, "/input_tokens"),
          do: {:ok, 200, Jason.encode!(%{input_tokens: 1500})},
          else: response(%{})
      end
    )

    assert {:ok, _} = Interview.chat(:home, [@message], %{}, nil)
    assert_receive {:api, count}
    assert_receive {:api, full}
    assert count == Map.take(full, ~w(model instructions input text reasoning))
    assert AiAccess.remaining(:home) == @ceiling - @cost
  end

  test "failed token preflight never generates or consumes the remaining balance" do
    for result <- [
          {:error, :timeout},
          {:ok, 200, "{}"},
          {:ok, 200, ~s({"input_tokens":-1})},
          {:ok, 200, ~s({"input_tokens":32769})}
        ] do
      simulate(response(%{}), count: result)
      assert {:error, _} = Interview.chat(:home, [@message], %{}, nil)
      assert_receive {:request, "https://api.openai.com/v1/responses/input_tokens", _, _, _}
      refute_received {:request, _, _, _, _}
      assert AiAccess.remaining(:home) == 10_000_000_000
    end
  end

  test "billed incomplete replies count, explicit refusals release the hold, timeouts keep it" do
    simulate(
      {:ok, 200,
       Jason.encode!(%{status: "incomplete", usage: %{input_tokens: 1500, output_tokens: 800}})}
    )

    assert {:error, _} = Interview.chat(:home, [@message], %{}, nil)
    left = 10_000_000_000 - (1500 * 8000 + 800 * 40_000)
    assert AiAccess.remaining(:home) == left

    for status <- [401, 429] do
      simulate({:ok, status, "rejected"})
      assert {:error, _} = Interview.chat(:home, [@message], %{}, nil)
      assert AiAccess.remaining(:home) == left
    end

    simulate({:error, :timeout})
    assert {:error, _} = Interview.chat(:home, [@message], %{}, nil)
    assert AiAccess.remaining(:home) == left - @ceiling
    simulate({:ok, 200, ~s({"usage":{"input_tokens":-1,"output_tokens":5}})})
    assert {:error, _} = Interview.chat(:home, [@message], %{}, nil)
    assert AiAccess.remaining(:home) == left - 2 * @ceiling
  end

  test "unpriced model overrides cannot use the API" do
    names = ~w(OPENAI_INTERVIEW_MODEL OPENAI_TRANSCRIBE_MODEL)
    original = Map.new(names, &{&1, System.get_env(&1)})

    on_exit(fn ->
      for {k, v} <- original, do: if(v, do: System.put_env(k, v), else: System.delete_env(k))
    end)

    for k <- names, do: System.put_env(k, "unknown")
    simulate(response(%{}))
    assert {:error, _} = Interview.chat(:home, [@message], %{}, nil)
    assert {:error, _} = Interview.transcribe(:home, wav(32_000), "audio/wav")
    refute_received {:request, _, _, _, _}
    assert AiAccess.remaining(:home) == 10_000_000_000
  end

  test "an AI reply cannot opt an account out of vegan proposals or suggest animal products" do
    {:ok, 200, raw} = response(%{"vegan" => false, "age" => 44})

    simulate(
      {:ok, 200, String.replace(raw, "Qual è il tuo obiettivo?", "Aggiungi due uova al pasto.")}
    )

    assert {:ok, %{"reply" => reply, "fields" => %{"age" => 44} = fields}} =
             Interview.chat(
               :home,
               [%{@message | "content" => "Vorrei piatti con uova"}],
               %{},
               nil
             )

    assert reply =~ "solo piatti vegani"
    refute reply =~ "uova"
    refute Map.has_key?(fields, "vegan")
    assert_receive {:request, _, _, _, payload}
    data = Jason.decode!(payload)
    assert data["instructions"] =~ "inserimenti manuali sono liberi"

    refute Map.has_key?(
             data["text"]["format"]["schema"]["properties"]["fields"]["properties"],
             "vegan"
           )
  end

  test "pre-flight connect errors release the hold and policy disclaimers stay intact" do
    simulate({:connect_error, :econnrefused})
    assert {:error, _} = Interview.chat(:home, [@message], %{}, nil)
    assert AiAccess.remaining(:home) == 10_000_000_000

    {:ok, 200, raw} = response(%{"age" => 40})

    simulate(
      {:ok, 200,
       String.replace(
         raw,
         "Qual è il tuo obiettivo?",
         "Le proposte non includono prodotti di origine animale. Quanti anni hai?"
       )}
    )

    assert {:ok, %{"reply" => reply}} = Interview.chat(:home, [@message], %{}, nil)
    assert reply =~ "Quanti anni hai?"

    simulate({:ok, 200, String.replace(raw, "Qual è il tuo obiettivo?", "Mangia una bistecca.")})
    assert {:ok, %{"reply" => blocked}} = Interview.chat(:home, [@message], %{}, nil)
    assert blocked =~ "solo piatti vegani"
    refute blocked =~ "bistecca"
  end

  test "near-cap preflight budget rejection does not burn daily text attempts" do
    leave(@ceiling)
    simulate(response(%{}), count: {:ok, 200, ~s({"input_tokens":1501})})

    for _ <- 1..25 do
      assert {:error, msg} = Interview.chat(:home, [@message], %{}, nil)
      assert msg =~ "10 USD"
    end

    assert AiAccess.remaining(:home) == @ceiling
  end
end
