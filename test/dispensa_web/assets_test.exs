defmodule DispensaWeb.AssetsTest do
  use ExUnit.Case, async: true
  import Phoenix.ConnTest
  @endpoint DispensaWeb.Endpoint

  test "the layout requests the shipped JavaScript and styles by content version" do
    html = get(build_conn(), "/login") |> html_response(200)

    for name <- ~w(capture.js app.js imports.css app.css progress.css accounts.css profile.css) do
      data = File.read!(Application.app_dir(:dispensa, "priv/static/" <> name))
      version = :crypto.hash(:sha256, data) |> Base.encode16(case: :lower) |> binary_part(0, 16)
      path = "/#{name}?v=#{version}"
      assert html =~ path
      assert get(build_conn(), path).resp_body == data
    end

    {capture, _} = :binary.match(html, "/capture.js?v=")
    {app, _} = :binary.match(html, "/app.js?v=")
    assert capture < app
  end
end
