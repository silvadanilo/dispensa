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

  def price_range(max_output), do: AiPricing.text(response_model(), max_output)
  defp response_model, do: model("OPENAI_MODEL", "gpt-5.4-mini")

  def responses(scope, %{instructions: instructions, input: input, text: text}, max_output) do
    params = %{model: response_model(), instructions: instructions, input: input, text: text}

    with {:ok, range} <- AiPricing.text(params.model, max_output),
         {:ok, body} <-
           Jason.encode(
             Map.merge(params, %{
               store: false,
               max_output_tokens: max_output,
               service_tier: "default"
             })
           ),
         {:ok, token} <- credential() do
      AiAccess.metered(scope, "text", range, fn held ->
        with {:ok, maximum} <- text_ceiling(token, params, held, range.last, max_output) do
          bill(
            request(token, "responses", "application/json", body),
            fn data -> AiPricing.actual(data["usage"]) || maximum end,
            maximum
          )
        else
          {:error, _} = error -> {error, 0}
        end
      end)
    end
  end

  defp valid_text?(s, limit) do
    is_binary(s) and byte_size(s) <= 4 * limit and String.valid?(s) and
      String.trim(s) != "" and String.length(s) <= limit
  end

  # Only when the full context no longer fits, count the identical input and
  # schema before generation. No generation if counting fails or funds fall short.
  defp text_ceiling(_, _, held, held, _), do: {:ok, held}

  defp text_ceiling(token, params, held, _, max_output) do
    case request(token, "responses/input_tokens", "application/json", Jason.encode!(params)) do
      {:ok, %{"input_tokens" => input}} ->
        case AiPricing.maximum(input, max_output) do
          nil -> {:error, @unavailable}
          cost when cost <= held -> {:ok, cost}
          _ -> AiAccess.insufficient()
        end

      _ ->
        {:error, @unavailable}
    end
  end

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
    do: Application.get_env(:dispensa, Dispensa.Interview, [])[name] || default

  defp key do
    value = option(:api_key, nil) || Dispensa.AiAccess.api_key()
    if is_binary(value) and String.match?(value, ~r/\A[!-~]+\z/), do: value
  end

  defp model(name, default) do
    case System.get_env(name) do
      nil -> default
      value -> if String.match?(value, ~r/\A[\w.:-]+\z/), do: value, else: default
    end
  end

  defp request(token, path, type, body) do
    with send_request = option(:transport, &post/4),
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
      _ -> {:error, @unavailable}
    end
  rescue
    _ -> {:error, @unavailable}
  catch
    :exit, _ -> {:error, @unavailable}
  end

  # A single POST per attempt. OTP :httpc transparently retries even non-idempotent
  # requests after some 503 responses, which would bypass the quota reservation.
  defp post(@base <> path, headers, type, body) do
    opts = [
      mode: :passive,
      protocols: [:http1],
      transport_opts: [cacerts: :public_key.cacerts_get(), timeout: 6000, send_timeout: 6000]
    ]

    headers = [{"content-type", type} | headers]
    deadline = System.monotonic_time(:millisecond) + 30_000

    with {:ok, conn} <- Mint.HTTP.connect(:https, "api.openai.com", 443, opts) do
      try do
        with {:ok, next, ref} <- Mint.HTTP.request(conn, "POST", "/v1/" <> path, headers, body) do
          receive_response(next, ref, deadline, nil, "")
        end
      after
        Mint.HTTP.close(conn)
      end
    end
  end

  defp receive_response(conn, ref, deadline, status, body) do
    with timeout when timeout > 0 <- deadline - System.monotonic_time(:millisecond),
         {:ok, next, events} <- Mint.HTTP.recv(conn, 0, timeout) do
      result =
        Enum.reduce_while(events, {status, body}, fn
          {:status, ^ref, code}, {_, acc} ->
            {:cont, {code, acc}}

          {:headers, ^ref, _}, acc ->
            {:cont, acc}

          {:data, ^ref, bytes}, {code, acc} when byte_size(acc) + byte_size(bytes) <= 256_000 ->
            {:cont, {code, acc <> bytes}}

          {:done, ^ref}, {code, acc} ->
            {:halt, {:ok, code, acc}}

          _, _ ->
            {:halt, :error}
        end)

      case result do
        {code, acc} -> receive_response(next, ref, deadline, code, acc)
        result -> result
      end
    else
      _ -> :error
    end
  end
end
