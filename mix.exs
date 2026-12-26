defmodule Dispensa.MixProject do
  use Mix.Project

  def project do
    [
      app: :dispensa,
      version: "0.1.0",
      releases: [dispensa: [steps: [:assemble, &bundle_catalog/1]]],
      elixir: "~> 1.17",
      start_permanent: Mix.env() == :prod,
      elixirc_paths: if(Mix.env() == :test, do: ["lib", "test/support"], else: ["lib"]),
      compilers: [:phoenix_live_view] ++ Mix.compilers(),
      deps: deps(),
      aliases: [
        setup: ["deps.get", "ecto.create", "ecto.migrate", "assets"],
        assets: ["compile", "dispensa.assets"],
        test: ["ecto.create --quiet", "ecto.migrate --quiet", "dispensa.assets", "test"]
      ]
    ]
  end

  # Write only inside the assembled release, never into priv/ or the build cache.
  defp bundle_catalog(release) do
    priv = Path.join([release.path, "lib", "dispensa-#{release.version}", "priv"])
    Dispensa.Catalog.bundle!(priv)
    release
  end

  def application do
    # OTP's SAX reader is only needed by the offline catalog importer.
    tools = if Mix.env() == :prod, do: [], else: [:xmerl]

    [
      mod: {Dispensa.Application, []},
      extra_applications: [:logger, :runtime_tools, :crypto, :ssl, :inets] ++ tools
    ]
  end

  defp deps do
    [
      {:phoenix, "~> 1.8.3"},
      {:phoenix_live_view, "~> 1.1.0"},
      {:phoenix_html, "~> 4.1"},
      {:phoenix_ecto, "~> 4.6"},
      {:ecto_sql, "~> 3.13"},
      {:postgrex, ">= 0.0.0"},
      {:jason, "~> 1.4"},
      {:bandit, "~> 1.6"},
      {:mint, "~> 1.12"},
      {:oban, "~> 2.19"},
      {:lazy_html, ">= 0.1.0", only: :test},
      {:mimic, "~> 2.3.1", only: :test}
    ]
  end
end
