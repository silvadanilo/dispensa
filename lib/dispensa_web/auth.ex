defmodule DispensaWeb.Auth do
  @moduledoc "Session verification shared by HTTP and LiveView mounts."
  import Bitwise
  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveView, only: [attach_hook: 4, redirect: 2]
  alias Dispensa.{Accounts, Kitchen, Plan}
  alias DispensaWeb.Endpoint

  defmodule Session do
    @derive {Inspect, only: [:scope]}
    defstruct [:scope, :id, :expires_at, :salt_digest]
  end

  @member_salt "dispensa-member-v1"
  def valid?(session), do: match?({:ok, _}, kitchen(session))

  def kitchen(session) do
    case verify_session(session) do
      {:ok, %Session{scope: scope}} -> {:ok, scope}
      :error -> :error
    end
  end

  def verify_session(%{"live_socket_id" => id, "access" => token} = session)
      when is_binary(id) and is_binary(token) do
    now = System.system_time(:second)
    expires_at = session["session_expires_at"]

    with true <- is_nil(expires_at) or (is_integer(expires_at) and expires_at > now),
         {:ok, scope} <- verify(id, token),
         true <- Accounts.session_active?(scope, id) do
      {:ok,
       %Session{
         scope: scope,
         id: id,
         expires_at: expires_at || now + Accounts.session_ttl(),
         salt_digest: if(scope == :home, do: salt_digest())
       }}
    else
      _ -> :error
    end
  end

  def verify_session(_session), do: :error

  def session_alive?(%Session{scope: scope, id: id, expires_at: expires_at, salt_digest: digest}) do
    now = System.system_time(:second)

    now < expires_at and Accounts.session_active?(scope, id) and
      case scope do
        :home -> is_binary(digest) and Plug.Crypto.secure_compare(digest, salt_digest())
        {:user, _} -> true
      end
  end

  def session_alive?(_), do: false

  def on_mount(:require_kitchen, _params, session, socket) do
    # The HTTP plug has verified this request. A socket connection, including
    # every reconnect, always authenticates against the current database.
    result =
      if Phoenix.LiveView.connected?(socket) do
        verify_session(session)
      else
        static =
          Phoenix.Component.assign_new(socket, :verified_session, fn ->
            verify_session(session)
          end)

        static.assigns.verified_session
      end

    case result do
      {:ok, %Session{scope: scope} = auth} ->
        socket =
          socket
          |> assign(auth: auth, scope: scope)
          |> attach_hook(:verify_session, :handle_event, fn _event, _params, s ->
            if session_alive?(s.assigns.auth),
              do: {:cont, s},
              else: {:halt, redirect(s, to: "/login")}
          end)

        {:cont, socket}

      :error ->
        {:halt, redirect(socket, to: "/login")}
    end
  end

  def on_mount(:require_ready, params, session, socket) do
    case on_mount(:require_kitchen, params, session, socket) do
      {:cont, socket} ->
        doc = Kitchen.load(socket.assigns.scope)

        # Everything starts from the consultation: without a plan there is no menu.
        if Plan.ready?(doc.body),
          do: {:cont, assign(socket, doc: doc)},
          else: {:halt, redirect(socket, to: "/consulenza")}

      halt ->
        halt
    end
  end

  # Trust X-Forwarded-For only when the direct peer is loopback or a private
  # reverse-proxy network (e.g. Dokku Nginx / Docker bridge), picking the
  # rightmost non-private address so spoofed leftmost entries cannot bypass limits.
  def client_ip(%Plug.Conn{remote_ip: remote} = conn) do
    if trusted_proxy?(remote) do
      conn
      |> Plug.Conn.get_req_header("x-forwarded-for")
      |> Enum.flat_map(&String.split(&1, ","))
      |> Enum.map(&parse_ip/1)
      |> Enum.reject(&is_nil/1)
      |> Enum.reverse()
      |> Enum.find(fn ip -> not trusted_proxy?(ip) end)
      |> Kernel.||(remote)
    else
      remote
    end
  end

  defp parse_ip(raw) do
    case raw |> String.trim() |> String.to_charlist() |> :inet.parse_address() do
      {:ok, ip} -> ip
      _ -> nil
    end
  end

  defp trusted_proxy?({127, _, _, _}), do: true
  defp trusted_proxy?({10, _, _, _}), do: true
  defp trusted_proxy?({172, b, _, _}) when b in 16..31, do: true
  defp trusted_proxy?({192, 168, _, _}), do: true
  defp trusted_proxy?({0, 0, 0, 0, 0, 0, 0, 1}), do: true
  defp trusted_proxy?({a, _, _, _, _, _, _, _}) when (a &&& 0xFE00) == 0xFC00, do: true
  defp trusted_proxy?(_), do: false

  defp verify(id, token) do
    opts = [max_age: Accounts.session_ttl()]

    if Phoenix.Token.verify(Endpoint, salt(), token, opts) == {:ok, id} do
      {:ok, :home}
    else
      case Phoenix.Token.verify(Endpoint, @member_salt, token, opts) do
        {:ok, {^id, user_id}} when is_integer(user_id) and user_id > 0 ->
          {:ok, {:user, user_id}}

        _ ->
          :error
      end
    end
  end

  def owner_password?(password)
      when is_binary(password) and byte_size(password) in 1..256 do
    Plug.Crypto.secure_compare(
      :crypto.hash(:sha256, password),
      :crypto.hash(:sha256, password!())
    )
  end

  def owner_password?(_), do: false

  def authenticate(password) do
    if owner_password?(password) do
      id = session_id()
      {:ok, id, Phoenix.Token.sign(Endpoint, salt(), id)}
    else
      :error
    end
  end

  def authenticate(username, password) when username in [nil, ""], do: authenticate(password)

  def authenticate(username, password) do
    with {:ok, user_id} <- Accounts.verify(username, password), do: member_session(user_id)
  end

  def register(params) do
    with {:ok, user_id} <- Accounts.register(params), do: member_session(user_id)
  end

  defp member_session(user_id) do
    id = session_id()
    {:ok, id, Phoenix.Token.sign(Endpoint, @member_salt, {id, user_id})}
  end

  defp session_id,
    do: "sessions:" <> Base.url_encode64(:crypto.strong_rand_bytes(24), padding: false)

  # Preserve the original owner token format and invalidate on password rotation.
  defp salt, do: "dispensa-access:" <> :crypto.hash(:sha256, password!())
  defp salt_digest, do: :crypto.hash(:sha256, salt())
  defp password!, do: Application.fetch_env!(:dispensa, :password)
