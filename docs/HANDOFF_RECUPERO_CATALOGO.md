# Handoff — recupero e ampliamento del catalogo Dispensa

## Mandato da consegnare al prossimo agente

Lavora sul progetto Dispensa in `/Users/danilo.silva/sviluppo/private/dispensa-cataloghi`. Leggi AGENTS.md, README.md, [RECUPERO_SPESAVEG.md](RECUPERO_SPESAVEG.md) e [RIESAME_SPESAVEG.md](RIESAME_SPESAVEG.md). Il tuo obiettivo è massimizzare il numero di alimenti validi nel catalogo condiviso e realmente utilizzabili in menù automatici, sostituzioni e ricette, riducendo i falsi negativi. Procedi con analisi, implementazione, prove e commit locali, in autonomia.

## Stato preciso al passaggio di consegne

Il branch che contiene il lavoro è **`feature/ruoli-catalogo-menu`**, nel checkout `/Users/danilo.silva/sviluppo/private/dispensa-cataloghi`. Il codice operativo più recente è il commit **`c43dea9`**. Questo handoff è un aggiornamento documentale successivo allo stesso commit. Il riferimento locale `origin/master` era `dba93f4`. Il merge-base era `27c1e04`, con nove commit sul branch e 44 commit successivi su master prima dell'aggiornamento documentale. La modifica locale a `.gitignore` era preesistente alla consegna.

Riprendi da questo branch. Leggi il diff con il master aggiornato, crea un branch di continuazione a partire dal branch di lavoro (anche in un worktree isolato) e integra localmente `origin/master`. Non ripartire da master perdendo i recuperi già implementati. Tra i file modificati da entrambi i rami ci sono `lib/dispensa/menu.ex`, `planner.ex`, `offers.ex`, `discovery/screen.ex`, `dynamic_recipes.ex` e README. La sola sovrapposizione dei file non implica un conflitto. Verifica e conserva i comportamenti di entrambi i rami. Nessun push o merge su master senza esplicita autorizzazione alla pubblicazione.

### Lavoro già implementato

| Commit | Cosa contiene |
|---|---|
| `53e0166` | Separazione dell'idoneità dalle preferenze. Estensione di ruoli, ricette e porzioni |
| `0ccc668` | Verifica puntuale dei pasti, simulazioni e registri |
| `c4c29c9` | Recupero con categorie OFF, 200 schede SpesaVeg e dolci nei pasti |
| `c01e82a` | Sitemap SpesaVeg integrata nell'aggiornamento notturno con il CSV |
| `85ff548` | Nuove preparazioni, zucca, lasagne, eritritolo e 43 schede Carrefour collegate a SpesaVeg |
| `938c940` | Risultati e registri degli 850 codici SpesaVeg |
| `edf0081` | Verdetto positivo SpesaVeg sufficiente per l'idoneità vegana, default g per unità assente, 102 nuove schede |
| `84a2b25` | Ricerca nutrizionale per EAN, confronto FoodFactor e fotografie OFF, CSV aggiornati |
| `c43dea9` | Indice delle fotografie dal Parquet, download selettivo, OCR locale e cache |

Il risultato precedente al pilota OCR è di 16.273 schede condivise, 14.177 con almeno un pasto generato e 2.096 senza pasto. I conteggi derivano dalla verifica completa precedente e dalle verifiche mirate successive. Gli 850 codici SpesaVeg oggetto del riesame comprendevano 145 schede recuperate, delle quali 131 con pasto. Rimanevano 705 candidature senza scheda, fra cui 439 senza riscontro e 145 con tabella da correggere o completare. Ricalcola il riferimento dopo l'integrazione con master.

L'ultima suite Elixir eseguita sul codice a `84a2b25` ha completato 945 test senza errori su PostgreSQL isolato. Sono state simulate anche 16 settimane complete, per 448 pasti. Sono passati i 10 test Python del commit OCR. Nessun nuovo test Elixir è stato eseguito per la sola modifica degli script Python/Swift e dei documenti.

## Riprendi da qui — lavoro OCR in corso da completare

