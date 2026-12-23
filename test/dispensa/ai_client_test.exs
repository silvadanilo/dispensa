defmodule Dispensa.AiClientTest do
  use ExUnit.Case, async: false
  import Dispensa.FakeAi
  alias Dispensa.{AiAccess, AiClient, AiPricing, Repo}
  alias Ecto.Adapters.SQL.Sandbox

  @cap 10_000_000_000
  @ceiling 1500 * 8000 + 8192 * 40_000
  @cost 1500 * 8000 + 100 * 40_000
  @url "https://api.openai.com/v1/responses"
  @params %{
    instructions: "Conversa.",
    input: [%{"role" => "user", "content" => "Ho 44 anni."}],
    text: %{format: %{type: "json_schema", name: "prova", strict: true, schema: %{}}}
  }

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    :ok
  end

  defp ask(scope \\ :home), do: AiClient.interview(scope, @params, 8192)

  defp leave(n) do
    used = @cap - n
    assert :ok = AiAccess.metered(:home, "text", used..used, fn held -> {:ok, held} end)
  end

  test "a consultation is counted first, then asked once to the capable model" do
    simulate(answer(%{"ok" => true}))
    assert AiClient.available?()
    assert {:ok, %{"status" => "completed"}} = ask()

    assert_receive {:request, @url <> "/input_tokens", _, _, count}
    assert_receive {:request, @url, headers, "application/json", raw}
    refute_received {:request, _, _, _, _}

    assert {"authorization", "Bearer test"} in headers
    data = Jason.decode!(raw)
    assert data["store"] == false
    assert data["service_tier"] == "default"
    assert data["model"] == "gpt-6.3-astra"
    assert data["reasoning"] == %{"effort" => "high"}
    assert data["prompt_cache_options"] == %{"mode" => "explicit"}
    refute raw =~ "prompt_cache_breakpoint"
    assert data["max_output_tokens"] == 8192
    assert Jason.decode!(count) == Map.take(data, ~w(model instructions input text reasoning))
    assert AiAccess.remaining(:home) == @cap - @cost
  end

  test "small judgements use the small model" do
    simulate(answer(%{"ok" => true}))
    assert {:ok, _} = AiClient.responses(:home, @params, 500)
    assert_receive {:request, @url, _, _, raw}
    assert Jason.decode!(raw)["model"] == AiClient.small_model()
    assert AiAccess.remaining(:home) == @cap - (1500 * 750 + 100 * 4500)
  end

  test "model prices cannot cross between photos and consultations" do
    assert {:error, _} = AiPricing.rates(:photo, "gpt-6.3-astra")
    assert {:error, _} = AiPricing.rates(:interview, "gpt-5.4-mini")
    assert {:ok, rates} = AiPricing.rates(:interview, "gpt-6.3-astra")
    assert AiPricing.text(rates, 8192).last == 589_824_000
  end

  test "malformed, refused and failed answers never expose what came back" do
    for invalid <- [
          {:ok, 200, "not-json"},
          {:ok, 401, "private"},
          {:ok, 500, "private"},
          {:error, :timeout}
        ] do
      simulate(invalid)
      assert {:error, message} = ask()
      refute message =~ "private"
    end

    simulate({:ok, 429, "private"})
    assert {:error, "Limite" <> _} = ask()
  end

  test "without credentials nothing is sent" do
    simulate(answer(%{}), key: "")
    refute AiClient.available?()
    assert {:error, _} = ask()
    assert {:error, _} = AiClient.transcribe(:home, wav(32_000), "audio/wav")
    refute_received {:request, _, _, _, _}
  end

  test "transcription returns the draft and sends exactly one multipart request" do
    simulate({:ok, 200, Jason.encode!(%{"text" => "  Faccio yoga. "})})
    audio = wav(32_002)
    assert {:ok, "Faccio yoga."} = AiClient.transcribe(:home, audio, "audio/wav")

    assert_receive {:request, "https://api.openai.com/v1/audio/transcriptions", _,
                    "multipart/form-data; boundary=" <> boundary, body}

    assert String.starts_with?(body, "--#{boundary}\r\n")
    assert body =~ "name=\"model\""
    assert body =~ "filename=\"voce.wav\"\r\nContent-Type: audio/wav\r\n\r\n"
    assert AiAccess.remaining(:home) == @cap - 2 * 75_000
    assert String.ends_with?(body, audio <> "\r\n--#{boundary}--\r\n")
    refute_received {:request, _, _, _, _}
  end

  test "compressed, oversized and mislabelled audio is rejected before spending anything" do
    simulate({:ok, 200, Jason.encode!(%{text: "Ok"})})

    for invalid <- ["OggS", wav(0), wav(3), wav(32) <> "extra", wav(1_920_002)] do
      assert {:error, _} = AiClient.transcribe(:home, invalid, "audio/wav")
    end

    assert {:error, _} = AiClient.transcribe(:home, wav(32_000), "text/plain")
    refute_received {:request, _, _, _, _}
    assert {:ok, "Ok"} = AiClient.transcribe(:home, wav(1_920_000), "audio/wav")
    assert AiAccess.remaining(:home) == @cap - 4_500_000
  end

  test "the last fraction of a dollar cannot be spent twice or borrowed across accounts" do
    simulate({:ok, 200, Jason.encode!(%{text: "Ok"})})
    leave(75_000)
    assert {:error, _} = AiClient.transcribe(:home, wav(32_002), "audio/wav")
    assert {:error, _} = ask()
    refute_received {:request, _, _, _, _}

    assert {:ok, "Ok"} = AiClient.transcribe(:home, wav(32_000), "audio/wav")
    assert_receive {:request, _, _, _, _}
    assert AiAccess.remaining(:home) == 0
    assert {:error, _} = AiClient.transcribe(:home, wav(2), "audio/wav")
    refute_received {:request, _, _, _, _}
    assert {:ok, "Ok"} = AiClient.transcribe({:user, 1}, wav(32_000), "audio/wav")
    assert AiAccess.remaining({:user, 1}) == 9_999_925_000
  end

  test "near the cap the count reserves all the output, and a refusal burns no daily attempt" do
    leave(@ceiling)
    simulate(answer(%{}), count: {:ok, 200, ~s({"input_tokens":1501})})

    for _ <- 1..25 do
      assert {:error, message} = ask()
      assert message =~ "10 USD"
      assert_receive {:request, @url <> "/input_tokens", _, _, _}
      refute_received {:request, _, _, _, _}
    end

    assert AiAccess.remaining(:home) == @ceiling
    simulate(answer(%{}))
    assert {:ok, _} = ask()
    assert AiAccess.remaining(:home) == @ceiling - @cost
  end

  test "a failed count never generates or consumes the remaining balance" do
    for result <- [
          {:error, :timeout},
          {:ok, 200, "{}"},
          {:ok, 200, ~s({"input_tokens":-1})},
          {:ok, 200, ~s({"input_tokens":32769})}
        ] do
      simulate(answer(%{}), count: result)
      assert {:error, _} = ask()
      assert_receive {:request, @url <> "/input_tokens", _, _, _}
      refute_received {:request, _, _, _, _}
      assert AiAccess.remaining(:home) == @cap
    end
  end

  test "incomplete answers are paid, explicit refusals release the hold, timeouts keep it" do
    simulate(
      {:ok, 200,
       Jason.encode!(%{status: "incomplete", usage: %{input_tokens: 1500, output_tokens: 800}})}
    )

    assert {:ok, %{"status" => "incomplete"}} = ask()
    left = @cap - (1500 * 8000 + 800 * 40_000)
    assert AiAccess.remaining(:home) == left

    for status <- [401, 429] do
      simulate({:ok, status, "rejected"})
      assert {:error, _} = ask()
      assert AiAccess.remaining(:home) == left
    end

    simulate({:connect_error, :econnrefused})
    assert {:error, _} = ask()
    assert AiAccess.remaining(:home) == left

    simulate({:error, :timeout})
    assert {:error, _} = ask()
    assert AiAccess.remaining(:home) == left - @ceiling

    # An answer with an impossible usage is charged at its maximum.
    simulate({:ok, 200, ~s({"usage":{"input_tokens":-1,"output_tokens":5}})})
    ask()
    assert AiAccess.remaining(:home) == left - 2 * @ceiling
  end

  test "a model without a known price cannot be used" do
    names = ~w(OPENAI_INTERVIEW_MODEL OPENAI_TRANSCRIBE_MODEL)
    original = Map.new(names, &{&1, System.get_env(&1)})

    on_exit(fn ->
      for {k, v} <- original, do: if(v, do: System.put_env(k, v), else: System.delete_env(k))
    end)

    for k <- names, do: System.put_env(k, "unknown")
    simulate(answer(%{}))
    assert {:error, _} = ask()
    assert {:error, _} = AiClient.transcribe(:home, wav(32_000), "audio/wav")
    refute_received {:request, _, _, _, _}
    assert AiAccess.remaining(:home) == @cap
  end
end
