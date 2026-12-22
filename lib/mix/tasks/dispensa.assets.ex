defmodule Mix.Tasks.Dispensa.Assets do
  use Mix.Task
  @shortdoc "Copia i client del framework dalle dipendenze Hex"
  def run(_) do
    dest = "priv/static/vendor"
    File.mkdir_p!(dest)

    for {app, name} <- [
          phoenix: "phoenix.min.js",
          phoenix_html: "phoenix_html.js",
          phoenix_live_view: "phoenix_live_view.min.js"
        ] do
      File.cp!(
        Path.join([Application.app_dir(app), "priv", "static", name]),
        Path.join(dest, name)
      )
    end
  end
end
