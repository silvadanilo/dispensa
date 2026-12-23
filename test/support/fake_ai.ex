defmodule Dispensa.FakeAi do
  @moduledoc """
  Answers like the external models would, without any network. Every request is
  sent to the test as `{:request, url, headers, type, payload}`.
  """
  alias Dispensa.AiClient

  @doc """
  Reply with `response` to every generation until the end of the test. It can be
  a function of the decoded payload. `:count` is the reply to the token count that
  comes first, `:key` the credential.
  """
  def simulate(response, opts \\ []) do
    previous = Application.fetch_env(:dispensa, AiClient)

    ExUnit.Callbacks.on_exit(fn ->
      case previous do
        {:ok, config} -> Application.put_env(:dispensa, AiClient, config)
        :error -> Application.delete_env(:dispensa, AiClient)
      end
    end)

    test = self()

    Application.put_env(:dispensa, AiClient,
      api_key: Keyword.get(opts, :key, "test"),
      transport: fn url, headers, type, payload ->
        send(test, {:request, url, headers, type, payload})

        cond do
          String.ends_with?(url, "/input_tokens") ->
            Keyword.get(opts, :count, {:ok, 200, ~s({"input_tokens":1500})})

          is_function(response, 1) ->
            response.(if type == "application/json", do: Jason.decode!(payload), else: payload)

          true ->
            response
        end
      end
    )
  end

  @doc "A completed generation whose text is `data` as JSON."
  def answer(data, usage \\ %{input_tokens: 1500, output_tokens: 100}) do
    {:ok, 200,
     Jason.encode!(%{
       status: "completed",
       usage: Map.put(usage, :input_tokens_details, %{cached_tokens: 0}),
       output: [
         %{type: "reasoning"},
         %{type: "message", content: [%{type: "output_text", text: Jason.encode!(data)}]}
       ]
     })}
  end

  @doc "A dish as the model invents it, with some values changed."
  def invented(changes \\ %{}) do
    Map.merge(
      %{
        "nome" => "Sedanini con tofu dorato",
        "stile" => "cucinato",
        "perche" => "Il tofu croccante sta bene con la pasta.",
        "ingredienti" => [
          %{"codice" => "tofu-affumicato", "quantita" => 180},
          %{"codice" => "sedanini", "quantita" => 60}
        ],
        "aromi" => ["limone", "pepe"],
        "passi" => ["Cuoci la pasta.", "Dora il tofu e unisci."],
        "minuti" => 12
      },
      changes
    )
  end

  @doc "An answer with some invented dishes."
  def invents(dishes \\ nil, text \\ "Ecco tre idee.") do
    dishes =
      dishes ||
        for {style, name} <- [
              {"goloso", "Pasta golosa"},
              {"da assemblare", "Pasta fredda"},
              {"cucinato", "Pasta saltata"}
            ],
            do: invented(%{"stile" => style, "nome" => name})

    answer(%{"risposta" => text, "piatti" => dishes, "suggerimenti" => ["Più veloce"]})
  end

  @doc "What the consultant says, with some values changed."
  def says(changes \\ %{}) do
    answer(
      Map.merge(
        %{
          "reply" => "Qual è il tuo obiettivo?",
          "suggestions" => ["Dimagrire", "Mantenere"],
          "caution" => false,
          "fields" => %{},
          "plan" => nil
        },
        changes
      )
    )
  end

  @doc "One second of mono 16 kHz PCM is 32,000 bytes."
  def wav(size) do
    pcm = :binary.copy(<<42>>, size)

    <<"RIFF", size + 36::little-32, "WAVEfmt ", 16::little-32, 1::little-16, 1::little-16,
      16_000::little-32, 32_000::little-32, 2::little-16, 16::little-16, "data", size::little-32,
      pcm::binary>>
  end
end
