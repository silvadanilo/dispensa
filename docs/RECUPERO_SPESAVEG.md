# Dal codice a barre al pasto · 25 dicembre 2026

Il [CSV dei recuperi](catalogo-recuperati.csv) mostra per ogni prodotto almeno un piatto ottenuto dal motore, occasione e dose. Il [CSV delle esclusioni](catalogo-da-rivedere.csv) mantiene la colonna U per i commenti. Le 2.085 esclusioni di questa rilevazione sono ora aggiornate nel [riesame successivo](RIESAME_SPESAVEG.md). Il [registro degli 850 codici SpesaVeg](spesaveg-recupero.csv) comprende anche prodotti assenti dal catalogo condiviso. Importare i codici come testo per conservare gli zeri iniziali.

## Confronto con c4c29c9

| Provenienza | Schede | Prima con pasto | Ora con pasto | Incremento | Senza pasto |
|---|---:|---:|---:|---:|---:|
| Catalogo precedente al lotto del 24 dicembre | 11.089 | 9.391 | 9.446 | 55 | 1.643 |
| Lotto di 27c1e04 | 4.839 | 4.370 | 4.409 | 39 | 430 |
| Primo recupero SpesaVeg | 200 | 189 | 189 | 0 | 11 |
| Nuove schede Carrefour | 43 | — | 42 | 42 | 1 |
| Totale | 16.171 | 13.950 | 14.086 | 136 | 2.085 |

La copertura passa da 13.950 su 16.128 (86,50%) a 14.086 su 16.171 (87,11%). Delle 2.178 esclusioni del controllo precedente, 94 hanno ora un pasto (4,32%). Nessuna delle 13.950 schede già utilizzabili perde la possibilità di generarlo. Nel solo catalogo di 27c1e04 si è passati da 5.863 a 13.855 su 15.928, recuperando 7.992 delle 10.065 esclusioni iniziali (79,40%).

La prova richiede una sostituzione con quel prodotto tramite `Kitchen.ideas`, con possibilità di fare la spesa e tempo libero, in almeno una fra colazione, pranzo, cena e spuntino. Controlla porzioni, pezzi, istruzioni, tempi e compatibilità degli ingredienti. Misura la possibilità concreta di usare un prodotto. In una settimana specifica contano anche negozi, disponibilità di tempo, abbinamenti, voti, obiettivi e scorte. Un prodotto raggiungibile può quindi non essere scelto mai nel campione di settimane.

## Preparazioni verificate

| Prodotto | Piatto | Quantità del prodotto | Minuti attivi / totali |
|---|---|---:|---:|
| Zucca butternut a cubetti 3560071072797 | Vellutata di zucca e legumi con crostini | 260 g | 12 / 35 |
| Lasagna 3560071360757 | Lasagne al ragù di legumi | 95 g a secco | 18 / 60 |
| Sfoglia rustica Maffei 8003039016242 | Lasagne fresche con crema di zucca e tofu | 125 g | 20 / 65 |
| Eritritolo 8054181989441 | Tortino morbido alla banana e cacao | 6 g | 8 / 35 |
| Natù ai mirtilli 8052575090025 | Fette biscottate con crema di arachidi e preparazione di frutta | 25 g | 4 / 4 |

