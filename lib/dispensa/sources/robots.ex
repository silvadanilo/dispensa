defmodule Dispensa.Sources.Robots do
  @moduledoc """
  A reading of robots.txt: the group of our user agent, else `*`, with the
  longest matching rule winning and `Allow` on a tie. A site that shuts out an
  AI crawler from everything is treated as closed to us too.
  """

  @ai ~w(gptbot claudebot claude-web anthropic-ai ccbot google-extended)

  @doc "`%{rules: [{:allow | :disallow, path}], delay: seconds | nil, sitemaps: [], ai_closed: bool}`."
  def parse(text, agent) do
    groups = groups(text)
    agent = String.downcase(agent)

    ours =
      case Enum.filter(groups, fn {agents, _} -> agent in agents end) do
        [] -> Enum.filter(groups, fn {agents, _} -> "*" in agents end)
        found -> found
      end

    fields = Enum.flat_map(ours, &elem(&1, 1))

    %{
      rules:
        for({kind, path} <- fields, kind in [:allow, :disallow], path != "", do: {kind, path}),
      delay: Enum.find_value(fields, fn {kind, v} -> kind == :delay && number(v) end),
      sitemaps: for([_, url] <- Regex.scan(~r/^\s*sitemap\s*:\s*(\S+)/im, text), do: url),
      ai_closed:
        Enum.any?(groups, fn {agents, fields} ->
          Enum.any?(agents, &(&1 in @ai)) and {:disallow, "/"} in fields
        end)
    }
  end

  @doc "Whether this URL may be fetched."
  def allowed?(robots, url) do
    uri = URI.parse(url)
    path = (uri.path || "/") <> if(uri.query, do: "?" <> uri.query, else: "")

    robots.rules
    |> Enum.filter(fn {_, rule} -> matches?(rule, path) end)
    |> Enum.max_by(
      fn {kind, rule} -> {String.length(rule), kind == :allow} end,
      fn -> {:allow, ""} end
    )
    |> elem(0) == :allow
  end

  defp matches?(rule, path) do
    {rule, anchor} =
      if String.ends_with?(rule, "$"),
        do: {String.slice(rule, 0..-2//1), "\\z"},
        else: {rule, ""}

    source = rule |> String.split("*") |> Enum.map_join(".*", &Regex.escape/1)
    Regex.match?(Regex.compile!("\\A" <> source <> anchor), path)
  end

  # Consecutive user-agent lines share the rules that follow them.
  defp groups(text) do
    text
    |> String.split(~r/\r?\n|\r/)
    |> Enum.map(&(&1 |> String.split("#") |> hd() |> String.split(":", parts: 2)))
    |> Enum.reduce([], fn
      [key, value], groups -> line(String.downcase(String.trim(key)), String.trim(value), groups)
      _, groups -> groups
    end)
  end

  defp line("user-agent", value, [{agents, []} | rest]),
    do: [{[String.downcase(value) | agents], []} | rest]

  defp line("user-agent", value, groups), do: [{[String.downcase(value)], []} | groups]

  defp line(key, value, [{agents, fields} | rest])
       when key in ["allow", "disallow", "crawl-delay"] do
    kind = %{"allow" => :allow, "disallow" => :disallow, "crawl-delay" => :delay}[key]
    [{agents, fields ++ [{kind, value}]} | rest]
  end

  defp line(_, _, groups), do: groups

  defp number(value) do
    case Float.parse(value) do
      {n, _} -> n
      :error -> nil
    end
  end
end
