defmodule DispensaWeb.Auth do
  @moduledoc "Session verification shared by HTTP and LiveView mounts."
  alias Dispensa.Accounts
  alias DispensaWeb.Endpoint

  @member_salt "dispensa-member-v1"
  def valid?(session), do: match?({:ok, _}, kitchen(session))

  def kitchen(%{"live_socket_id" => id, "access" => token})
      when is_binary(id) and is_binary(token) do
    with {:ok, scope} <- verify(id, token),
         false <- Accounts.revoked?(id) do
      {:ok, scope}
    else
      _ -> :error
    end
  end

  def kitchen(_session), do: :error

  defp verify(id, token) do
    opts = [max_age: Accounts.session_ttl()]

    if Phoenix.Token.verify(Endpoint, salt(), token, opts) == {:ok, id} do
      {:ok, :home}
    else
      case Phoenix.Token.verify(Endpoint, @member_salt, token, opts) do
        {:ok, {^id, user_id}} when is_integer(user_id) and user_id > 0 ->
          if Accounts.active?(user_id), do: {:ok, {:user, user_id}}, else: :error

        _ ->
          :error
      end
    end
  end

  def owner_password?(password) when is_binary(password) and password != "" do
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
  defp password!, do: Application.fetch_env!(:dispensa, :password)
end

defmodule DispensaWeb.SessionController do
  use Phoenix.Controller, formats: [:html], layouts: []

  alias Dispensa.Accounts
  alias DispensaWeb.{AccountHTML, Auth, Endpoint}

  def health(conn, _params), do: text(conn, "ok")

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

    if Accounts.allow_attempt?(conn.remote_ip, username, action) do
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
    conn |> put_view(html: AccountHTML) |> render(page, error: reason)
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
    |> render(:invites, created: created, invites: Accounts.list_invitations(:home))
  end

  def revoke(conn, %{"id" => raw_id}) do
    with true <- byte_size(raw_id) <= 19,
         {id, ""} <- Integer.parse(raw_id) do
      Accounts.revoke_invitation(:home, id)
    end

    redirect(conn, to: "/inviti")
  end
end
