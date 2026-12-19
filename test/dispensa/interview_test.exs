defmodule Dispensa.InterviewTest do
  use ExUnit.Case, async: false
  alias Dispensa.Interview
  @message %{"role" => "user", "content" => "Ho 44 anni."}

  setup do
    previous = Application.fetch_env(:dispensa, Interview)

    on_exit(fn ->
      case previous do
        {:ok, config} -> Application.put_env(:dispensa, Interview, config)
        :error -> Application.delete_env(:dispensa, Interview)
      end
    end)

    :ok
  end

  defp simulate(response, key \\ "test")

  defp simulate(response, key) do
    Application.put_env(:dispensa, Interview,
      api_key: key,
      transport: fn url, headers, content_type, payload ->
        send(self(), {:request, url, headers, content_type, payload})
        response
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
        List.duplicate(Map.put(@message, "name", "private"), 12)

    assert Interview.available?()

    assert {:ok, %{"fields" => ^changes, "caution" => false}} =
             Interview.chat(history, profile, %{"kcal" => 2000, "notes" => "private"})

    assert_receive {:request, "https://api.openai.com/v1/responses", headers, "application/json",
                    raw}

    assert {"authorization", "Bearer test"} in headers
    refute raw =~ "private"
    data = Jason.decode!(raw)
    assert data["store"] == false
    assert data["text"]["format"]["strict"]
    assert data["text"]["format"]["type"] == "json_schema"
    schema = data["text"]["format"]["schema"]
    assert schema["additionalProperties"] == false
    fields = schema["properties"]["fields"]
    assert fields["additionalProperties"] == false
    assert Enum.sort(fields["required"]) == Enum.sort(Map.keys(fields["properties"]))
    assert fields["properties"]["stores"]["items"]["enum"] == Dispensa.Stores.retailers()
    assert length(data["input"]) == 13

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
               Interview.chat([@message], %{}, nil)

      assert fields == %{}
      assert reply =~ "professionista"
    end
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
             output: [%{type: "message", content: [%{type: "refusal", refusal: "private"}]}]
           })},
          {:ok, 200, Jason.encode!(%{status: "incomplete"})},
          {:ok, 401, "private"},
          {:error, :timeout}
        ] do
      simulate(invalid)
      assert {:error, message} = Interview.chat([@message], %{}, nil)
      refute message =~ "private"
    end

    simulate({:ok, 429, "private"})
    assert {:error, "Limite" <> _} = Interview.chat([@message], %{}, nil)
  end

  test "refuses invalid roles, long messages, excessive audio and missing credentials locally" do
    simulate(response(%{}))
    assert {:error, _} = Interview.chat([%{@message | "role" => "system"}, @message], %{}, nil)

    assert {:error, _} =
             Interview.chat([%{@message | "content" => String.duplicate("x", 2001)}], %{}, nil)

    assert {:error, _} = Interview.transcribe("a", "text/plain")
    assert {:error, _} = Interview.transcribe(:binary.copy(<<0>>, 4_000_001), "audio/webm")
    simulate(response(%{}), "")
    refute Interview.available?()
    assert {:error, _} = Interview.chat([@message], %{}, nil)
    assert {:error, _} = Interview.transcribe("a", "audio/webm")
    refute_received {:request, _, _, _, _}
  end

  test "transcription returns the draft and sends exactly one multipart request" do
    simulate({:ok, 200, Jason.encode!(%{"text" => "  Faccio yoga. "})})
    audio = <<0, 255, 86, 100>>
    assert {:ok, "Faccio yoga."} = Interview.transcribe(audio, "audio/webm;codecs=opus")

    assert_receive {:request, "https://api.openai.com/v1/audio/transcriptions", _,
                    "multipart/form-data; boundary=" <> boundary, body}

    assert String.starts_with?(body, "--#{boundary}\r\n")
    assert body =~ "name=\"model\""
    assert body =~ "filename=\"voce.webm\"\r\nContent-Type: audio/webm\r\n\r\n"
    assert String.ends_with?(body, audio <> "\r\n--#{boundary}--\r\n")
    refute_received {:request, _, _, _, _}
  end
end
