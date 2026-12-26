# Ricerca delle tabelle per EAN · 25 dicembre 2026

[Registro aggiornato degli 850 codici](spesaveg-riesame.csv) · [Confronto delle 56 tabelle](spesaveg-macro.csv) · [Destinazione e resa, con colonna per le decisioni](spesaveg-da-decidere.csv). Aprire gli EAN come testo per conservare gli zeri iniziali.

## Come cercare un prodotto

```sh
python3 scripts/nutrition_lookup.py 8012666009886
python3 scripts/nutrition_lookup.py 8001300401407 --nome 'Fusilli integrali' --catalogo integrazioni.csv --catalogo da_verificare.csv
python3 scripts/test_nutrition_lookup.py
```

Per un singolo codice pubblico, [lo strumento](../scripts/nutrition_lookup.py) verifica la cifra di controllo e confronta le fonti senza scrivere nel catalogo. Mostra le eventuali trascrizioni locali datate. Interroga Open Food Facts e tenta l’URL di FoodFactor costruito con EAN e nome. Se il nome non è disponibile o il percorso differisce, si può specificare `--nome`. Un errore HTTP non dimostra l’assenza del prodotto. Gli export locali dei negozi sono facoltativi e usano i campi CSV `ean,nome,base,kcal,proteine,carboidrati,grassi,qualita,url` e, se presenti, `limiti` in JSON e `letto`. Ogni fonte conserva la sua tabella. Non usare dati privati.

Per accettare una tabella confrontare prodotto, marca, formato e codice, poi leggere i quattro valori sulla stessa base. Privilegiare l’etichetta leggibile o una scheda ufficiale del produttore o del negozio. Se la foto mostra un codice diverso, isolare la scheda. Se le quantità sono del preparato, distinguere quanta polvere e quanta acqua servono. Una porzione arrotondata può dare soltanto una stima per 100 g o ml. Un limite come «meno di 0,5 g» resta un limite. Il comando segnala eventuali fotografie, senza trascriverle automaticamente.

## Ricerca offline e OCR

Il Parquet OFF del 22 dicembre contiene `images`, comprese le revisioni delle fotografie selezionate e l'ID dell'originale. L'indice conserva il nome e la marca, la revisione della scheda e i riferimenti alle immagini. La scansione usa una query DuckDB sui codici richiesti. Per i lotti viene usato il [bucket pubblico delle immagini OFF](https://openfoodfacts.github.io/openfoodfacts-server/api/aws-images-dataset/). Per un piccolo campione si può scegliere il ritaglio selezionato con `--selezionate`. Il percorso dell'originale segue il codice a 13 cifre con zeri iniziali, mentre quello della selezione conserva il codice OFF.

```sh
PYTHONDONTWRITEBYTECODE=1 uv run --offline --script scripts/nutrition_photos.py scan \
  --parquet "$TMPDIR/opencode/dispensa-off-20261222.parquet" \
  --registro docs/spesaveg-riesame.csv --esito Tabella --esito 'Assente da OFF' \
  --ean 8001300401407 --output tmp/nutrition-photos/indice.json
python3 -B scripts/nutrition_photos.py read --indice tmp/nutrition-photos/indice.json \
  --cache tmp/nutrition-photos/cache --output tmp/nutrition-photos/risultati.json
python3 -B scripts/nutrition_lookup.py 8001300401407 \
  --indice tmp/nutrition-photos/indice.json --offline
```

Per un registro diverso indicare una colonna `ean`, `codice` oppure `code`. È possibile ripetere `--registro`, `--ean` e `--esito`. Il comando `read` accetta anche `--ean` per scegliere singoli codici, `--limit` per limitare il campione e `--offline` per usare le immagini già nella cache. L'OCR usa Vision di macOS tramite un programma Swift compilato localmente. La cache delle letture dipende dal contenuto della foto e dalla versione del programma. Il JSON conserva le righe lette, la posizione, la confidenza, la fonte e una proposta dei valori per 100 g/ml. Le proposte richiedono il confronto con la foto e il controllo dell'identità. Le letture con più colonne, limiti o macro incompleti restano nel risultato per la revisione.

Il 25 dicembre, su 145 candidati SpesaVeg con problemi di tabella, 97 avevano una fotografia nutrizionale selezionata, 46 non ne avevano e due non risultavano nel Parquet. Gli altri 439 codici senza riscontro sono risultati assenti. Il pilota su cinque codici ha restituito due proposte complete e tre letture da rivedere. La seconda esecuzione ha riutilizzato tutte e cinque le immagini e le cinque letture senza rete. Nessuna nuova tabella del pilota è stata ancora importata.

## Riscontri

Dei 121 casi inizialmente classificati come «Tabella», 56 riportavano come unico motivo «Tabella nutrizionale incompleta». Su questi 56 la ricerca ha trovato 27 fotografie nutrizionali in OFF. Diciotto tabelle lette sulle confezioni sono entrate nel [lotto](../priv/products/spesaveg_confermati.json), 17 con un pasto. La pizza alla cipolla resta manuale. Le altre nove foto hanno un problema di identità, leggibilità, destinazione o valori mancanti o espressi come limiti. Le [trascrizioni](../priv/discovery/spesaveg_photos.json) si applicano solo alla revisione dell’estratto usato per il confronto.

FoodFactor ha restituito 23 pagine per codice e nome, di cui 14 con quattro valori per porzione. Le due fonti si sovrappongono. FoodFactor attribuisce i dati ai contributori OFF e può conservare numeri di una versione diversa. Non conta come conferma indipendente. Nessuna stima da FoodFactor è entrata nel catalogo.

