# Revisione del catalogo del 25 dicembre 2026

I conteggi di questa pagina si riferiscono a `c4c29c9`. Il [CSV da rivedere](catalogo-da-rivedere.csv) segue il [controllo più recente](RECUPERO_SPESAVEG.md). Il [confronto SpesaVeg](spesaveg-mancanti.csv) riguarda invece i codici senza corrispondenza iniziale tramite codice a barre. In entrambi i file usare UTF-8, separatore punto e virgola e codici come testo, compresi gli zeri iniziali. Si confrontano i prodotti distribuiti con l’app. Le aggiunte locali del servizio di scoperta e le cucine personali non fanno parte del conteggio.

## Copertura misurata

| Gruppo | Schede | Con pasto a 27c1e04 | Con pasto a 0ccc668 | Con pasto ora | Recuperi da 0ccc668 | Ancora esclusi |
|---|---:|---:|---:|---:|---:|---:|
| Precedente | 11.089 | 4.449 | 8.861 | 9.391 | 530 (23,79%) | 1.698 |
| Nuovo | 4.839 | 1.414 | 4.298 | 4.370 | 72 (13,31%) | 469 |
| A parità di catalogo | 15.928 | 5.863 | 13.159 | 13.761 | 602 (21,74%) | 2.167 |
| Aggiunte SpesaVeg | 200 | — | — | 189 | — | 11 |
| Attuale | 16.128 | — | — | 13.950 | — | 2.178 |

Copertura attuale **86,50%**. Tutti i 13.159 prodotti con un pasto alla verifica precedente ne hanno ancora almeno uno. Delle 10.065 schede senza pasto a 27c1e04, nello stesso perimetro ne sono state recuperate 7.898 (78,47%).

### Cause delle esclusioni residue

La prima causa di ciascuna delle 2.178 esclusioni determina la riga della tabella. In 63 casi ci sono più ostacoli espliciti. La colonna E riporta le intersezioni e la C gli indicatori, anche sovrapposti.

| Prima causa | Schede |
|---|---:|
| Funzione gastronomica non riconosciuta | 458 |
| Denominazione insufficiente senza lista degli ingredienti | 384 |
| Stato o resa non identificati | 333 |
| Bevanda alcolica o riferimento da verificare | 211 |
| Base o tecnica di cottura incerta | 185 |
| Conflitto nel controllo vegano | 118 |
| Condimento da caratterizzare | 112 |
| Uso della bevanda o del liquido incerto | 105 |
| Preparato senza ricetta verificata | 83 |
| Formato di spuntino non identificato | 61 |
| Prova o testo incompleto | 57 |
| Energia e macro da riconciliare | 55 |
| Integratore o funzione diversa da un alimento per il pasto | 5 |
| Forma riconosciuta ma controlli non superati | 4 |
| Identità o variante da confermare | 3 |
| Prodotto da masticare | 2 |
| Cottura non garantita | 1 |
| Consistenza o impiego del sostituto vegetale da verificare | 1 |

Il confronto parte dalla [verifica precedente](COPERTURA_MENU.md) a `0ccc668`. Il gruppo nuovo corrisponde sempre ai 4.839 prodotti di `27c1e04`. Il numeratore del recupero conta chi prima non aveva alcun pasto e ora ne ha almeno uno. Le aggiunte hanno un denominatore separato. Per ogni ID [verify_off.exs](../scripts/verify_off.exs) richiede una sostituzione con spesa consentita, nessun supermercato obbligatorio e tempo libero, fino a quattro occasioni. Controlla ingredienti, quantità, limiti di porzione, pezzi interi, tempi, istruzioni e adeguatezza del pasto. È una prova di raggiungibilità. Un prodotto può comparire raramente e la qualità gastronomica richiede anche il controllo umano.

## Le note al CSV

Le 13 schede segnalate hanno prodotto tutte un pasto. Le otto schede OFF erano già nell’archivio del 22 dicembre. Nessuna delle otto compare nel lotto italiano dei nuovi prodotti con ingredienti valutati. Il codice MilanoVeg era fuori da quel lotto perché privo di ingredienti. Da questi dati non si può attribuire l’esclusione a un modello. La classificazione per i menù è un passaggio distinto e ripetibile con le regole del progetto.

