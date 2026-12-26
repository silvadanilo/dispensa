defmodule Dispensa.TestOptions do
  @moduledoc "Runtime overrides owned by one ExUnit test and its caller-tracked processes."
  alias Dispensa.{AiClient, Menu}

  def start do
    :ets.new(__MODULE__, [:named_table, :public, read_concurrency: true])
    menu = Application.get_env(:dispensa, Menu, [])
    Application.put_env(:dispensa, Menu, fn -> get(Menu, menu) end)

    Application.put_env(:dispensa, AiClient, fn ->
      # An unconfigured test must never send a real network request, even if a
      # credential exists in its database or environment.
      Keyword.put_new(get(AiClient, []), :transport, &no_network/4)
    end)

    :ok
  end

  def put(module, options) do
    key = {self(), module}
    :ets.insert(__MODULE__, {key, options})
    ExUnit.Callbacks.on_exit(fn -> :ets.delete(__MODULE__, key) end)
    :ok
  end

  defp get(module, default) do
    Enum.find_value([self() | Process.get(:"$callers", [])], default, fn pid ->
      case :ets.lookup(__MODULE__, {pid, module}) do
        [{_, options}] -> options
        [] -> nil
      end
    end)
  end

  defp no_network(_, _, _, _), do: {:connect_error, :test_transport_not_configured}
end
