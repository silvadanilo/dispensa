defmodule DispensaWeb.ImportVisionLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Dispensa.{AiAccess, Interview, Kitchen, Repo}
  alias Ecto.Adapters.SQL.Sandbox

  @endpoint DispensaWeb.Endpoint
  # The intentionally unreadable single pixel exercises the manual/AI fallback
  # regardless of whether a local OCR executable is installed on the test host.
  @jpeg Base.decode64!(
          "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgFBgcGBQgHBgcJCAgJDBMMDAsLDBgREg4THBgdHRsYGxofIywlHyEqIRobJjQnKi4vMTIxHiU2OjYwOiwwMTD/wAALCAABAAEBAREA/8QAFAABAAAAAAAAAAAAAAAAAAAACP/EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AP7//2Q=="
        )

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    previous = Application.fetch_env(:dispensa, Interview)

    on_exit(fn ->
      Sandbox.stop_owner(owner)

      case previous do
        {:ok, config} -> Application.put_env(:dispensa, Interview, config)
        :error -> Application.delete_env(:dispensa, Interview)
      end
    end)

    pid = self()

    transport = fn url, _, _, payload ->
      send(pid, {:request, url, Jason.decode!(payload)})

      text =
        Jason.encode!(%{
          lines: [%{name: "Farro", count: 2, gross: 480, discount: 10}],
          total: 470,
          date: nil
        })

      {:ok, 200,
       Jason.encode!(%{
         status: "completed",
         usage: %{input_tokens: 2000, output_tokens: 150},
         output: [%{type: "message", content: [%{type: "output_text", text: text}]}]
       })}
    end

    Application.put_env(:dispensa, Interview, api_key: "test", transport: transport)

    conn =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    {:ok, view, _} = live(recycle(conn), "/importa")
    %{view: view, initial: Kitchen.load(:home).body}
  end

  defp upload(view) do
    photo =
      file_input(view, "#photo-upload", :photo, [
        %{name: "crop.jpg", type: "image/jpeg", content: @jpeg}
      ])

    render_upload(photo, "crop.jpg")
    render_async(view, 3000)
  end

  defp local(view) do
    render_hook(view, "new-photo", %{})
    render_hook(view, "prepare", %{"method" => "local"})
    upload(view)
    assert has_element?(view, "#consent-photo")
  end

  defp consent(view), do: render_hook(view, "prepare", %{"method" => "vision", "consent" => true})

  test "a key, a failed local scan or consent for a previous picture cannot start a request", %{
    view: view
  } do
    refute has_element?(view, "#consent-photo")
    consent(view)
    upload(view)
    local(view)
    render_hook(view, "prepare", %{"method" => "vision", "consent" => false})
    upload(view)
    consent(view)
    render_hook(view, "new-photo", %{})
    refute has_element?(view, "#consent-photo")
    upload(view)
    refute_received {:request, _, _}
    assert AiAccess.remaining(:home) == 10_000_000_000
  end

  test "an explicitly approved crop gives an editable transcript and a read-only preview", %{
    view: view,
    initial: initial
  } do
    local(view)
    refute_received {:request, _, _}
    consent(view)
    upload(view)
    assert_receive {:request, "https://api.openai.com/v1/responses", %{"store" => false}}
    assert has_element?(view, "#transcription textarea", "2x Farro 4,80")
    assert has_element?(view, "#transcription textarea", "SCONTO -0,10")
    assert AiAccess.remaining(:home) == 10_000_000_000 - (2000 * 750 + 150 * 4500)
    upload(view)
    refute_received {:request, _, _}

    view
    |> form("#transcription", %{"text" => "2x Farro bio 4,80\nSCONTO -0,10\nTOTALE 4,70"})
    |> render_submit()

    assert has_element?(view, "#preview", "Farro bio")
    assert has_element?(view, "#receipt", "4,70 €")
    assert Kitchen.load(:home).body == initial
  end
end
