defmodule Dispensa.Sources.HTTP do
  @moduledoc """
  One HTTPS GET for the importer, offline tooling only: no redirect is followed,
  the certificate is verified and `HTTPS_PROXY` and `SSL_CERT_FILE` are honoured.
  """

  @max 8_000_000

  def get(url) do
    {:ok, _} = Application.ensure_all_started([:inets, :ssl])
    proxy()

    agent = String.to_charlist(Dispensa.Sources.Importer.agent() <> "/0.1")
    request = {String.to_charlist(url), [{~c"user-agent", agent}]}

    http = [
      autoredirect: false,
      timeout: 30_000,
      connect_timeout: 10_000,
      ssl: ssl(URI.parse(url).host)
    ]

    case :httpc.request(:get, request, http, body_format: :binary) do
      {:ok, {{_, status, _}, headers, body}} when byte_size(body) <= @max ->
        headers = for {k, v} <- headers, do: {to_string(k), to_string(v)}
        {:ok, status, headers, unzip(body)}

      {:ok, _} ->
        {:error, :too_large}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp unzip(<<0x1F, 0x8B, _::binary>> = body), do: :zlib.gunzip(body)
  defp unzip(body), do: body

  defp ssl(host) do
    certs =
      case System.get_env("SSL_CERT_FILE") do
        nil -> [cacerts: :public_key.cacerts_get()]
        file -> [cacertfile: String.to_charlist(file)]
      end

    [
      verify: :verify_peer,
      depth: 4,
      server_name_indication: String.to_charlist(host),
      customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
    ] ++ certs
  end

  defp proxy do
    with value when is_binary(value) <- System.get_env("HTTPS_PROXY"),
         %{host: host, port: port} when is_binary(host) <- URI.parse(value) do
      :httpc.set_options(https_proxy: {{String.to_charlist(host), port}, []})
    end
  end
end
