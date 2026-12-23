defmodule Dispensa.AiClient do
  @moduledoc """
  Common transport and billing for chat, scans and transcription. Only code-defined
  prompts and schemas are allowed in responses/3. Images are billed as input tokens
  and share the Responses daily counter with chat.
  """
  alias Dispensa.{AiAccess, AiPricing}
  @base "https://api.openai.com/v1/"
  @pcm_per_second 32_000
  @max_text 2000
  @unavailable "Servizio AI non disponibile. Puoi continuare a mano."
  @unexpected "Risposta incompleta. Riprova o continua a mano."

  def available?, do: is_binary(key())

  def price_range(max_output) do
    with {:ok, rates} <- AiPricing.rates(:photo, small_model()),
         do: {:ok, AiPricing.text(rates, max_output)}
  end

  @doc "The model for photos, labels and small judgements."
  def small_model, do: model("OPENAI_MODEL", "gpt-5.4-mini")

  def responses(scope, %{instructions: instructions, input: input, text: text}, max_output) do
    params = %{model: small_model(), instructions: instructions, input: input, text: text}
    generate(scope, :photo, params, max_output)
  end

  def interview(scope, %{instructions: instructions, input: input, text: text}, max_output) do
    params = %{
      model: model("OPENAI_INTERVIEW_MODEL", "gpt-6.3-astra"),
      instructions: instructions,
      input: input,
      text: text,
      reasoning: %{effort: "high"}
    }

    generate(scope, :interview, params, max_output)
  end

  @doc "The model that invents dishes, chosen by the person after a blind comparison."
  def invent(scope, %{instructions: instructions, input: input, text: text}, max_output) do
    params = %{
      model: model("OPENAI_DISH_MODEL", "gpt-6.2-sol"),
      instructions: instructions,
      input: input,
      text: text,
      reasoning: %{effort: "medium"}
    }

    generate(scope, :dish, params, max_output)
  end

  # A conversation can be long: its tokens are always counted before.
  @conversations [:interview, :dish]

  defp generate(scope, kind, params, max_output) do
    conversation? = kind in @conversations
    options = %{store: false, max_output_tokens: max_output, service_tier: "default"}

    options =
      if conversation?,
        do: Map.put(options, :prompt_cache_options, %{mode: "explicit"}),
        else: options

    with {:ok, rates} <- AiPricing.rates(kind, params.model),
         {:ok, body} <- Jason.encode(Map.merge(params, options)),
         {:ok, token} <- credential() do
      range = AiPricing.text(rates, max_output)

      AiAccess.metered(scope, "text", range, fn held ->
        count? = conversation? or held < range.last

        with {:ok, maximum} <- text_ceiling(count?, token, params, held, rates, max_output) do
          bill(
            request(
              token,
              "responses",
              "application/json",
              body,
              if(conversation?, do: 120_000, else: 45_000)
            ),
            fn data -> AiPricing.actual(rates, data["usage"]) || maximum end,
            maximum
          )
        else
          {:budget, error} -> {error, 0, :not_attempted}
          {:error, _} = error -> {error, 0}
        end
      end)
    end
  end

  defp valid_text?(s, limit) do
    is_binary(s) and byte_size(s) <= 4 * limit and String.valid?(s) and
      String.trim(s) != "" and String.length(s) <= limit
  end

  defp text_ceiling(false, _, _, held, _, _), do: {:ok, held}

  defp text_ceiling(true, token, params, held, rates, max_output) do
    case request(token, "responses/input_tokens", "application/json", Jason.encode!(params)) do
      {:ok, %{"input_tokens" => input}} ->
        case AiPricing.maximum(rates, input, max_output) do
          nil when is_integer(input) and input > rates.limit ->
            {:error, "Troppi dati per questa richiesta. Riduci il testo o continua a mano."}

          nil ->
            {:error, @unavailable}

          cost when cost <= held ->
            {:ok, cost}

          _ ->
            {:budget, AiAccess.insufficient()}
        end

      {:rejected, message} ->
        {:error, message}

      _ ->
        {:error, @unavailable}
    end
  end

  @doc "The JSON object a finished generation was asked for, or :error."
  def json(%{"status" => "completed", "output" => items}) when is_list(items) do
    texts =
      for %{"type" => "message", "content" => content} when is_list(content) <- items,
          %{"type" => "output_text", "text" => text} when is_binary(text) <- content,
          do: text

    with [json] <- texts, {:ok, %{} = data} <- Jason.decode(json) do
      {:ok, data}
    else
      _ -> :error
    end
  end

  def json(_), do: :error

  # Accept only canonical mono 16 kHz, 16-bit PCM. Validate against actual
  # sample bytes, not browser timers, compressed file sizes or claimed duration.
  def transcribe(
        scope,
        <<"RIFF", riff::little-32, "WAVEfmt ", 16::little-32, 1::little-16, 1::little-16,
          16_000::little-32, @pcm_per_second::little-32, 2::little-16, 16::little-16, "data",
          size::little-32, pcm::binary>> = bytes,
        "audio/wav"
      )
      when size == byte_size(pcm) and riff == size + 36 and rem(size, 2) == 0 and
             size > 0 and size <= 60 * @pcm_per_second do
    seconds = div(size + @pcm_per_second - 1, @pcm_per_second)
    model = model("OPENAI_TRANSCRIBE_MODEL", "gpt-transcribe")

    with {:ok, cost} <- AiPricing.audio(model, seconds),
         {:ok, token} <- credential() do
      boundary = Base.url_encode64(:crypto.strong_rand_bytes(30), padding: false)

      body =
        IO.iodata_to_binary([
          "--#{boundary}\r\nContent-Disposition: form-data; name=\"model\"\r\n\r\n#{model}\r\n",
          "--#{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"voce.wav\"\r\n",
          "Content-Type: audio/wav\r\n\r\n",
          bytes,
          "\r\n--#{boundary}--\r\n"
        ])

      result =
        AiAccess.metered(scope, "audio", cost..cost, fn held ->
          type = "multipart/form-data; boundary=#{boundary}"
          bill(request(token, "audio/transcriptions", type, body), fn _ -> held end, held)
        end)

      case result do
        {:ok, %{"text" => text}} ->
          if valid_text?(text, @max_text),
            do: {:ok, String.trim(text)},
            else: {:error, "Prova con un messaggio vocale più breve e chiaro."}

        {:error, message} ->
          {:error, message}

        _ ->
          {:error, @unexpected}
      end
    end
  end

  def transcribe(_, _, _),
    do:
      {:error,
       "Registra un vocale di massimo 60 secondi. Se il problema persiste, ricarica la pagina."}

  defp credential do
    case key() do
      token when is_binary(token) -> {:ok, token}
      _ -> {:error, @unavailable}
    end
  end

  # Settle on API usage before parsing business data, even for refusals and
  # incomplete responses. Only explicit rejections release the entire hold.
  defp bill({:ok, data} = result, price, _), do: {result, price.(data)}
  defp bill({:rejected, reason}, _, _), do: {{:error, reason}, 0}
  defp bill({:error, _} = error, _, maximum), do: {error, maximum}

  defp option(name, default),
    do: Application.get_env(:dispensa, __MODULE__, [])[name] || default

  defp key do
    value = option(:api_key, nil) || Dispensa.AiAccess.api_key()
    if is_binary(value) and String.match?(value, ~r/\A[!-~]+\z/), do: value
  end

  defp model(name, default) do
    case System.get_env(name) do
      nil ->
        default

      value ->
        trimmed = String.trim(value)
        if trimmed == "", do: default, else: trimmed
    end
  end

  defp request(token, path, type, body, timeout \\ 45_000) do
    with send_request = option(:transport, &post(&1, &2, &3, &4, timeout)),
         headers = [{"authorization", "Bearer " <> token}, {"accept", "application/json"}],
         {:ok, status, result} <- send_request.(@base <> path, headers, type, body) do
      case status do
        200 when is_binary(result) and byte_size(result) <= 256_000 ->
          case Jason.decode(result) do
            {:ok, data} when is_map(data) -> {:ok, data}
            _ -> {:error, @unexpected}
          end

        429 ->
          {:rejected, "Limite del servizio AI raggiunto. Riprova più tardi o usa il modulo."}

        code when code in [400, 401, 403, 404, 413, 415, 422] ->
          {:rejected, @unavailable}

        _ ->
          {:error, @unavailable}
      end
    else
      {:connect_error, _} -> {:rejected, @unavailable}
      _ -> {:error, @unavailable}
    end
  rescue
    _ -> {:error, @unavailable}
  catch
    :exit, _ -> {:error, @unavailable}
  end

  # A single POST per attempt. OTP :httpc transparently retries even non-idempotent
  # requests after some 503 responses, which would bypass the quota reservation.
  defp post(@base <> path, headers, type, body, timeout) do
    opts = [
      mode: :passive,
      protocols: [:http1],
      transport_opts: [cacerts: :public_key.cacerts_get(), timeout: 6_000, send_timeout: 15_000]
    ]

    headers = [{"content-type", type} | headers]

    deadline = System.monotonic_time(:millisecond) + timeout

    case Mint.HTTP.connect(:https, "api.openai.com", 443, opts) do
      {:ok, conn} ->
        try do
          with {:ok, next, ref} <- Mint.HTTP.request(conn, "POST", "/v1/" <> path, headers, body) do
            receive_response(next, ref, deadline, nil, [], 0)
          end
        after
          Mint.HTTP.close(conn)
        end

      {:error, reason} ->
        {:connect_error, reason}
    end
  end

  defp receive_response(conn, ref, deadline, status, chunks, size) do
    timeout = deadline - System.monotonic_time(:millisecond)

    if timeout > 0 do
      case Mint.HTTP.recv(conn, 0, timeout) do
        {:ok, next, events} ->
          case consume_events(events, ref, status, chunks, size) do
            {:cont, code, acc, bytes} -> receive_response(next, ref, deadline, code, acc, bytes)
            result -> result
          end

        {:error, _conn, _reason, events} when is_list(events) and events != [] ->
          case consume_events(events, ref, status, chunks, size) do
            {:ok, _, _} = ok -> ok
            _ -> :error
          end

        _ ->
          :error
      end
    else
      :error
    end
  end

  defp consume_events(events, ref, status, chunks, size) do
    Enum.reduce_while(events, {:cont, status, chunks, size}, fn
      {:status, ^ref, code}, {:cont, _, acc, bytes} ->
        if code == 200,
          do: {:cont, {:cont, code, acc, bytes}},
          else: {:cont, {:cont, code, [], 0}}

      {:headers, ^ref, _}, state ->
        {:cont, state}

      {:data, ^ref, _data}, {:cont, code, acc, bytes} when code != 200 and not is_nil(code) ->
        {:cont, {:cont, code, acc, bytes}}

      {:data, ^ref, data}, {:cont, code, acc, bytes} when bytes + byte_size(data) <= 256_000 ->
        {:cont, {:cont, code, [data | acc], bytes + byte_size(data)}}

      {:done, ^ref}, {:cont, code, acc, _} when is_integer(code) ->
        body = if code == 200, do: acc |> Enum.reverse() |> IO.iodata_to_binary(), else: ""
        {:halt, {:ok, code, body}}

      _, _ ->
        {:halt, :error}
    end)
  end
end