L'ultima attività era il recupero dei macro mancanti senza interrogare l'API di OFF per ogni EAN. È stato verificato che il Parquet locale da 7,3 GB contiene la colonna `images`, con tipo, revisione, dimensioni e ID della foto originale. Il codice per la scansione, il download e l'OCR è già stato scritto e collaudato. **Il lotto completo deve ancora essere scaricato, letto, validato e importato.** Non considerare il pilota un recupero completato del catalogo.

### Script e punto d'ingresso

| File | Funzione |
|---|---|
| [nutrition_photos.py](../scripts/nutrition_photos.py) | `scan` crea l'indice offline con DuckDB. `read` scarica per ID l'originale dal bucket OFF pubblico, mantiene la cache e analizza le immagini |
| [nutrition_ocr.swift](../scripts/nutrition_ocr.swift) | Vision di macOS, OCR con posizione e confidenza di ogni osservazione. Il programma viene compilato e memorizzato nella cache |
| [nutrition_lookup.py](../scripts/nutrition_lookup.py) | Cerca valori in trascrizioni locali, export dei negozi, OFF e FoodFactor. Con `--indice` usa il Parquet già indicizzato. Con `--offline` evita la rete |
| [test_nutrition_photos.py](../scripts/test_nutrition_photos.py), [test_nutrition_lookup.py](../scripts/test_nutrition_lookup.py) | I dieci test Python su riferimenti, cache, assenza di chiamate API, unità, valori e limiti |
| [spesaveg_recheck.exs](../scripts/spesaveg_recheck.exs) | Procedura di riesame per importare tabelle già verificate e applicare i controlli dell'app |
| [spesaveg_photos.json](../priv/discovery/spesaveg_photos.json), [spesaveg_tables.json](../priv/discovery/spesaveg_tables.json) | Tabelle già trascritte e fonti ufficiali legate alla revisione, da conservare |
| [spesaveg_confermati.json](../priv/products/spesaveg_confermati.json) | Lotto di 102 schede già ammesse, da conservare anche durante la nuova importazione |

### Dati locali e ripresa immediata

La cartella `tmp/nutrition-photos/` del checkout originale contiene:

- `indice.json` (585 codici, 98 con foto, 46 senza foto e 441 assenti). I 98 includono i fusilli Despar già recuperati usati per il collaudo. Fra i 145 casi di tabella ancora da correggere ci sono quindi 97 foto selezionate, 46 senza foto e due codici assenti. I restanti 439 assenti appartengono al gruppo senza riscontro OFF.
- `cache/images/` e `cache/ocr/`, con immagini e letture del pilota. La cache evita richieste e OCR ripetuti. Le immagini del lotto vanno lette dal bucket AWS pubblico consigliato da OFF. Per piccoli campioni è possibile usare il ritaglio selezionato con `--selezionate`. Il percorso del bucket per EAN8 richiede zeri iniziali, già gestiti.
- `pilota.json`, `pilota-risultati.json`, `fusilli.json` e `ripetizione.json` con i dati del collaudo.
- L'estratto precedente con i verdetti SpesaVeg e OFF è in `tmp/dolci/` (`spesaveg.csv`, `extra.csv`, `off.jsonl`, `codes.json`). I risultati della verifica precedente sono in `tmp/freschi/finale.jsonl` e `tmp/sv2/`. I file sotto `tmp/` sono ignorati da git. In un worktree diverso usa i percorsi assoluti del checkout originale o ricostruiscili.

Dopo aver verificato il codice e la disponibilità dei file, puoi continuare direttamente dal manifest esistente. Dal checkout originale il comando è:

```sh
python3 -B scripts/nutrition_photos.py read \
  --indice tmp/nutrition-photos/indice.json \
  --cache tmp/nutrition-photos/cache \
  --output tmp/nutrition-photos/risultati.json
```

Per ricostruire l'indice dal Parquet locale, disponibile nella cartella temporanea macOS:

