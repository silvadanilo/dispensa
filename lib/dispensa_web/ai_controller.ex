defmodule DispensaWeb.AiController do
  use Phoenix.Controller, formats: [:html]
  alias Dispensa.AiAccess
  alias DispensaWeb.Auth

  def save(conn, _params) do
    params = conn.body_params

    with {:ok, :home} <- Auth.kitchen(get_session(conn)),
         true <- Dispensa.Accounts.allow_attempt?(conn.remote_ip, nil, :login),
         true <- Auth.owner_password?(params["password"]),
         :ok <- AiAccess.configure(params["mode"], params["secret"] || "") do
      text =
        if params["mode"] == "remove",
          do: "Chiave rimossa.",
          else: "Chiave salvata. Verrà verificata al primo utilizzo."

      conn |> put_flash(:info, text) |> redirect(to: "/profilo")
    else
      {:ok, {:user, _}} ->
        send_resp(conn, 403, "Accesso riservato.")

      {:error, reason} when is_binary(reason) ->
        conn |> put_flash(:error, reason) |> redirect(to: "/profilo")

      _ ->
        conn
        |> put_flash(:error, "Controlla la password del proprietario.")
        |> redirect(to: "/profilo")
    end
  end
end
