import Config
config :dispensa, ecto_repos: [Dispensa.Repo]
config :dispensa, Dispensa.Repo, pool_size: 5, migration_timestamps: [type: :utc_datetime]

config :dispensa, Oban,
  repo: Dispensa.Repo,
  queues: [catalog: 1],
  plugins: [{Oban.Plugins.Pruner, max_age: 86400}]

config :dispensa, DispensaWeb.Endpoint,
  adapter: Bandit.PhoenixAdapter,
  url: [host: "localhost"],
  render_errors: [formats: [html: DispensaWeb.ErrorHTML], layout: false],
  pubsub_server: Dispensa.PubSub,
  live_view: [signing_salt: "piano-vegano"],
  secret_key_base: String.duplicate("solo-ambiente-locale-", 5)

config :phoenix, :json_library, Jason

config :phoenix, :filter_parameters, [
  "text",
  "receipt",
  "raw",
  "shelf",
  "lot",
  "quantity",
  "trial",
  "use_food",
  "photo",
  "transcript",
  "password",
  "secret",
  "token",
  "passcode",
  "message",
  "weight",
  "height",
  "hunger",
  "energy",
  "age",
  "sex",
  "activity",
  "goal",
  "username"
]

config :logger, level: :info

if config_env() == :test do
  # Tests check the rules of a menu, not how good it is.
  config :dispensa, Dispensa.Menu, steps: 600
  # The tests bring their own real recipes: synthetic ones.
  config :dispensa, :cookbook, Path.expand("../test/support/cookbook.json", __DIR__)
  # Every test has its own database transaction.
  config :dispensa, Dispensa.Discovery, cache: false
  # Keep PBKDF2 fast in tests while preserving 600,000 iterations in dev/prod.
  config :dispensa, pbkdf2_iterations: 1_000
end

if config_env() == :prod do
  # The VPS runs all discovery. Keep barcode lookups on a separate queue.
  config :dispensa, Oban,
    queues: [catalog: 1, discovery: 1],
    stager: [interval: :timer.seconds(10)],
    plugins: [
      {Oban.Plugins.Pruner, max_age: 86400},
      {Oban.Plugins.Lifeline, rescue_after: :timer.minutes(6)},
      {Oban.Cron,
       crontab: [
         {"@reboot", Dispensa.Discovery.Worker, args: %{task: "start"}},
         {"13 3 * * *", Dispensa.Discovery.Worker, args: %{task: "index"}},
         {"43 3,11,19 * * *", Dispensa.Discovery.Worker, args: %{task: "koro"}},
         {"23 4 * * *", Dispensa.Pairings.Refresh},
         {"53 4 * * 1", Dispensa.Discovery.Worker, args: %{task: "amazon"}},
         {"* * * * *", Dispensa.Discovery.Worker, args: %{task: "barcode"}}
       ]}
    ]

  config :dispensa, DispensaWeb.Endpoint,
    force_ssl: [rewrite_on: [:x_forwarded_proto], hsts: true, exclude: [paths: ["/health"]]],
    secret_key_base: nil

  config :dispensa, secure_cookie: true
end

if config_env() == :test do
  config :dispensa, Dispensa.Repo, pool: Ecto.Adapters.SQL.Sandbox
  config :dispensa, Oban, testing: :manual
  config :logger, level: :warning
  config :phoenix_live_view, enable_expensive_runtime_checks: true
end
