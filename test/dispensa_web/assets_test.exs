defmodule DispensaWeb.AssetsTest do
  use ExUnit.Case, async: true
  import Phoenix.ConnTest
  @endpoint DispensaWeb.Endpoint

  test "the layout requests the shipped JavaScript and styles by content version" do
    html = get(build_conn(), "/login") |> html_response(200)

    for name <-
          ~w(theme.js capture.js scan.js app.js app.css today.css talk.css week.css lists.css pages.css imports.css) do
      data = File.read!(Application.app_dir(:dispensa, "priv/static/" <> name))
      version = :crypto.hash(:sha256, data) |> Base.encode16(case: :lower) |> binary_part(0, 16)
      path = "/#{name}?v=#{version}"
      assert html =~ path
      assert get(build_conn(), path).resp_body == data
    end

    for name <- ~w(vendor/phoenix.min.js vendor/phoenix_live_view.min.js) do
      data = File.read!(Application.app_dir(:dispensa, "priv/static/" <> name))
      version = :crypto.hash(:sha256, data) |> Base.encode16(case: :lower) |> binary_part(0, 16)
      path = "/#{name}?v=#{version}"
      assert html =~ path
      assert get(build_conn(), path).resp_body == data
    end

    {imports_css, _} = :binary.match(html, "/imports.css?v=")
    {phoenix_js, _} = :binary.match(html, "/vendor/phoenix.min.js?v=")
    {capture, _} = :binary.match(html, "/capture.js?v=")
    {app, _} = :binary.match(html, "/app.js?v=")
    assert imports_css < phoenix_js
    assert phoenix_js < capture
    assert capture < app
    assert html =~ ">Accedi · Dispensa</title>"
    assert html =~ ~s(rel="apple-touch-icon" sizes="180x180" href="/apple-touch-icon.png")
    assert html =~ ~s[media="(prefers-color-scheme: dark)"]
  end

  # LiveView puts the element's own value, which is "" for a button, over phx-value-value:
  # the tests would pass and the browser would send nothing.
  test "no button sends a parameter called value" do
    for path <- Path.wildcard("lib/dispensa_web/**/*.{ex,heex}") do
      refute File.read!(path) =~ "phx-value-value", path
    end
  end

  test "PWA manifest and raster icons are served" do
    manifest =
      get(build_conn(), "/manifest.webmanifest")
      |> response(200)
      |> Jason.decode!()

    assert Enum.any?(manifest["icons"], &(&1["sizes"] == "192x192" and &1["type"] == "image/png"))

    assert Enum.any?(
             manifest["icons"],
             &(&1["sizes"] == "512x512" and &1["purpose"] == "maskable")
           )

    assert %{"action" => "/prodotti", "params" => %{"text" => "testo", "url" => "link"}} =
             manifest["share_target"]

    shortcut_urls = Enum.map(manifest["shortcuts"] || [], & &1["url"])
    assert Enum.all?(~w(/spesa /casa /registra /settimana), &(&1 in shortcut_urls))

    for icon <-
          ~w(/art/icon-192.png /art/icon-512.png /art/icon-maskable-512.png /apple-touch-icon.png) do
      conn = get(build_conn(), icon)
      assert conn.status == 200
      assert <<0x89, "PNG", _::binary>> = conn.resp_body
    end
  end
end
