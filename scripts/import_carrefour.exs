Code.require_file("carrefour_sitemap.exs", __DIR__)

{options, args} = OptionParser.parse!(System.argv(), strict: [write: :boolean])
[path, stamp] = args
date = Date.from_iso8601!(stamp)
file = "priv/discovery/carrefour.json"
previous = Jason.decode!(File.read!(file))

if Enum.any?(previous, fn [_, last, _] -> last > stamp end),
  do: raise("Sitemap precedente all’ultima verifica")

xml = File.open!(path, [:read, :binary], &IO.binread(&1, 55_000_001))
{:ok, urls} = CarrefourSitemap.parse(xml)
{count, results} = CarrefourSitemap.compare(urls, Map.values(Dispensa.Kitchen.catalog("catalog")))
rows = CarrefourSitemap.merge(previous, results, Date.to_iso8601(date))

IO.inspect({length(urls), count, Enum.frequencies_by(results, & &1.status)},
  label: "URL, codici validi e confronto"
)

File.mkdir_p!("tmp")
File.write!("tmp/carrefour-review.jsonl", Enum.map(results, &[Jason.encode!(&1), "\n"]))

if options[:write] do
  if !Enum.any?(results, &(&1.status == :verified)),
    do: raise("Nessuna corrispondenza verificata")

  File.write!(file <> ".tmp", ["[\n", Enum.map_join(rows, ",\n", &Jason.encode!/1), "\n]\n"])
  File.rename!(file <> ".tmp", file)
end
