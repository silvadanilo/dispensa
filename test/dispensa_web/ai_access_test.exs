defmodule DispensaWeb.AiAccessTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{AiAccess, Kitchen, Repo}
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    holder = Sandbox.start_owner!(Repo, shared: true)
    previous = System.get_env("OPENAI_API_KEY")
    System.delete_env("OPENAI_API_KEY")

    on_exit(fn ->
      if previous,
        do: System.put_env("OPENAI_API_KEY", previous),
        else: System.delete_env("OPENAI_API_KEY")

      Sandbox.stop_owner(holder)
    end)

    pw = Application.fetch_env!(:dispensa, :password)
    conn = post(build_conn(), "/login", %{"password" => pw})
    %{conn: conn, pw: pw}
  end

  test "the owner reauthenticates, the server encrypts the key, hides and removes it", %{
    conn: conn,
    pw: pw
  } do
    secret = "sk-test-" <> Base.url_encode64(:crypto.strong_rand_bytes(30), padding: false)
    data = %{"mode" => "save", "secret" => secret, "password" => pw}
    refute AiAccess.api_key()
    post(conn, "/configura-ai", %{data | "password" => "bad"})
    refute AiAccess.api_key()
    post(conn, "/configura-ai", %{data | "secret" => "bad"})
    refute AiAccess.api_key()
    saved = post(conn, "/configura-ai", data)
    assert redirected_to(saved) == "/profilo"
    assert AiAccess.api_key() == secret
    refute Jason.encode!(Repo.get!(Kitchen, "integration.openai.v1").body) =~ secret
    {:ok, _, html} = live(recycle(saved), "/profilo")
    assert html =~ "Configurato"
    refute html =~ secret
    refute Jason.encode!(Kitchen.load(:home).body) =~ secret
    post(saved, "/configura-ai", %{"password" => pw, "mode" => "remove"})
    refute AiAccess.api_key()
  end

  test "a deployment key takes precedence and is never echoed", %{conn: conn} do
    value = "example-deployment-key"
    System.put_env("OPENAI_API_KEY", value)
    assert AiAccess.api_key() == value
    assert {:error, _} = AiAccess.configure("remove", "")
    {:ok, _, html} = live(recycle(conn), "/profilo")
    refute html =~ value
    refute html =~ ~s(name="secret")
  end

  test "an exhausted audio quota does not lock other users or text, and resets daily" do
    for _ <- 1..6, do: assert(AiAccess.reserve(:home, "audio") == :ok)
    assert {:error, _} = AiAccess.reserve(:home, "audio")
    assert :ok = AiAccess.reserve({:user, 5}, "audio")
    assert :ok = AiAccess.reserve(:home, "text")
    doc = Repo.get!(Kitchen, "integration.openai.usage")
    {:ok, _} = Kitchen.save(doc, Map.put(doc.body, "day", "2020-05-01"))
    assert :ok = AiAccess.reserve(:home, "audio")
  end
end
