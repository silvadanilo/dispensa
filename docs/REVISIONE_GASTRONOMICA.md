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

## Risultati del 26 dicembre 2026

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

Per il confronto conservare come `tmp/prima.jsonl` la precedente verifica completa. Il report arresta il confronto in caso di regressioni prive di motivazione documentata. Senza `--meals` la revisione dichiara i pasti non provati. Con `--meals` controlla copertura, univocità, codice, ruolo e idoneità delle prove. Usare sempre risultati relativi alla stessa versione delle ricette e delle schede.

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
