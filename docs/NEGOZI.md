# Verifica dei negozi del 24 dicembre 2026

Il [README](../README.md#ricerca-periodica) descrive le fonti attive. La sitemap Carrefour integra i negozi delle schede esistenti. Open Prices aggiunge segnalazioni datate. Le altre verifiche sui siti sono esplorative.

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

## Importare la sitemap Carrefour

La [sitemap dei prodotti](https://www.carrefour.it/sitemap_0-product.xml) è indicata nell’[indice](https://www.carrefour.it/sitemap_index.xml). Salvare il file XML originale. Dalla radice del progetto, in sviluppo o test, passare al comando il file e la data del riscontro in formato ISO. Esempio del 24 dicembre 2026.

```sh
mix run --no-start scripts/import_carrefour.exs /percorso/sitemap_0-product.xml 2026-12-24
```

La prima esecuzione scrive il confronto in `tmp/carrefour-review.jsonl`. Dopo averlo controllato, ripetere il comando aggiungendo `--write` per rigenerare [l’indice della release](../priv/discovery/carrefour.json). Controllare il diff. L’operazione è offline, senza cookie, database o scritture nelle cucine. L’app legge l’indice al primo uso e lo conserva in memoria fino al riavvio.

| Risultato sul file del 24 dicembre | Conteggio |
|---|---:|
| URL di prodotti | 24.894 |
| Codici a 13 cifre con cifra di controllo valida | 23.746 |
| Corrispondenze esatte con il catalogo | 642 |
| Ulteriori EAN-8 con cinque zeri a sinistra | 14 |
| Verificati (`verified`), compresi 4 EAN-8 | 213 |
| Identità da controllare (`identity`) | 348 |
| Formato da controllare (`pack`) | 94 |
| Alimento di base escluso (`skip`) | 1 |

Il [lettore XML](../scripts/carrefour_sitemap.exs) considera solo le posizioni dei prodotti nel dominio italiano. File originale SHA-256 `b1b2949fec5bb59dcd14ed4d66e0cbc5fae5cfc2f059578347007cb08101cd87`. Due URL diversi o due schede per lo stesso codice normalizzato danno esito `ambiguous`. Il codice originale di Dispensa resta invariato. Se una pagina manca, il riscontro precedente conserva la sua data. Una corrispondenza diventata ambigua o discordante esce dall’indice ufficiale. Le associazioni delle altre fonti restano indipendenti.

Il [controllo](../lib/dispensa/discovery/carrefour.ex) richiede nell’URL le parole della marca e del prodotto dopo la normalizzazione e una quantità finale equivalente, con la stessa unità di misura dopo conversione. Esclude formati incerti, multipli riconosciuti e pesi sgocciolati. L’URL è un indizio sull’assortimento online e può essere datato o incompleto. Questi controlli non leggono l’etichetta, non attestano le scorte di una filiale e non cambiano le regole vegane, i valori o l’uso manuale. Ad esempio, i codici `8006779000809` e `8050043993960` rimandano a un raccoglitore e a un levasmalto e sono rimasti fuori.

Le due segnalazioni Carrefour di Open Prices trovano lo stesso codice nella sitemap. Il secondo identifica [La Crème Valsoia da 2 × 115 g](https://www.carrefour.it/p/valsoia-bonta-e-salute-la-creme-cioccolato-2-x-115-g/8006040257109.html). Entrambi i casi richiedono un controllo della confezione di vendita.

## Cataloghi ufficiali

Una verifica per nome e formato ha rintracciato il [Lavazza Qualità Oro 2 × 250 g da Carrefour](https://www.carrefour.it/p/lavazza-qualita-oro-caffe-macinato-2-x-250-g/8000070012233.html). Nell’URL compare proprio il codice `8000070012233` di Open Prices. La [confezione singola da 250 g](https://www.carrefour.it/p/lavazza-qualita-oro-caffe-macinato-250-g/0000080007104.html) ha un codice diverso. Anche il [budino Valsoia da 2 × 115 g](https://www.carrefour.it/p/valsoia-bonta-e-salute-il-budino-cacao-2-x-115-g/8006040000477.html) pesa 230 g come il dessert segnalato, ma i codici non coincidono. Le ricerche per codice sui siti di Conad ed Esselunga non hanno dato conferme per le cinque segnalazioni del 2026.

Usare le mappe pubbliche consentite per trovare le schede. Cercare il GTIN della variante principale nella scheda, controllare la cifra di verifica e confrontare il codice completo con quello del catalogo. Controllare anche marca, peso e numero di confezioni. Se i dati discordano, lasciare il caso in revisione. Per ogni riscontro conservare URL, catena, data e tipo di prova. Una pagina mancante o bloccata non prova che il prodotto sia uscito dall’assortimento.

| Catena | Riscontro su un campione |
|---|---|
| [Carrefour](https://www.carrefour.it/p/barilla-pasta-penne-rigate-n.73-500g/8076802085738.html) | Le Penne Rigate Barilla n. 73 da 500 g hanno il codice esatto `8076802085738` nell’URL indicizzato. La richiesta automatica diretta al sito ha ricevuto HTTP 403. |
| [Tigros](https://www.tigros.it/product/penne-rigate-n73-barilla-gr500) | Il file `products.xml` della [mappa](https://www.tigros.it/sitemap.xml) esaminato il 24 dicembre contiene 12.304 URL distinti sotto `/product/`. Nessuno contiene un codice di 13 cifre. Nella pagina da 500 g il codice compare nel nome della foto. Il dato strutturato riporta solo il codice interno. Serve un secondo riscontro. |
| [Coop Shop](https://www.coopshop.it/product/099-arachidi-salate-g100) | [Mappa](https://www.coopshop.it/sitemap.xml) leggibile. Per le arachidi da 100 g la scheda caricata espone un codice interno senza GTIN. |
| [Iperal](https://www.iperalspesaonline.it/sitemap_ebsn.xml) | Mappa leggibile. HTTP 403 sulla scheda campione. |
| [Bennet](https://www.bennet.com/) e [Conad](https://spesaonline.conad.it/) | HTTP 403 e 406 nelle richieste automatiche. Servono un canale autorizzato o una verifica manuale. |

Per le catene che non pubblicano il GTIN in modo accessibile, chiedere un elenco di assortimento con EAN e varianti. Evitare di interrogare una pagina per ogni coppia prodotto e negozio.
