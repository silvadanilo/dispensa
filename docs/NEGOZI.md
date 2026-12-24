# Verifica dei negozi del 24 dicembre 2026

Il [README](../README.md#ricerca-periodica) descrive le fonti attive. I riscontri qui sotto sono esplorativi e non cambiano il catalogo.

## Open Prices in Italia

Il confronto usa il file pubblico [prices.parquet](https://huggingface.co/datasets/openfoodfacts/open-prices) e i codici a barre delle schede condivise di Dispensa. Tiene conto anche dei negozi già attribuiti da SpesaVeg e dai marchi. In base alla [guida ai dati di Open Prices](https://openfoodfacts.github.io/open-prices/guides/data/) per un controllo completo conviene usare l’esportazione.

| Passaggio | Risultato |
|---|---:|
| Rilevazioni italiane dopo l’esclusione dei duplicati indicati dalla fonte | 1.736 |
| Punti di rilevazione distinti | 266 |
| Codici prodotto distinti | 1.421 |
| Codici presenti anche in Dispensa | 166 |
| Coppie codice e catena identificabili dalla marca del negozio | 120 |
| Coppie già note a Dispensa | 99 |
| Coppie da controllare | 21 |
| Prodotti che passerebbero da «Altro» a un negozio noto | 19 |

Per ripetere il confronto, filtrare per `lower(location_osm_address_country_code) = 'it'` e `duplicate_of IS NULL`. Unire `product_code` a `barcode` come testo, senza togliere zeri. Per il negozio usare `location_osm_brand` e i nomi delle catene senza distinguere maiuscole e minuscole. Ricondurre Carrefour Market ed Express a Carrefour, Conad City, Conad Superstore e Spazio Conad a Conad, Ipercoop e Coop.fi a Coop, In's Supermercati e In's Mercato a In’s, Iper Tosano a Tosano. Escludere le insegne sconosciute. Per ogni coppia conservare l’ultima data. Confrontare con tutti i negozi della scheda, compresi quelli secondari.

Le 21 coppie comprendono 7 segnalazioni per Decò, 5 per Conad, 4 per Esselunga, 2 per Carrefour, 2 per Lidl e una per Coop. Solo 5 risalgono al 2026. Conviene verificare prima quelle recenti, per esempio la zuppa di farro e legumi con codice `8011515953592` rilevata da Conad il 1° dicembre 2026. Un prezzo osservato in passato non garantisce la reperibilità oggi.

| Ultima rilevazione | Catena | Prodotto in Dispensa | Codice |
|---|---|---|---|
| 01/12/2026 | Conad | Zuppa di farro e legumi | `8011515953592` |
| 05/09/2026 | Esselunga | Acqua minerale naturale | `8020141810001` |
| 22/08/2026 | Esselunga | Basilico | `8053017940045` |
| 05/08/2026 | Esselunga | Pomodoro Secco | `8022859070371` |
| 08/03/2026 | Esselunga | Fiocchi di avena grandi Senza glutine | `8001863008006` |
| 07/12/2025 | Conad | Passata di pomodoro | `8003712009318` |
| 07/12/2025 | Conad | Paprika affumicata | `5941390048126` |
| 07/12/2025 | Conad | Crema Di Arachidi | `8009750923852` |
| 18/07/2025 | Decò | Pai - patatine | `8041790505827` |
| 10/03/2025 | Conad | Caffè crema e gusto classico in grani | `8000070038974` |
| 22/02/2025 | Coop | Bifidus al limone | `3273227583015` |
| 30/11/2024 | Lidl | Fecola di patate | `4056489347682` |
| 30/11/2024 | Lidl | Spaghetti N° 5 1000 g | `8076800105056` |
| 29/11/2024 | Carrefour | Caffè Qualità Oro | `8000070012233` |
| 29/11/2024 | Carrefour | Plant-based chocolate dessert | `8006040257109` |
| 30/09/2024 | Decò | Pasta Farfallette n.82 | `8007066005828` |
| 10/09/2024 | Decò | Grissini senza strutto | `8033256095232` |
| 03/09/2024 | Decò | Riso integrale | `8001860190513` |
| 29/08/2024 | Decò | Lenticchie Giganti | `8006280010816` |
| 19/08/2024 | Decò | San carlo junior Patatine | `8003130137860` |
| 13/08/2024 | Decò | Vera Naturale On The Go S. Rosalia | `8052679270019` |

Fonte © contributori di Open Prices, Open Food Facts e OpenStreetMap, [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). SHA-256 dell’esportazione esaminata `bb06d58352156a28c4a466b4d1847667b1b9bd2c376fed85d46dd630fb60a4a9`.

## Cataloghi ufficiali

Una verifica per nome e formato ha rintracciato il [Lavazza Qualità Oro 2 × 250 g da Carrefour](https://www.carrefour.it/p/lavazza-qualita-oro-caffe-macinato-2-x-250-g/8000070012233.html). Nell’URL compare proprio il codice `8000070012233` di Open Prices. La [confezione singola da 250 g](https://www.carrefour.it/p/lavazza-qualita-oro-caffe-macinato-250-g/0000080007104.html) ha un codice diverso. Anche il [budino Valsoia da 2 × 115 g](https://www.carrefour.it/p/valsoia-bonta-e-salute-il-budino-cacao-2-x-115-g/8006040000477.html) pesa 230 g come il dessert segnalato, ma i codici non coincidono. Le ricerche per codice sui siti di Conad ed Esselunga non hanno dato conferme per le cinque segnalazioni del 2026.

Usare le mappe pubbliche consentite per trovare le schede. Cercare il GTIN della variante principale nella scheda, controllare la cifra di verifica e confrontare il codice completo con quello del catalogo. Controllare anche marca, peso e numero di confezioni. Se i dati discordano, lasciare il caso in revisione. Per ogni riscontro conservare URL, catena, data e tipo di prova. Una pagina mancante o bloccata non prova che il prodotto sia uscito dall’assortimento.

| Catena | Riscontro su un campione |
|---|---|
| [Carrefour](https://www.carrefour.it/p/barilla-pasta-penne-rigate-n.73-500g/8076802085738.html) | Le Penne Rigate Barilla n. 73 da 500 g hanno il codice esatto `8076802085738` nell’URL indicizzato. La richiesta automatica diretta al sito ha ricevuto HTTP 403. |
| [Tigros](https://www.tigros.it/product/penne-rigate-n73-barilla-gr500) | La [mappa](https://www.tigros.it/sitemap.xml) distingue le confezioni da 500 g e 1 kg. Nella pagina da 500 g il codice compare nel nome della foto. Il dato strutturato riporta solo il codice interno. Serve un secondo riscontro. |
| [Coop Shop](https://www.coopshop.it/product/099-arachidi-salate-g100) | [Mappa](https://www.coopshop.it/sitemap.xml) leggibile. Per le arachidi da 100 g la scheda caricata espone un codice interno senza GTIN. |
| [Iperal](https://www.iperalspesaonline.it/sitemap_ebsn.xml) | Mappa leggibile. HTTP 403 sulla scheda campione. |
| [Bennet](https://www.bennet.com/) e [Conad](https://spesaonline.conad.it/) | HTTP 403 e 406 nelle richieste automatiche. Servono un canale autorizzato o una verifica manuale. |

Per le catene che non pubblicano il GTIN in modo accessibile, chiedere un elenco di assortimento con EAN e varianti. Evitare di interrogare una pagina per ogni coppia prodotto e negozio.
