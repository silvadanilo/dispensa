defmodule DispensaWeb.Layouts do
  use Phoenix.Component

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
        <link rel="stylesheet" href="/app.css" />
        <script defer src="/vendor/phoenix.min.js">
        </script>
        <script defer src="/vendor/phoenix_live_view.min.js">
        </script>
        <script defer src="/app.js">
        </script>
      </head>
      <body>
        {@inner_content}
      </body>
    </html>
    """
  end

  def login(assigns) do
    ~H"""
    <main class="login">
      <form method="post" action="/login">
        <img src="/art/logo.svg" width="64" height="64" alt="" />
        <h1>Dispensa</h1>
        <input type="hidden" name="_csrf_token" value={Plug.CSRFProtection.get_csrf_token()} />
        <label for="password">Password</label>
        <input type="password" id="password" name="password" autocomplete="current-password" required />
        <p :if={@invalid} role="alert">Password errata. Riprova.</p>
        <button class="primary" type="submit">Accedi</button>
      </form>
    </main>
    """
  end
end
