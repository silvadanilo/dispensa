defmodule Dispensa.Discovery.SpesaVegTest do
  use ExUnit.Case, async: true

  alias Dispensa.Discovery.{Client, Index, SpesaVeg}

  setup_all do
    {extras, base} = Map.keys(Index.snapshot()) |> Enum.sort() |> Enum.split(12)
    header = "code,name,brand,chain,verdict\n"
    csv = header <> Enum.map_join(base, "", &"#{&1},Ceci,Test,lidl,ingredients\n")
    %{extras: extras, csv: csv, base: base}
  end

  defp xml(codes) do
    ~s(<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">) <>
      Enum.map_join(codes, "", &"<url><loc>#{Client.page_url(&1)}</loc></url>") <>
      "<url><loc>https://example.test/prodotto/8002114990026</loc></url></urlset>"
  end

  defp page(code, verdict) do
    state = %{
      ("api:/products/" <> code) => %{
        "barcode" => code,
        "name" => "Ceci",
        "chains" => ["coop", "lidl"],
        "veganStatus" => verdict
      }
    }

    ~s(<script id="ng-state" type="application/json">#{Jason.encode!(state)}</script>)
  end

  defp run(old, stamp, csv, site, handler) do
    get = fn url ->
      cond do
        url == Client.index_url() ->
          csv

        url == Client.sitemap_url() ->
          site

        true ->
          "https://spesaveg.com/prodotto/" <> code = url
          handler.(code)
      end
    end

    SpesaVeg.refresh(old, get, stamp, fn 1000 -> :ok end)
  end

  test "CSV vetoes, rotation, new pages and partial outages", c do
    [blocked, conflict, more | extra] = c.extras

    csv =
      c.csv <>
        "#{blocked},Ceci,Test,coop,doubt\n#{conflict},Ceci,Test,lidl,label\n#{conflict},Fagioli,Test,coop,label\n"

    site = {:ok, xml(c.base ++ [blocked, conflict | extra])}

    accept = fn code ->
      assert code in extra
      {:ok, page(code, "ingredients")}
    end

    assert {:ok, first, n} = run(%{}, 1, {:ok, csv}, site, accept)
    assert n == length(c.base) + 8
    assert map_size(first["page_checks"]) == 8
    assert first["entries"][hd(extra)]["store"] == "Lidl"
    assert first["entries"][hd(extra)]["also_at"]["Coop"]
    refute first["entries"][blocked]
    refute first["entries"][conflict]

    assert {:ok, second, _} =
             run(first, 2, {:error, :timeout}, {:ok, xml(c.base ++ c.extras)}, fn code ->
               if code == more, do: {:ok, page(code, "label")}, else: accept.(code)
             end)

    assert second["csv_stale"]
    assert second["entries"][more]
    assert second["entries"][List.last(extra)]

    assert {:ok, third, _} =
             run(
               second,
               3,
               {:ok, csv <> "#{more},Ceci,Test,coop,doubt\n"},
               {:ok, xml([more])},
               fn _ -> flunk() end
             )

    assert third["sitemap_stale"]
    refute third["csv_stale"]
    refute third["entries"][more]
    assert third["entries"][hd(extra)]

    assert {:ok, fourth, _} = run(third, 4, {:ok, csv}, site, fn _ -> {:error, :rate_limit} end)
    assert Enum.count(fourth["page_checks"], fn {_, t} -> t == 4 end) == 1
    assert fourth["entries"] == third["entries"]

    assert {:ok, final, _} =
             run(fourth, 5, {:ok, csv}, site, fn code -> {:ok, page(code, "doubt")} end)

    assert map_size(final["entries"]) == length(c.base) + 1
  end

  test "no foreign URLs or unsigned claims from page slugs", c do
    [one, two | _] = c.extras
    assert {:error, :format} = Index.page(one, page(two, "label"))
    assert {:ok, nil} = Index.page(one, page(one, "unknown"))
    assert {:error, :format} = Index.page(one, "<html></html>")

    for url <- [
          Client.page_url(one) <> "?tracker",
          Client.page_url("../x"),
          "http://spesaveg.com/sitemap.xml"
        ] do
      assert {:error, :unknown_source} = Client.get(url)
    end
  end
end
