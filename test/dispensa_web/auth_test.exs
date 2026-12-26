defmodule DispensaWeb.AuthTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn

  alias DispensaWeb.Auth
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Ecto.Adapters.SQL.Sandbox.start_owner!(Dispensa.Repo, shared: true)
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(owner) end)
    :ok
  end

  test "anonymous requests cannot access a kitchen, profile or invitation management" do
    for path <- ~w(/ /consulenza /piano /settimana /spesa /registra /casa /prodotti /andamento
          /impostazioni /importa /preparazioni),
        do: assert(redirected_to(get(build_conn(), path)) == "/login")

    assert redirected_to(post(build_conn(), "/inviti")) == "/login"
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
    refute Auth.valid?(get_session(conn))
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

  test "the existing owner can issue a single-use invitation and retain the original kitchen" do
    alias Dispensa.{Accounts, Kitchen}

    owner =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    assert Auth.kitchen(get_session(owner)) == {:ok, :home}
    assert redirected_to(get(build_conn(), "/inviti")) == "/login"
    assert html_response(get(owner, "/inviti"), 200) =~ "Nessuno."
    invite_html = html_response(post(owner, "/inviti"), 200)
    [_, code] = Regex.run(~r/<code>([A-Z2-7-]+)<\/code>/, invite_html)
    refute html_response(get(owner, "/inviti"), 200) =~ code
    assert html_response(get(build_conn(), "/registrati"), 200) =~ "Codice d’invito"

    data = %{
      "invite_token" => String.downcase(code),
      "username" => "Pippo",
      "password" => "example phrase 123!"
    }

    assert_error_sent 403, fn ->
      build_conn()
      |> put_private(:plug_skip_csrf_protection, false)
      |> post("/registrati", data)
    end

    member = post(build_conn(), "/registrati", data)
    assert redirected_to(member) == "/"
    # Whoever arrives starts from the consultation, on an empty kitchen.
    assert redirected_to(get(member, "/")) == "/consulenza"
    session = get_session(member)
    assert {:ok, {:user, id} = scope} = Auth.kitchen(session)
    assert is_integer(id)
    doc = Kitchen.load(scope)
    assert doc.key == "user:#{id}"
    assert Kitchen.load(:home).key == "home"
    assert {:ok, _} = Kitchen.save(doc, Map.put(doc.body, "stock", %{"member-food" => 500}))
    assert Kitchen.load(scope).body["stock"] == %{"member-food" => 500}
    refute Kitchen.load(:home).body["stock"]["member-food"]
    assert Accounts.list_invitations(:home) == []
    assert Auth.kitchen(Map.put(session, "scope", "home")) == {:ok, scope}
    assert get(member, "/inviti").status == 403
    assert post(member, "/configura-ai", %{"mode" => "remove"}).status == 403
    assert post(member, "/inviti").status == 403
    assert post(member, "/inviti/123/revoca").status == 403
    assert html_response(post(build_conn(), "/registrati", data), 422) =~ "Controlla il codice"
    assert redirected_to(post(member, "/logout")) == "/login"
    refute Auth.valid?(session)
    assert Auth.valid?(get_session(owner))

    login = Map.take(data, ["username", "password"]) |> Map.put("username", "pippo")

    assert html_response(post(build_conn(), "/login", %{login | "password" => "sbagliata"}), 401) =~
             "Nome utente o password errati"

    assert {:ok, ^scope} = post(build_conn(), "/login", login) |> get_session() |> Auth.kitchen()
  end

  test "a taken name, malformed input or a weak password do not consume the code" do
    alias Dispensa.Accounts
    {:ok, _, first} = Accounts.invite(:home)
    {:ok, _, second} = Accounts.invite(:home)

    params = %{
      "invite_token" => first,
      "username" => "renato",
      "password" => "example phrase 123!"
    }

    assert {:ok, a} = Accounts.register(params)
    attrs = Map.put(params, "invite_token", second)
    assert {:error, :taken} = Accounts.register(%{attrs | "username" => "Renato"})
    assert {:error, :username} = Accounts.register(%{attrs | "username" => "a b"})
    assert {:error, :password} = Accounts.register(%{attrs | "password" => "breve"})
    assert {:ok, b} = Accounts.register(%{attrs | "username" => "franco"})
    refute a == b
    u1 = Dispensa.Repo.get!(Accounts, a)
    u2 = Dispensa.Repo.get!(Accounts, b)
    assert Accounts.default_iterations() == 600_000
    refute u1.password_hash == params["password"]
    refute u1.password_hash == u2.password_hash
  end

  test "expired and revoked codes do not work" do
    alias Dispensa.Accounts
    assert :error = Accounts.invite({:user, 12})
    {:ok, id, first} = Accounts.invite(:home)
    {:ok, _, second} = Accounts.invite(:home)
    assert :error = Accounts.revoke_invitation({:user, 12}, id)

    owner =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    assert redirected_to(post(owner, "/inviti/#{id}/revoca")) == "/inviti"

    params = %{
      "invite_token" => first,
      "username" => "renato",
      "password" => "example phrase 123!"
    }

    assert {:error, :invite} = Accounts.register(params)
    Dispensa.Repo.update_all("account_invitations", set: [expires_at: 0])
    assert {:error, :invite} = Accounts.register(%{params | "invite_token" => second})
    assert Accounts.list_invitations(:home) == []
  end

  test "attempt counter is atomic, per identity and per source, with rejection signalled by HTTP" do
    # Twenty-one attempts must hit the limit even across a minute boundary.
    responses =
      for _ <- 1..21 do
        post(build_conn(), "/login", %{"password" => "incorrect"})
      end

    assert Enum.all?(Enum.take(responses, 10), &(&1.status == 401))
    assert limited = Enum.find(responses, &(&1.status == 429))
    assert get_resp_header(limited, "retry-after") == ["60"]
    assert Dispensa.Accounts.allow_attempt?({127, 0, 0, 1}, "franco", :login)
  end

  test "malformed usernames do not exhaust the owner bucket and client_ip trusts only private proxies" do
    for i <- 1..15 do
      assert post(build_conn(), "/login", %{
               "username" => "bad@email-#{i}.test",
               "password" => "incorrect"
             }).status in [401, 429]
    end

    owner =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    assert redirected_to(owner) == "/"

    proxied =
      build_conn()
      |> Map.put(:remote_ip, {172, 17, 0, 1})
      |> put_req_header("x-forwarded-for", "1.2.3.4, 203.0.113.9, 10.0.0.2")

    assert Auth.client_ip(proxied) == {203, 0, 113, 9}

    direct =
      build_conn()
      |> Map.put(:remote_ip, {198, 51, 100, 7})
      |> put_req_header("x-forwarded-for", "203.0.113.9")

    assert Auth.client_ip(direct) == {198, 51, 100, 7}
  end

  test "a member revoked after the HTTP response cannot connect or reuse that response" do
    import Phoenix.LiveViewTest
    %{conn: conn} = Dispensa.Kitchens.member()
    response = get(conn, "/impostazioni")
    assert response.status == 200
    session = get_session(response)
    {:ok, auth} = Auth.verify_session(session)
    Dispensa.Accounts.revoke_session(session["live_socket_id"])
    refute Auth.session_alive?(auth)
    assert {:error, {:redirect, %{to: "/login"}}} = live(response)
    assert redirected_to(get(recycle(response), "/impostazioni")) == "/login"
  end

  test "a removed member cannot continue using a connected session" do
    import Phoenix.LiveViewTest
    %{conn: conn, scope: {:user, id}} = Dispensa.Kitchens.member()
    {:ok, view, _} = live(conn, "/impostazioni")
    Dispensa.Repo.delete!(Dispensa.Repo.get!(Dispensa.Accounts, id))
    assert {:error, {:redirect, %{to: "/login"}}} = render_click(view, "only-shops")
    assert redirected_to(get(conn, "/impostazioni")) == "/login"
  end

  test "revoked sessions are blocked on LiveView handle_event and tokens stay out of assigns" do
    import Phoenix.LiveViewTest

    owner =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    {:ok, auth} = Auth.verify_session(get_session(owner))
    refute inspect(auth) =~ get_session(owner)["access"]

    Dispensa.Kitchens.ready()
    {:ok, view, _} = live(recycle(owner), "/impostazioni")
    Dispensa.Accounts.revoke_session(get_session(owner)["live_socket_id"])
    assert {:error, {:redirect, %{to: "/login"}}} = render_click(view, "only-shops")
  end
end
