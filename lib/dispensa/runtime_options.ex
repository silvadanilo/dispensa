defmodule Dispensa.RuntimeOptions do
  @moduledoc "Resolve runtime settings supplied as values or by a configured provider."

  def get(module, key, default \\ nil) do
    settings = Application.get_env(:dispensa, module, [])
    settings = if is_function(settings, 0), do: settings.(), else: settings
    settings[key] || default
  end
end
