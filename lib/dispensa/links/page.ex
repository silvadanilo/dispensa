defmodule Dispensa.Links.Page do
  @moduledoc """
  Read one public web page for a link pasted by a person.

  The address comes from outside, so the server must never be led to its own
  network: only HTTPS on the usual port, only names that resolve to public
  addresses, checked again at each redirect, and the connection goes to the
  address that was checked. No cookies, credentials or account data are sent.
  """
  import Bitwise

  @max_bytes 4_000_000
  @total 12_000
  @hops 4

  @doc "The page as UTF-8 HTML, with the address it was read from."
  def get(url, resolve \\ &resolve/1) do
    follow(url, resolve, System.monotonic_time(:millisecond) + @total, @hops)
  rescue
    _ -> {:error, :unavailable}
  end

  defp follow(_, _, _, 0), do: {:error, :unavailable}

  defp follow(url, resolve, deadline, hops) do
    with {:ok, uri} <- allowed(url),
         [_ | _] = addresses <- resolve.(uri.host),
         true <- Enum.all?(addresses, &public?/1) || {:error, :refused},
         {:ok, status, headers, body} <- request(uri, hd(addresses), deadline) do
      cond do
        status in [301, 302, 303, 307, 308] and is_binary(headers["location"]) ->
          uri
          |> URI.merge(headers["location"])
          |> URI.to_string()
          |> follow(resolve, deadline, hops - 1)

        status == 200 ->
          html(headers, body, URI.to_string(uri))

        status in [404, 410] ->
          {:error, :missing}

        status in [401, 403, 429, 503] ->
          {:error, :closed}

        true ->
          {:error, :unavailable}
      end
    else
      {:error, reason} when reason in [:refused, :closed] -> {:error, reason}
      _ -> {:error, :unavailable}
    end
  end

  @doc "A web address this module may open, always as HTTPS."
  def allowed(url) when is_binary(url) and byte_size(url) <= 2048 do
    case URI.new(url) do
      {:ok, %URI{scheme: scheme, host: host, userinfo: nil, port: port} = uri}
      when scheme in ["http", "https"] and is_binary(host) and port in [80, 443] ->
        host = String.downcase(host)

        if Regex.match?(~r/\A(?:[a-z0-9_-]+\.)+[a-z][a-z0-9-]+\z/, host),
          do: {:ok, %{uri | scheme: "https", host: host, port: 443, fragment: nil}},
          else: {:error, :refused}

      _ ->
        {:error, :refused}
    end
  end

  def allowed(_), do: {:error, :refused}

  defp resolve(host) do
    case :inet.getaddrs(String.to_charlist(host), :inet, 4_000) do
      {:ok, addresses} -> addresses
      _ -> []
    end
  end

  # Everything that is not the public Internet, by the IANA special registry.
  @reserved [
    {{0, 0, 0, 0}, 8},
    {{10, 0, 0, 0}, 8},
    {{100, 64, 0, 0}, 10},
    {{127, 0, 0, 0}, 8},
    {{169, 254, 0, 0}, 16},
    {{172, 16, 0, 0}, 12},
    {{192, 0, 0, 0}, 24},
    {{192, 0, 2, 0}, 24},
    {{192, 88, 99, 0}, 24},
    {{192, 168, 0, 0}, 16},
    {{198, 18, 0, 0}, 15},
    {{198, 51, 100, 0}, 24},
    {{203, 0, 113, 0}, 24},
    {{224, 0, 0, 0}, 3}
  ]

  @doc false
  def public?({_, _, _, _} = address) do
    n = number(address)

    not Enum.any?(@reserved, fn {net, bits} ->
      n >>> (32 - bits) == number(net) >>> (32 - bits)
    end)
  end

  def public?(_), do: false

  defp number({a, b, c, d}), do: (a <<< 24) + (b <<< 16) + (c <<< 8) + d

  defp request(uri, address, deadline) do
    opts = [
      mode: :passive,
      protocols: [:http1],
      hostname: uri.host,
      transport_opts: [cacerts: :public_key.cacerts_get(), timeout: 5_000, send_timeout: 5_000]
    ]

    path = (uri.path || "/") <> if(uri.query, do: "?" <> uri.query, else: "")

    headers = [
      {"user-agent", "Dispensa/0.2"},
      {"accept", "text/html,application/xhtml+xml"},
      {"accept-language", "it-IT,it;q=0.9"},
      {"accept-encoding", "identity"}
    ]

    with {:ok, conn} <- Mint.HTTP.connect(:https, address, 443, opts) do
      try do
        with {:ok, conn, ref} <- Mint.HTTP.request(conn, "GET", path, headers, nil),
             do:
               receive_page(conn, ref, deadline, %{status: nil, headers: %{}, body: [], size: 0})
      after
        Mint.HTTP.close(conn)
      end
    end
  end

  defp receive_page(conn, ref, deadline, page) do
    left = deadline - System.monotonic_time(:millisecond)

    with true <- left > 0,
         {:ok, conn, events} <- Mint.HTTP.recv(conn, 0, left) do
      case Enum.reduce(events, page, &event(&1, &2, ref)) do
        %{size: size} when size > @max_bytes -> :too_big
        %{done: true} = page -> {:ok, page.status, page.headers, joined(page.body)}
        page -> receive_page(conn, ref, deadline, page)
      end
    else
      # Some servers close the connection instead of ending the answer.
      {:error, _, _, events} ->
        case Enum.reduce(events, page, &event(&1, &2, ref)) do
          %{done: true} = page -> {:ok, page.status, page.headers, joined(page.body)}
          _ -> :interrupted
        end

      _ ->
        :late
    end
  end

  defp event({:status, ref, status}, page, ref), do: %{page | status: status}
  defp event({:headers, ref, headers}, page, ref), do: %{page | headers: Map.new(headers)}
  defp event({:done, ref}, page, ref), do: Map.put(page, :done, true)

  defp event({:data, ref, data}, page, ref),
    do: %{page | body: [data | page.body], size: page.size + byte_size(data)}

  defp event(_, page, _), do: page

  defp joined(body), do: body |> Enum.reverse() |> IO.iodata_to_binary()

  defp html(headers, body, url) do
    type = String.downcase(headers["content-type"] || "")

    cond do
      headers["content-encoding"] not in [nil, "", "identity"] -> {:error, :unavailable}
      type != "" and not String.contains?(type, "html") -> {:error, :not_a_page}
      String.valid?(body) -> {:ok, body, url}
      true -> {:ok, :unicode.characters_to_binary(body, :latin1), url}
    end
  end
end
