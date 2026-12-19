defmodule Dispensa.AiPricing do
  @moduledoc """
  Standard USD rates as of 2026-12-19, in integer billionths of a dollar.
  Only enable models with a verified price and a bound on billable usage.
  https://developers.openai.com/api/docs/models/gpt-5.4-mini
  https://developers.openai.com/api/docs/models/gpt-transcribe
  """
  @input 750
  @cached 75
  @output 4_500
  @context 400_000
  @second 75_000
  @unsupported {:error,
                "Tariffa OpenAI non configurata per questo modello. Puoi continuare a mano."}

  def text(model, max_output) when model in ~w(gpt-5.4-mini gpt-5.4-mini-2026-03-17) do
    # Reserve the uncached context ceiling unless an exact input count is needed.
    output = max_output * @output
    {:ok, (output + @input)..(output + @context * @input)}
  end

  def text(_, _), do: @unsupported

  def maximum(input, max_output) when is_integer(input) and input in 1..@context,
    do: input * @input + max_output * @output

  def maximum(_, _), do: nil

  # output_tokens already includes reasoning. Missing cache details get no discount.
  def actual(%{"input_tokens" => input, "output_tokens" => output} = usage)
      when is_integer(input) and input > 0 and is_integer(output) and output >= 0 do
    cached =
      case usage["input_tokens_details"] do
        %{"cached_tokens" => n} when is_integer(n) and n >= 0 and n <= input -> n
        _ -> 0
      end

    (input - cached) * @input + cached * @cached + output * @output
  end

  def actual(_), do: nil

  def audio("gpt-transcribe", seconds) when seconds in 1..60, do: {:ok, seconds * @second}
  def audio(_, _), do: @unsupported
end
