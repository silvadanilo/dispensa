defmodule DispensaWeb.Layouts do
  use Phoenix.Component

  # Static files can outlive a deployment in browser and proxy caches.
  # Build the URLs from the shipped bytes, even without an asset bundler.
  for name <-
        ~w(app.css today.css talk.css week.css lists.css pages.css imports.css theme.js capture.js scan.js app.js) do
    path = Path.expand("../../priv/static/" <> name, __DIR__)
    @external_resource path
    digest =
      :crypto.hash(:sha256, File.read!(path)) |> Base.encode16(case: :lower) |> binary_part(0, 16)

    defp asset(unquote(name)), do: unquote("/" <> name <> "?v=" <> digest)
  end

  for {app, name} <- [phoenix: "phoenix.min.js", phoenix_live_view: "phoenix_live_view.min.js"] do
    path = Path.join([Application.app_dir(app), "priv", "static", name])
    @external_resource path
    digest =
      :crypto.hash(:sha256, File.read!(path)) |> Base.encode16(case: :lower) |> binary_part(0, 16)

    defp asset(unquote("vendor/" <> name)),
      do: unquote("/vendor/" <> name <> "?v=" <> digest)
  end

  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="it">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
        <meta name="theme-color" media="(prefers-color-scheme: light)" content="#ffffff" />
        <meta name="theme-color" media="(prefers-color-scheme: dark)" content="#131417" />
        <script src={asset("theme.js")}>
        </script>
        <meta name="apple-mobile-web-app-title" content="Dispensa" />
        <meta name="csrf-token" content={Plug.CSRFProtection.get_csrf_token()} />
        <.live_title default="Dispensa" suffix=" · Dispensa">{assigns[:page_title]}</.live_title>
        <link rel="icon" type="image/svg+xml" href="/art/logo.svg" />
        <link rel="apple-touch-icon" sizes="180x180" href="/apple-touch-icon.png" />
        <link rel="manifest" href="/manifest.webmanifest" />
        <link rel="preload" href="/fonts/archivo.woff2" as="font" type="font/woff2" crossorigin />
        <link rel="stylesheet" href={asset("app.css")} />
        <link rel="stylesheet" href={asset("today.css")} />
        <link rel="stylesheet" href={asset("talk.css")} />
        <link rel="stylesheet" href={asset("week.css")} />
        <link rel="stylesheet" href={asset("lists.css")} />
        <link rel="stylesheet" href={asset("pages.css")} />
        <link rel="stylesheet" href={asset("imports.css")} />
        <script defer src={asset("vendor/phoenix.min.js")}>
        </script>
        <script defer src={asset("vendor/phoenix_live_view.min.js")}>
        </script>
        <script defer src={asset("capture.js")}>
        </script>
        <script defer src={asset("scan.js")}>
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
