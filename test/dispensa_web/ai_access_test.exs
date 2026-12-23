defmodule DispensaWeb.AiAccessTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{AiAccess, Kitchen, Kitchens, Repo}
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
    assert redirected_to(saved) == "/impostazioni"
    assert AiAccess.api_key() == secret
    refute Jason.encode!(Repo.get!(Kitchen, "integration.openai.v1").body) =~ secret
    Kitchens.ready()
    {:ok, view, _} = live(recycle(saved), "/impostazioni")
    view |> element("button[phx-value-name=key]") |> render_click()
    assert has_element?(view, "button[name=mode][value=remove]")
    refute render(view) =~ secret
    refute Jason.encode!(Kitchen.load(:home).body) =~ secret
    post(saved, "/configura-ai", %{"password" => pw, "mode" => "remove"})
    refute AiAccess.api_key()
  end

  test "a deployment key takes precedence and is never echoed", %{conn: conn} do
    value = "example-deployment-key"
    System.put_env("OPENAI_API_KEY", value)
    assert AiAccess.api_key() == value
    assert {:error, _} = AiAccess.configure("remove", "")
    Kitchens.ready()
    {:ok, view, _} = live(recycle(conn), "/impostazioni")
    html = view |> element("button[phx-value-name=key]") |> render_click()
    assert html =~ "La chiave è configurata sul server"
    refute html =~ value
    refute html =~ ~s(name="secret")
  end

  test "an exhausted audio quota does not lock other users or text, and resets daily" do
    for _ <- 1..6, do: assert(reserve(:home, "audio") == :ok)
    assert {:error, _} = reserve(:home, "audio")
    assert :ok = reserve({:user, 5}, "audio")
    assert :ok = reserve(:home, "text")
    doc = Repo.get!(Kitchen, "integration.openai.usage")
    {:ok, _} = Kitchen.save(doc, Map.put(doc.body, "day", "2020-05-01"))
    assert :ok = reserve(:home, "audio")
  end

  defp reserve(scope, kind), do: AiAccess.metered(scope, kind, 1..1, fn n -> {:ok, n} end)

  test "concurrent calls share the same hold, even over midnight and after key rotation" do
    parent = self()

    task =
      Task.async(fn ->
        AiAccess.metered({:user, 5}, "text", 10_000_000_000..10_000_000_000, fn held ->
          send(parent, :reserved)

          receive do
            :finish -> {:ok, held - 75_000}
          after
            3000 -> flunk("request did not finish")
          end
        end)
      end)

    assert_receive :reserved, 2000
    doc = Repo.get!(Kitchen, "integration.openai.usage")
    {:ok, _} = Kitchen.save(doc, Map.put(doc.body, "day", "2020-05-01"))
    assert :ok = AiAccess.configure("remove", "")
    assert :ok = reserve(:home, "audio")
    for kind <- ~w(text audio), do: assert({:error, _} = reserve({:user, 5}, kind))
    send(task.pid, :finish)
    assert :ok = Task.await(task)
    assert AiAccess.remaining({:user, 5}) == 75_000
    assert AiAccess.remaining(:home) == 9_999_999_999
  end

  test "trims whitespace on OPENAI_API_KEY and settles budget when caller dies mid-request", %{
    conn: conn,
    pw: pw
  } do
    System.put_env("OPENAI_API_KEY", "  sk-env-trimmed-key\n")
    assert AiAccess.environment?()
    assert AiAccess.api_key() == "sk-env-trimmed-key"
    assert Dispensa.AiClient.available?()
    System.delete_env("OPENAI_API_KEY")

    parent = self()

    caller =
      spawn(fn ->
        AiAccess.run(fn ->
          AiAccess.metered(:home, "text", 1_000..300_000_000, fn _held ->
            send(parent, {:worker, self()})

            receive do
              :finish ->
                send(parent, :done)
                {:ok, 50_000}
            after
              2_000 -> {:error, 50_000}
            end
          end)
        end)
      end)

    assert_receive {:worker, worker}, 2_000
    Process.exit(caller, :kill)
    send(worker, :finish)
    assert_receive :done, 2_000
    # Wait briefly for settlement transaction to commit.
    Process.sleep(40)
    assert AiAccess.remaining(:home) == 10_000_000_000 - 50_000

    for _ <- 1..10 do
      post(conn, "/configura-ai", %{"mode" => "remove", "password" => "wrong"})
    end

    limited = post(conn, "/configura-ai", %{"mode" => "remove", "password" => pw})
    assert Phoenix.Flash.get(limited.assigns.flash, :error) =~ "Troppi tentativi"
  end
end
