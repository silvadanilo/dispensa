defmodule DispensaWeb.AiController do
  use Phoenix.Controller, formats: [:html]
  alias Dispensa.AiAccess
  alias DispensaWeb.Auth

  def save(conn, _params) do
    params = conn.body_params

    with {:ok, :home} <- Auth.kitchen(get_session(conn)),
         {:limit, true} <-
           {:limit, Dispensa.Accounts.allow_attempt?(Auth.client_ip(conn), nil, :ai_config)},
         {:password, true} <- {:password, Auth.owner_password?(params["password"])},
         :ok <- AiAccess.configure(params["mode"], params["secret"] || "") do
      text =
        if params["mode"] == "remove",
          do: "Chiave rimossa.",
          else: "Chiave salvata. Verrà verificata al primo utilizzo."

      conn |> put_flash(:info, text) |> redirect(to: "/impostazioni")
    else
      {:ok, {:user, _}} ->
        send_resp(conn, 403, "Accesso riservato.")

      {:limit, false} ->
        conn
        |> put_flash(:error, "Troppi tentativi. Riprova tra un minuto.")
        |> redirect(to: "/impostazioni")

      {:error, reason} when is_binary(reason) ->
        conn |> put_flash(:error, reason) |> redirect(to: "/impostazioni")

      _ ->
        conn
        |> put_flash(:error, "Controlla la password del proprietario.")
        |> redirect(to: "/impostazioni")
    end
  end
end
