# Revisione gastronomica del catalogo condiviso

## Cosa misura Dispensa

Il catalogo incluso nell'app contiene solo schede pubbliche. La classificazione parte dai JSON distribuiti con la release. Ogni scheda passa da [MenuForms.decision/1](../lib/dispensa/menu_forms.ex), la stessa funzione chiamata durante il caricamento. Le decisioni manuali esterne all'archivio e le schede personali restano protette. La verifica del prodotto precede ogni valutazione di convenienza o frequenza.

Il [profilo gastronomico](../lib/dispensa/culinary.ex) riporta i ruoli effettivi, la base di peso, gli eventuali pezzi e la resa nota, le dosi dei piatti componibili, le tecniche e i dati di [FoodProfile](../lib/dispensa/food_profile.ex). I tempi e le porzioni sono stime di preparazione. Le tecniche sono possibilità da provare. Per contare un recupero occorre una proposta di `Kitchen.ideas` con il prodotto richiesto, quantità ragionevoli, pasto sufficiente e istruzioni presenti. Un esito negativo riguarda le proposte esaminate e può ancora nascondere una combinazione valida.

Nel [CSV](catalogo-da-rivedere.csv) la colonna E contiene i controlli falliti, compresi quelli sovrapposti. La colonna U resta disponibile per annotazioni. Le ultime tre colonne riportano fase, percorso di classificazione e ruoli tentati. L'indicazione di lavoro in colonna T è un suggerimento. Il nome da solo può essere fuorviante, ad esempio “Gran Brodo Risotto Facile” va usato nel brodo e “misto per soffritto” è una base da cuocere.

| Fase | Significato |
| --- | --- |
| `manual` | Blocco esplicito su una scheda esterna all'archivio |
| `barriers` | Uno o più controlli preliminari, come identità, alcol, ingredienti, macro o unità |
| `unrecognized` | Nessun ruolo restituito dalle regole disponibili |
| `format` | Una proposta è caduta al controllo del formato |
| `evidence` | Il confronto con composizione, categoria o destinazione ha respinto una proposta |
| `cooking` | La cottura obbligatoria è incompatibile con almeno uno degli usi proposti |
| `unsound` | La scheda non supera il controllo finale sulla forma |
| `existing`, `classified` | Un percorso di classificazione è terminato. Restano da verificare idoneità effettiva e pasto |

## Anteprima di una fonte pubblica

Ogni fonte traduce le proprie colonne in una riga JSON per prodotto. Per un archivio nuovo occorre scrivere questa conversione. Le [regole gastronomiche](../lib/dispensa/culinary/label.ex) appartengono a Dispensa e si applicano anche alle schede pubbliche ammesse da archivio, da ricerca e da link del proprietario. Restano specifici della fonte i controlli su identità, traduzioni, qualità e provenienza.

Esempio sintetico per `tmp/prodotti.jsonl`

```json
{"dataset":"esempio","external_id":"a17","source":"https://example.test/1","barcode":"4006381333931","name":"Dolce Alba","sales_name":"Zucchero semolato","unit":"g","kcal":400,"protein":0,"carbs":100,"fat":0,"offers":[{"store":"A","collection_date":"2026-12-01","currency":"EUR","price":"1.10"},{"store":"B","collection_date":"2026-12-01","currency":"EUR","price":"1.35"}]}
```

```sh
MIX_ENV=test mix run --no-start scripts/preview_catalog.exs --details --trials < tmp/prodotti.jsonl
```

