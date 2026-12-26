import Config

if config_env() == :prod do
  host = System.fetch_env!("PHX_HOST")
  secret = System.fetch_env!("SECRET_KEY_BASE")
  password = System.fetch_env!("DISPENSA_PASSWORD")

  if byte_size(password) < 16 or byte_size(secret) < 64 or
       not String.starts_with?(System.fetch_env!("DATABASE_URL"), ["postgres://", "postgresql://"]) do
    raise "Verifica le credenziali di Dispensa e DATABASE_URL"
  end

  config :dispensa, DispensaWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [ip: {0, 0, 0, 0}, port: String.to_integer(System.get_env("PORT", "5000"))],
    server: System.get_env("PHX_SERVER") in ["true", "1"],
    secret_key_base: secret

  config :dispensa, :password, password

  config :dispensa, Dispensa.Repo,
    url: System.fetch_env!("DATABASE_URL"),
    pool_size: String.to_integer(System.get_env("POOL_SIZE", "10"))
else
  test = config_env() == :test
  db = if test, do: "dispensa_test", else: "dispensa_dev"
  var = if test, do: "TEST_DATABASE_URL", else: "DATABASE_URL"

  config :dispensa, Dispensa.Repo,
    url: System.get_env(var, "ecto://postgres:postgres@localhost/" <> db)

  if test do
    # Each concurrent database test can reserve a connection for its lifetime.
    config :dispensa, Dispensa.Repo, pool_size: min(max(5, System.schedulers_online() * 2), 32)
  end

  config :dispensa, DispensaWeb.Endpoint,
    http: [ip: {127, 0, 0, 1}, port: String.to_integer(System.get_env("PORT", "4000"))]

  config :dispensa,
         :password,
         if(test,
           do: "password-test-privata",
           else: System.get_env("DISPENSA_PASSWORD", "dispensa-locale")
         )
end
