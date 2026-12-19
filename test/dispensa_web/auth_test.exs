defmodule DispensaWeb.AuthTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn

  alias DispensaWeb.Auth
  @endpoint DispensaWeb.Endpoint

  test "anonymous requests reach only the login form and the health check" do
    assert redirected_to(get(build_conn(), "/")) == "/login"
    assert text_response(get(build_conn(), "/health"), 200) == "ok"

    conn = get(build_conn(), "/login")
    assert html_response(conn, 200) =~ ~s(name="password")
    assert get_resp_header(conn, "cache-control") == ["no-store"]
    assert [csp] = get_resp_header(conn, "content-security-policy")
    assert csp =~ "frame-ancestors 'none'"
    assert csp =~ "default-src 'self'"
  end

  test "rejects wrong passwords and missing CSRF tokens" do
    conn = post(build_conn(), "/login", %{"password" => "no-such-password"})
    assert html_response(conn, 401) =~ "Password errata"
    refute Auth.valid?(get_session(conn))

    assert_error_sent 403, fn ->
      build_conn()
      |> put_private(:plug_skip_csrf_protection, false)
      |> post("/login", %{"password" => Application.fetch_env!(:dispensa, :password)})
    end
  end

  test "a form login grants access and logout disconnects live sessions" do
    login = get(build_conn(), "/login")
    [_, csrf] = Regex.run(~r/name="_csrf_token" value="([^"]+)"/, html_response(login, 200))

    conn =
      login
      |> recycle()
      |> put_private(:plug_skip_csrf_protection, false)
      |> post("/login", %{
        "password" => Application.fetch_env!(:dispensa, :password),
        "_csrf_token" => csrf
      })

    assert redirected_to(conn) == "/"
    assert Auth.valid?(get_session(conn))
    assert redirected_to(get(conn, "/login")) == "/"

    id = get_session(conn, :live_socket_id)
    DispensaWeb.Endpoint.subscribe(id)
    logged_out = post(conn, "/logout")
    assert_receive %Phoenix.Socket.Broadcast{topic: ^id, event: "disconnect"}
    assert redirected_to(logged_out) == "/login"
    assert redirected_to(get(logged_out, "/")) == "/login"
  end

  test "rotating the password invalidates existing sessions" do
    password = Application.fetch_env!(:dispensa, :password)
    on_exit(fn -> Application.put_env(:dispensa, :password, password) end)
    {:ok, id, token} = Auth.authenticate(password)
    session = %{"live_socket_id" => id, "access" => token}
    assert Auth.valid?(session)
    refute Auth.valid?(%{session | "live_socket_id" => "different-socket"})
    Application.put_env(:dispensa, :password, password <> "-rotated")
    refute Auth.valid?(session)
  end
end