- [PublicProduct.assess/1](../lib/dispensa/discovery/public_product.ex) restituisce la scheda, l’osservazione pubblica, la fase e i motivi di revisione. Servono `name`, `source` e un `barcode` testuale valido oppure, in assenza del codice, la coppia `dataset` e `external_id`. Quest’ultima consente una prova isolata del pasto (`source_only`). Non genera un codice a barre e non consente abbinamenti fra fonti. Un codice presente ma errato richiede una verifica. Il comando distingue codici già presenti, duplicati nel lotto e identità da verificare.
- `name` è il nome commerciale mostrato in elenco. `sales_name` è la denominazione facoltativa riportata dalla fonte. Deve descrivere cosa si acquista. La descrizione pubblicitaria può andare in `description`. La ricerca comprende entrambe le denominazioni. Il confronto con i dati dichiarati può fermare la scheda, ad esempio in presenza di latte tra gli ingredienti o di due ingredienti dichiarati per un presunto alimento semplice.
- La lettura degli estratti Carrefour conserva `denominazione`, quella di KoRo conserva «Denominazione di vendita». Per OFF usiamo `generic_name_it` o in sua assenza `generic_name`, quando l’archivio o la risposta li contiene. È una descrizione del prodotto fornita dalla fonte e può essere incompleta. Le schede già distribuite non vengono riscritte.
- La tabella usa numeri per 100 g o 100 ml del prodotto in vendita. Si possono indicare `nutrition_basis` (`100g` o `100ml`), `unit`, `pack`, nutrienti facoltativi e provenienza. Una base per porzione, per prodotto preparato o incerta va segnalata con `nutrition_issue`. Se manca solo l’unità si presumono grammi, si segnala la stima e si lascia ignota la confezione utilizzabile. Un valore mancante resta sconosciuto.
- `brand`, `ingredients`, `allergens`, `traces`, `ingredients_n` e `unknown_ingredients_n` permettono di verificare la denominazione. Per gli alimenti semplici riconosciuti bastano il nome intero e una tabella coerente. «Zucchero filato» e «biscotto con zucchero» richiedono altre prove. Una corsia commerciale, una possibile traccia e un ingrediente dichiarato hanno significati distinti.
- I [dati commerciali](../lib/dispensa/discovery/observation.ex) sono facoltativi. Per un solo prezzo si possono mettere i campi direttamente nella riga. Per più rilevazioni si usa `offers`, con insegna, zona (`geographic_context`), data, valuta, prezzo, prezzo unitario e relativa unità, listino, promozione ed eventuale indisponibilità al momento del controllo. Gli importi decimali possono essere stringhe con punto. Il prezzo zero resta distinto da un dato assente. I prezzi rimangono nel risultato dell’anteprima, separati dai costi degli scontrini e dalle prove di disponibilità.
- Senza opzioni si ottiene un riepilogo. `--details` aggiunge una riga per osservazione. `--trials` prova i nuovi candidati idonei in memoria con [la stessa verifica](../scripts/culinary_trial.exs) di `verify_off.exs`. Solo `passed` conferma un pasto. L’anteprima non scrive sul catalogo, sulle scorte o sullo storico.

### Denominazioni e lavorazioni del 26 dicembre 2026

Il confronto con `a1f9e6b` copre le stesse 21.070 schede. Le [regole sulle lavorazioni](../lib/dispensa/culinary/staples.ex) e la lettura delle denominazioni portano da 19.152 a **19.165** prodotti con pasto. L’aumento riguarda 12 prodotti del catalogo precedente e uno del lotto OFF valutato. La verifica ha ricontrollato e conservato 18.958 prove, ha generato 207 pasti e non ha perso alcun prodotto già utilizzabile. Restano 1.905 schede da rivedere, 218 con un’insegna e 1.509 senza forma riconosciuta.

Tra i recuperi figurano la farina di mais precotta riconosciuta dal testo in francese, le lenticchie al pomodoro e l’ananas a fette in succo. La prova con la sola Conad ha generato uno yogurt vegetale con avena, banana e 14 g di cocco fresco. Il peso di vendita del cocco intero rimane separato dalla porzione edibile.

Nell’anteprima di 15 schede sintetiche con lo stesso nome commerciale, senza EAN né ingredienti, 12 denominazioni hanno generato un pasto. A parità di nome, 65 g di ceci secchi richiedono ammollo e cottura, mentre per i ceci al vapore il pasto usa 125 g sgocciolati. Rimangono in revisione due schede con valori incompatibili con la preparazione e una con latte dichiarato. Le simulazioni non contribuiscono ai conteggi del catalogo.

### Verifica delle regole comuni del 26 dicembre 2026

Rispetto a `5563374`, 19.152 prodotti su 21.070 hanno un pasto, compresi 4.644 del lotto OFF e 14.508 degli altri gruppi. La verifica incrementale ha conservato 18.932 prove valide e rigenerato 220 pasti, senza perdite. La farina di carruba Rapunzel entra in un porridge ai frutti di bosco in dose da 14 g. Dieci zuccheri prima trattati come sciroppo hanno ora il ruolo di zucchero. Restano 1.918 schede da rivedere, 1.522 per forma sconosciuta. Le altre cause della terza revisione sono invariate.