- Le denominazioni dei sostituti possono menzionare il prodotto imitato. Per 2.614 schede è stato possibile recuperare categorie o tag vegano dall’estratto italiano a parità di nome e codice. Le categorie suggeriscono una forma. La deroga sul nome richiede un riscontro vegano, un contesto pertinente e ingredienti compatibili. Resta il controllo sulle altre parole e su tutta la lista. Gli aromi generici e gli emulsionanti di origine non specificata non bastano a escludere un prodotto.
- Il Gondino nelle cinque varianti usa il ruolo del grattugiato, anche quando si parte da un pezzo. Restano visibili le liste mancanti. Per la bevanda di avena, gli affettati e il preparato per [uova vegetali](https://www.beamybegood.com/preparato-per-uova-plant-based/) si distinguono liquido pronto, farcitura e miscela da stemperare e cuocere. La pasta brisée non si serve come dolce pronto. Una fetta di kiwi essiccato non è un affettato.
- Banane, lattughino, spremuta, champignon e zuppa di lenticchie Lidl mantengono la richiesta di conferma sullo scontrino. Per i [funghi](https://it.openfoodfacts.org/product/20004101) e la [zuppa](https://it.openfoodfacts.org/product/4056489892380) la ricetta di riferimento riguarda una variante o un formato da confermare sulla confezione. I dati sono stimati e non viene trasferito il codice di un altro prodotto. Per i funghi si pesa la parte sgocciolata e si lascia ignoto il numero di barattoli.
- Le nuove ricette comprendono strapazzato di lenticchie, pasta al pomodoro con grattugiato, crostoni filanti, piadina cremosa, ragù di macinato vegetale, zuppa al miso con tofu e patate mantecate con legumi. Per i dolci ci sono anche yogurt e frutta, bevanda vegetale, dolce tostato con frutti cotti e dessert con cereali. I piatti con dessert hanno quantità, istruzioni, tempi e voto propri.

| Prodotto | Occasione | Pasto verificato | Dose |
|---|---|---|---:|
| Banane bio, parte edibile (Lidl) | Colazione | Porridge con banana e crema di arachidi | 143 g |
| Champignons III scelta, sgocciolati (Lidl) | Cena | Secondo vegetale a pezzi con funghi e basmati | 200 g |
| Lattughino bio (Lidl) | Cena | Falafel e insalata con pane in padella | 100 g |
| Spremuta di arancia 100% frutta con polpa (Lidl) | Spuntino | Spremuta di arancia e frutta a guscio | 166 ml |
| Zuppa con lenticchie (Lidl) | Cena | Zuppa di lenticchie con friselle e semi di zucca | 413 g |
| Questo non è latte (03251331) | Spuntino | Frullato di banana con proteine vegetali | 260 ml |
| Gondino al pepe (0701197223356) | Cena | Tagliatelle con secondo vegetale a pezzi | 5 g |
| Gondino stagionato (0701197223417) | Cena | Tagliatelle con secondo vegetale a pezzi | 5 g |
| Gondino (0701197223431) | Cena | Tagliatelle con secondo vegetale a pezzi | 5 g |
| Gondino Truffle flavor (0701197223455) | Cena | Tagliatelle con secondo vegetale a pezzi | 5 g |
| Gondino (0701197223486) | Cena | Tagliatelle con secondo vegetale a pezzi | 5 g |
| I gustosissimi al prosciutto crudo (8053853072078) | Cena | Pane tostato con fette vegetali e hummus | 45 g |
| Uovo plant-based (8054314401420) | Cena | Strapazzato di lenticchie con pane e pomodori | 35 g |

## SpesaVeg e MilanoVeg

Il [CSV pubblico](https://spesaveg.com/api/data/products.csv) aveva 6.191 righe e 5.789 codici distinti. La [sitemap](https://spesaveg.com/sitemap.xml) conteneva 3.111 pagine prodotto, di cui 73 assenti dal CSV. Le 73 pagine aggiuntive sono state lette singolarmente. Sono 5.862 codici distinti in totale. Su 1.873 codici senza corrispondenza per barcode, 1.831 erano nel CSV e 42 soltanto nelle pagine. L’indice filtrato storico di 3.352 codici ne aveva già 947 senza scheda condivisa collegata.

Dei 5.862 codici, 4.189 ora hanno un codice a barre corrispondente e 3.852 hanno prodotto un pasto. Le 337 schede presenti ma senza pasto si trovano nel CSV da rivedere.

L’importazione ha aggiunto [200 prodotti](../priv/products/spesaveg.json), 195 dal CSV e cinque dalle pagine aggiuntive. Fra le schede aggiunte, 14 hanno una stima dichiarata, di cui 12 con unità dedotta. Le segnalazioni di negozio restano distinte dalle prove ufficiali. Le fonti esterne possono essere obsolete. In questa rilevazione la ricerca delle pagine supplementari era offline. Il controllo notturno ora usa anche la sitemap.

Il [dolce MilanoVeg](https://spesaveg.com/prodotto/8002114990026) manca nel CSV. [OFF](https://it.openfoodfacts.org/product/8002114990026) non forniva la lista degli ingredienti. [Carrefour](https://www.carrefour.it/p/milanoveg-il-dolce-di-natale-al-cioccolato-750-g/8002114990026.html) conferma EAN, prodotto da 750 g e idoneità vegana. Frumento e soia sono allergeni presenti, latte e uova tra le possibili tracce. La scheda usa la tabella Carrefour per intero. Le 377 kcal per 100 g sono coerenti con i macro, ma discordano sia dalle 340 kcal di OFF sia dai 1.518 kJ riportati da Carrefour. Verificare sulla confezione. In una prova di sostituzione sono usciti 80 g con bevanda di soia e banana, 55 g con yogurt e frutti di bosco e 35 g dopo un’insalata di legumi e pomodoro. A cena la stessa dose può seguire pane al pomodoro e tofu dorato.

**Restano 1.673 codici senza collegamento tramite barcode**. Il primo controllo ferma 66 codici non validi, fra i quali 49 hanno già una pagina OFF in catalogo indicata nella colonna dedicata. Seguono 801 esiti dubbi o da verificare, 18 problemi di indice, 485 assenze nell’estratto mondiale OFF e 303 casi di dati o compatibilità da verificare. Limitandosi ai verdetti positivi della fonte, ancora 850 codici sono senza collegamento. Il registro conserva le cause sovrapposte quando disponibili. Un esito positivo su SpesaVeg non fornisce da solo unità, valori nutrizionali e istruzioni di cottura.

## Settimane e sostituzioni

Quattro semi per profilo, 16 settimane complete, 448 pasti. Medie sui quattro semi. Le combinazioni diverse contano insiemi di prodotti a pranzo e cena. Lo scarto calorico è assoluto rispetto al piano settimanale. Per le proteine si prende il giorno più basso di ogni settimana rispetto all’obiettivo e poi si fa la media.

| Profilo | Combinazioni su 14 | Scarto kcal | Proteine giorno minimo | Confezioni | Prodotti a peso |
|---|---:|---:|---:|---:|---:|
| 2.450 kcal, Esselunga e Tigros | 12,3 | 0,6% | 90% | 30,8 | 10,3 |
| 2.100 kcal, Esselunga e Tigros | 13,0 | 0,9% | 91% | 30,0 | 8,3 |
| 2.450 kcal, solo Lidl | 13,0 | 0,4% | 92% | 30,8 | 11,5 |
| 2.450 kcal, 15 minuti | 14,0 | 0,4% | 94% | 32,8 | 7,0 |

La simulazione controlla tempi, negozi vincolanti e arrotondamento delle confezioni. La suite di 935 test è passata, inclusi i dieci prodotti della prima verifica, scorte, sostituzioni, voti e calcolo della spesa con dessert. In Chrome a 375 px sono stati verificati il filtro Dolci, la ricerca vuota e quattro schede prodotto. Il profilo rapido non ha selezionato verdure classificate come fresche. Gli obiettivi nutrizionali sono criteri di ottimizzazione e non sono centrati esattamente ogni giorno.

## Riproduzione

Dati [SpesaVeg](https://spesaveg.com/) e © contributori [Open Food Facts](https://world.openfoodfacts.org/data), [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). I file pubblici cambiano. La rilevazione del 25 dicembre usa il CSV e la sitemap salvati in una stessa directory di lavoro, il [Parquet mondiale](https://huggingface.co/datasets/openfoodfacts/product-database) `food.parquet` con SHA-256 `48dff2f54ae159687741ee47117bc2b38bd9739102ec8f3e7770a7efd157b273` e l’estratto italiano `candidati.csv` del 22 dicembre. Le schede ufficiali curate a parte stanno in [spesaveg_labels.json](../priv/discovery/spesaveg_labels.json).

Salvare il CSV come `spesaveg.csv`, la sitemap come `sitemap.xml` e le pagine aggiuntive come `pages/CODICE.html`. L’opzione `--fetch-missing` di [spesaveg_sources.py](../scripts/spesaveg_sources.py) recupera le sole pagine mancanti con una pausa di un secondo. Senza questa opzione l’elaborazione dei dati avviene offline. Per la fotografia di riferimento si usa il [CSV precedente](catalogo-esclusi.csv), senza annotazioni.

```sh
export MIX_ENV=test
uv run scripts/spesaveg_sources.py "$dir" "$italia/candidati.csv" docs/catalogo-esclusi.csv
cmp "$dir/menu_tags.json" priv/discovery/menu_tags.json
mix run --no-start scripts/spesaveg_import.exs "$dir" --check
mix run --no-start scripts/verify_off.exs "$dir/dopo.jsonl" --all
mix run --no-start scripts/menu_report.exs "$dir/prima.jsonl" "$dir/dopo.jsonl" "$dir/catalogo"
mix run --no-start scripts/verify_menu.exs --seeds 4
```

Per `prima.jsonl` eseguire la stessa prova con `--all` su `0ccc668`. Per una nuova importazione rivedere il confronto, aggiornare i tag e usare `--write` al posto di `--check`. Il confronto dei menù conserva le colonne A–T e lascia U libera per i commenti. Da V in avanti riporta categorie, tag vegano, ingredienti, formato utilizzabile e base del peso. Un campo vuoto indica un dato non disponibile.
