defmodule Dispensa.Discovery.ArchiveBrands do
  @moduledoc """
  Brands whose maker, or a trade publication reporting on the maker, says that
  the whole line is made without anything of animal origin.

  A brand alone proves nothing: `ArchiveRecovery` asks for it together with the
  vegan claim recorded on that very barcode. Every page was read on 24/12/2026.
  Left out because the page read does not say it of every product: Vivera,
  Vemondo ("vegana e vegetariana"), Iswari, Mediterranea Bioveg, Biolab, Liveg,
  Io Veg and Fermaggio.
  """

  @checked "2026-12-24"

  @brands %{
    # "All products in the Fresh and Frozen lines, with the exception of
    # I'meat green, are suitable for a vegan diet."
    "kioene" => {"https://kioene.copiaincolla.com/en/faq", ~r/meat|grantagliat|grantaliat/iu},
    # "Siamo vegani al 100%"
    "violife" => {"https://www.violife.com/it-it", nil},
    # "Alle Produkte sind zu 100 % auf Pflanzenbasis"
    "mozzarisella" =>
      {"https://www.yumda.com/de/news/1170594/mozzarisella-die-vegane-kaesealternative-aus-gekeimtem-bio-vollkornreis.html",
       nil},
    # "Italian company Verys produces 100% vegan food"
    "verys" =>
      {"https://dairyreporter.com/Article/2018/06/28/Verys-vegan-alternative-cheeses-tested-on-non-vegans",
       nil},
    # Only ingredients of plant origin, no eggs, milk or dairy products
    "grezzo" => {"https://www.greenme.it/?p=505478", nil}
  }

  @doc "Page that covers this product of the brand, or nil."
  def source(brand, name \\ "") do
    (brand || "")
    |> String.downcase()
    |> String.split(",")
    |> Enum.find_value(fn part ->
      with {url, except} <- @brands[String.trim(part)],
           false <- except != nil and Regex.match?(except, name || "") do
        url
      else
        _ -> nil
      end
    end)
  end

  def checked, do: @checked
end