## Terza revisione del 26 dicembre 2026

Il confronto parte da `5d74dd9`. Dei 2.119 esclusi, **199 hanno ora un pasto verificato** (9,39%). Una scheda già esclusa è stata ritirata. Nessun prodotto precedentemente utilizzabile ha perso il pasto.

| Perimetro | Schede prima | Schede dopo | Con pasto prima | Con pasto dopo | Recuperate |
| --- | ---: | ---: | ---: | ---: | ---: |
| Lotto OFF valutato | 4.839 | 4.839 | 4.613 | 4.644 | 31 |
| Altri prodotti, inclusi quelli di Carrefour | 16.232 | 16.231 | 14.339 | 14.507 | 168 |
| Catalogo completo | 21.071 | 21.070 | 18.952 | 19.151 | 199 |
| Sottoinsieme con supermercato | 8.382 | 8.381 | 8.139 | 8.162 | 23 |

La causa precedente era una forma sconosciuta in 193 casi, evidenza insufficiente in 5 e formato in uno. Ben 141 schede avevano un riferimento simile senza conflitti segnalati, 29 avevano un conflitto da risolvere e 29 erano fuori dalla lista di priorità. La somiglianza orienta la ricerca. Per abilitare una forma si verificano anche descrizione, composizione, categoria, stato di cottura e formato in base all’uso. Le 199 schede coprono 54 ruoli principali e 79 hanno un’indicazione di stima.

### Porzioni e preparazioni

Le [regole per le conserve](../lib/dispensa/culinary/preserves.ex) e [per i prodotti da dispensa](../lib/dispensa/culinary/pantry.ex) alimentano sette [preparazioni](../lib/dispensa/dynamic_recipes/preparations.ex). Dosi di partenza per una persona, prima dell’adattamento della porzione del pasto.

| Forma | Dose | Uso |
| --- | ---: | --- |
| Zafferano in polvere | 0,1 g fissi | Riso con soffritto e legumi. Anche le scorte mantengono i decimali |
| Noodles secchi | 85 g | Cuocere secondo la confezione, poi saltare con tofu e carote |
| Edamame in baccello | 110 g edibili | Riso con tofu e carote. Scartare i baccelli, tenere separato il peso di vendita |
| Insalata condita | 75 o 130 g | Tofu alla piastra e crostini, con porzione ridotta nelle varianti più energetiche |
| Sott’oli | 30 g con il condimento | Crostoni con crema di legumi e l’olio della porzione |
| Conserve sgocciolate | 30 g al netto del liquido | Crostoni con crema di legumi e olio pesato a parte |
| Condimento piccante sott’olio | 4 g | Legumi al pomodoro con pane tostato |

Le bevande con unità incerta usano grammi e riportano una stima. I residui in grammi e in millilitri non si sommano. Altre estensioni coprono confetture, spezie, farine, prodotti da forno, snack, yogurt, alternative vegetali al formaggio e formati di pasta anche con denominazioni straniere.