```sh
PYTHONDONTWRITEBYTECODE=1 uv run --offline --script scripts/nutrition_photos.py scan \
  --parquet "$TMPDIR/opencode/dispensa-off-20261222.parquet" \
  --registro docs/spesaveg-riesame.csv --esito Tabella --esito 'Assente da OFF' \
  --ean 8001300401407 --output tmp/nutrition-photos/indice.json
```

Il comando `read` accetta `--ean` ripetibile, `--limit` e `--offline`. Puoi interrompere e riprendere la lettura riutilizzando la cache. Il programma localmente richiede Python, Swift e Vision di macOS. DuckDB serve alla scansione del Parquet. Per i risultati che non hanno ancora una tabella completa, leggi il JSON con le osservazioni OCR e la fonte e risali alla foto.

### Pilota realmente eseguito e casi da risolvere

| EAN | Prodotto | Esito corrente |
|---|---|---|
| `8001300401407` | Fusilli integrali Despar | 349 kcal, P 12, C 67, G 2 per 100 g, già presente a catalogo |
| `20009816` | Piselli finissimi Freshona | Proposta OCR 82 kcal, P 6, C 8,5, G 1,1. Confermare foto, base, confezione e importare se valida |
| `1044176077847` | Olio EVO | OCR parziale, manca il valore dei carboidrati nella lettura. Controllare foto e tabella |
| `3048120829849` | Piadina al farro biologica | Due colonne, per 100 g e per piadina. Separare correttamente i valori |
| `3560070392063` | Nettare albicocca | Due colonne e proteine espresse come limite. Preservare il limite, evitare di convertirlo in zero |

Tutte e cinque le immagini e le letture sono state riutilizzate nella ripetizione offline. Le due proposte complete sono solo risultati del pilota, e il fusillo era già stato recuperato nel lotto precedente.

### Cosa fare subito dopo la lettura

1. Completare il download e l'OCR dei 97 candidati del gruppo Tabella con foto. Misurare quante tabelle vengono lette, quante sono parziali, quante hanno più colonne o foto illeggibili e quante hanno errori di download. Migliorare estrazione geometrica, rotazione e scelta della colonna per 100 g/ml, senza mescolare valori per porzione e preparato. Una lettura OCR incompleta deve restare un candidato da recuperare.
2. Verificare foto, EAN, variante, revisioni e coerenza dei valori. Per le foto che danno problemi usare il ritaglio nutrizionale selezionato, gli OCR pubblici già presenti nel bucket OFF o altre fonti. Per i crostini integrali `8012666009886` cercare una tabella primaria, perché OFF ha solo il fronte e FoodFactor presenta valori discordanti. Anche i 46 senza foto selezionata possono avere foto originali o non classificate da cercare.
3. Trasformare le tabelle verificate in schede mediante il flusso di riesame, ampliandolo per le altre sorgenti e conservando dati precedenti e identificativi. Il check degli ingredienti deve seguire le regole vegane concordate più avanti. Controllare ogni recupero con il motore reale dei pasti, quindi aggiornare i registri. L'obiettivo è aggiungere prodotti realmente utilizzabili. Un report OCR da solo non conclude il compito.
4. Estendere lo stesso processo ai prodotti con macro mancanti nell'intera selezione italiana, alle nuove schede provenienti dagli export Carrefour e Tigros e ai prodotti già valutati da altri agenti. Incrociare prima tutte le fonti locali in modo da scaricare soltanto le foto necessarie.

### File di lavoro e agenti concorrenti

