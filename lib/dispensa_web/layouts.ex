defmodule DispensaWeb.Layouts do
  use Phoenix.Component

  # Static files can outlive a deployment in browser and proxy caches.
  # Build the URLs from the shipped bytes, even without an asset bundler.
  for name <- ~w(app.css accounts.css profile.css progress.css imports.css capture.js app.js) do
    path = Path.expand("../../priv/static/" <> name, __DIR__)
    @external_resource path
    digest =
      :crypto.hash(:sha256, File.read!(path)) |> Base.encode16(case: :lower) |> binary_part(0, 16)

    defp asset(unquote(name)), do: unquote("/" <> name <> "?v=" <> digest)
  end

  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="it">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
        <meta name="theme-color" content="#164b3c" />
        <meta name="csrf-token" content={Plug.CSRFProtection.get_csrf_token()} />
        <title>Dispensa</title>
        <link rel="icon" type="image/svg+xml" href="/art/logo.svg" />
        <link rel="manifest" href="/manifest.webmanifest" />
        <link rel="stylesheet" href={asset("app.css")} />
        <link rel="stylesheet" href={asset("accounts.css")} />
        <link rel="stylesheet" href={asset("profile.css")} />
        <link rel="stylesheet" href={asset("progress.css")} />
        <script defer src="/vendor/phoenix.min.js">
        </script>
        <script defer src="/vendor/phoenix_html.js">
        </script>
        <script defer src="/vendor/phoenix_live_view.min.js">
        </script>
        <link rel="stylesheet" href={asset("imports.css")} />
        <script defer src={asset("capture.js")}>
        </script>
        <script defer src={asset("app.js")}>
        </script>
      </head>
      <body>
        {@inner_content}
      </body>
    </html>
    """
  end
end