Per le patate surgelate abbiamo confrontato le indicazioni di [Patasnella Ultraveloci](https://www.pizzoli.it/site/it/prodotti-dettaglio/id-625-prod-ultraveloci.html), [We Love Extrafini](https://www.pizzoli.it/site/it/prodotti-dettaglio/id-40-prod-we%2Blove%2Bextrafini.html) e [Potato Petals](https://www.mccain.it/p/potato-petals/). La classificazione per famiglia richiede una preparazione compatibile. Le [Fiammifero professional da 2 kg](https://www.carrefour.it/p/pizzoli-professional-fiammifero-surgelate-2-kg/8002411102153.html) restano escluse dalla ricetta al forno perché la scheda indica la friggitrice a olio.

La lista greca della [barretta 4056489884880 su OFF](https://it.openfoodfacts.org/product/4056489884880) nell’archivio locale riporta latte scremato in polvere e collagene fra gli ingredienti. Il [rifiuto documentato](../lib/dispensa/discovery/archive_refusals.ex) richiede di verificare la confezione italiana prima di riconsiderare la scheda positiva su SpesaVeg. Le possibili tracce rimangono distinte dagli ingredienti. La lettura OCR incerta «geiatina alimentare» richiede una verifica e blocca il menù automatico.

### Verifiche e prossime priorità

La verifica incrementale ha ricontrollato idoneità, quantità, componenti e totali di 18.661 prove conservate. Sono state generate di nuovo 490 prove positive, inclusi tutti i recuperi. Le 71 prove con un solo supermercato abilitato sono riuscite, comprese le 23 nuove, i dieci esempi iniziali e nove soffritti. In 12 prove con scorte esatte abbiamo controllato la lista della spesa vuota, il consumo e il ripristino delle dosi e il blocco con voto negativo.

Le 16 settimane simulate con quattro semi per scenario hanno prodotto 448 pasti e 13–14 piatti diversi fra i 14 pranzi e cene. Le prove coprono Esselunga e Tigros a 2.450 e 2.100 kcal, solo Lidl a 2.450 kcal e il limite di 15 minuti per pasto a 2.450 kcal. Scostamento calorico settimanale fra 0,2% e 1,2%, massimo giornaliero 5,8%. Nel giorno più debole le proteine raggiungono l’85% dell’obiettivo. La copertura gastronomica è distinta dalla frequenza di selezione e dalla qualità nutrizionale della settimana.

Restano 1.919 schede, 219 con supermercato. Per prima causa si contano 1.523 forme sconosciute, 213 casi di alcol, 57 liste ingredienti, 50 problemi nutrizionali, 27 evidenze insufficienti, 26 controlli vegani, 17 formati, 3 blocchi manuali, 2 conferme e un controllo finale sulla forma. I problemi nutrizionali diventano 109 includendo le sovrapposizioni.

La nuova lista di priorità contiene 662 confronti, di cui 580 senza conflitti rilevati e 77 di questi con supermercato. Su 396 prodotti tenuti fuori dall’indice di confronto, il primo suggerimento compatibile coincide con un ruolo noto in 304 casi e uno dei primi tre in 323. Il metodo può suggerire le patate da forno anche per le Fiammifero, esempio del perché serva la verifica della cottura.

## Seconda revisione del 26 dicembre 2026

Il confronto parte da `0a1da9d` e comprende i cambiamenti di `origin/master` alla revisione `e6f3216`. Le schede sono le stesse. Abbiamo usato il confronto con prodotti simili per selezionare le famiglie da rivedere, verificando poi le evidenze di ciascuna forma.

| Schede | Totale | Con pasto prima | Con pasto dopo | Recuperate |
| --- | ---: | ---: | ---: | ---: |
| Lotto OFF valutato | 4.839 | 4.580 | 4.613 | 33 |
| Altri prodotti inclusi quelli di Carrefour | 16.232 | 14.228 | 14.339 | 111 |
| Catalogo completo | 21.071 | 18.808 | 18.952 | 144 |
| Sottoinsieme con supermercato | 8.382 | 8.110 | 8.139 | 29 |

Delle 2.263 esclusioni iniziali ne sono state risolte 144 (6,36%). Tra le 272 con supermercato i recuperi sono 29 (10,66%). Le vecchie cause erano una forma sconosciuta in 131 casi, evidenza insufficiente in 9, formato in 3 e cottura obbligatoria in 1. Per 116 era disponibile un confronto. Le altre 28 sono emerse applicando le stesse regole all’intero catalogo. Su 144 schede, 33 mantengono almeno un dato stimato, compresa l’applicazione dei valori alla porzione sgocciolata se la base nutrizionale della conserva è incerta.

I condimenti conservano la denominazione nelle istruzioni e condividono la famiglia gastronomica per gli abbinamenti. Per esempio, un condimento a base di aceto di riso usa gli abbinamenti dell’aceto.

Le [preparazioni salate](../lib/dispensa/culinary/savoury.ex) comprendono pizza già condita, pane da cuocere, sfoglie e ortaggi. Sono state estese anche le regole per [frutta e verdure](../lib/dispensa/culinary/produce.ex), [prodotti da forno e snack](../lib/dispensa/culinary/bakery.ex) e [bevande e condimenti](../lib/dispensa/culinary/drinks.ex). Il Saltimbocca Penny richiede il forno prima della farcitura. La scarola con categoria di surgelato passa dall’insalata cruda alla padella. La resa delle prugne con nocciolo e della frutta in succo rimane sconosciuta quando manca il peso edibile.

La verifica incrementale ha conservato 18.256 prove precedenti dopo i controlli di idoneità, quantità e totali. Le altre 696 prove positive sono state generate di nuovo, inclusi tutti i recuperi e i dieci esempi iniziali. Nessuna prova positiva è andata persa. Le 48 verifiche con negozio vincolato sono riuscite, comprese quelle dei 29 recuperi con insegna e di 9 soffritti. Le prove riguardano il catalogo associato al negozio. La disponibilità in filiale resta da verificare.

Rimangono 2.119 schede, 243 con un’insegna. Contando la prima causa si trovano 1.718 forme sconosciute, 213 casi di alcol, 57 pannelli ingredienti, 50 problemi nutrizionali, 32 evidenze insufficienti, 25 verifiche vegane, 18 formati, 3 blocchi manuali, 2 conferme e un controllo finale sulla forma. Con le sovrapposizioni i problemi nutrizionali sono 109.

Il CSV delle priorità propone 828 confronti, di cui 114 con supermercato. Per 718 c’è almeno un riferimento privo di conflitti rilevati. Su un campione di 389 prodotti esclusi dall’indice di confronto, il primo suggerimento compatibile coincide con un ruolo noto in 297 casi e uno dei primi tre in 316. Il suggerimento resta da verificare, per esempio una pera fresca e un nettare di pera possono avere liste di ingredienti simili.

Le 16 settimane simulate con quattro semi per scenario hanno prodotto 448 pasti, con 13 o 14 pranzi e cene diversi su 14. Gli scenari comprendevano Esselunga e Tigros a 2.450 e 2.100 kcal, solo Lidl a 2.450 kcal e un vincolo di 15 minuti per pasto a 2.450 kcal. Lo scarto energetico settimanale variava dallo 0,3% all’1,7%. Il giorno più distante dall’obiettivo energetico aveva uno scarto del 5,2%. Il valore proteico giornaliero minimo era il 75% dell’obiettivo nello scenario da 2.100 kcal e 130 g di proteine, seme 1. Nelle altre 15 settimane il minimo giornaliero era almeno l’85%. I prodotti distinti erano da 26 a 34 per settimana.

A parità di catalogo e semi, abbiamo confrontato la selezione di `5f0ca9a` con quella che considera la [parte inutilizzata delle confezioni](MENU.md) e compensa la scelta limitata di abbinamenti dell’avocado nel suo turno stagionale. La media dei prodotti distinti scende da 31,13 a 30,13 e quella delle confezioni da 30,38 a 28,13. La varietà media passa da 13,94 a 13,88 piatti principali su 14. La giornata peggiore scende dall’87% al 75% dell’obiettivo proteico e merita attenzione. Sono osservazioni su cucine sintetiche. Le due modifiche di ranking riguardano la composizione di più pasti e lasciano invariata la prova del singolo prodotto.

## Prima revisione del 26 dicembre 2026

Il riferimento è il decimo riesame del branch, commit `4f516cf`. Il confronto riguarda le stesse 21.071 schede e include le ricette e i freschi di `origin/master` alla revisione `2e32e80`.

| Schede | Totale | Con pasto prima | Con pasto dopo | Recuperate |
| --- | ---: | ---: | ---: | ---: |
| Lotto OFF valutato (`off_valutati.json`) | 4.839 | 4.573 | 4.580 | 7 |
| Altri prodotti, compresi i recuperi successivi | 16.232 | 14.171 | 14.228 | 57 |
| Catalogo completo | 21.071 | 18.744 | 18.808 | 64 |
| Sottoinsieme con supermercato | 8.382 | 8.092 | 8.110 | 18 |

La verifica ha eseguito una ricerca completa durante il lavoro, seguita da un aggiornamento incrementale dopo le ultime modifiche. Delle 18.808 prove positive, 18.574 sono state conservate dal giro completo e 234 rigenerate nella verifica finale, inclusi tutti i 64 recuperi. La prova vincolata ha interessato 58 schede con supermercato, fra cui tutte le 18 recuperate con insegna. Il totale del sottoinsieme con supermercato conta le schede associate con un pasto, senza estendere il risultato della prova vincolata a tutti i punti vendita.

Il 2,75% dei 2.327 esclusi iniziali ha ora un pasto. I 17 soffritti e basi aromatiche hanno tutti una prova, comprese 9 prove vincolate all’insegna. Per evitare che l'ampliamento del catalogo penalizzi i freschi meno comuni, la rotazione stagionale compensa una volta nella settimana le patate di una famiglia meno abituale. Il test di rotazione e il limite di spesa restano invariati.

Restano 2.263 prodotti, 272 con supermercato. La prima causa è un ruolo non riconosciuto per 1.850, un controllo preliminare per 347, una proposta respinta per le evidenze per 40, il formato per 21, un blocco manuale per 3, la cottura per 1 e il controllo finale sulla forma per 1. I controlli preliminari comprendono 213 casi di alcol da escludere o chiarire, 57 pannelli incompleti, 50 problemi nutrizionali, 25 conflitti vegani e 2 identità da confermare, contando la prima causa. Considerando le sovrapposizioni i codici con problemi nutrizionali sono 109. Il Parquet OFF locale consultato il 26 dicembre ha restituito 12 tabelle complete, 65 schede da verificare con foto e 32 senza foto nutrizionale selezionata. Una tabella completa può ripetere i dati già contestati.

La ricerca per somiglianza offre un confronto per 937 schede. Nel campione di controllo di 387 prodotti già classificati, 342 hanno almeno un suggerimento privo di conflitti rilevati. Il primo concorda con un ruolo noto per 297 prodotti e uno dei primi tre per 315. Il campione comprende prodotti già noti al classificatore, esclusi solo dall’indice di confronto. Questi numeri non misurano il tasso di falsi negativi fra gli scarti.

Le otto simulazioni di [verify_menu](../scripts/verify_menu.exs) con due semi hanno generato 224 pasti. Ogni settimana ha prodotto 14 pranzi e cene diversi. Lo scarto energetico settimanale è compreso fra 0,5% e 1,1%. Nel giorno meno vicino all'obiettivo proteico si è raggiunto l'89% del valore richiesto. Gli scenari includono 2.450 e 2.100 kcal, Esselunga e Tigros, solo Lidl e il vincolo di 15 minuti per pasto. I risultati riguardano cucine sintetiche.

## Procedura ripetibile

Le scritture dei lotti tramite [promote_off](../scripts/promote_off.exs), [promote_valutati](../scripts/promote_valutati.exs) e [spesaveg_import](../scripts/spesaveg_import.exs) producono in `tmp/culinary` la diagnosi sul file appena scritto e l'elenco degli ID. Non avviano inferenze. Per verificare anche correzioni trasversali o nuove ricette, usare una nuova VM Mix dopo la modifica del catalogo.

```sh
export MIX_ENV=test
mkdir -p tmp/controllo
mix run --no-start scripts/verify_off.exs tmp/controllo/pasti.jsonl --all
mix run --no-start scripts/culinary_review.exs tmp/controllo --meals tmp/controllo/pasti.jsonl --benchmark
mix run --no-start scripts/menu_report.exs tmp/prima.jsonl tmp/controllo/pasti.jsonl tmp/controllo/confronto
```

Per il confronto conservare come `tmp/prima.jsonl` la precedente verifica completa. Il file `confronto-pasti-recuperati.csv` contiene una riga per recupero, con ingredienti, quantità, stime, istruzioni e totali del pasto. I minuti impegnati sono il tempo prudenziale usato dal pianificatore (`Times.needed/1`), che può includere attese. Il report arresta il confronto in caso di regressioni prive di motivazione documentata. Senza `--meals` la revisione dichiara i pasti non provati. Con `--meals` controlla copertura, univocità, codice, ruolo e idoneità delle prove. Usare sempre risultati relativi alla stessa versione delle ricette e delle schede.

Per una verifica mirata dopo un'importazione si può usare l'elenco prodotto dall'importatore. Il test vincolato sceglie la prima insegna nota per ogni prodotto con almeno un supermercato.

```sh
mix run --no-start scripts/verify_off.exs tmp/controllo/negozi.jsonl --ids tmp/culinary/spesaveg-ids.json --strict-store
mix run --no-start scripts/verify_off.exs tmp/controllo/incrementale.jsonl --refresh tmp/prima.jsonl tmp/culinary/spesaveg-ids.json
```

Il secondo comando ripete la generazione per gli ID indicati, nuovi o con ruolo, codice o idoneità cambiati e per i pasti che li contenevano. Ricontrolla ingredienti disponibili, dosi e totali di energia e proteine prima di conservare una prova precedente con `reused: true`. Quando cambiano le regole del generatore in generale usare `--all`. La modalità incrementale richiede l'elenco completo delle schede modificate e non intercetta da sola ogni cambiamento a testi, allergeni o ricette.

## Come scegliere il prossimo intervento

- `profiles.jsonl` descrive tutte le schede. `queue.jsonl` dà precedenza alle insegne e alle evidenze SpesaVeg. `groups.jsonl` raggruppa le diagnosi per ruolo ipotizzato, categoria disponibile o primo termine del pannello ingredienti.
- [Neighbors](../lib/dispensa/culinary/neighbors.ex) restituisce fino a tre schede idonee con indizi e conflitti. Confronta nome, ingredienti, categorie, base di peso, unità, stato, cottura e macro. Una tabella simile da sola è insufficiente. `--benchmark` esclude dall'indice un campione deterministico per codice (o ID in assenza di codice) e misura la concordanza dei suggerimenti privi di conflitti con i ruoli già assegnati. È una misura di concordanza interna, non una validazione indipendente del catalogo.
- `nutrition.txt` raccoglie i codici con problemi nutrizionali. La scansione del Parquet locale trova dati e riferimenti alle foto. Per raccogliere i confronti solo dalle fonti locali utilizzare il comando seguente. I valori e le stime restano separati dalla classificazione. Vedi anche la [verifica delle foto](RIESAME_SPESAVEG.md#ricerca-offline-e-ocr).

```sh
python3 scripts/nutrition_lookup.py --coda tmp/controllo/queue.jsonl --indice tmp/indice.json > tmp/controllo/tabelle.jsonl
```

La revisione semantica è facoltativa. Il [runner](../scripts/culinary_local.py) parla con Ollama su loopback, richiede un modello già installato e salva le risposte progressivamente. Per le prove è sufficiente un simulatore. Le richieste includono solo campi pubblici selezionati. Le risposte devono riferirsi all'impronta della richiesta corrente, citare i campi usati e rispettare il [vocabolario controllato](../lib/dispensa/culinary/semantic.ex). L'output convalidato appare come ipotesi nella coda di lavoro. Nessuna risposta può modificare ingredienti, valori nutrizionali, idoneità o ricette. Cambiando modello o prompt usare un nuovo file di risposte.

```sh
python3 scripts/culinary_local.py tmp/controllo/requests.jsonl tmp/ipotesi.jsonl --prompt tmp/controllo/prompt.txt --model "$MODELLO_LOCALE"
mix run --no-start scripts/culinary_review.exs tmp/controllo --meals tmp/controllo/pasti.jsonl --responses tmp/ipotesi.jsonl
```

## Esempi verificati il 26 dicembre 2026

Il soffritto entra nei piatti caldi di legumi o tofu con pasta, riso o patate. È utilizzabile anche in ricette complete come il riso con brodo e legumi. La dose del compositore è 25–45 g, mentre le ricette dedicate scalano in base al pasto. L'impiego come verdura principale o guarnizione cruda rimane escluso.

La [scheda Terra Nostra](https://shop.terranostrafood.it/it/frittata-alla-cipolla-bio-120gr) riporta le dosi per una busta di preparato da 120 g e la cottura in padella. La ricetta base usa 60 g di preparato secco, olio conteggiato nel piatto e acqua proporzionata secondo la confezione. La scheda OFF inclusa riporta 333 kcal per 100 g e il sito del produttore ne indica 352. I valori originali sono conservati in attesa di identificare la revisione dell'etichetta.

La crema tiepida al cacao o alla vaniglia usa bevanda vegetale, amido di mais e zucchero. Le polveri commerciali con valori riferibili al dolce già preparato restano da verificare. Anche le [patate a fiammifero Pizzoli](https://www.pizzoli.it/site/en/products-detail/id-275-prod-fiammifero.html) richiedono una preparazione specifica. Le istruzioni per la friggitrice a olio non convalidano la cottura in forno.
