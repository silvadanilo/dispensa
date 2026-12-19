defmodule DispensaWeb.Auth do
  @moduledoc "Private single-user access, shared by HTTP and LiveView mounts."
  alias DispensaWeb.Endpoint

  def valid?(%{"live_socket_id" => id, "access" => token})
      when is_binary(id) and is_binary(token) do
    Phoenix.Token.verify(Endpoint, salt(), token, max_age: 30 * 86_400) == {:ok, id}
  end

  def valid?(_session), do: false

  # The current password grants access to the existing household only.
  def kitchen(session), do: if(valid?(session), do: {:ok, :home}, else: :error)

  def authenticate(password) when is_binary(password) and password != "" do
    if Plug.Crypto.secure_compare(
         :crypto.hash(:sha256, password),
         :crypto.hash(:sha256, password!())
       ) do
      id = "sessions:" <> Base.url_encode64(:crypto.strong_rand_bytes(24), padding: false)
      {:ok, id, Phoenix.Token.sign(Endpoint, salt(), id)}
    else
      :error
    end
  end

  def authenticate(_), do: :error

  # Bind tokens to this password as well as the endpoint secret. Rotating either
  # invalidates all existing sessions without putting a password in a cookie.
  defp salt, do: "dispensa-access:" <> :crypto.hash(:sha256, password!())
  defp password!, do: Application.fetch_env!(:dispensa, :password)
end

defmodule DispensaWeb.SessionController do
  use Phoenix.Controller, formats: [:html], layouts: []

  alias DispensaWeb.{Auth, Endpoint, Layouts}

  def health(conn, _params), do: text(conn, "ok")

  def new(conn, _params) do
    if Auth.valid?(get_session(conn)) do
      redirect(conn, to: "/")
    else
      conn |> put_view(html: Layouts) |> render(:login, invalid: false)
    end
  end

  def create(conn, _params) do
    case Auth.authenticate(conn.body_params["password"]) do
      {:ok, id, access} ->
        delete_csrf_token()

        conn
        |> configure_session(renew: true)
        |> clear_session()
        |> put_session(:live_socket_id, id)
        |> put_session(:access, access)
        |> redirect(to: "/")

      :error ->
        conn
        |> put_status(:unauthorized)
        |> put_view(html: Layouts)
        |> render(:login, invalid: true)
    end
  end

  def delete(conn, _params) do
    if id = get_session(conn, :live_socket_id) do
      Endpoint.broadcast(id, "disconnect", %{})
    end

    delete_csrf_token()
    conn |> configure_session(drop: true) |> redirect(to: "/login")
  end
end