I registri sono `docs/catalogo-da-rivedere.csv` (colonna U per i commenti dell'utente), `docs/spesaveg-riesame.csv` (850 candidature), `docs/spesaveg-macro.csv`, `docs/spesaveg-da-decidere.csv`. Conserva commenti, EAN come testo e motivazioni individuali. Altri agenti raccolgono dati Carrefour e Tigros e valutano il catalogo con Qwen. Usa copie in sola lettura dei loro export già disponibili e verifica le intestazioni, la data di estrazione e la stabilità del file. Lascia i processi, gli SQLite, i lock e i loro file di lavoro al rispettivo agente.

### Fonti da incrociare

| Fonte | Dove trovarla | Impiego |
|---|---|---|
| Catalogo condiviso | `priv/catalog.json`, `priv/products/*.json` | Riferimento degli identificativi, controllo duplicati, prodotti manuali e ruoli |
| OFF, dump mondiale del 22 dicembre 2026 | `$TMPDIR/opencode/dispensa-off-20261222.parquet`, 7,3 GB | Ricerca per EAN, ingredienti, macro, etichette, immagini e revisione |
| OFF, selezione italiana e mondiale | `~/Downloads/dispensa/off-20261222-italia/`, `~/Downloads/dispensa/off-20261222-mondo/` | Candidati e CSV già esportati. In Italia c'è anche `nuovi_con_ingredienti_valutati.csv` |
| SpesaVeg | CSV pubblico `https://spesaveg.com/api/data/products.csv`, sitemap `https://spesaveg.com/sitemap.xml`, snapshot `priv/discovery/index.json` | Idoneità vegana da verdetti positivi univoci e associazioni a tutte le catene supportate |
| Carrefour e Tigros | `~/Downloads/dispensa/carrefour/`, `~/Downloads/dispensa/tigros/`, `~/Downloads/dispensa/privato/integrazioni.csv`, `~/Downloads/dispensa/privato/da_verificare.csv` | Sitemap, schede ufficiali, tabella e formato, associazioni per EAN. Verifica gli export pubblici aggiornati |
| Foto OFF | Campo `images` del Parquet e bucket pubblico | Recupero da etichetta, OCR, distinzione del peso sgocciolato e del preparato |
| FoodFactor, siti produttori e altre catene | `scripts/nutrition_lookup.py`, ricerche per EAN | Recupero residuale delle tabelle. FoodFactor può derivare da OFF e contiene talvolta errori di base o porzione |
| Associazioni negozio | [NEGOZI.md](NEGOZI.md), scontrini, Open Prices, marchi esclusivi | Migliorare copertura e provenienza. Le informazioni private degli scontrini restano circoscritte alla cucina |

Normalizza EAN preservando gli zeri iniziali e riconcilia gli identificativi OFF legacy senza generare duplicati. Un confronto per nome deve distinguere traduzioni dallo scambio di variante, peso o prodotto. Un marchio esclusivo comprovato costituisce un'associazione verificata. La copertura supermercati e la corrispondenza delle tabelle sono problemi distinti. Un prodotto può entrare senza negozio. Confronta la sitemap SpesaVeg con il CSV a ogni aggiornamento per individuare nuove segnalazioni.

### Regole di ammissione e false esclusioni

- SpesaVeg con esito positivo `label` o `ingredients` univoco e identità confermata costituisce prova vegana anche senza la lista. Una lista incompleta può essere completata da altre fonti. Risolvi i conflitti espliciti, distinguendo gli allergeni dichiarati come ingredienti dalle tracce. Aromi generici, E471 e additivi analoghi senza origine specificata sono ammessi. Mantieni esclusi gli ingredienti esplicitamente animali. Non trasformare un inserimento personale in un prodotto condiviso.
- Per prodotti senza verdetto SpesaVeg usa etichetta, ingredienti, fotografie e fonti ufficiali. Rileggi le cause dei falsi negativi invece di dipendere da un singolo tag OFF o da una parola chiave. Mantieni le decisioni documentate pubbliche e controlla i risultati della valutazione già disponibile. Non avviare Qwen e non usare API OpenAI a pagamento.
- Se mancano i valori nutrizionali cerca prima i campi nel dump e le immagini. Distingui per 100 g, per 100 ml, per porzione, prodotto secco, cotto, sgocciolato e preparato. Quando l'unità è veramente ignota usa grammi con indicazione esplicita. Conserva ml dichiarati, limiti, valori sconosciuti e stime con la loro provenienza. Evita conversioni fra massa e volume prive di una base. Verifica EAN, formato e coerenza energetica della tabella prima di importare.
- La desiderabilità del prodotto va regolata dal ranking, dalle dosi e dalla frequenza. Recupera snack, dolci, patatine, salse, condimenti, succhi, pane e prodotti pronti tramite ruoli reali e porzioni sensate. Ketchup, olive, eritritolo, lasagne da farcire e cacao devono poter avere un ruolo nelle preparazioni. Il pasto e la giornata devono essere equilibrati nel complesso.
- Amplia le regole generali e gli abbinamenti, senza costruire eccezioni isolate solo per alzare la percentuale. Verifica stato dell'alimento e cottura, peso edibile, multipack, pezzi, spesa, scorte, tempi attivi e totali. Rispetta FoodProfile, voti, preferenze, vincoli negozio, pasti fissati e storico.

### Obiettivo successivo al recupero OCR

- Integra i nuovi export dei supermercati e dei prodotti valutati già disponibili. Fai il confronto per codice con l'intero catalogo e quantifica nuove schede, schede arricchite e quelle ancora assenti.
- Riesamina i 2.096 prodotti esclusi e il resto dei nuovi candidati, usando le indicazioni dell'utente nel CSV. Perfino in una scheda con ruolo controlla che possa generare un pasto. Le parole «amaro», «gocce», «multivitaminico» e «caffè» hanno causato falsi positivi. Il file `spesaveg-da-decidere.csv` raccoglie 24 prodotti d'uso specifico e sei di resa per le decisioni dell'utente. Conserva le decisioni esplicite e chiedi conferma solo dove resta effettivamente una scelta aperta.
- Crea un registro di recupero per EAN con fonte, data/revisione, motivazione precedente, motivazione aggiornata, stato dell'ammissione, eventuale pasto e quantità. Risolvi i falsi negativi prima di ampliare il ranking. Aggiorna il CSV delle esclusioni mantenendo la colonna U.

### Casi di regressione indicati dal proprietario

I dieci esempi originari devono generare pasti reali, con dosi e abbinamenti sensati:

- Tofu Bio al naturale Vemondo (Lidl), piadina integrale Prix, zuppa farro e legumi Coop.
- Gnocchi di patate Carrefour, olive taggiasche Il Viaggiator Goloso, cioccolato fondente 50% Penny.
- Patatine pepe e lime Snack Day (Lidl), ketchup Le Gusto (Aldi), succo e polpa di pesca Solevita (Lidl), Burger Buns Prime Burger (Lidl).

Verifica anche il dolce MilanoVeg `8002114990026`, la zucca, i formati di pasta da lasagne e l'eritritolo per preparazioni dolci. I piatti sono già stati provati nel lavoro precedente e riportati in [RECUPERO_SPESAVEG.md](RECUPERO_SPESAVEG.md). Usa i test e gli identificativi presenti nel codice per ritrovare le schede e ripetere la verifica dopo l'integrazione.

### Verifica e consegna

- Riusa `scripts/spesaveg_sources.py`, `scripts/spesaveg_recheck.exs`, `scripts/import_carrefour.exs`, `scripts/verify_off.exs`, `scripts/menu_report.exs`, `scripts/verify_menu.exs` e `scripts/verify_pantry.exs` adattandoli alla base integrata. Un pasto deve avere quantità positive, dose ragionevole, istruzioni coerenti e abbinamenti gastronomici.
- Misura prima e dopo sull'intero catalogo. Esegui prove puntuali sui recuperati, sui prodotti già utilizzabili e sui dieci esempi originari. Esegui settimane complete, sostituzioni, scorte e spesa con negozi, voti, tempi e obiettivi differenti. Rispetta AGENTS.md per ambiente isolato, test Elixir, formattazione e documentazione. Esegui anche i test Python del recupero nutrizionale. Nessun deploy senza autorizzazione.
- Riporta schede aggiunte, arricchite, realmente utilizzabili e ancora manuali per fonte, sovrapposizioni e cause residue. Includi quantitativi, piatti reali, test eseguiti, file CSV aggiornati, commit e problemi aperti. Il criterio di successo è la copertura degli alimenti effettivamente utilizzabili, senza imporre una percentuale artificiale.