end

defmodule DispensaWeb.SessionController do
  use Phoenix.Controller, formats: [:html], layouts: []

  alias Dispensa.{Accounts, Repo}
  alias DispensaWeb.{AccountHTML, Auth, Endpoint}

  def health(conn, _params) do
    case Repo.query("SELECT 1", [], timeout: 2_000) do
      {:ok, _} -> text(conn, "ok")
      _ -> conn |> put_status(:service_unavailable) |> text("error")
    end
  rescue
    _ -> conn |> put_status(:service_unavailable) |> text("error")
  end

  def new(conn, _params), do: show(conn, :login)
  def signup(conn, _params), do: show(conn, :signup)

  defp show(conn, page) do
    if Auth.valid?(get_session(conn)) do
      redirect(conn, to: "/")
    else
      form(conn, page, nil)
    end
  end

  def create(conn, _params), do: authenticate(conn, :login)
  def register(conn, _params), do: authenticate(conn, :signup)

  defp authenticate(conn, page) do
    values = conn.body_params
    username = values["username"]
    action = if page == :signup, do: :register, else: :login

    if Accounts.allow_attempt?(Auth.client_ip(conn), username, action) do
      result =
        case page do
          :login -> Auth.authenticate(username, values["password"])
          :signup -> Auth.register(values)
        end

      case result do
        {:ok, id, access} ->
          disconnect(conn)
          delete_csrf_token()

          conn
          |> configure_session(renew: true)
          |> clear_session()
          |> put_session(:live_socket_id, id)
          |> put_session(:access, access)
          |> put_session(
            :session_expires_at,
            System.system_time(:second) + Accounts.session_ttl()
          )
          |> redirect(to: "/")

        :error ->
          reason = if username in [nil, ""], do: :owner, else: :credentials
          conn |> put_status(:unauthorized) |> form(page, reason)

        {:error, reason} ->
          conn |> put_status(:unprocessable_entity) |> form(page, reason)
      end
    else
      conn
      |> put_status(:too_many_requests)
      |> put_resp_header("retry-after", "60")
      |> form(page, :limit)
    end
  end

  defp form(conn, page, reason) do
    title = if page == :login, do: "Accedi", else: "Registrati"
    conn |> put_view(html: AccountHTML) |> render(page, error: reason, page_title: title)
  end

  defp disconnect(conn) do
    if Auth.valid?(get_session(conn)) do
      id = get_session(conn, :live_socket_id)
      Accounts.revoke_session(id)
      Endpoint.broadcast(id, "disconnect", %{})
    end
  end

  def delete(conn, _params) do
    disconnect(conn)
    delete_csrf_token()
    conn |> configure_session(drop: true) |> redirect(to: "/login")
  end
end

defmodule DispensaWeb.InvitationController do
  use Phoenix.Controller, formats: [:html], layouts: []

  alias Dispensa.Accounts
  alias DispensaWeb.{Auth, AccountHTML}

  plug :owner_only

  defp owner_only(conn, _opts) do
    case Auth.kitchen(get_session(conn)) do
      {:ok, :home} -> conn
      _ -> conn |> send_resp(403, "Accesso riservato.") |> halt()
    end
  end

  def index(conn, _params), do: list(conn, nil)

  def create(conn, _params) do
    {:ok, id, code} = Accounts.invite(:home)
    list(conn, %{id: id, code: code})
  end

  defp list(conn, created) do
    conn
    |> put_view(html: AccountHTML)
    |> render(:invites,
      created: created,
      invites: Accounts.list_invitations(:home),
      page_title: "Inviti"
    )
  end

  def revoke(conn, %{"id" => raw_id}) do
    with true <- byte_size(raw_id) <= 19,
         {id, ""} <- Integer.parse(raw_id) do
      Accounts.revoke_invitation(:home, id)
    end

    redirect(conn, to: "/inviti")
  end
end