- Per i [fusilli integrali Despar](https://images.openfoodfacts.org/images/products/800/130/040/1407/nutrition_it.7.full.jpg) i campi strutturati erano vuoti. La confezione da 500 g riporta 349 kcal, 12 g di proteine, 67 g di carboidrati e 2 g di grassi per 100 g. Il motore ne ha usati 75 g a secco.
- I [crostini integrali Carrefour](https://www.foodfactor.net/produits/8012666009886/crostini%2Bintegrali.php) riportano 0,2 g di zuccheri per 9 g e 68 g per 100 g. In OFF i dati sono nella sezione del preparato e l’energia è incoerente. Serve una foto della variante integrale. I [crostini classici](https://images.openfoodfacts.org/images/products/801/266/600/9893/nutrition_it.11.full.jpg) hanno un altro EAN e una propria tabella.
- Per il [nettare di albicocca](https://images.openfoodfacts.org/images/products/356/007/039/2063/nutrition_it.31.400.jpg) la confezione indica meno di 0,5 g di proteine per 200 ml. La [scheda secondaria](https://www.foodfactor.net/produits/3560070392063/nettare%2Balbicocca.php) ne indica 1 g.

## Avanzamento del lotto foto OCR e incrocio fonti · 26 dicembre 2026

- **OCR locale completo** eseguito sull'indice `tmp/nutrition-photos/indice.json` (98 prodotti con foto `nutrition`, 110 riferimenti immagine) senza errori di rete o OCR. Migliorati [nutrition_ocr.swift](../scripts/nutrition_ocr.swift) (rotazioni opzionali `right`/`left`/`down`) e [nutrition_photos.py](../scripts/nutrition_photos.py) (isolamento geometrico colonna 100 g/ml, esclusione piè di pagina `8400 kJ / 2000 kcal`, `%RI`/`%AR`, separatore migliaia `1.632 kJ`, flag `prepared`/`drained` e `--tutte-le-foto`).
- **Revisione visiva** completata su tutti i 21 fogli di contatto (`sheet_01.png`–`sheet_21.png`):
  - **60 nuove tabelle** verificate su foto OFF e aggiunte a [spesaveg_photos.json](../priv/discovery/spesaveg_photos.json) (totale **78** dopo aver rimosso `8076809570374`, la cui lista ingredienti su OFF risulta vandalizzata). Risolte due voci storiche di revisione (`8017596120755` carciofi sott'olio: la foto conferma `1,5 g` di proteine e non `15 g`; `8032793921011` olio Tuscus: base confermata `100 g` e non `100 ml`).
  - **Scartati intenzionalmente**: 5 discrepanze di codice a barre stampato (`0028156008176`, `1044176077847`, `1045190008374`, `2789704003477`, `6276852671406`), 4 tabelle con macro principali espressi come `<` (`3560070392063`, `3760192490641`, `4335619161719`, `4337256833318`), 1 alimento per l'infanzia (`8001040423226`), 1 brodo pronto (`8033520534511`), 2 refusi di etichetta (`8033424030027`, `8033520528596`) e 3 foto non leggibili/incomplete (`8002895033523`, `8019730048765`, `8012666041206`).
- **Correzione tecnica** in [archive_photos.ex](../lib/dispensa/discovery/archive_photos.ex): quando la tabella nutrizionale viene sostituita da quella verificata su foto, i vecchi `data_quality_errors_tags` di OFF vengono azzerati per evitare falsi rifiuti.
- **Schede aggiunte al catalogo locale** (totale `priv/`: da `16.273` a **`16.386`**):
  - **`+57`** nuove schede SpesaVeg da foto OFF verificate in [spesaveg_confermati.json](../priv/products/spesaveg_confermati.json) (`20009816` esclusa per revisione divergente tra `off.jsonl` e Parquet; `8001395001926` per maltitolo; `8003000368004` lievito istantaneo).
  - **`+27`** nuove schede SpesaVeg da tabelle Carrefour `qualita == "ok"` (esclusi energy drink `5000232626141`, alimento per l'infanzia `8017619400369` e i due codici con `<0,5` su foto `8006862002154` e `8012666057610`). Totale [spesaveg_confermati.json](../priv/products/spesaveg_confermati.json): **`186`**.
  - **`+29`** nuove schede dall'archivio OFF in [off_recuperati.json](../priv/products/off_recuperati.json) (solo prodotti che superano integralmente `Barcode.classify == "compatible"`, assenza di allergeni animali e `MenuForms.barriers == []`).
- **Scansione raw `senza_foto`**: sui 46 EAN SpesaVeg classificati `senza_foto`, `--tutte-le-foto` ha individuato 41 schede con foto grezze non etichettate (135 riferimenti) e 4 `tabella_completa` nel Parquet; l'OCR sulle 124 immagini grezze ha estratto valori solo parziali (nessuna tabella completa automatica).
- **Recupero sistematico Carrefour e archivio OFF (26 dicembre 2026, secondo giro)**:
  - Corretto in `~/Downloads/dispensa/esporta.py` e `dispensa-prodotti.js` il troncamento della sezione ingredienti su `Stili di vita` (plurale), `Additivi` e `Reclami nutrizionali`, con estrazione dei claim vegani espliciti `"Adatto ai vegani"` prima nascosti dentro `ingredienti`.
  - Ampliato il vocabolario inequivocabilmente vegetale e gli aggettivi di stato/agricoltura in [barcode.ex](../lib/dispensa/barcode.ex) (senza aggiungere additivi ambigui né alcolici come `birra`/`vino`).
  - Aggiunte **`+720`** nuove schede in [carrefour_recuperati.json](../priv/products/carrefour_recuperati.json) (`574` con ruolo `eligible`, `146` `manual_only`, zero limiti `<` sui macro principali) ed esteso [off_recuperati.json](../priv/products/off_recuperati.json) da `29` a **`92`** schede (`67` `eligible`, `25` `manual_only`). Totale catalogo locale `priv/`: **`17.169` schede**.

## Dal verdetto al pasto

SpesaVeg serve per l’idoneità vegana e la segnalazione delle catene. Una scheda Carrefour per lo stesso codice può completare la tabella anche quando la segnalazione SpesaVeg riguarda un altro negozio. Fra gli 850 codici del [confronto precedente](RECUPERO_SPESAVEG.md), 43 erano già stati recuperati, 42 con un pasto. Il riesame aggiunge 102 schede, 89 con un pasto e 13 manuali. Fra le 102 ci sono 57 delle 130 classificate sotto «Ingredienti», 21 delle 25 sotto «Unità» e 24 delle 121 sotto «Tabella». Per 44 la base di 100 g è presunta. La confezione resta vuota quando manca il formato.

| Esito aggiornato | Codici |
|---|---:|
| Pasto verificato | 131 |
| A catalogo, solo manuale | 14 |
| Mancanti dall’estratto OFF e senza tabella della catena | 439 |
| Tabella da completare o correggere | 145 |
| Identità o codice | 63 |
| Destinazione o scarto precedente | 24 |
| Conflitto su nome, allergene, testo o verdetto OFF | 22 |
| Unità discordanti | 6 |
| Resa da chiarire | 6 |

La categoria «Identità» raggruppava 44 codici non validi, 17 segnalazioni respinte dal filtro dell’indice e due nomi senza termini in comune. Una pagina OFF può esistere senza avere un codice a barre valido. Per 36 codici è già presente un identificativo OFF. Un filtro sul nome può anche respingere un’imitazione vegetale. Le clementine essiccate in inglese e in tedesco sembrano lo stesso prodotto. Per «Bio albicocche» va chiarito se si tratta di una preparazione spalmabile.

Le 23 righe originarie sulla destinazione e le sei sulla resa restano da decidere. Si aggiunge una bevanda energetica emersa dal riesame degli ingredienti. Il registro conserva la causa iniziale anche quando è evidente un errore, come «gocce» interpretato come integratore.

Il controllo puntuale ha riguardato anche 89 schede precedenti interessate dalle regole gastronomiche. Tutte le 86 che avevano già un pasto lo conservano. Il pane guttiau 0020926000588 e l’olio 8002470029941 ne acquistano uno. Sommando la verifica precedente e quelle mirate si passa da 14.086 su 16.171 a 14.177 su 16.273. La prova misura una sostituzione possibile con spesa e tempo libero, non la frequenza in una settimana. I conteggi non comprendono modifiche concorrenti su master.

La rilevazione aveva 2.096 esclusioni. Il [CSV delle esclusioni](catalogo-da-rivedere.csv) segue il perimetro più recente e conserva la colonna U per i commenti. Le 705 candidature SpesaVeg ancora senza scheda sono un insieme distinto. Una parte può riferirsi a prodotti già censiti con un altro identificativo.

### Prova delle settimane

Con `scripts/verify_menu.exs --seeds 4` i quattro profili hanno generato 16 settimane complete, 448 pasti. Medie sui quattro semi di ciascun profilo. L’ultima colonna confronta le proteine del giorno più basso di ogni settimana con il suo obiettivo.

| Profilo | Piatti distinti su 14 | Scarto calorico settimanale assoluto | Confezioni | Proteine |
|---|---:|---:|---:|---:|
| 2.450 kcal, Esselunga e Tigros | 13,5 | 0,6% | 31,5 | 94% |
| 2.100 kcal, Esselunga e Tigros | 13,5 | 0,4% | 27 | 93% |
| 2.450 kcal, solo Lidl | 13,3 | 0,5% | 34,5 | 93% |
| 2.450 kcal, 15 minuti per pasto | 13,3 | 0,4% | 32 | 94% |

La prova mostra ancora giornate sotto l’obiettivo proteico. Le simulazioni sui preferiti e sulle ripetizioni dei piatti inventati usano il numero di iterazioni dell’app. La ricerca abbreviata dei test può fermarsi prima di risolvere la rotazione.

## Ripetere il riesame

Usare la stessa cartella dell’importazione storica con `spesaveg.csv`, `extra.csv` e `off.jsonl`. Il [registro di partenza](spesaveg-recupero.csv) identifica il sottoinsieme già vagliato per identità, separando gli scarti e le decisioni aperte. Le [tre tabelle ufficiali](../priv/discovery/spesaveg_tables.json) riportano solo avvertenze sulle tracce. Il riscontro vegano viene dall’indice. Il primo comando scrive in una cartella di lavoro esistente. La verifica dei pasti usa le schede distribuite, dopo il confronto del file.

```sh
python3 -c 'import json,csv; [print(json.dumps(row)) for row in csv.DictReader(open("docs/spesaveg-recupero.csv",encoding="utf-8-sig"),delimiter=";")]' | MIX_ENV=test mix run --no-start scripts/spesaveg_recheck.exs tmp/dolci tmp/schede.json >tmp/motivi.jsonl
cmp tmp/schede.json priv/products/spesaveg_confermati.json
MIX_ENV=test mix run --no-start scripts/verify_off.exs tmp/pasti.jsonl --spesaveg
```

Dati [SpesaVeg](https://spesaveg.com/), © contributori [Open Food Facts](https://world.openfoodfacts.org/data), [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Le foto rimangono sui server originali.


## Riesame dopo l'integrazione del 26 dicembre

La correzione parte dal catalogo integrato in master (21.005 schede distinte) e mantiene gli identificativi esistenti dei prodotti vegani. I nove falsi positivi animali sono rifiutati esplicitamente per prevenirne il reinserimento. Fonti e date dei nuovi prodotti sono conservate nelle relative schede.

Per ripetere il confronto pubblico Carrefour partendo dagli export già scaricati:

```bash
python3 scripts/retail_recover.py /percorso/integrazioni.csv /percorso/da_verificare.csv > tmp/candidati-retail.json
MIX_ENV=test mix run --no-start scripts/recover_retail.exs tmp/candidati-retail.json tmp/candidati-confermati.json > tmp/esiti-retail.jsonl
```

La selezione richiede EAN esatto nell'URL ufficiale Carrefour, una tabella coerente per 100 g/ml, ingredienti senza componenti animali, e una dichiarazione vegana o una lista verificata. I [riscontri manuali](../priv/discovery/retail_reviews_20261226.json) sono legati all'URL e all'hash SHA-256 della lista integrale, così una revisione della fonte richiede un nuovo controllo. Un limite nutrizionale essenziale ancora da interpretare o la base dichiarata sul prodotto preparato rimangono in riesame.

Per rielaborare risposte OFF pubbliche già archiviate per i codici positivi SpesaVeg:

```bash
MIX_ENV=test mix run --no-start scripts/recover_spesaveg_live.exs /percorso/csv-spesaveg /percorso/off-risposte.jsonl tmp/spesaveg-ulteriori.json > tmp/esiti-spesaveg.jsonl
```

La cartella contiene `spesaveg.csv` ed `extra.csv`, con i risultati di CSV e sitemap. Il JSONL contiene la risposta di OFF e `_queried`, il codice richiesto. I due comandi producono file di candidatura separati. Le cinque schede aggiunte da foto OFF indicano il riferimento dell'immagine, la revisione OFF e la provenienza della lista ingredienti. I valori sono stati controllati visivamente sulla colonna per 100 g.

Gli export Tigros disponibili in questo riesame erano privi di EAN. Le schede richiedono un abbinamento affidabile a codice, formato e variante prima di essere aggiunte.


### Risultati del riesame

| Indicatore | Master integrato | Riesame |
| --- | ---: | ---: |
| Schede nel catalogo | 21.005 | 21.050 |
| Schede con ruolo idoneo | 17.589 | 17.656 |
| Nuove schede verificate nel riesame | — | 54 |
| Nuove schede con pasto generato | — | 52 |

La verifica selettiva ha prodotto un pasto per 377 dei 380 prodotti interessati, comprese tutte le 314 schede idonee il cui ruolo o la cui idoneità sono cambiati rispetto al master iniziale. Diciannove schede già presenti e precedentemente escluse sono recuperate; 90 surgelati vegani prima classificati come gelati hanno ora istruzioni coerenti. Le tre eccezioni sono la miscela per frittura, il dolcificante liquido concentrato e la salsa di soia con il 43% di sale in meno (tabella energetica da chiarire). Il confronto dei codici già verificati in precedenza non rileva perdite di idoneità, salvo i quattro prodotti animali che erano stati proposti erroneamente come gelato e sono stati rimossi. Per le schede idonee dal ruolo invariato sono riutilizzate le prove effettive precedenti, insieme alle nuove prove per tutte le schede cambiate. Tutte le 17.656 schede idonee hanno quindi almeno un pasto verificato.

Con riferimento alle 850 righe del registro storico SpesaVeg, ora 672 hanno un codice esatto nel catalogo, di cui 613 con un ruolo idoneo. 36 corrispondono a un identificativo legacy senza codice verificato e 142 sono ancora assenti. La lista è storica e non sostituisce la sitemap aggiornata. Le cause prevalenti delle 3.394 esclusioni attuali includono ruoli o preparazioni da verificare (2.967 schede senza altri ostacoli rilevati), destinazione alcolica, conflitti di idoneità vegana e dati o pannelli incompleti.


Le simulazioni della revisione hanno completato otto settimane da 28 pasti con obiettivi da 2.100 e 2.450 kcal, negozi diversi, incluso il solo Lidl, e disponibilità di 15 minuti per pasto. La suite locale completa, ripartita sui 106 file di test con PostgreSQL 17.7, OTP 27.3.4 ed Elixir 1.19.4, ha superato 1.296 test (666 + 630). Sono passati anche i 12 test Python degli strumenti nutrizionali. La decodifica del catalogo ETF ha restituito le stesse 21.050 schede e i 17.656 ruoli idonei.


## Secondo riesame del CSV

Il CSV con 3.394 righe escluse è stato analizzato a partire dall'intero catalogo di 21.050 schede. Le categorie specifiche di 79 schede Carrefour sono state ricavate dai due estratti locali del rivenditore (`integrazioni.csv` e `da_verificare.csv`), abbinati per codice e URL della variante. Gli altri dati delle schede sono quelli già registrati. Per il codice OFF 8032715245614, privo di nome, la dicitura in etichetta «WILD BERRIES PRESERVE» e la lista dei frutti e della pectina permettono di riportare la denominazione italiana «Confettura di frutti di bosco».

[MenuPanel](../lib/dispensa/menu_panel.ex) legge la composizione quando il nome commerciale da solo non stabilisce un ruolo. La lista completa, la forma e, se presente, la categoria del negozio permettono di utilizzare insalate, confetture, frutta secca, cereali, legumi, sughi, patatine e altri alimenti. I nomi delle alternative vegetali sono interpretati insieme agli ingredienti o alla dichiarazione pertinente. La normalizzazione degli avvisi di tracce preserva le righe successive e gli ingredienti dopo una parentesi di avvertenza. Le quantità rispettano il ruolo e la resa già prevista dal ricettario.

| Gruppo | Schede | Prima con pasto | Dopo con pasto | Recuperi |
| --- | ---: | ---: | ---: | ---: |
| Catalogo fuori dal lotto OFF valutato | 16.211 | 13.236 | 13.481 | 247 |
| Lotto OFF valutato | 4.839 | 4.420 | 4.460 | 40 |
| Totale | 21.050 | 17.656 | 17.941 | 287 |

Il recupero riguarda l'8,46% delle schede precedentemente escluse (170 Carrefour e 117 OFF). Il guadagno netto è 285. Due precedenti prove sono sospese, con testo originale conservato sulla scheda e motivazione individuale.

- `8004263674864` (wafer con crema alla nocciola). La trascrizione OCR contiene una lista troncata con il frammento «sier acao» e parte della tabella nutrizionale. Occorre un'immagine leggibile degli ingredienti.
- `8017596013408` (preparato per crème caramel). I valori di OFF potrebbero riferirsi al dessert preparato con latte intero. Occorre verificare la tabella del preparato e una resa con bevanda vegetale.

La verifica con [verify_off.exs](../scripts/verify_off.exs) ha prodotto 302 pasti reali per 287 recuperi e 15 schede con ruolo corretto. Per le altre schede utilizzabili sono state riutilizzate le prove effettive precedenti dopo aver verificato l'idoneità e l'insieme dei ruoli, oltre all'idoneità di tutti gli ingredienti dei rispettivi pasti. Il controllo dell'intero catalogo non ha rilevato ingredienti esplicitamente animali nei pannelli delle schede. I prodotti ancora in riesame rimangono 3.109.

| Prodotto | EAN | Piatto verificato | Porzione |
| --- | --- | --- | ---: |
| Bonduelle Armonia | 8006862008965 | Cotolette vegetali con insalata e purè | 85 g |
| San Carlo classica | 8003130126550 | Edamame e patatine | 25 g |
| Saclà OlivOlì | 8001060004474 | Tempeh con verdure miste e basmati | 25 g |
| Giovanni Rana BologNew! Ragù vegetale | 0000080937579 | Polenta con legumi al sugo | 120 g |
| Carrefour fecola di patate | 8012666009947 | Tofu croccante con riso e salsa di soia | 12 g |
| Pizzoli We Love Extrafini | 8002411102245 | Ragù di legumi con verdure pastellate e patate da forno | 175 g |

Il [report dei menù](../scripts/menu_report.exs) esporta anche le schede precedentemente dotate di pasto e poi sospese, richiedendo una causa documentata con il pannello originale. I motivi residui più frequenti sono funzione gastronomica da chiarire (812), stato o resa (500), bevanda o diluizione (386), denominazione insufficiente senza lista (374), base o cottura (239), alcol (211), condimento (179), preparato senza formula (155), e controlli di ingredienti o tabella nutrizionale. Una scheda di puro burro di cacao rimane da completare con una formula che preveda la fusione.


Le otto simulazioni di `scripts/verify_menu.exs --seeds 2` hanno prodotto 224 pasti, con 12–14 piatti principali diversi su 14 in ogni settimana. Lo scostamento energetico settimanale è compreso fra 0,4% e 0,8%, quello del giorno più distante fra 1,7% e 3,9%; il minimo giornaliero delle proteine nelle otto settimane è l'84% dell'obiettivo. Sono stati verificati tempi effettivi, vincoli del singolo Lidl, quantità acquistate e arrotondamento delle confezioni. La taratura dei costi della settimana conserva i pesi della ricerca di un singolo pasto, per rispettare le sostituzioni con le scorte già disponibili.


Sul codice definitivo sono passati 1.299 test Elixir su 109 file, ripartiti in due database PostgreSQL di test isolati (676 + 623), e 15 test Python con fixture locali. Sono passati anche il controllo di formattazione e `git diff --check`. Le verifiche non hanno eseguito la valutazione del catalogo tramite modelli né richieste a pagamento.


## Riesame iterativo del campione

Il punto di partenza è il CSV delle 3.109 schede ancora da rivedere. Il campione casuale di 20 prodotti (seed 3034422577) indica 13 casi con forma e prova già sufficienti, 5 utilizzabili dopo aver chiarito preparazione o base nutrizionale e 2 da mantenere manuali (integratore e vino). Dopo il primo passaggio, ulteriori campioni senza barriere preliminari di 35 e 28 righe (seed 26122603 e 26122604) guidano l'estensione delle regole. I conteggi intermedi delle schede potenzialmente recuperate sono 66, 165, 210 e 287. Il controllo finale comprende 288 recuperi effettivi e 4 schede già utilizzabili con ruolo o descrizione corretti.

| Gruppo | Schede | Prima con pasto | Dopo con pasto | Recuperi |
| --- | ---: | ---: | ---: | ---: |
| Catalogo fuori dal lotto OFF valutato | 16.211 | 13.481 | 13.735 | 254 |
| Lotto OFF valutato | 4.839 | 4.460 | 4.494 | 34 |
| Totale | 21.050 | 17.941 | 18.229 | 288 |

I recuperi corrispondono al 9,26% delle 3.109 esclusioni di partenza. Sono 125 schede Carrefour e 163 schede OFF. Per i prodotti con denominazione inequivocabile, ad esempio amido di mais, marmellata, crema tartufata o piadina, una prova vegana verificabile permette di recuperare la forma anche quando manca la lista trascritta. Il riconoscimento da pannello completo si estende alle farine, ai legumi già pronti, ai germogli in conserva, ai funghi secchi, alle zuppe e alle bevande. La categoria degli integratori e le indicazioni di possibili ingredienti animali restano soggette ai controlli esistenti.

- Per il [Rigacuore integrale n.1000 La Molisana](https://www.lamolisana.it/pasta/n-1000-rigacuore-integrale/) è registrata la semola integrale di grano duro indicata dal produttore.
- La [scheda tecnica Pedon dei ceci pronti](https://raja.scene7.com/is/content/Raja/PDF/oit5605867FA.pdf) e la [scheda dei fagioli rossi](https://emigross.it/prodotto/pedon-i-pronti-fagioli-rossi-250-g/) confermano il consumo del prodotto in busta senza resa da calcolare. I codici 8008703157948 e 8008703157962 sono proposti come legumi pronti, mantenendo la confezione di 250 g.
- Per l'[orzo da moka Alce Nero](https://www.alcenero.com/products/orzo-moka-tostato-e-macinato-biologico-or672) e gli altri prodotti con forma di orzo da filtrare, la [tabella USDA del surrogato di caffè ai cereali preparato](https://fdc.nal.usda.gov/food-details/174139/nutrients), già presente nei riferimenti del catalogo, fornisce la stima per la bevanda. Il tè e le tisane preparati seguono gli stessi riferimenti USDA esistenti. I dati della polvere restano distinti e la resa in tazze del pacco rimane sconosciuta.
- L'infuso solubile ha una ricetta di merenda con acqua secondo etichetta, biscotti e frutta secca, usando il ruolo esistente del preparato solubile e le dosi asciutte. La preferenza per una precisa composizione di ingredienti comprende il condimento votato e resta subordinata ai tempi effettivi, al negozio e agli altri vincoli del menù.

Sono effettivamente utilizzabili 16 dei 20 prodotti del campione iniziale. I funghi trifolati (8017596005427, olio 25% e grassi 34 g/100 g) e i peperoncini sott'olio (8034139270913, olio 34% e grassi 5,5 g/100 g) rimangono in attesa di chiarimento sulla tabella o sul peso sgocciolato. La piadina 8001551020167, individuata tra le altre schede, conserva una nota sul possibile errore OCR «strutta» e richiede una lista leggibile prima dell'abilitazione.

La valutazione di idoneità rimane separata dai costi per varietà, nutrizione e desiderabilità. Il confronto non propone nuovi alimenti con pannelli animali e non perde prodotti precedentemente abilitati.

La verifica individuale ha generato un pasto con dose positiva per tutte le 292 schede riesaminate (288 recuperi e 4 correzioni di prodotti già utilizzabili). Le 17.937 prove precedenti riutilizzate sono state ricontrollate rispetto ai ruoli attuali e all'idoneità di tutti i loro ingredienti. Il CSV delle esclusioni comprende 2.821 schede, con causa prioritaria, eventuali cause sovrapposte, evidenze e soluzione proposta. Le cause principali sono funzione gastronomica (752), porzione o resa (461), denominazione senza evidenze sufficienti (359), bevanda o diluizione (277), base o cottura (220), alcol (211), condimento (164), formula (125) e spuntino o dolce (83). Nessuna precedente prova è stata sospesa in questo passaggio.

Le otto simulazioni finali di `scripts/verify_menu.exs --seeds 2` hanno generato 224 pasti, con 13–14 piatti principali diversi su 14 in ogni settimana. Lo scostamento energetico settimanale è compreso fra 0,2% e 0,8%, quello del giorno più distante fra 1,5% e 4,6%; il minimo giornaliero delle proteine osservato è l'83% dell'obiettivo. Le simulazioni comprendono 2.100 e 2.450 kcal, Esselunga e Tigros, il solo Lidl e il limite di 15 minuti per ogni pasto, con verifica delle quantità acquistate e delle confezioni.

Sul codice definitivo sono passati tutti i 1.312 test Elixir (685 + 627) con due database PostgreSQL isolati, i 15 test Python con fixture locali, il controllo di formattazione e `git diff --check`. La verifica non ha eseguito valutazioni del catalogo tramite modelli o chiamate OpenAI a pagamento.


## Secondo campione casuale

Il 26 dicembre 2026 si estraggono 20 schede dalle 2.821 esclusioni del riesame precedente con `random.Random(1529794289).sample(rows, 20)` sul CSV, senza filtri. Tutte superano le barriere preliminari di idoneità, ma la classificazione non identifica la forma. La combinazione di categorie specifiche, composizione e denominazioni lette da fonti pubbliche, applicata all'intero catalogo, permette di recuperare le 20 schede e altre sette simili. Il totale passa da 18.229 a 18.256 prodotti con pasto reale su 21.050 (86,73%), con 2.794 esclusioni residue e nessuna nuova sospensione. Tre nuovi prodotti appartengono al ruolo della frutta in conserva, tre alle bevande, due ciascuno ai biscotti, alle creme di balsamico, agli infusi, alle focacce, ai concentrati per bibita, alle alternative da grattugiare e agli impasti per pizza. Le restanti sette schede comprendono una barretta, cracker, gallette, cannella, farina, cicoria per moka e snack salato.

La denominazione e la confezione sono comprovate dalla [scheda Fiorentini delle mini gallette](https://irp.cdn-website.com/a4d2b345/files/uploaded/COD.8384%20SNICK%20SNACK%20VEGGIE%20MIX%2020g%20FIORENTINI_IT-EN_Rev.2%2011.02.2021.pdf), dalla [scheda Doriano per EAN](https://www.bell-italia.com/en/doria/doriano-crackers-salati-700gr-t00841701) e dal [catalogo Mlinotest](https://www.mlinotest.si/wp-content/uploads/2022/10/katalog-brez-glutena-slo.pdf#page=7). Le foto OFF permettono di identificare [Casado Cola](https://images.openfoodfacts.org/images/products/801/973/001/0670/front_fr.11.400.jpg), [SNACTION](https://images.openfoodfacts.org/images/products/801/622/536/5703/front_it.3.400.jpg), [farina integrale Fiorentini](https://images.openfoodfacts.org/images/products/800/288/500/1945/nutrition_it.7.400.jpg), [Gratta Zero](https://images.openfoodfacts.org/images/products/805/414/488/0129/front_it.3.400.jpg) e [cicoria Salomoni per moka](https://images.openfoodfacts.org/images/products/802/565/802/2213/front_it.24.400.jpg). Le denominazioni originali e le fonti della correzione sono registrate sulle schede. Le tre tabelle di Casado Cola, SNACTION e farina integrale sono registrate con la revisione OFF corrispondente. L'avviso di ingredienti assenti di SNACTION resta visibile; la confezione dichiara la compatibilità vegana e la porzione da 25 g. Il motore usa una barretta intera.

Il concentrato SodaStream ha una tabella per 100 ml tal quale da 280 kcal e 70 g di carboidrati, confermata per il codice specifico [8718692610729](https://www.e.leclerc/fp/concentre-saveur-citron-500ml-8718692610729). La precedente tabella OFF resta conservata sulla scheda. I concentrati con base tal quale esplicita possono entrare in uno spuntino con una dose misurata e acqua secondo la diluizione indicata sulla confezione. Per la cicoria Salomoni la foto conferma la macinatura per moka; la stima della bevanda usa il [riferimento USDA FNDDS Chicory beverage 2710487](https://fdc.nal.usda.gov/food-details/2710487/nutrients), espresso per 100 g della bevanda e approssimato a 100 ml. La tabella secca da 335 kcal/100 g e il peso della confezione di 250 g sono conservati. La resa rimane sconosciuta.

| Prodotto | EAN | Pasto verificato | Dose |
| --- | --- | --- | ---: |
| Ananas a fette al naturale | 8022780020513 | Dolce con bevanda di soia e frutta sgocciolata | 100 g |
| Fruit e Veg | 8013455900094 | Edamame e snack croccante | 20 g |
| Doria Doriano crackers con sale iodato - sacco 700 g Gardaland | 8000605820388 | Edamame e salatini | 25 g |
| Gran Pizza | 7613035382923 | Pizza al pomodoro e olive | 220 g |
| Preparato concentrato per bevanda al gusto limone | 8006063902901 | Bibita da diluire e gallette | 18 g |
| Veggie mix – mini gallette di patate con verdure | 8002885008340 | Gallette e bibita | 30 g |
| Crema all aceton balsamico Di Modena ijp | 8033210891702 | Insalata di tofu dorato e crostini al balsamico | 9 g |
| Casado Cola | 8019730010670 | Gallette e bibita | 180 ml |
| Concentrato per la preparazione di bibite al gusto Limone | 8718692610729 | Bibita da diluire e gallette | 18 ml |
| Mlinotest Glutenfree – biscotti doppi ripieni al limone | 3831001845652 | Biscotti e bevanda di soia | 32 g |
| Gratta Zero | 8054144880129 | Minestra di verdure con focaccia e grattugiato vegetale | 10 g |
| Skipper bevanda frutti di bosco zero | 7000334774182 | Gallette e bibita | 180 g |
| SNACTION – barretta di frolla al cacao farcita con cioccolato | 8016225365703 | Barretta e frutta fresca | 25 g |
| Bio farina integrale di grano tenero | 8002885001945 | Tortino morbido alla banana e cacao con eritritolo | 64 g |
| Canela molida | 4056489487364 | Porridge alla banana e cannella | 1 g |
| The | 8001840340396 | Infuso e biscotti | 260 ml |
| Palmiers | 8010247011204 | Biscotti e bevanda di soia | 32 g |
| Cicoria biologica macinata per moka | 8025658022213 | Cicoria e fette biscottate con confettura | 52 ml |
| Balsamoco creme | 2003020035364 | Insalata di tofu dorato e crostini al balsamico | 9 g |
| Crescia con rosmarino | 8055687420063 | Focaccia con burger vegetale e porri | 75 g |

Sono stati generati 49 pasti reali, 27 per nuovi recuperi e 22 per prodotti già utilizzabili che hanno ora le istruzioni di sgocciolamento corrette. Le altre 18.207 prove esistenti sono state ricontrollate rispetto ai ruoli e ai prodotti idonei. Le otto simulazioni settimanali hanno prodotto 224 pasti e 14 piatti principali diversi su 14 in ogni settimana, uno scostamento energetico settimanale fra 0,1% e 0,9%, uno scostamento del giorno più distante fra 2,1% e 3,5% e un minimo giornaliero delle proteine pari all'88% dell'obiettivo.

Sul codice e sulle schede definitive sono passati tutti i 1.314 test Elixir (685 + 629) con database PostgreSQL distinti, i 15 test Python con fixture locali, il controllo di formattazione e `git diff --check`. Nessuna valutazione del catalogo tramite modelli o chiamata OpenAI a pagamento è stata eseguita.


## Riesame con priorità ai supermercati

Il 26 dicembre 2026 il CSV di partenza contiene 2.794 esclusioni, di cui 697 con una catena specifica. Le etichette generiche «Base» e «Altro» non contano come associazioni a un supermercato; sono comunque considerate come possibili analoghi gastronomici. Anche le associazioni aggiuntive sono considerate attraverso `Stores.outlets/1`. Delle 697 schede, 612 superano già le barriere preliminari, 72 sono bevande alcoliche (18 anche con problemi nutrizionali), 8 hanno una tabella da riconciliare, 3 richiedono conferma di identità, una ha un conflitto vegano e una una lista incompleta.

| Insieme | Totale | Utilizzabili prima | Utilizzabili dopo | Recuperi |
| --- | ---: | ---: | ---: | ---: |
| Prodotti con supermercato associato | 8.382 | 7.685 | 7.802 | 117 |
| Altri prodotti | 12.668 | 10.571 | 10.593 | 22 |
| Intero catalogo | 21.050 | 18.256 | 18.395 | 139 |

Il recupero riguarda il 16,79% delle esclusioni con una catena associata. Ne rimangono 580; complessivamente ne rimangono 2.655. Le 117 nuove prove con catena vincolante comprendono Carrefour (92), Lidl (5), Esselunga (5), Coop (4), Conad (3), Despar (3), Tigros (2), Eurospin, In’s e Unes (una ciascuna). I restanti 22 prodotti recuperati seguono le stesse regole generali. Nessun prodotto precedentemente idoneo perde il suo ruolo utilizzabile; sei ricevono una classificazione più precisa, compresi tre mix salati, una pastina, una bevanda al cacao e una zuppa surgelata.

Le liste contenenti soltanto avvisi di tracce delle paste di semola e delle farine vengono completate solo dopo un riscontro pubblico della variante. Fra le fonti si trovano le schede ufficiali di [De Cecco Puntalette](https://shop.dececco.com/it-it/prodotto/pasta-di-semola-di-grano-duro-puntalette-n-73-de-cecco), [La Molisana Scialatielli](https://www.lamolisana.it/pasta/109-scialatielli-speciali/), [Barilla farina integrale](https://www.barilla.com/it-it/prodotti/farine-e-cereali/farine/farina-integrale-di-grano-tenero), [Molino Chiavazza farina 00](https://www.molinochiavazza.it/prodotto/farina-00/) e la [scheda distributore per Caputo Pizzeria](https://eurousa.com/products/caputo-00-pizza-flour/?print=pdf). Il testo originale e la fonte dell'ingrediente completato rimangono sulle schede. Le dichiarazioni del produttore sulla [Tenerotta Valsoia](https://www.valsoia.it/prodotti/formaggi-vegetali/la-tenerotta/) confermano la forma di crema vegetale. Per il [Dialbrodo Classico](https://www.dialbrodo.com/prodotto/classico/) la [scheda tecnica](https://www.dialbrodo.com/wp-content/uploads/2021/07/ALL_00000e_STP_IT_DBC-150g.pdf) precisa 4 g di granulare ogni 250 ml d'acqua; la conversione dalla tabella del brodo pronto a quella della miscela secca è dichiarata come stima, e la tabella originale è conservata. Le schede troncate e i prodotti che chiedono conferma di variante rimangono manuali.

Le regole distinguono le farine dai formati di pastina, le foglie fresche dalle conserve, la frutta secca dai mix da aperitivo salati, le bevande vegetali fermentate o al cacao dagli integratori, le zuppe da cuocere e la pasta surgelata già condita. Le preparazioni pronte e già condite di cereali e pasta possono essere completate con proteine, verdure e piccole guarnizioni coerenti. Per evitare un secondo sugo si applica lo stesso controllo gastronomico durante generazione e sostituzione delle parti del piatto. Gli ingredienti esplicitamente animali, i conflitti di identità e le tabelle inconciliabili continuano a impedire l'abilitazione.

| Prodotto | Supermercato vincolante | Pasto verificato | Dose |
| --- | --- | --- | ---: |
| De Cecco Puntalette n°73 500 g | Carrefour | Pastina in brodo con cannellini | 70 g |
| Carrefour Bio Farina di Farro 500 g | Carrefour | Crespelle salate con hummus e pomodoro | 53 g |
| Carrefour Pennette alla Arrabbiata Surgelate 300 g | Carrefour | Pasta pronta da scaldare con olive | 200 g |
| Bonduelle Carta delle Insalate Ricetta Olive 140 g | Carrefour | Panino con burger vegetale e insalata | 93 g |
| High Protein Sojamilch Schoko-Geschmack | Lidl | Biscotti e bevanda vegetale al cacao | 250 ml |
| Crema di verdure con zucca e castagne | Esselunga | Zuppa pronta con pane e pesto di pistacchio | 345 g |
| Yosoi bianco cremoso | Despar | Dolce lievitato con yogurt e arancia | 166 g |
| Spaghetti di soia | Coop | Spaghetti di soia con verdure, tofu e finocchi | 250 g |
| Composto di pesche | Unes | Orzo e fette biscottate con confettura | 30 g |
| Dialbrodo Insaporitore Granulare Classico 200 g | Carrefour | Minestra di pastina e legumi | 3 g |
| Cappero di Pantelleria IGP | Conad | Pasta al sugo di olive e capperi | 9 g |
| La tenerotta | Carrefour | Piadina con crema vegetale e insalata | 66 g |
| Vegetal tabulè mediterraneo | Carrefour | Tabulè mediterraneo, tofu affumicato e cavolo cappuccio | 270 g |
| Verdurì | Coop | Minestra da cuocere con pane in padella e hummus di ceci alle erbe | 533 g |
| Ventura BBMix Proteico 150 g | Carrefour | Yogurt alla frutta con mix di frutta secca | 25 g |
| Zenzero macinato | Coop | Legumi speziati su pane caldo | 1 g |

Lo script `verify_off.exs` accetta `--strict-store`, seleziona schede associate a una catena reale e prepara una cucina sintetica con il vincolo esclusivo. La verifica controlla anche che tutti gli altri ingredienti del pasto siano ammessi da quel supermercato. Sono state rigenerate 145 prove individuali, 139 per i recuperi e sei per le schede precedentemente idonee con ruolo corretto. Le altre 18.250 prove già generate sono state ricontrollate rispetto ai ruoli e all’idoneità dei loro ingredienti. Tutte le 117 schede con supermercato associato hanno una prova di pasto con la catena vincolante.

Le otto simulazioni settimanali hanno prodotto 224 pasti, con 13–14 piatti principali diversi su 14 in ogni settimana. Lo scostamento energetico settimanale è compreso fra 0,2% e 1,5%, quello del giorno più distante fra 1,4% e 3,2%; il minimo giornaliero delle proteine osservato è l'87% dell'obiettivo. Sono compresi i profili da 2.100 e 2.450 kcal, Esselunga e Tigros, il solo Lidl e il limite di 15 minuti per pasto. Le quantità acquistate, le confezioni e i tempi sono stati verificati.

Fra le 580 esclusioni con catena associata, le cause prioritarie più frequenti sono funzione gastronomica (128), stato o resa (98), bevanda o diluizione (91), bevanda alcolica (72), condimento (67), base o cottura (39) e preparato senza formula (37).

Sul codice definitivo sono passati tutti i 1.317 test Elixir (685 + 632) con database PostgreSQL isolati, i 15 test Python con fixture locali, il controllo di formattazione e `git diff --check`. Non sono state eseguite valutazioni del catalogo tramite modelli o chiamate OpenAI a pagamento.

## Quarto riesame del catalogo

Il 26 dicembre 2026 è stato riesaminato un campione di 25 schede fra le 580 escluse con supermercato associato, seguito dall’applicazione delle regole generali alle 21.050 schede. Le prove precedenti e quelle della revisione usano la stessa versione dei dati, con tre correzioni documentate alle schede esistenti.

| Gruppo | Schede | Prima | Dopo | Recuperate |
| --- | ---: | ---: | ---: | ---: |
| Con supermercato associato | 8.382 | 7.802 | 7.849 | 47 |
| Altre schede | 12.668 | 10.593 | 10.602 | 9 |
| Totale | 21.050 | 18.395 | 18.451 | 56 |

Il recupero riguarda l’8,10% delle esclusioni con catena associata e il 2,11% delle esclusioni complessive. Delle 47 prove con supermercato vincolante, 37 riguardano Carrefour, quattro Lidl, due Coop e una ciascuna Conad, Eurospin, Pam e Todis. Le 56 schede comprendono 34 prodotti del lotto Carrefour, 16 del catalogo precedente e sei del lotto nuovo. Restano 2.599 esclusioni, di cui 533 associate a una catena.

Le bevande pronte con succhi o puree di frutta e le bibite isotoniche con elettroliti ricevono una funzione gastronomica quando confezione e composizione indicano una bevanda da servire. Restano applicati i controlli su alcol, stimolanti, supplementi, ingredienti animali e dati nutrizionali. La miscela secca per [zuppa di legumi e miglio](https://www.pedon.it/prodotti/legumi-e-miglio/) e quella per [risotto di cereali con semi di zucca](https://www.pedon.it/prodotti/mix-di-chicchi/) usano preparazioni differenti. Le [lasagne Golfera da 250 g](https://www.carrefour.it/p/golfera-ben-fatto-lasagne-al-ragu-vegetale-250-g/8008481809824.html) si scaldano al microonde secondo etichetta e possono essere accompagnate da verdure e tofu. La [farinata Zanini](https://www.zaninialimentare.com/prodotto/farinata-surgelata-in-teglia/) è un piatto surgelato da scaldare in forno. La trascrizione OFF delle patate Todis riportava anche istruzioni di cottura e riciclo; la lista ingredienti è stata isolata dal testo. Per la quinoa D’Amico si conservano i 42 kcal per 100 g sgocciolati e la confezione netta da 400 g, con 240 g utilizzabili, in base alla [scheda nutrizionale del rivenditore](https://www.spesasicura.com/product/details/42796?provenienza=fromReparto) e al [catalogo D’Amico, p. 47](https://naturalifood.com/wp-content/uploads/2020/01/DAMICO_catalogo_retail.pdf#page=47).

| Prodotto | Supermercato | Pasto verificato | Dose |
| --- | --- | --- | ---: |
| Yoga Zero Multi Frutti Rossi | Carrefour | Cracker salati e bibita | 180 ml |
| Ponti DolceAgro il Delicato | Carrefour | Insalata di legumi con vinaigrette | 6 ml |
| Spaghettata Italiana | Eurospin | Legumi speziati su pane caldo | 1 g |
| Erdbeeren | Lidl | Dolce lievitato con crema di yogurt e frutti di bosco | 110 g |
| Pedon Legumi e Miglio | Carrefour | Zuppa con crostini dorati | 90 g |
| Pedon Mix di Chicchi | Carrefour | Risotto con legumi mantecati | 100 g |
| Golfera Lasagne al Ragù Vegetale | Carrefour | Lasagne al ragù vegetale, tofu e cavolo cappuccio | 250 g |
| Zanini Farinata della Spezia | Coop | Farinata di ceci, tofu e cavolo cappuccio | 160 g |
| Quinoa D’Amico | Pam | Tofu con cavolo nero, legumi cotti e quinoa sgocciolata | 240 g |
| Patate a spicchi con buccia | Todis | Ragù di legumi con verdure miste e patate da forno | 305 g |
| Fantasia di Risi per Insalate | Carrefour | Tofu con broccoli e riso integrale | 70 g |

La verifica individuale ha generato pasti per tutte le 56 schede recuperate e rigenerato le 22 prove con descrizioni delle bibite più precise. Le altre 18.373 prove precedenti sono state ricontrollate rispetto ai ruoli e ai prodotti idonei. Per 47 recuperi è stata generata una prova con il supermercato vincolante, controllando tutti gli ingredienti. Nessun prodotto precedentemente idoneo ha perso il ruolo utilizzabile. Le otto simulazioni settimanali hanno prodotto 224 pasti, con 13–14 piatti principali diversi su 14, scostamento energetico settimanale fra 0,2% e 1,1%, massimo giornaliero fra 1,4% e 3,6% e minimo proteico giornaliero del 91% dell’obiettivo.

Fra le 533 esclusioni associate a una catena, le cause prioritarie più frequenti sono funzione gastronomica (121), stato o resa (96), bevanda alcolica (72), condimento (67), bevanda o diluizione (60), preparato senza formula (36) e base o cottura (35). Ogni scheda conserva la motivazione e la possibile soluzione nel CSV di riesame.

La suite Elixir ha eseguito 1.318 test in due partizioni (685 + 633). Sono emerse due asserzioni: il peso sgocciolato documentato e il riuso che poteva scegliere un alimento equivalente nel catalogo ampliato. Le due verifiche sono state corrette e ripetute con esito positivo. La suite mirata alle ricette, agli schemi e alle forme è passata (58 test) anche dopo la correzione delle istruzioni per i piatti pronti. I 15 test Python utilizzano fixture locali. Nessuna valutazione Qwen o chiamata OpenAI a pagamento è stata eseguita.

## Quinto riesame del catalogo

Il 26 dicembre 2026 tre passaggi di classificazione, verifica delle etichette e ampliamento delle ricette hanno interessato le 533 schede rimanenti con supermercato associato e i prodotti analoghi di tutto il catalogo.

| Gruppo | Schede | Prima | Dopo | Recuperate |
| --- | ---: | ---: | ---: | ---: |
| Con supermercato associato | 8.382 | 7.849 | 7.947 | 98 |
| Altre schede | 12.668 | 10.602 | 10.614 | 12 |
| Totale | 21.050 | 18.451 | 18.561 | 110 |

Le prove con catena vincolante comprendono Carrefour (68), Esselunga (9), Lidl (7), Coop (6), Eurospin (3), Conad, Bennet, Todis, Iperal e Prix (una ciascuna). I recuperi comprendono 50 schede del lotto Carrefour, 39 del catalogo precedente e 21 del lotto nuovo. Restano 2.489 esclusioni, di cui 435 con supermercato associato; le cause prioritarie più frequenti sono stato o resa (76), funzione gastronomica (75), bevanda alcolica (72), bevanda o diluizione (60), condimento (49), preparato senza formula (31) e base o cottura (26). Nessuna scheda prima utilizzabile perde l’idoneità. Tre zuccheri prima trattati come sciroppo hanno ricevuto la funzione di zucchero; la ricetta e la dose sono state rigenerate.

Le nuove regole riconoscono olive in salamoia, ortaggi e funghi sott’olio solo con base sgocciolata registrata, mix di frutta a guscio, verdure cotte, snacks di cereali e patate, condimenti piccanti, frutta candita, prodotti di soia e puree di sola frutta. Le puree destinate ai bambini entrano soltanto quando il pannello effettivo è di frutta e ingredienti compatibili con la preparazione, mantenendo esclusi i latti formulati e i pasti infantili. Le verdure cotte sono identificate anche tramite le schede ufficiali [Coop rape rosse](https://coop.it/il-prodotto-coop/coop/verdura/alimenti-freschi/verdura-preparata/rape-rosse-100-italiane-cotte) e [Santambrogio barbabietole](https://www.fllisantambrogiosrl.it/schede/scheda_barbabietole.pdf#page=1).

Il porridge con zucchero e la focaccina lievitata rendono utilizzabili ingredienti in piccola dose, con farina di frumento, zucchero e lievito proporzionati. Il [lievito secco Coop](https://www.coop.it/il-prodotto-coop/dosa/dolci-caramelle-e-pasticceria/alimentari-confezionati/preparati-dolci-33) richiede 10 g per 500–1.000 g di farina e la [pasta madre Paneangeli](https://www.spesasicura.com/product/details/20223) contiene anche lievito disidratato. Le preparazioni in padella rispettano la lievitazione, con 18 minuti attivi e 110 totali. Le [sfoglie di riso Lien Ying](https://www.carrefour.it/p/lien-ying-asia-spirit-reispapier-9-pezzi-50-g/4013200880040.html) si idratano prima di avvolgere il ripieno, con nove fogli per 50 g. Per i [ramen classici Suzi Wan](https://www.carrefour.it/p/suzi-wan-noodles-ramen-classici-2-x-150-g/4002359018855.html) si usa una busta da 150 g; le varianti con salsa hanno porzioni da 160 g. Gli [involtini freschi Mulan](https://www.carrefour.it/p/mulan-mini-involtini-veggie-160-g/8053369401744.html) conservano la richiesta di cottura. Gli abbinamenti manuali per le bietole e gli anelli di cipolla panati sono disponibili anche senza servizio AI. I nuovi ruoli sono inclusi nella generazione di ricette, nelle porzioni e in FoodProfile.

| Prodotto | Supermercato | Pasto verificato | Dose |
| --- | --- | --- | ---: |
| Lien Ying Carta di Riso | Carrefour | Involtini freschi di carta di riso con tofu e verdure | 39 g |
| Suzi Wan Ramen classici | Carrefour | Noodles saltati con tofu e carote | 150 g |
| Suzi Wan Ramen Curry Giallo | Carrefour | Noodles precotti con salsa e semi di zucca | 160 g |
| PANEANGELI Pasta madre disidratata con lievito | Carrefour | Focaccina lievitata con hummus e pomodoro | 6 g |
| Lievito di birra disidratato | Coop | Focaccina lievitata con hummus di ceci alle erbe e pomodoro | 1 g |
| Omogeneizzato mela | Esselunga | Frutta frullata con frutta a guscio | 120 g |
| Mango in pezzi | Carrefour | Porridge con mango | 120 g |
| Cocco Bello Pocket | Carrefour | Yogurt alla frutta con cereali e granella | 12 g |

Sono state rigenerate 118 prove individuali, 110 per i recuperi e otto per prodotti già utilizzabili o ricette con ruoli aggiornati. Le altre 18.443 prove sono state ricontrollate rispetto ai ruoli e ai prodotti idonei. Tutte le 98 schede con supermercato associato hanno una prova di pasto con la catena vincolante. Le otto simulazioni finali generano 224 pasti, con 13–14 piatti principali diversi su 14, scostamento energetico settimanale fra 0,1% e 0,9%, massimo giornaliero fra 1,5% e 4,6% e minimo proteico giornaliero pari al 90% dell’obiettivo.

La suite Elixir ha eseguito 1.319 test (685 + 634). Le cinque regressioni segnalate sono state affrontate completando i nuovi ruoli nella generazione, gli abbinamenti manuali e la fixture che esclude tutti i prodotti di finocchio. Le 36 verifiche mirate sul codice corretto sono passate. Sono passati anche i 15 test Python. Le prove sono eseguite su database locali con risposte AI simulate; nessuna valutazione Qwen o richiesta OpenAI a pagamento.

## Sesto riesame del catalogo

Il 26 dicembre 2026 è stato riesaminato il gruppo di 435 schede escluse con supermercato associato, applicando le regole risultanti anche al resto del catalogo.

| Gruppo | Schede | Prima | Dopo | Recuperate |
| --- | ---: | ---: | ---: | ---: |
| Con supermercato associato | 8.382 | 7.947 | 8.024 | 77 |
| Altre schede | 12.668 | 10.614 | 10.626 | 12 |
| Totale | 21.050 | 18.561 | 18.650 | 89 |

Sono state recuperate il 17,70% delle esclusioni con catena associata e il 3,58% delle esclusioni complessive del passaggio precedente. I recuperi comprendono 49 schede del lotto Carrefour, 32 del catalogo precedente e otto del lotto nuovo. Le 77 prove di catena riguardano Carrefour (54), Coop (6), Conad (4), Esselunga (3), Aldi, Lidl, In’s, Bennet, Crai, Eurospin, Todis, Dpiù, Famila e NaturaSì (una ciascuna). Restano 2.400 esclusioni, di cui 358 con supermercato associato. Le cause principali fra queste ultime sono stato o resa (66), funzione gastronomica (57), bevanda alcolica con o senza un problema nutrizionale (72), condimento (43), bevanda o diluizione (31), preparato senza formula (23), base o cottura (20). Il CSV completo mantiene anche le motivazioni sovrapposte.

La verifica delle etichette distingue il peso edibile delle noci con guscio dalla confezione acquistata, il peso della frutta insieme allo sciroppo dalla parte sgocciolata, e il preparato secco dalla bevanda ottenuta. I datterini [Mutti da 2 × 220 g](https://www.carrefour.it/p/mutti-pomodorini-datterini-2-x-220-g/8005110550515.html) mantengono le singole lattine. Lo sciroppo [Fabbri al latte di mandorla](https://www.carrefour.it/p/fabbri-sciroppo-latte-di-mandorla-560-ml/8001780150031.html) è dosato prima della diluizione. Per l'orzo tostato macinato si conserva il pannello secco e si usa una stima dichiarata da USDA della bevanda filtrata, come per il caffè. La bevanda [La Gioiosa 0%](https://www.alkoshop.sk/product/syteny-napoj-la-gioiosa-alcohol-free-vegan-00-075l/) ha confezione da 750 ml e valori per 100 ml, con la precedente unità registrata. Le bevande di malto dichiarate 0,0% ricevono un ruolo da spuntino solo in presenza di composizione compatibile e senza barriere; gli alcolici restano esclusi.

I preparati di [farina e lievito Chiavazza](https://www.molinochiavazza.it/prodotto/miscela-farina-lievito/) e [falafel Luxor](https://www.carrefour.it/p/luxor-falafel-preparato-per-bocconcini-vegetariani-150-g/8896860365579.html) vengono cucinati con le rispettive procedure. Le farine di cocco o di zigolo dolce entrano nel porridge con i fiocchi di avena o altri fiocchi di cereali. Il mais da popcorn richiede cottura e i lecca-lecca per cui è indicata la pezzatura conservano la porzione intera. I prodotti da soffritto interi vengono tritati prima della cottura; il cambio di ortaggio aromatico non duplica i titoli delle tecniche esistenti.

| Prodotto | Supermercato | Pasto verificato | Dose |
| --- | --- | --- | ---: |
| Alce Nero Brodo vegetale granulare | Coop | Minestra di pastina e legumi | 3 g |
| Fabbri Sciroppo latte di mandorla | Carrefour | Bibita da diluire e cracker salati | 11 ml |
| Luxor preparato per falafel | Carrefour | Dischi vegetali con pane e pomodori | 84 g |
| Select Poppy Mais per popcorn | Conad | Popcorn in pentola | 30 g |
| Frutta Oro Ananas allo sciroppo | Carrefour | Frullato di frutta allo sciroppo con avena e proteine vegetali | 141 g |
| Chupa Chups Melody Pops | Carrefour | Banana e lecca lecca | 15 g |
| Molino Chiavazza Miscela di farina e lievito | Carrefour | Pancake con crema di marroni | 80 g |
| La Gioiosa Bevanda frizzante 0% | Bennet | Snack croccante e bibita | 180 ml |
| Scalogno bio | Esselunga | Fusilli senza glutine al ragù di tofu | 55 g |
| Farina di chufa | NaturaSì | Porridge cremoso con banana | 14 g |

Sono state rigenerate 101 prove individuali, di cui 89 per nuovi recuperi e dodici per prodotti già utilizzabili interessati dalle modifiche. Le altre 18.549 prove precedenti sono state ricontrollate rispetto ai ruoli e ai prodotti idonei. Tutte le 77 schede con supermercato associato hanno una prova di pasto con la catena vincolante. Il controllo degli abbinamenti manuali non segnala famiglie mancanti. Nella settimana il costo morbido del sale inizia al 120% del riferimento giornaliero e ha un peso più alto, così gli altri pasti possono compensare quelli salati. Le otto simulazioni finali generano 224 pasti, con 12–14 piatti principali diversi su 14, scostamento energetico settimanale fra 0,2% e 1,1%, massimo giornaliero fra 2,5% e 5,4% e minimo proteico giornaliero pari all'83% dell'obiettivo.

La suite completa ha eseguito 1.320 test Elixir (685 + 635), con una verifica del sale da correggere dopo la deduplicazione delle tecniche e la correzione della provenienza dell’unità. Le verifiche mirate sul ranking del sale e sul tempo effettivo registrato sono passate dopo le ultime modifiche; i 15 test Python con fixture locali sono passati. Nessuna valutazione Qwen o chiamata OpenAI a pagamento.

## Settimo riesame del catalogo

Il 26 dicembre 2026 l'analisi di ulteriori 358 esclusioni con catena associata ha portato ai risultati seguenti sull'intero catalogo.

| Gruppo | Schede | Prima | Dopo | Recuperate |
| --- | ---: | ---: | ---: | ---: |
| Con supermercato associato | 8.382 | 8.024 | 8.065 | 41 |
| Altre schede | 12.668 | 10.626 | 10.626 | 0 |
| Totale | 21.050 | 18.650 | 18.691 | 41 |

I 41 recuperi comprendono nove schede del lotto Carrefour, 14 del catalogo precedente e 18 del lotto nuovo. Tutti hanno una prova con la catena vincolante, distribuita fra Carrefour (14), Esselunga (6), Eurospin (6), Conad (4), Coop (3), Lidl (2), Aldi, Despar, Pam, Iperal, MD e Dpiù (una ciascuna). Restano 2.359 esclusioni, di cui 317 associate a una catena. Le cause principali fra queste ultime sono bevanda alcolica con o senza un problema nutrizionale (72), stato o resa (56), funzione gastronomica (54), condimento (35), bevanda o diluizione (31) e preparato senza formula (23).

Le trascrizioni OFF di riso integrale, orzo perlato e bulgur con quinoa includevano istruzioni dentro la lista ingredienti. Sono state separate conservando il testo originario. Il riso Ribe richiede circa 50 minuti, l’orzo perlato 30–35 minuti, il bulgur e la quinoa 10 minuti. Le miscele secche con verdure vengono reidratate in pentola; il [bulgur ai carciofi Cerreto](https://www.alimentando.info/cerreto-amanti-del-biologico-presenta-le-bonta-in-5-minuti/) è da preparare con acqua. Le zuppe con seitan ricevono il ruolo della preparazione composta. L’insalata mediterranea con mais e olive è riconosciuta dalla lista ingredienti e dalla categoria di insalata preparata.

La [scheda Carrefour dell’orzo macinato](https://www.carrefour.it/p/carrefour-classic-orzo-macinato-500-g/8012666013548.html) conferma che il prodotto richiede filtraggio, anche se la categoria OFF riportava orzo solubile. Per Karisma MD [la denominazione associata all'EAN](https://nofruttosio.wordpress.com/md/) conferma invece l'orzo solubile da 200 g. Per l'infuso di menta piperita e l'orzo filtrato vengono conservati i pannelli secchi e dichiarate le stime USDA della bevanda pronta. La [pasta madre Esselunga disidratata con lievito](https://spesaonline.esselunga.it/commerce/nav/supermercato/store/prodotto/177050/esselunga-pasta-madre-disidratata-con-lievito-4-x-125-g) ha quattro buste da 12,5 g e dose del 5% rispetto alla farina; la focaccina ora prevede 140 minuti totali per la lievitazione e la cottura. L'[alternativa vegetale Veggarella](https://www.carrefour.it/p/io-veg-veggarella-a-base-di-mandorle-125-g/8052745709047.html) si può sbriciolare nella piadina. Sono riconosciuti anche gli snack di edamame tostato, i croccanti di sesamo e arachidi e le cialde di riso rivestite di cioccolato.

| Prodotto | Supermercato | Pasto verificato | Dose |
| --- | --- | --- | ---: |
| Edamame tostati e salati | Lidl | Soia edamame tostata e banana | 35 g |
| Riso integrale Ribe | Despar | Tofu con broccoli e riso integrale | 70 g |
| Orzo perlato | Eurospin | Secondo vegetale a pezzi con piselli e cereali | 55 g |
| Bulgur ai carciofi | Pam | Legumi in umido con spinaci e bulgur ai carciofi | 90 g |
| Grano cotto Carrefour | Carrefour | Ragù di legumi con verdure pastellate e grano cotto | 290 g |
| Minestrone di cannellini e seitan | Coop | Minestra di verdure con legumi e seitan con friselle e hummus | 300 g |
| Orzo macinato Carrefour | Carrefour | Orzo e fette biscottate con crema di marroni | 28 ml |
| Karisma Orzo solubile | MD | Tazza calda con biscotti | 5 g |
| Pasta madre disidratata | Esselunga | Focaccina lievitata con hummus e pomodoro | 5 g |
| Girasoli fave e friarielli | Aldi | Pasta ripiena di verdure al ragù di legumi con porri | 125 g |

Sono state rigenerate 43 prove individuali, 41 nuove più due con la dose della pasta madre aggiornata. Le altre 18.648 prove già generate sono state ricontrollate rispetto ai ruoli e ai prodotti idonei. Nessun prodotto precedentemente utilizzabile ha perso il ruolo. Tutte le 41 prove con catena esclusiva sono riuscite e gli abbinamenti manuali risultano completi.

La regressione sui voti è stata corretta impedendo di riproporre un piatto composto votato una stella aggiungendo semplicemente un contorno o una guarnizione. Resta valida la preferenza positiva più specifica su un piatto modificato. La prova della pausa verifica anche la ricerca dello stesso ortaggio prima e dopo la scadenza, quando la scelta del piano settimanale dipende da altri fattori. Le otto simulazioni definitive generano 224 pasti, con 13–14 piatti principali diversi su 14, scostamento energetico settimanale fra 0,3% e 1,3%, massimo giornaliero fra 1,1% e 3,9%, minimo delle proteine giornaliere pari all'88% dell'obiettivo.

La suite Elixir ha eseguito 1.321 test (685 + 636). Dopo le correzioni sono passati tutti i 685 della prima partizione e i test mirati relativi alla pausa, dopo aver verificato la sua effettiva scadenza nella ricerca del pasto. I 15 test Python con fixture locali sono passati. Nessuna valutazione Qwen o chiamata OpenAI a pagamento.

## Ottavo riesame del catalogo

Il 26 dicembre 2026 sono state recuperate altre 18 delle 2.359 esclusioni residue.

| Gruppo | Schede | Prima | Dopo | Recuperate |
| --- | ---: | ---: | ---: | ---: |
| Con supermercato associato | 8.382 | 8.065 | 8.080 | 15 |
| Altre schede | 12.668 | 10.626 | 10.629 | 3 |
| Totale | 21.050 | 18.691 | 18.709 | 18 |

I recuperi sono due del lotto Carrefour, 13 del catalogo precedente e tre del lotto nuovo. Le 15 prove con catena esclusiva riguardano Esselunga (4), Lidl (3), Carrefour (3), Coop, Crai, Conad, Despar e Tigros (una ciascuna). Restano 2.341 esclusioni, di cui 302 con catena associata. Sono 72 le bevande alcoliche con o senza un problema nutrizionale, 53 i casi con stato o resa ancora da verificare, 53 quelli con funzione gastronomica da definire, 33 i condimenti, 31 le bevande o diluizioni e 23 i preparati senza formula.

Per le [patatine San Carlo 1936](https://www.carrefour.it/p/san-carlo-1936-150-g/8003130142260.html), il pannello del rivenditore conferma la composizione e la porzione da 25 g. Per il [sugo al basilico Barilla](https://agatrade.pl/en/barilla-tomato-sauce-with-basil-400-g/) il codice, la lista ingredienti e i valori coincidono con la scheda del distributore. Il [Tostarelli Boscopan](https://www.foodfactor.net/produits/8005480214406/tostarelli.php) recupera la lista italiana. Il mango fresco già preparato viene verificato tramite la [scheda del rivenditore Fresco Senso](https://www.spesaonline.unes.it/u2/Frutta-e-verdura/Frutta-fresca/Altra-frutta/Frescosenso-Mango-a-Listarelle-e-Lime-150-g/p/83769). Si traduce la denominazione delle banane essiccate e delle [patatine Limopepe](https://www.primo-prezzo.it/drogheria-alimentare/fuori-pasto-salati/ortaggi/salati-preziosi-patatina-limopepe-gr-110.html), conservando la trascrizione originale. L’olio di cocco [SPAR Natur*pur](https://www.spar.at/produktwelt/spar-natur-pur-bio-kokosoel-nativ-p2020001462278) ha la quantità di vendita e la tabella espresse in millilitri; la revisione OFF precedente e la fonte dell'unità rimangono documentate. La [salsa Kikkoman con sale ridotto](https://www.kikkoman.it/prodotti/detail/salsa-di-soia-a-fermentazione-naturale-a-tasso-ridotto-di-sale) usa ora il pannello attuale del produttore con marchio V, mantenendo quello precedentemente registrato dal rivenditore.

Il caffè solubile «per latte» ha un'unica sostanza alimentare nella lista ingredienti e può essere sciolto nella bevanda vegetale. Le caramelle senza zuccheri con isomalto o maltitolo ricevono una dose di riferimento di 4 g e un massimo di 8 g nelle ricette inventate. La verifica energetica utilizza il fattore per i polioli previsto dall'allegato XIV del regolamento UE 1169/2011 senza registrare i grammi di polioli quando non sono dichiarati. Le preparazioni conservano le avvertenze del prodotto relative a un consumo eccessivo.

| Prodotto | Supermercato | Pasto verificato | Dose |
| --- | --- | --- | ---: |
| San Carlo Patatine 1936 | Coop | Lupini e snack croccante | 25 g |
| Barilla Sugo Basilico | Esselunga | Tempeh con verdure miste, purè e sugo al basilico | 133 g |
| Caramelle ripiene agli agrumi | Crai | Banana e caramelle senza zucchero | 3 g |
| Caramelle Golia alle erbe | Conad | Banana e caramelle senza zucchero | 3 g |
| Mango pronto a listarelle | Carrefour | Frullato di mango con avena e proteine vegetali | 150 g |
| Vemondo Dip di ceci e pomodori | Lidl | Patate al forno con tofu e salsa a parte | 13 g |
| Esselunga Caffè solubile per latte | Esselunga | Tazza calda con biscotti | 5 g |
| SPAR Olio di cocco | Despar | Legumi cotti e cavolo nero con pane integrale | 10 ml |
| Kikkoman Salsa di soia con sale ridotto | Tigros | Tofu con piselli e basmati | 10 ml |

Sono state rigenerate 23 prove individuali, 18 per i nuovi recuperi e cinque per sughi già utilizzabili la cui forma gastronomica è stata precisata. Le altre 18.686 prove sono state ricontrollate rispetto ai ruoli e ai prodotti idonei. Tutte le 15 prove con supermercato esclusivo sono riuscite e nessun prodotto già idoneo ha perso il ruolo. Le otto simulazioni definitive generano 224 pasti, con 13–14 piatti principali diversi su 14, scostamento energetico settimanale fra 0,0% e 0,8%, massimo giornaliero fra 0,9% e 4,3% e minimo delle proteine giornaliere pari al 90% dell'obiettivo.

I quattro riesami dal quinto all'ottavo hanno recuperato complessivamente 258 prodotti, 231 con prova di catena vincolante. Il controllo di qualità della settimana usa più passi di ricerca per il catalogo ampliato, conservando le soglie nutrizionali e di prodotto acquistato.
## Integrazione con master

Il 26 dicembre 2026 la revisione è stata integrata con `origin/master` (`ed27de7`). Le 21 nuove voci generiche di frutta e verdura comprendono 17 prodotti con pasto verificato e quattro ancora manuali. Tutte le 258 prove dei recuperi sono state rigenerate sul codice integrato, oltre alle 21 nuove voci e alle 231 prove con supermercato vincolante. Il totale è di 18.726 prodotti con pasto su 21.071 (88,87%), di cui 8.080 su 8.382 con supermercato associato. Nessuno dei prodotti precedentemente utilizzabili ha perso il ruolo.

La suite integrata ha superato 1.369 test Elixir, ripartiti nei 134 file di test (604 + 765), e 15 test Python. Otto simulazioni hanno generato 224 pasti, con 13–14 piatti principali diversi su 14, scostamento energetico settimanale fra 0,1% e 1,1%, massimo giornaliero del 4,5% e minimo delle proteine giornaliere pari al 90% dell’obiettivo.

## Nono riesame del catalogo

Cinque ulteriori esclusioni sono state recuperate il 26 dicembre 2026, portando il totale a 18.731 prodotti con pasto su 21.071 e 8.081 su 8.382 con negozio associato. Quattro riguardano il nuovo fresco generico di master, una la variante Santa Maria [Taco Shells 12 pezzi](https://www.santamariaworld.com/en-mt/all-products/taco-shells-12-pack/) da 135 g, con [scheda tecnica associata all’EAN](https://cdn.metro-group.com/nl/nl_fir_371097001001_nl.pdf). Il generatore usa quattro gusci, 45 g, come base del pasto anche con il solo Carrefour.

La prova delle castagne prevede 95 g di parte edibile da lessare con frutta a guscio, quella della cipolla 44 g nel ragù. Lime e limone usano rispettivamente 15 e 14 g di polpa fresca nella stessa insalata di legumi agli agrumi. La polpa di agrume viene pesata insieme al succo rilasciato, conservando la base nutrizionale CREA o USDA. Il tempo previsto per le castagne include 25–35 minuti di lessatura.

Tutte le cinque prove di sostituzione sono riuscite e la verifica dell’intero catalogo ha riscontrato soltanto i cinque nuovi ruoli, senza perdite di idoneità.

## Decimo riesame del catalogo

Il 26 dicembre 2026 la ricerca delle denominazioni di vendita e l’estensione delle regole di classificazione hanno recuperato altre 13 schede, 11 con prova limitata allo stesso supermercato. Per le [gallette Matt](https://www.matt.it/collections/offerte/products/le-mais-protein) il produttore conferma il codice e la composizione. Il [catalogo Carrefour](https://static.carrefour.fr/static/cfr/Carte-Carrefour/5-pourcent/2013/05_mai/mai_juin_market.pdf) identifica i cereali Stylesse ai frutti rossi come petali di riso e frumento; [Figulì](https://shop.figuli.it/products/nello-snack-bio-70g) identifica lo snack di piselli e lenticchie. [Eridania](https://eridania.it/prodotti/tropical/tropical-e-stevia/) conferma il potere dolcificante doppio, con dose di riferimento intorno a 2,5 g. Il motore dosa la miscela in grammi come ingrediente di un porridge senza assumere la proporzione di altri dolcificanti.

Il [produttore della pappa al pomodoro](https://mutti-parma.com/it/i-nostri-prodotti/pappa-al-pomodoro/) indica che è una zuppa pronta da scaldare. Le puree [Frullà](https://www.frutta-frullata.com/prodotto/frulla-bio-mela-cocco-ananas/) e [CheJoy](https://www.mammachetest.com/allattamento-e-pappa/alimentari/biscotti-e-merende/chejoy-frutta-frullata/) recuperano la denominazione a partire dalla forma della linea e dagli ingredienti specifici delle varianti. La crema di balsamico in francese e le cipolle fritte in inglese sono riconosciute dalla combinazione di nome e ingredienti. Tre schede di limoni interi hanno ora una preparazione con polpa edibile.

| Prodotto | Supermercato | Pasto verificato | Dose |
| --- | --- | --- | ---: |
| Matt gallette lenticchie e mais | Carrefour | Gallette con crema dolce e banana | 26 g |
| Eridania Tropical e Stevia | Carrefour | Porridge alla frutta | 3 g |
| Cipolle fritte croccanti | Lidl | Burger vegetale con pomodoro e cipolle croccanti | 9 g |
| Pappa al pomodoro Mutti | Bennet | Pappa al pomodoro con pane integrale e hummus | 366 g |
| Legumi-to-go | Coop | Legumi tostati e banana | 35 g |

### Bilancio dei sei passaggi

| Gruppo | Schede | Prima | Dopo | Recuperate |
| --- | ---: | ---: | ---: | ---: |
| Lotto Carrefour | 2.587 | 2.387 | 2.502 | 115 |
| Lotto OFF nuovo | 4.839 | 4.523 | 4.573 | 50 |
| Catalogo precedente, incluso fresco di master | 13.645 | 11.558 | 11.669 | 111 |
| Totale sul perimetro integrato | 21.071 | 18.468 | 18.744 | 276 |
| Con supermercato associato | 8.382 | 7.849 | 8.092 | 243 |

Prima dell’integrazione le schede erano 21.050, di cui 18.451 utilizzabili. Le 17 nuove voci già utilizzabili introdotte da master sono conteggiate nel perimetro iniziale integrato. I recuperi ed effettive prove di pasto effettuati dal quinto al decimo riesame rappresentano il 10,60% delle 2.603 esclusioni iniziali e il 45,59% delle 533 esclusioni con supermercato associato. Tutti i 243 prodotti del secondo gruppo hanno prodotto un pasto con la sola catena associata abilitata.

Restano 2.327 schede escluse, fra cui 290 con supermercato associato. Fra queste, 72 hanno un riferimento alcolico (18 anche con problemi nutrizionali), 49 una funzione gastronomica da definire, 46 uno stato o una resa incerti, 33 un condimento da caratterizzare, 31 una bevanda da identificare, 23 una formula mancante e 12 una base o tecnica incerta. I restanti 24 casi comprendono problemi di composizione, tabella, ingredienti, dosaggio e destinazione d’uso. Il CSV individuale include le cause sovrapposte e le possibili soluzioni.

### Prova finale dei dieci prodotti di riferimento

| Prodotto | EAN | Pasto verificato | Dose |
| --- | --- | --- | ---: |
| Tofu Vemondo | `0520000295676` | Tofu dorato con zucca calda e pane tostato | 150 g |
| Piadina integrale Prix | `8032974016123` | Piadina con ragù di legumi | 100 g |
| Zuppa farro e legumi Coop | `8001120931580` | Zuppa con crostini dorati | 95 g |
| Gnocchi Carrefour | `8012666059683` | Gnocchi con lenticchie e cavolo nero | 190 g |
| Olive taggiasche Il Viaggiator Goloso | `8000633054588` | Cotolette vegetali con piselli con olive come condimento | 25 g |
| Cioccolato fondente Penny | `4388860692440` | Frutta fresca e cioccolato | 18 g |
| Patatine pepe e lime Snack Day | `4056489230915` | Edamame e snack croccante | 25 g |
| Ketchup Le Gusto | `4061459516852` | Burger vegetale con pomodoro e cipolle croccanti | 14 g |
| Succo e polpa di pesca Solevita | `20068714` | Succo di frutta e frutta a guscio | 180 ml |
| Burger Buns Prime Burger | `20836573` | Burger vegetale con pomodoro e cipolle croccanti | 85 g |

Le otto simulazioni definitive hanno prodotto 224 pasti, con 12–14 piatti principali diversi su 14, scostamento energetico settimanale fra 0,0% e 1,4%, massimo giornaliero del 4,0% e minimo delle proteine giornaliere pari all’87% dell’obiettivo. I due profili nutrizionali, il vincolo al solo Lidl e i 15 minuti per pasto sono stati verificati con due semi ciascuno.

La suite finale sul branch integrato comprende 1.371 test Elixir, con 604 e 767 test nelle due partizioni, zero errori dopo la correzione delle regressioni sulle denominazioni, sui tempi di assemblaggio e sulle nuove ricette burger. Sono passati anche tutti i 15 test Python con fixture locali, il controllo `mix format --check-formatted`, la verifica dei dieci prodotti e le 18 prove dei due passaggi finali (12 anche a catena vincolante). Il registro versionato [delle 2.327 esclusioni](catalogo-da-rivedere.csv) include ora l'intero perimetro di 21.071 schede e mantiene la colonna U. Nessuna valutazione Qwen o chiamata OpenAI a pagamento.
