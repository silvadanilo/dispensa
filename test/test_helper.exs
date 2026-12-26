Mimic.copy(Dispensa.Discover)
Mimic.copy(Dispensa.Offers)
Mimic.copy(Dispensa.Discovery)
Mimic.copy(Dispensa.Swaps)
pool_size = Application.fetch_env!(:dispensa, Dispensa.Repo)[:pool_size]
ExUnit.start(max_cases: min(System.schedulers_online() * 2, pool_size))
Dispensa.TestOptions.start()
Ecto.Adapters.SQL.Sandbox.mode(Dispensa.Repo, :manual)
Dispensa.Bands.index(Dispensa.Kitchen.catalog("catalog"))