- La preparazione distingue 11 sfoglie secche, una fresca e quattro cannelloni da farcire. Le lasagnette di semola si lessano. La presenza di ragù, ripieno o besciamella impedisce di utilizzare la scheda come sfoglia.
- Tre zucche da cuocere, tre già cotte, una crema da spalmare e una zuppa hanno dosi e trattamenti distinti. Si aggiungono udon saltati con tofu e carote, tofu con crostini al balsamico, porridge alla cannella e usi per spezie, brodi, frutta e yogurt di soia.
- Sei schede di eritritolo hanno energia esplicitamente nulla e macro compatibili. Quattro riportano l’ingrediente. Per le altre due servono anche il riscontro vegano sulla foto della stessa revisione e la classificazione preesistente del dolcificante. Il nome, la tabella e la composizione richiedono comunque una verifica sulla confezione. L’[allegato XIV del regolamento UE 1169/2011](https://eur-lex.europa.eu/eli/reg/2011/1169/oj?locale=it) assegna all’eritritolo 0 kcal/g. I carboidrati restano quelli dichiarati. La scheda 8009750251672 riporta 400 kcal per 100 g e resta da controllare. La regola non riguarda miscele o alimenti dolcificati.
- Il tortino ha una variante da merenda da 30 minuti. Le proporzioni restano vincolate anche quando si adatta la dose alle scorte. Il motore conserva le istruzioni su cottura e riposo.
- Fra le correzioni di classificazione, le tracce dichiarate in francese non diventano ingredienti. Le categorie dei cereali al cacao impediscono di usare «Choco chips» come salatini. Per i biscotti salati da aperitivo contano anche nome e ingredienti.

### Controllo dei dieci prodotti di riferimento e del dolce MilanoVeg

Nella ripetizione sul catalogo aggiornato tutte le richieste hanno prodotto un pasto. Alcuni titoli non citano i condimenti. Il controllo si basa sulla presenza del prodotto e sulla dose effettiva nella lista degli ingredienti.

| Prodotto | Dose | Esempio del motore |
|---|---:|---|
| Tofu Vemondo | 180 g | Cannelloni di tofu al pomodoro |
| Piadina integrale Prix | 100 g | Piadina con secondo vegetale a pezzi e cavolo cappuccio |
| Zuppa farro e legumi Coop | 85 g a secco | Zuppa con crostini dorati |
| Gnocchi Carrefour | 190 g | Gnocchi con secondo vegetale a pezzi e cavolo nero |
| Olive taggiasche Il Viaggiator Goloso | 25 g | Secondo vegetale a pezzi con cavolo nero e riso carnaroli |
| Cioccolato fondente Penny | 18 g | Banana e cioccolato |
| Patatine pepe e lime Snack Day | 25 g | Edamame e snack croccante |
| Ketchup Le Gusto | 11 g | Burger vegetale con pomodoro e ketchup |
| Succo e polpa di pesca Solevita | 180 ml | Succo di frutta e frutta a guscio |
| Burger Buns Prime Burger | 85 g | Panino con tofu dorato alla senape |
| Dolce MilanoVeg 8002114990026 | 55 g | Dolce lievitato con yogurt e frutti di bosco al naturale |

## Cosa aggiunge la sitemap

Il [CSV pubblico](https://spesaveg.com/api/data/products.csv) aveva 5.789 codici distinti e la [sitemap](https://spesaveg.com/sitemap.xml) 3.111 pagine prodotto, di cui 73 assenti dal CSV. Le due letture del 25 dicembre non hanno mostrato differenze temporali. Il campo di modifica delle pagine era uniforme. Non si può dedurre quale fonte venga aggiornata prima.

Con i file salvati, dieci esecuzioni simulate dell’[aggiornamento notturno](../lib/dispensa/discovery/spesa_veg.ex) hanno esaminato tutte le pagine supplementari e riprodotto esattamente le 3.421 voci accettate dal confronto offline, catene e verdetti inclusi. È l’indice filtrato delle candidature. Fra i 5.862 codici grezzi, 4.232 hanno una scheda con quel barcode e 3.916 hanno generato un pasto. L’indice cambia nel tempo e non garantisce disponibilità in un singolo punto vendita.

## Come proseguire sugli 850

Il [registro iniziale](spesaveg-mancanti.csv) contiene 850 codici senza corrispondenza con verdetto positivo univoco. Le estrazioni pubbliche di [Carrefour Italia](https://www.carrefour.it/) disponibili al 25 dicembre alle 12.12 italiane hanno dato 52 corrispondenze per codice esatto. Le [43 schede aggiunte](../priv/products/carrefour_spesaveg.json) contengono l’indirizzo della pagina, l’elenco degli ingredienti e una sola tabella per 100 g o ml. Per 35 anche il controllo automatico su marca, prodotto e formato nell’URL conferma il negozio. Le altre otto conservano la fonte e non ricevono quella verifica automatica. Un valore espresso come limite non è stato trasformato in zero.

Quaranta delle 43 schede mancavano nell’estratto OFF. Per le altre tre il controllo iniziale aveva fermato gocce di cioccolato, babaganoush e granola per problemi di classificazione, unità, tabella o ingredienti. Quarantadue hanno un pasto. I gusci per tacos richiedono una preparazione con ripieno, istruzioni e porzioni in pezzi. Restano fuori dall’importazione quattro tabelle incomplete o incoerenti, tre farine con sole avvertenze sulle tracce, una merenda per la prima infanzia e una bevanda energetica.

| Prossima verifica per gli 807 codici ancora assenti | Codici |
|---|---:|
| Cercare una scheda ufficiale o una foto, assenti dall’estratto OFF e senza riscontro Carrefour | 439 |
| Verificare ingredienti e idoneità | 130 |
| Riconciliare la tabella nutrizionale | 121 |
| Verificare codice, variante, identità o catena | 63 |
| Confermare g o ml e base della dichiarazione | 25 |
| Controllare destinazione d’uso e scarti espliciti | 23 |
| Stabilire la resa in infusione | 6 |

La priorità suggerita è cercare gli EAN mancanti negli assortimenti di Coop, Lidl, Eurospin e Conad. Fra i 439 senza riscontro, **320 codici distinti** hanno almeno una segnalazione in queste quattro catene. Le catene si sovrappongono. Si può usare un modello per proporre una lettura delle etichette, distinguere impasto, alimento pronto e ingrediente da cuocere e indicare le frasi che motivano la scelta. Prima di accettare una proposta occorre verificare identità, dati dichiarati e un pasto attraverso il motore.

## Perché restano esclusi prodotti presenti

Il registro riporta la prima causa e le eventuali sovrapposizioni. Per le forme sconosciute le categorie sono indicazioni per la revisione, ricavate dal nome. In 61 righe ci sono più cause.

| Prima causa | Schede |
|---|---:|
| Funzione gastronomica non riconosciuta | 435 |
| Denominazione insufficiente senza lista | 381 |
| Stato o resa da chiarire | 311 |
| Alcol o riferimento da verificare | 211 |
| Base o tecnica da chiarire | 176 |
| Conflitto nel controllo vegano | 106 |
| Bevanda o liquido da caratterizzare | 105 |
| Condimento da caratterizzare | 96 |
| Preparato senza formula verificata | 81 |
| Formato di spuntino incerto | 59 |
| Testo incompleto | 55 |
| Energia e macro da riconciliare | 52 |
| Uso specifico, idoneità, identità, gomme, cottura, sostituto vegetale o guscio da farcire | 17 |

## Simulazioni

Quattro semi per profilo, 16 settimane complete, 448 pasti. Medie dei quattro semi. La varietà conta le combinazioni distinte a pranzo e cena. La colonna proteine indica il giorno più basso di ogni settimana rispetto all’obiettivo. Le simulazioni mostrano che in alcuni giorni le proteine restano sotto l’obiettivo.

| Profilo | Piatti su 14 | Scarto calorico settimanale assoluto | Proteine | Confezioni | Residui deperibili aperti |
|---|---:|---:|---:|---:|---:|
| 2.450 kcal, Esselunga e Tigros | 13,5 | 0,5% | 94% | 32,0 | 217 g |
| 2.100 kcal, Esselunga e Tigros | 13,8 | 0,5% | 93% | 27,5 | 132 g |
| 2.450 kcal, solo Lidl | 13,0 | 0,6% | 91% | 27,5 | 251 g |
| 2.450 kcal, 15 minuti | 13,3 | 0,4% | 93% | 33,3 | 241 g |

## Verifiche locali

La suite finale sul branch di lavoro ha completato 941 test senza errori, con Elixir 1.19.4, Erlang 27.3.4 e PostgreSQL 17.7 isolato. La prova del gazpacho usa dodici settimane per valutare la distribuzione del sale, con le soglie già previste. Sono passati anche il controllo di formattazione e la riproduzione del primo lotto SpesaVeg.

Il controllo puntuale è stato ripetuto su 2.598 schede, comprese tutte le 2.178 escluse in precedenza, le 43 aggiunte, le forme modificate e gli ingredienti delle formule interessate. L’ultima scheda ai mirtilli e la correzione dei biscotti salati da aperitivo sono entrate durante il controllo complessivo. I loro esiti nel registro provengono dalla ripetizione mirata. I conteggi misurano il branch derivato da `27c1e04` e non comprendono le modifiche concorrenti al pianificatore su master.

## Ripetere i controlli

Salvare la prima verifica su c4c29c9 in `tmp/prima.jsonl`. Sul branch aggiornato, con ambiente di test isolato, eseguire i comandi sotto. Passare al confronto gli export pubblici Carrefour con campi `ean`, `negozio`, `url`, `letto`, `nome`, `qualita` e `ingredienti`. Lo script legge le fonti e verifica quali schede revisionate hanno un pasto. Non importa automaticamente le righe. Per una rilevazione successiva indicare una data UTC con `--through`. I CSV di lavoro si possono confrontare con quelli in docs prima di sostituirli, conservando eventuali commenti.

```sh
MIX_ENV=test mix run --no-start scripts/verify_off.exs tmp/dopo.jsonl --all
MIX_ENV=test mix run --no-start scripts/menu_report.exs tmp/prima.jsonl tmp/dopo.jsonl tmp/catalogo
MIX_ENV=test mix run --no-start scripts/verify_menu.exs --seeds 4
python3 scripts/spesaveg_followup.py tmp/dopo.jsonl tmp/spesaveg-recupero.csv integrazioni.csv da_verificare.csv
```

Dati SpesaVeg e © contributori [Open Food Facts](https://world.openfoodfacts.org/data), [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Le singole schede riportano le fonti. I prodotti possono cambiare formulazione.
