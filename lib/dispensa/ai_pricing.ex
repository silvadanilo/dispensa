defmodule Dispensa.AiPricing do
  @moduledoc """
  Standard USD rates in integer billionths of a dollar.
  Only enable models with a verified price and a bound on billable usage.
  https://developers.openai.com/api/docs/models/gpt-5.4-mini
  https://developers.openai.com/api/docs/models/gpt-transcribe
  https://developers.openai.com/api/docs/models/gpt-6.3-astra (2026-12-22)
  https://developers.openai.com/api/docs/models/gpt-6.2-sol (2026-12-23)
  https://developers.openai.com/api/docs/guides/prompt-caching
  """
  @mini %{input: 750, cached: 75, output: 4_500, limit: 400_000}
  # Count every conversation before generating. Remain below the 272k long-context
  # threshold. Explicit caching without breakpoints disables cache writes.
  @astra %{input: 8_000, cached: 400, output: 40_000, limit: 32_768}
  @sol %{input: 2_000, cached: 100, output: 10_000, limit: 32_768}
  @second 75_000
  @unsupported {:error,
                "Tariffa OpenAI non configurata per questo modello. Puoi continuare a mano."}

  def rates(:photo, model) when model in ~w(gpt-5.4-mini gpt-5.4-mini-2026-03-17),
    do: {:ok, @mini}

  def rates(:interview, "gpt-6.3-astra"), do: {:ok, @astra}
  def rates(:dish, "gpt-6.2-sol"), do: {:ok, @sol}
  def rates(_, _), do: @unsupported

  def text(rates, max_output) do
    maximum(rates, 1, max_output)..maximum(rates, rates.limit, max_output)
  end

  def maximum(rates, input, max_output) when is_integer(input) and input in 1..rates.limit//1,
    do: input * rates.input + max_output * rates.output

  def maximum(_, _, _), do: nil

  # output_tokens already includes reasoning. Missing cache details get no discount.
  def actual(rates, %{"input_tokens" => input, "output_tokens" => output} = usage)
      when is_integer(input) and input > 0 and is_integer(output) and output >= 0 do
    cached =
      case usage["input_tokens_details"] do
        %{"cached_tokens" => n} when is_integer(n) and n >= 0 and n <= input -> n
        _ -> 0
      end

    (input - cached) * rates.input + cached * rates.cached + output * rates.output
  end

  def actual(_, _), do: nil

  def audio("gpt-transcribe", seconds) when seconds in 1..60, do: {:ok, seconds * @second}
  def audio(_, _), do: @unsupported
end
