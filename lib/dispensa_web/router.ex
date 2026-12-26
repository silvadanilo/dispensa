defmodule DispensaWeb.Router do
  use Phoenix.Router, helpers: false

  import Plug.Conn
  import Phoenix.Controller
  import Phoenix.LiveView.Router

  @csp "default-src 'self'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; " <>
         "base-uri 'none'; object-src 'none'; form-action 'self'"

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {DispensaWeb.Layouts, :root}

    plug :put_secure_browser_headers, %{
      "content-security-policy" => @csp,
      "cache-control" => "no-store",
      "x-frame-options" => "DENY",
      "referrer-policy" => "same-origin"
    }

    plug :protect_from_forgery
  end

  pipeline :private do
    plug :require_login
  end

  scope "/", DispensaWeb do
    get "/health", SessionController, :health

    pipe_through :browser
    get "/login", SessionController, :new
    post "/login", SessionController, :create
    post "/logout", SessionController, :delete
    get "/registrati", SessionController, :signup
    post "/registrati", SessionController, :register
  end

  scope "/", DispensaWeb do
    pipe_through [:browser, :private]

    live_session :menu, on_mount: [{DispensaWeb.Auth, :require_ready}] do
      live "/", TodayLive, :index
      live "/settimana", WeekLive, :index
      live "/spesa", ShopLive
      live "/compro", ShelfLive, :index
      live "/casa", PantryLive, :index
      live "/prodotti", ProductsLive, :index
      live "/ispira", InspireLive, :index
      live "/andamento", TrendLive, :index
      live "/riepilogo", RecapLive, :index
      live "/registra", HappenedLive, :index
      live "/gusti", TastesLive, :index
      live "/inventa", InventionLive, :index
      live "/ricette", CookbookLive, :index
      live "/tu", MeLive, :index
    end

    live_session :private, on_mount: [{DispensaWeb.Auth, :require_kitchen}] do
      live "/consulenza", ConsultationLive, :index
      live "/piano", PlanLive, :index
      # The key of the consultant is typed in here, so it comes before the plan.
      live "/impostazioni", SettingsLive, :index
      live "/importa", ImportLive, :index
      live "/preparazioni", PreparationLive, :index
    end

    post "/configura-ai", AiController, :save
    get "/inviti", InvitationController, :index
    post "/inviti", InvitationController, :create
    post "/inviti/:id/revoca", InvitationController, :revoke
  end

  defp require_login(conn, _opts) do
    case DispensaWeb.Auth.verify_session(get_session(conn)) do
      {:ok, _} = verified -> assign(conn, :verified_session, verified)
      :error -> conn |> redirect(to: "/login") |> halt()
    end
  end
end
