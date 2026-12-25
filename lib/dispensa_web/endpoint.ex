defmodule DispensaWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :dispensa

  @session_options [
    store: :cookie,
    key: "_dispensa_session",
    signing_salt: "dispensa-cookie-sign",
    encryption_salt: "dispensa-cookie-enc",
    secure: Application.compile_env(:dispensa, :secure_cookie, false),
    same_site: "Lax",
    http_only: true,
    max_age: 30 * 86_400
  ]

  socket "/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session_options]]

  plug Plug.Static,
    at: "/",
    from: :dispensa,
    only:
      ~w(art fonts vendor app.css today.css talk.css week.css lists.css pages.css imports.css theme.js capture.js scan.js app.js sw.js manifest.webmanifest apple-touch-icon.png)

  plug Plug.RequestId
  plug Plug.Telemetry, event_prefix: [:phoenix, :endpoint]
  plug Plug.Parsers, parsers: [:urlencoded, :multipart, :json], json_decoder: Jason
  plug Plug.Head
  plug Plug.Session, @session_options
  plug DispensaWeb.Router
end
