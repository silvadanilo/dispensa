# Come nasce un menù

Descrive il motore dei menù introdotto il 23 dicembre 2026. [Uso](../README.md#come-nasce-la-settimana). Il motore considera anche ricette intere, fra cui la pastina con legumi e la pasta con broccoli e crema vegetale: vedi [Cucina con le scorte](CUCINA_CON_LE_SCORTE.md) e [Generazione dinamica](RICETTE_DINAMICHE.md).

## I moduli

| Modulo | Che cosa decide |
|---|---|
| [Plan](../lib/dispensa/plan.ex) | Il piano: energia, macro, divisione dei pasti, tempi, gusti, negozi. Traduce tutto in richieste per il motore. |
| [Bands](../lib/dispensa/bands.ex) | Che pezzo è un prodotto: proteina, verdura, base, tocco, piatto già completo. Ruolo, nome di tutti i giorni, famiglia per gli abbinamenti, idoneità. |
| [Plates](../lib/dispensa/plates.ex) | Le dosi di ogni pezzo, i minuti, il nome del piatto, il procedimento. |
| [Pairings](../lib/dispensa/pairings.ex) | Che cosa sta bene con che cosa, da −3 a 3, e 95 piatti che funzionano come insieme. |
| [Ideas](../lib/dispensa/ideas.ex) | Il libro delle idee ([ideas.json](../priv/ideas.json)): piatti interi scritti a mano, riempiti con i prodotti che la persona può trovare. |
| [Functions](../lib/dispensa/functions.ex) | Le schede: che cosa può fare ogni ruolo in un piatto (sugo, proteina saporita, verdura cotta o cruda, crema, nota croccante, base) e con quanti grammi. |
| [Schemes](../lib/dispensa/schemes.ex) | I piatti descritti per funzione ([schemes.json](../priv/schemes.json)), combinati con gli alimenti del catalogo che stanno bene insieme. |
| [Breakfasts](../lib/dispensa/breakfasts.ex) | 36 combinazioni di colazione e spuntino, riempite con pochi prodotti per settimana. |
| [Season](../lib/dispensa/season.ex) | I mesi della frutta e della verdura fresca. |
| [Menu](../lib/dispensa/menu.ex) | La ricerca della settimana intera, di un pasto, di altri piatti. |
| [Offers](../lib/dispensa/offers.ex) | I piatti che si possono scegliere per un pasto: con le scorte, con più tempo, con la spesa, dal ricettario. |
| [Discover](../lib/dispensa/discover.ex) | **Vai sul sicuro**, **Fammi scoprire**, **Sorprendimi**: quali piatti, in che ordine e perché. Ricontrolla tutto prima di scrivere. |
| [Habits](../lib/dispensa/habits.ex) | Che cosa mangia questa cucina, da voti e diario, e quanto un piatto ne è lontano. |
| [Leftovers](../lib/dispensa/leftovers.ex) | Che cosa resta aperto dopo un piatto e quale pasto vicino può usarlo. |
| [Tools](../lib/dispensa/tools.ex) | Gli strumenti che un piatto richiede e quelli che la cucina ha, non ha o non ha detto. |
| [Rules](../lib/dispensa/rules.ex) | I gusti con un contesto: cibo, forma, pasto, durata. Che cosa escludono, quanto pesano e quali domande fare. |
| [Sweets](../lib/dispensa/sweets.ex) | Che cosa è un dolce e quanti ne vuole la persona. |
| [Novelty](../lib/dispensa/novelty.ex) | Quanto un piatto è lontano da quelli noti e quanti ne ammette ogni livello. |
| [Trials](../lib/dispensa/trials.ex) | **Com’è venuto?**: le risposte, i minuti veri, quando chiedere e quando smettere. |
| [Pieces](../lib/dispensa/pieces.ex) | Che cosa può prendere il posto di un pezzo, e in che quantità. |
| [Substitutions](../lib/dispensa/substitutions.ex), [Corpus](../lib/dispensa/corpus.ex) | Quando uno scambio è nuovo e quali ricette approvate lo provano. |
| [Kitchen](../lib/dispensa/kitchen.ex) | Che cosa si può cambiare e che cosa resta fermo. Salva il risultato. |

## I minuti di un piatto

Sono minuti dal frigo alla tavola, per una porzione, arrotondati ai cinque per quello che si cuoce. Li dà [Components](../lib/dispensa/dynamic_recipes/components.ex), uno per ruolo (`total`), con le eccezioni di singoli cibi (`times`):

| Cibo | Minuti | Da dove vengono |
|---|---:|---|
| Pasta di legumi | 15 | Acqua a bollore in 7, cottura 4–6, scolare |
| Pasta di grano o grano saraceno | 20 | Acqua 7, cottura 9–12 |
| Quinoa, bulgur, farro precotto · riso · farro, orzo, miglio | 20 · 25 · 30 | Acqua più il tempo della confezione |
| Polenta istantanea · tradizionale | 15 · 50 | |
| Lenticchie decorticate | 20 | 10 minuti dal bollore |
| Ceci e fagioli secchi interi | 840 | Stima con ammollo dalla sera prima, cambio dell’acqua e cottura completa |
| Tofu, tempeh, burger, polpette, falafel, impanati | 15 | Padella calda, 6–10 minuti |
| Mini Cake Vemondo con bevanda vegetale | 12 | 10 minuti di cottura in padella, una porzione da 75 g |
| Pane con avocado e pomodori | 5 | Tostare il pane e preparare la polpa |
| Gazpacho freddo | 2 | Per il solo gazpacho, cui si accompagnano i legumi |
| Verdure surgelate · fagiolini | 15 · 20 | 8–10 minuti · 13–18 |
| Verdure fresche | 10, 15 o 20 | Spinaci e germogli · zucchine, funghi, broccoli, asparagi, bieta, porri · le altre |

I fuochi lavorano insieme, quindi in un piatto conta il cibo più lento (`Components.together/1`). Le mani no: con due cibi da affettare, come tempeh e funghi freschi, il secondo arriva cinque minuti dopo. Nel procedimento va per primo quello che richiede più tempo e, a pari minuti, la base, perché l’acqua deve scaldarsi mentre si taglia il resto. I minuti dei piatti già in programma si ricalcolano alla lettura. Le frecce non allungano un piatto oltre il tempo del pasto.

Con il tempo del pasto si confronta il lavoro delle mani, non l’orologio (`Components.hands/1`, nella ricetta `hands`). Quello che si scalda, si lessa o si rosola quasi da solo conta 5 minuti se è a tavola entro 15: pasta di legumi, gnocchi, cous cous, ratatouille, impanati, burger, falafel, verdure surgelate o già cotte, zuppe, tofu e tempeh, che sono un solo panetto da tagliare. Accanto a una verdura da pulire anche il panetto conta per intero. Conta 15 se è a tavola entro 20: pasta di grano, riso bianco, quinoa e bulgur. Per esempio, sedanini di lenticchie con ratatouille e tempeh stanno in un pasto da 5, la pasta di grano in uno da 15. Contano per intero le verdure da pulire, la polenta, i cereali lunghi, i legumi secchi e i piatti con più di due cose da seguire insieme sui fuochi. La schermata mostra sempre i minuti veri e sotto **Poco lavoro, il resto è cottura**. «Inventa un piatto» continua a confrontare i minuti totali.

Le [fonti dei tempi](FONTI_RICETTE.md#tempi-di-cottura) sono le confezioni di alcuni prodotti. Il resto è una stima. I tempi specifici del prodotto hanno precedenza sulla stima per il ruolo, anche nelle composizioni con le scorte. Per esempio, una confezione di tramezzini al tofu e il contorno Gias richiedono insieme 5 minuti. Con una base secca da cuocere, una cotoletta da 5 minuti può far parte di un piatto da 30 minuti.

Le [ricette vere](../README.md#ricette-vere) fanno eccezione: quando il sito dice il tempo totale, il piatto prende il maggiore fra quello e il minimo dei prodotti scelti (`site_minutes`), e con il tempo del pasto si confronta il totale, attese comprese. È una stima prudente: un forno acceso 40 minuti non sta in un pasto da 15. Senza quel dato resta il minimo dei prodotti (`at_least`) e il piatto non va da solo nei pasti di fretta. Oltre 180 minuti nessun menù lo mette da solo, nemmeno con «Ho tempo», perché il motore non sa prepararlo in anticipo: lo si sceglie a mano. Il codice è in [cookbook.ex](../lib/dispensa/cookbook.ex).

## Regole che non si scambiano con altro

- Regola vegana, voto «Mai» su prodotti e piatti, alimenti evitati nel piano.
- Un gusto «Mai» o in pausa, al pasto e nei giorni in cui vale.
- Minuti del pasto. Se niente ci sta, il pasto resta vuoto e la schermata lo spiega.
- Filtro **Solo questi negozi**, con gli alimenti di base sempre ammessi.
- Coppie giudicate −2 o −3, salvo un piatto votato 4 o 5 dalla persona.
- Pasti fissati, segnati o passati. Una cena doppia e il pranzo che ne deriva cambiano insieme.

## Che cosa si pesa

Tutto è nella stessa unità. Un prodotto in più da comprare vale 10 punti. Se ci sono più pasti liberi da comporre e un prodotto da acquistare compare una sola volta, lasciare inutilizzata una frazione della prima confezione costa altri 2 punti moltiplicati per quella frazione. Per esempio, usare 100 g di un pacco da 400 g aggiunge 1,5 punti. Questa voce si applica solo con formato noto e senza scorta utilizzabile.

| Voce | Come |
|---|---|
| Energia | Scarto di ogni giorno su una tolleranza del 5,5% e della settimana sul 2,5%. |
| Proteine | Pesa più restare sotto che andare sopra: 10% e 20% nel giorno, 5% e 12% nella settimana. |
| Carboidrati, grassi, sale, fibre | Tolleranze più larghe. Le fibre contano solo sotto l’obiettivo. Per il sale, nella composizione della settimana ogni giorno costa `8 × e²` per i grammi oltre il 120% del riferimento e altri `20 × e²` per quelli oltre il 140%. La ricerca di un piatto applica solo `3 × e²` oltre il 130%. Anche la media della settimana contribuisce al costo. |
| Verdura e frutta | Solo sotto i 400 g al giorno indicati dall’OMS. |
| Confezioni | Prodotti diversi, confezioni, prezzo se il piano ha un budget, deperibili che restano aperti, scadenze vicine. |
| Gusto | Abbinamenti, voti ai prodotti e ai piatti, gusti detti nella consulenza. Ogni gusto trovato nei negozi arriva in tavola almeno una volta. Una delle 90 combinazioni note vale 6 punti in più dei suoi abbinamenti. |
| Prodotti simili a quelli votati | Un prodotto senza voto guadagna o perde fino a 3 punti secondo la media dei voti dati alla sua famiglia, per esempio i falafel. Un solo voto vale al massimo la metà. Un voto diretto «Spesso» ne vale 7 e sostituisce questa stima. |
| Prodotti preferiti | Oltre al voto normale, la prima presenza di un prodotto con voto 5 vale fino a 75 punti. Altri due preferiti possono valere 16 punti ciascuno. Le ripetizioni mantengono il peso ordinario. |
| Piatti preferiti | A settimana intera dimenticare il primo piatto preferito costa 105 punti. Il seme sceglie fino ad altri due preferiti da 22 punti ciascuno. Un piatto «Spesso» ne vale 9. Per i piatti composti a pezzi conta la combinazione precisa dei prodotti, mentre per la varietà contano le famiglie. Valgono anche i piatti di **Inventa un piatto**, di tutti e quattro i pasti, e quelli composti dall’app che la persona ha salvato: quelli salvati e non ancora votati contano come «Spesso». Restano interi, con le dosi scelte fra quelle sensate per ogni prodotto ([Plates](../lib/dispensa/plates.ex)). |
| Idee | Ogni idea che manca alle tre della settimana costa 30 punti, il prezzo dei due o tre prodotti che servono solo a lei. Un terzo del libro, scelto dal seme, vale 15 punti in più, altrimenti tornerebbero sempre le idee con meno prodotti. La stessa idea due volte in una settimana costa 40 punti. |
| Piatti per funzione | Ogni piatto che manca ai due della settimana costa 30 punti, con lo stesso turno e la stessa regola sulle ripetizioni delle idee. |
| Varietà | Stessa proteina, verdura o base in due pasti vicini, stesso piatto due volte, quante volte torna una famiglia. Il piano sceglie tra bassa, media e alta. |
| I tuoi gusti | «Meno spesso» costa 9 punti, «Più spesso» ne vale 5 e «Mi incuriosisce» 4, fra −8 e 14 per piatto. Per lo stesso cibo conta il gusto più preciso. |
| Dolci e novità | Ogni giorno di dolce fuori dalla frequenza scelta costa 50 punti, uno confezionato 22 se si chiedono fatti in casa. Ogni piatto di scarto dal livello di novità costa 13 punti se è una variante e 16 se è tutto nuovo. Con «Nessuna» i due costi salgono a 60 e 80. Contano anche i pasti che restano, pure quando ne manca uno solo. Chi cerca un altro piatto per un pasto non ha questi costi. Senza una scelta non si misura niente. |
| Stagione | I prodotti freschi fuori stagione restano possibili, ma vengono dopo. |
| Freschi a turno | Ogni settimana un ortaggio da cuocere, uno da insalata e uno fra patate, patate dolci e avocado, sfusi e di stagione, valgono 12 punti alla spesa. Dal 27 dicembre 2026 la rotazione di patate, patate dolci e avocado vale 24 punti per una settimana intera se non ci sono deperibili in casa. Il turno passa al successivo la settimana dopo. Lo stesso vale per le verdure pronte o surgelate: due tipi a settimana su una ventina, come fagiolini o champignon, qualunque sia la marca. Quelli da pulire hanno il turno solo se qualche pasto ha più di 15 minuti. Con la novità «Nessuna» non c’è turno. I valori delle tabelle non sono più uno svantaggio per ciò che si vende sfuso, senza etichetta. A colazione e merenda la frutta fresca di stagione viene prima di quella sgocciolata o sciroppata. In un anno simulato i freschi passano da 10,5 a 15,1 usi a settimana e da 30 a 44 alimenti diversi, l’avocado da mai a 27 settimane su 52, contando gli avocado toast. La spesa cresce di circa 1,5 prodotti a settimana; calorie e proteine medie non cambiano. |
| Tempo e verdura | A pranzo e a cena, fino a 15 minuti una verdura fresca da comprare costa 12 punti: viene prima quella già pronta, come insalata in busta, ratatouille, surgelata o in barattolo. Con più tempo quella già pronta costa 6 punti nella settimana e 4 nella ricerca del singolo piatto. Quello che è in casa non paga niente. Le categorie sono in [Greens](../lib/dispensa/greens.ex). |

La ricerca è una ricottura simulata con un numero fisso di passi e un seme, seguita da una rifinitura sistematica. Per ogni piatto a pezzi il motore prova anche a usare una porzione di un deperibile in casa. Se il piatto si ripete, cerca una variante con le proteine, le verdure e le basi già previste nella settimana. La stessa richiesta dà sempre lo stesso menù. Il risultato dipende dal tempo di ricerca e dai prodotti disponibili.

Quando si compongono più pasti, la presenza di una seconda confezione di un deperibile in casa aumenta di altri 8 punti al massimo il vantaggio di usare quella scorta. Se la seconda confezione è a metà, l’aumento è di 4 punti. Le confezioni successive non lo aumentano. Il vantaggio effettivo è proporzionale alla frazione di scorta usata.

### Rotazione dei prodotti preferiti

Quando restano almeno tre giorni con pasti da comporre, [Menu](../lib/dispensa/menu.ex) considera i prodotti votati 5 acquistabili secondo il filtro sui negozi e candidati in almeno un pasto libero. Contano sia i pezzi sia gli ingredienti delle ricette intere. Se il prodotto è già presente in un pasto conservato, anche mangiato, ha già avuto il suo turno. Fra gli altri vengono prima quelli assenti dal menù della settimana precedente; a parità decide il seme. Il peso aggiuntivo è proporzionale ai giorni ancora da comporre su sette. Durante la rifinitura si provano anche sostituzioni in un solo piatto per far posto a un preferito ancora assente.

Il primo utilizzo può giustificare una tappa in più. Comprare un prodotto costa di solito 10 punti, uscire dai negozi preferiti ne costa altri 22 e aggiungere un negozio 18. Le sostituzioni di un singolo pasto e la ricerca manuale mantengono i pesi precedenti.

Quando restano almeno sei pranzi o cene da comporre, il primo utilizzo dei **falafel** con etichetta verificata vale fino a 12 punti, in proporzione ai pasti principali liberi su 14. Occorre un’unica variante verificata tra quelle ammesse, in un negozio preferito e senza voto. Se ci sono già falafel in casa, familiari o con voto 4 o 5, vale la rotazione ordinaria. I falafel Vemondo `4056289451893` arrivano a 150 g per piatto (2,48 g di sale). Per questa confezione e per il Mini Cake manca la lista completa: basta un ingrediente da evitare nel piano per escluderli.

Con **Solo questi negozi** un prodotto di un altro negozio già in casa mantiene la precedenza delle scorte, senza il nuovo incentivo all’acquisto. Per ogni proposta il motore conta tutte le porzioni della settimana, comprese le cene doppie, e verifica che le scorte bastino fino al giorno di utilizzo. Prima riserva le quantità dei pasti già previsti, escludendo quelli passati o registrati. La ricerca **Solo quello che ho in casa** continua a mostrare che cosa si può cucinare adesso.

Prova locale del 23 dicembre 2026 con la ricerca dell’app, prima e dopo la modifica. Sedici simulazioni indipendenti della settimana dell’11 gennaio 2027, semi iniziali da 1 a 16, [profilo di prova](../test/support/kitchens.ex) da 2.450 kcal, casa vuota, nessun voto ai piatti. Con i quattro negozi [predefiniti per la cucina del proprietario](../lib/dispensa/stores.ex) (Esselunga, KoRo, Lidl e Tigros), le cotolette Vemondo `4056489892106` compaiono in queste settimane:

| Voto al prodotto | Prima | Dopo |
|---|---:|---:|
| Nessun voto | 0/16 | 0/16 |
| 4 · Spesso | 10/16 | 10/16 |
| 5 · Preferito | 12/16 | 16/16 |

Con voto 5, i pasti con quel prodotto passano da 32 a 46 su 224 pranzi e cene. La media dei piatti principali diversi passa da 13,0 a 13,1 su 14. Lo scarto medio sulle calorie settimanali passa dallo 0,38% allo 0,41%; nel giorno più basso le proteine passano in media dall’89% all’86% dell’obiettivo.

In una seconda prova, per 12 settimane consecutive dall’11 gennaio 2027, ogni lunedì `Kitchen.compose/5` ha trovato i menù precedenti e la dispensa vuota. Con sette preferiti (cotolette Vemondo, farro, seitan, patate grigliate, avena, ratatouille e tempeh) i prodotti usati almeno una volta passano da quattro a sette. Con cinque preferiti tutti fra gli impanati passano da tre a quattro: i nuggets Coop restano fuori. Quando il solo voto 5 è quello delle Vemondo, le cotolette compaiono in tutte e 12 le settimane sia prima sia dopo. Il voto dà una priorità, senza garantire una frequenza.

## Il libro delle idee

Ogni ingrediente di [ideas.json](../priv/ideas.json) ha un prodotto di riferimento (`id`), i grammi (`g`) e, se serve, le parole che il nome di un sostituto deve contenere (`like`) e i ruoli ammessi (`roles`). Un sostituto ha la stessa famiglia e lo stesso ruolo. Vengono prima quello che è in casa, i negozi preferiti, la stagione, i voti, il prodotto del libro. Un prodotto con negozio «Altro» entra solo se è in casa. Restano validi i voti «Mai», gli alimenti da evitare, **Solo questi negozi** e il controllo vegano. Un «Mai» a un’idea vale con qualsiasi marca. Gli alimenti da evitare si cercano anche negli aromi e nel procedimento.

Aromi, aceto e spezie non sono fra le scorte. La ricetta li elenca in **Ti servono anche**. Fra i piatti che si fanno solo con quello che è in casa diventano facoltativi: **Se li hai, usa anche**.

Una verdura può avere delle sostitute in `or`. Ognuna porta le parole per il nome e i passaggi: `called`, `the` e `do`, che nel testo stanno al posto di `{called}`, `{the}` e `{do}`. A parità di scorte, negozi, stagione e voti la verdura cambia da un menù all’altro. Il gusto di una persona passa dai suoi voti e dagli alimenti da evitare, mai dal libro, che è di tutti.

Le idee da 5 minuti si assemblano: cereali, legumi e verdure già cotti, tofu che si mangia freddo, al più il microonde o il tostapane. Quelle con `hands` si cuociono quasi da sole, senza verdure da pulire: `minutes` sono i minuti sull’orologio, `hands` quelli che contano. Un sostituto più lento, come la polenta tradizionale al posto di quella istantanea, allunga i minuti dell’idea.

La ricetta salvata ha per `template` l’idea e un codice che dipende dai prodotti. Cambiare marca in **Oggi** crea un’altra ricetta della stessa idea; un alimento diverso la trasforma in un piatto a pezzi. Per aggiungere un’idea basta una riga nel file: [ideas_test.exs](../test/dispensa/ideas_test.exs) controlla prodotti, energia e parole.

Medie su 16 settimane per riga, 25 dicembre 2026, con lo stesso catalogo (15.928 schede), prima e dopo il libro e il conteggio del lavoro delle mani:

| Persona di prova | Prodotti | Confezioni | Deperibili aperti | Piatti diversi su 14 | Settimana | Giorno più lontano | Proteine del giorno più basso |
|---|---:|---:|---:|---:|---:|---:|---:|
| 2.450 kcal, Esselunga e Tigros | 24,9 → 28,0 | 31,8 → 33,6 | 123 → 229 g | 13,1 → 13,6 | 0,4% → 0,6% | 2,9% → 2,5% | 90% → 89% |
| 2.100 kcal, Esselunga e Tigros | 25,1 → 27,7 | 29,4 → 32,1 | 82 → 349 g | 12,6 → 13,4 | 0,4% → 0,7% | 3,2% → 2,4% | 88% → 89% |
| 2.450 kcal, solo Lidl | 25,4 → 29,3 | 34,2 → 34,6 | 112 → 309 g | 12,9 → 13,7 | 0,6% → 0,7% | 3,1% → 2,9% | 88% → 83% |

## Piatti per funzione

Il libro nomina i prodotti. Un piatto per funzione nomina quello che serve: «una base, un sugo pronto, una proteina saporita, qualcosa di fresco». Così i ceci al curry, che come proteina danno 7 g a porzione e non venivano mai scelti, diventano il sugo di un riso con tofu affumicato, e un sugo pronto arrivato ieri entra negli stessi piatti senza scrivere niente.

- Una **scheda** appartiene al ruolo, non al prodotto: `vegetable_stew` può essere un sugo da 185 g, `corn` una nota croccante da 90 g. Un alimento può avere più funzioni.
- Uno **schema** di [schemes.json](../priv/schemes.json) elenca i posti (`slots`) e la funzione che li occupa (`take`). `families`, `not` e `roles` restringono la scelta, `doses` cambia i grammi. I posti con `each` danno un piatto diverso per ogni alimento, gli altri restano aperti e girano.
- Due alimenti con un abbinamento sotto zero in [pairings.json](../priv/pairings.json), della stessa famiglia o di due cucine diverse non si incontrano mai. Vale anche per i posti aperti.
- Nome, passaggi e minuti vengono dai prodotti nel piatto. Voti, cambi di marca, negozi, esclusioni e scorte funzionano come per le idee.
- `brief` dà allo schema una seconda versione, senza la verdura cruda da lavare e tagliare: un riso con ceci al curry e tofu resta un piatto anche quando il tempo è poco.
- Lavare e tagliare la verdura cruda conta nei minuti: 15 per cavolo cappuccio e verza, 10 per le carote, 6 per i cetrioli. Tofu e tempeh a cubetti restano veloci.
- Ogni menù vede al massimo due piatti per schema, su alimenti che cambiano con il seme, più quelli graditi.

Quando il catalogo cresce, questo comando elenca gli alimenti che nessun menù usa e i ruoli senza scheda. Non usa database, rete o modelli:

```bash
MIX_ENV=test mix run --no-start scripts/unused_foods.exs --weeks 24 --shops Esselunga,Tigros
```

Con Esselunga, KoRo, Lidl e Tigros, 2.450 kcal e casa vuota, in 24 settimane simulate i tipi di alimento usati a pranzo e cena passano **da 47 a 57 su 69**. Il sale medio dichiarato passa da 4,0 a 4,8 g al giorno, con una settimana massima di 5,4 g; molte etichette non lo dichiarano, quindi è un minimo. Medie di `verify_menu.exs` su 16 settimane, prima e dopo:

| Profilo | Prodotti diversi | Confezioni | Deperibili aperti |
|---|---|---|---|
| 2.450 kcal, Esselunga e Tigros | 28,1 → 28,3 | 33,9 → 35,8 | 225 → 392 g |
| 2.100 kcal, Esselunga e Tigros | 27,7 → 29,7 | 32,1 → 33,6 | 349 → 392 g |
| 2.450 kcal, solo Lidl | 29,3 → 28,5 | 34,6 → 34,3 | 309 → 315 g |

## Due verdure, due condimenti, pane e semi

- **Una seconda verdura.** Un piatto può averne due, come pomodorini e cetrioli o funghi e spinaci, se [pairings.json](../priv/pairings.json) dà alla coppia almeno 1. La seconda è mezza porzione (posto `W` in `Dispensa.Menu`) e i suoi minuti contano. Sughi, stufati di verdure e sottaceti restano da soli. In «Oggi» il pulsante è «Un’altra verdura».
- **Un secondo condimento.** Salsa di soia e semi, tahina e limone, avocado e semi: a pranzo e a cena il condimento può avere un seguito (posto `S`), se la coppia vale almeno 1. Il secondo può essere limone, semi, lievito, olive (in mezza dose), capperi, senape, ketchup o aceto. Gli ultimi quattro non sono mai l’unico condimento di un piatto composto. La salsa di soia segue soltanto l’avocado, in mezza dose (5 g) per il sale, e solo in piatti con riso, cereali o insalata, come una poke: mai con pasta, pane o piadina. Il nome del piatto cita solo il primo, i passi entrambi. In «Oggi» il pulsante è «Un altro condimento».
- **Verdure riconosciute.** Fagiolini, champignon, spinaci, carciofi e le altre verdure che il catalogo chiamava solo «ortaggi» ora hanno il loro ruolo, deciso da nome, ingredienti, sale e grassi: fresche, surgelate, già cotte o condite ([Vegetables](../lib/dispensa/vegetables.ex)). Restano generiche le cipolle, che nessuno mangia a piatti, e le confezioni di cui non si capisce lo stato. Succhi, omogeneizzati, piatti pronti a base di pasta o riso, impanati e salse non contano come verdura. Anche i surgelati passano di qui: piselli, spinaci o fagiolini surgelati hanno il loro nome, invece di un generico «verdure miste». Legumi crudi, fritti, pastellati e soffritti surgelati restano fuori.
- **Polenta pronta.** Quella in panetto è una base come le altre, da 120 a 200 g: si taglia a fette e si dora in padella o in friggitrice ad aria per circa 10 minuti.
- **Pane e semi a colazione.** Il pane comune entra dove c'erano solo pan bauletto e fette biscottate, tranne quello con olive, pomodoro o cipolla. I semi stanno nello stesso posto della frutta secca, in porridge, yogurt e avena.

### Le lacune si vedono così

Le ricette vere controllano i menù. L’elenco è privato e resta fuori dal repository: ci entrano solo i conteggi di [food_pairs.tsv](../test/fixtures/food_pairs.tsv), cioè quante ricette salate (piatti e insalate) ci sono, quante hanno un alimento e quante ne hanno due insieme, e le proporzioni di [food_ratios.tsv](../test/fixtures/food_ratios.tsv). Nessun titolo, sito o link. «Attese» sono le ricette che avrebbero entrambi per puro caso.

```bash
MIX_ENV=test mix run --no-start scripts/coverage.exs [ricette.json] [--all] [--update]
```

Senza database, rete o modelli, in circa un minuto compone settimane di quattro persone di prova in quattro mesi e stampa:

- **assurde**: coppie in almeno due piatti, con almeno 5 ricette attese e viste al massimo un quinto di quelle;
- **mancanti**: almeno 10 ricette e 1,3 volte il caso, mai proposte anche se un piatto le può contenere;
- **piatti mai visti**: nessuna coppia di alimenti (olio, limone e semi a parte) sta insieme in una ricetta. Contano gli alimenti con almeno 10 ricette;
- le coppie comuni che nessun piatto può contenere, i voti di [pairings.json](../priv/pairings.json) che le ricette smentiscono e i ruoli senza posto nei piatti composti.

- **proporzioni lontane dalle ricette**: quanto c’è, non solo che cosa (vedi sotto).

Ogni elenco mostra le prime 8 righe, `--all` tutte. `--seeds` cambia le settimane per persona e mese (4).

**Quando cambia l’elenco delle ricette** si rigenerano i conteggi con `scripts/coverage.exs ricette.json --update`, si lancia il test qui sotto e si guarda il diff. Le schede con `"partial": true` non contano.

`coverage_test.exs` ferma la pubblicazione se un tipo con almeno dieci prodotti non ha un posto né una spiegazione, se una coppia comune non sta in nessun piatto, se un voto contraddice le ricette o se dodici settimane simulate propongono una coppia assurda con almeno 10 ricette attese (sotto, una ricetta in più o in meno è un caso: lo script le elenca lo stesso). Le eccezioni sono in `@known`, nello stesso file, ognuna con il motivo. Davanti a un caso nuovo si corregge `pairings.json` oppure si aggiunge la riga.

### Quanto, non solo che cosa

Delle ricette che dicono le quantità (`amounts`) si tiene, per ogni coppia di alimenti presente in almeno 12, il rapporto fra i grammi al 10%, a metà e al 90%, e lo stesso per un alimento contro tutto il resto del piatto. I grammi sono quelli delle ricette: pasta, riso e cereali a secco, legumi cotti. Un prodotto dell’app venduto in altra forma (legumi secchi, cereali pronti, pasta fresca) si converte con la regola di `Doses.told`.

Una dose è segnalata quando è oltre 1,5 volte sotto il 10% o sopra il 90%. Non si cercano le scelte del proprietario: meno pasta e riso dei siti con più verdura e proteine, e condimenti scarsi quanto si vuole. Fra due condimenti conta solo la quota di ognuno sul piatto. Due verdure stanno insieme come una porzione e mezza, ognuna con la sua dose: si segnala solo un pizzico sotto i 40 g.

La prova ferma la pubblicazione oltre il doppio, in due modi: da tre piatti in su nelle stesse dodici settimane delle coppie assurde, e per le porzioni usuali di ogni coppia che un piatto può contenere (226 coppie). Il secondo serve perché una dose sbagliata spesso fa solo sparire il piatto dai menù, ma resta in quello che si compone con le scorte. Le eccezioni sono in `@odd`: olive e pomodori secchi con la pasta, e il sedano, che nelle ricette è un gambo per il soffritto e nei menù è la verdura.

Il 27 dicembre 2026, con 2.969 ricette salate (2.109 con almeno due quantità), 16 proporzioni su 891 pranzi e cene sono fuori fascia, quasi tutte in un piatto o due. Nessuna è una dose che chi cucina scarterebbe, quindi le dosi non sono cambiate. Il controllo vede solo le coppie con 12 ricette e non giudica la porzione intera, che le ricette non dicono.

Con la seconda verdura, in 26 settimane simulate con Esselunga, Lidl e Tigros, i piatti con due verdure passano da 7 a 126 su 364, gli usi di prodotti freschi sfusi da 13,3 a 16,6 a settimana, la verdura da 589 a 652 g al giorno. Con il secondo condimento 119 piatti su 364 ne hanno due. In media su quattro serie da 26 settimane calorie, proteine e sale restano uguali, la verdura passa da 647 a 636 g al giorno e i prodotti diversi sono circa 32 a settimana. Con le verdure riconosciute e a turno, sulle stesse quattro serie i piatti con due verdure passano in media da 109 a 138 su 364 e la verdura da 636 a 656 g al giorno; i freschi sfusi scendono da 16,8 a 15,8 usi a settimana. I fagiolini avevano voti prudenti con quasi tutto e uscivano meno che nelle ricette vere: rialzati i voti, sulle 104 settimane i loro piatti passano da 11 a 20 (l’1,4% dei pranzi e delle cene; nelle ricette l’1,7%). Restano scoperte 3 coppie comuni su 147: avocado con sugo, ketchup con olio, grattugiato vegetale con lievito.

## Scegli un altro piatto

`Menu.choices/4` usa una ricerca diversa. Per una dozzina di proteine, per i piatti votati 4 o 5 e per le combinazioni note costruisce il piatto migliore intorno al resto della settimana. Poi ordina le proposte in modo che due vicine non si somiglino. I piatti «Preferito» vengono prima di tutti.

[Offers](../lib/dispensa/offers.ex) la interroga in parallelo, fuori dalla pagina, e restituisce cinque elenchi:

- i piatti salvati, inventati o composti dall’app, nei pasti per cui sono nati. Quello che chiede uno strumento di cui non si sa niente apre prima la domanda. Da **Hai già tutto in casa** un piatto salvato toglie solo sé stesso, e solo se le scorte bastano per la sua dose;
- **Hai già tutto in casa**, fino a 150 piatti, così il numero mostrato è quello vero;
- **Hai già tutto, con più tempo**, quando il pasto ha un limite;
- **Con qualcosa da comprare**, al massimo 18, ognuno con i prodotti che mancano. Un piatto già possibile con le scorte non si ripete qui con una dose più grande, solo se con un altro prodotto è più veloce;
- **Dal ricettario**, solo per una ricerca: ricette fisse e piatti della persona con quelle parole.

Chi chiede un prodotto o scrive qualche parola vede anche i piatti che superano il tempo del pasto, con i minuti, e quello che il pasto ha già, segnato «già in programma». Ogni parola deve trovarsi nel nome del piatto o in un suo prodotto. [Finder](../lib/dispensa/finder.ex) riconosce anche singolare e plurale. «Pizza» da sola non seleziona il pane in padella fatto con farina per pizza. Le ricette dinamiche danno precedenza alla confezione richiesta prima di raggruppare le varianti con lo stesso nome. Restano validi i voti «Mai», le esclusioni e **Solo questi negozi**.

Con le sole scorte (`home: true`):

- entrano solo prodotti presenti, in porzioni che ci stanno. Per i piatti a pezzi un avanzo può valere come porzione se arriva all’80% della dose minima. Piadine, burger di soia, marinara e porzioni fisse restano interi. Per le cotolette Vemondo servono multipli di 100 g, per i bastoncini 80 o 160 g, per tramezzini e ravioli al vapore una confezione da 150 g;
- valgono anche le tecniche riservate alla dispensa. A colazione e merenda ci sono pure le [composizioni con pochi ingredienti](CUCINA_CON_LE_SCORTE.md#dal-prodotto-al-piatto-con-pochi-ingredienti), a pranzo e cena bastano i piatti a pezzi;
- quello che scade prima del giorno del pasto non conta (`Offers.counted/4`). La stessa regola vale per le frecce, per la scritta «in casa» e per quello che la pagina dice che manca;
- una proteina con una base è un piatto anche senza verdura, tofu e lievito da soli no;
- un prodotto che serve a un pasto dei prossimi 14 giorni resta disponibile, ma a parità di piatto passa dopo. Se il piatto scelto lo toglie a un altro pasto, l’app lo rimette nella lista della spesa e lo dice;
- l’olio si considera in casa finché la persona non lo conta, anche a zero (`Stock.with_staples/1`).

La pagina ripete la ricerca quando cambia qualcosa nella cucina. Non salva niente finché non si sceglie un piatto.

## Le tre scelte

`Discover.find/8` parte dai candidati di ogni altra ricerca (`Kitchen.ideas/7`), senza modello. Voti «Mai», regola vegana, alimenti evitati, **Solo questi negozi**, sole scorte e strumenti assenti escludono. L’intenzione ordina quello che resta.

[Habits](../lib/dispensa/habits.ex) riduce un piatto a forma (coppa, porridge, piatto di pasta), alimento principale, alimenti accanto e tratti come cremoso o al cacao. Conta i tipi di alimento, non i prodotti: un’altra marca, qualche grammo in più, un condimento o una bevanda non fanno un altro piatto. La distanza si misura dai piatti votati 4 o 5, anche mai serviti, e da quelli segnati nelle ultime 12 settimane. Un piatto votato dista zero da sé stesso. «Nei tuoi menù degli ultimi mesi» guarda invece solo i menù. Colazioni e merende si confrontano tra loro, pranzi e cene tra loro.

| Scelta | Distanza | Se non basta |
|---|---|---|
| Vai sul sicuro | Nessun passo, o un passo che non cambia né forma né alimento principale | Un passo, con un alimento principale già conosciuto |
| Fammi scoprire | Un passo: forma o alimento principale | Due passi, con qualcosa di familiare. Poi qualunque piatto diverso |
| Sorprendimi | Almeno due passi | |

Senza voti e senza diario la frase riporta solo fatti sul piatto. Le proposte sono al massimo 12. Prima vengono quelle che stanno nel tempo del pasto, poi al massimo sei più lunghe, segnalate.

- **Avanzi.** Il resto di un deperibile esclude quello che altri pasti dei 14 giorni successivi hanno già impegnato, una cena doppia compresa. Quello che prende il primo piatto risulta da comprare per il secondo. Se la merenda è dopo cena, la cena dello stesso giorno non vale. Il secondo piatto viene da una vera ricerca su un pranzo o una cena libera, entro due giorni, nei grammi rimasti. La pagina la fa solo per la scheda aperta, dopo averla mostrata. La durata da aperto non è nel catalogo.
- **Scelta.** La pagina rilegge la cucina e `Discover.choose/5` ripete i controlli. Se pasti, voti, scorte o negozi sono cambiati riparte la ricerca. Un piatto salvato per dopo o una risposta su uno strumento non la invalidano.
- **Tempi misurati** il 25 dicembre 2026 in locale su 4 core, dal tocco alla scheda nel browser: circa 1,4 secondi per la merenda e da 1,9 a 2,4 per la cena. Il calcolo della sola ricerca prende circa 0,6 e 2 secondi. Con la ricerca degli avanzi per tutte le proposte erano da 1,0 a 1,4 e da 3,1 a 3,7.

### Creme da comprare

`crema-cacao`, `crema-fondente` e `pasta-tofu` con il vellutato si propongono anche quando i prodotti mancano in casa, a chi ha il frullatore. Chi non lo ha detto le trova solo nelle tre scelte, con la domanda, e fra i piatti salvati: nei menù automatici non entrano, neppure se votate. Contro il tempo del pasto contano i 10 minuti di lavoro. I 25 o 30 in frigorifero (`chill`) si leggono a parte e non sono mai chiamati cottura.

Una crema votata «Preferito» torna nei menù anche quando è da comprare, al massimo una volta a settimana, se la merenda ha almeno 15 minuti. Con i 5 minuti iniziali non ci sta. La stessa frequenza vale per i piatti composti che la persona ha salvato.

### Attrezzatura

Una tecnica dichiara gli strumenti in `tools`. Per gli altri piatti [Tools](../lib/dispensa/tools.ex) li legge dai passaggi: «in friggitrice ad aria o in forno» chiede uno dei due, «in padella o in forno» niente. «Inforna» e «cuoci al forno» chiedono il forno o la friggitrice ad aria. Il microonde che scalda soltanto non è uno strumento necessario, quello che cuoce sì. Con uno strumento assente il piatto esce da menù, elenchi, salvati e proposte di **Inventa un piatto**. `Kitchen.drop_unusable/3` toglie quelli già in programma, tranne fissati, segnati e passati, e la pagina li ricompone. Uno strumento sconosciuto non cambia i piatti di prima.

### Dopo cena

Il dopocena è lo spuntino dello stesso giorno, con la stessa chiave e il campo `after_dinner`. `Kitchen.day_slots/3` dà l’ordine dei pasti. `Kitchen.after_dinner/5` rifiuta pasti segnati, passati, saltati o fissati con «Fissa». Una merenda fissata perché scelta dalla persona si può spostare. Il posto è del giorno, non del piatto: resta se la settimana si ricompone, se due merende si scambiano e, in `late`, finché il pasto è saltato.

### Colazioni e merende inventate

[Light](../lib/dispensa/invention/light.ex) sceglie i prodotti adatti e [Checks](../lib/dispensa/invention/checks.ex) controlla le risposte. Una ricetta conserva i pasti per cui è nata: una colazione non finisce a cena. I test usano risposte finte: **per colazioni e merende nessuna chiamata al modello vero è stata fatta**, quindi la qualità delle idee resta da provare.

Le medie di `verify_menu.exs` con quattro semi per profilo sono identiche prima e dopo queste novità, per una cucina che non le usa.

## Gusti, dolci e novità

Tutto sta nel documento della cucina (`rules`, `sweets`, `novelty`, `trials`, `trial_prompts`). Una chiave assente vuol dire nessuna scelta.

**Gusti.** Una regola riguarda un tipo di cibo o un piatto, con forma e pasto facoltativi. La forma si legge dal prodotto e dai passaggi: tofu a cubetti, a fette, sbriciolato, in crema, vellutato, affumicato o alle erbe; verdura cruda o cotta. Solo la persona può escludere. `Kitchen.drop_refused/4` toglie i pasti ancora da mangiare che un «Mai» o una pausa rifiutano, tranne fissati, segnati e passati. Se rifiutano il pranzo di una cena doppia ancora da cucinare, se ne va anche la cena. Valgono anche per elenchi, tre scelte, frecce, sostituzioni in **Spesa** e **Inventa un piatto**. Nella ricerca con le sole scorte un piatto «Meno spesso» viene dopo tutti gli altri. Le frecce saltano anche i prodotti che ricomporrebbero un piatto votato «Mai».

**Domande.** `Rules.guesses/4` è l’unico posto da cui escono, al massimo due per volta, e non le salva. Dai voti servono tre piatti diversi concordi e nessuno contrario. Dalle risposte dopo la cucina ne servono due, andati male con lo stesso cibo nella stessa forma e mai bene. Un’altra marca o un altro riso non fanno un altro piatto. Lo stesso cibo fa una sola domanda. Un sì diventa un gusto leggero, mai un’esclusione. Un gusto nato così e poi tolto vale come un no, e non viene richiesto.

**Dolci.** `Sweets.kind/3` guarda i ruoli: dessert, gelati, pasticceria, biscotti, caramelle, tortine e barrette sono confezionati; cacao e creme dolci sono fatti in casa, il cioccolato solo se i passaggi lo sciolgono, lo frullano o lo cuociono. Un prodotto solido con cacao o cioccolato nel nome, come una granola o dei ceci al cioccolato, conta come confezionato. Bevande, yogurt e proteine in polvere al cacao non contano. Si contano solo gli spuntini. Con «Dopo cena» ci vanno i dolci nuovi. Un posto scelto a mano per quel giorno prevale.

**Novità.** Un piatto è noto se uno gradito ha la stessa forma e lo stesso alimento principale, è una variante se ne cambia uno, altrimenti è nuovo. Prova locale del 25 dicembre 2026: due serie di sei settimane consecutive segnate per intero, profilo da 2.450 kcal, due colazioni votate, prima settimana esclusa.

| Livello | Noti | Varianti | Nuovi |
|---|---:|---:|---:|
| Come viene | 54% | 25% | 21% |
| Nessuna | 100% | 0% | 0% |
| Poche | 81% | 15% | 5% |
| Un po’ ogni settimana | 60% | 30% | 11% |

Ogni livello quindi riduce le novità. Nessuno ne porta più di adesso. La pagina lo dice senza numeri, perché cambiano con la cucina.

**Com’è venuto?** Si chiede per un pasto di oggi o di ieri fatto di più prodotti, anche veloce, o che ha richiesto più di cinque minuti, una volta sola, mai per una seconda porzione o un pasto fuori. Tre domande di fila senza risposta mettono in pausa, e la terza lo annuncia. Una risposta azzera il conto, un pasto riportato a «da mangiare» senza risposta non conta. L’interruttore in **Impostazioni** riaccende. Con ogni risposta restano prodotti, dosi e passaggi di quel giorno: riportare il pasto a «da mangiare» la mette da parte, segnare lo stesso piatto la ritrova. Si tengono le ultime 200.

I minuti detti contano solo se superano quelli della ricetta e finché i passaggi sono gli stessi. Si sommano al lavoro, quindi un piatto può uscire da un pasto breve. Nei menù valgono anche per il piatto a pezzi con gli stessi prodotti.

## Quando uno scambio è provato

Le fonti sono le ricette scritte a mano di [recipes.json](../priv/recipes.json) e [ideas.json](../priv/ideas.json), elencate in [corpus.json](../priv/corpus.json) con id, revisione, permesso, dolce o salato, forme frullate e impronta di ingredienti, dosi e passaggi. Una ricetta modificata smette di contare finché qualcuno la rilegge: il test [substitutions_test.exs](../test/dispensa/substitutions_test.exs) indica la nuova impronta. Per ritirarne una si aggiunge il suo id in `withdrawn`; i pasti salvati restano come sono. I piatti di un modello, importati o votati non contano. Per una fonte esterna si scrivono nel file anche gli `ingredients`.

Uno scambio è provato se in una stessa ricetta compaiono il nuovo alimento e quelli che caratterizzano il piatto, con lo stesso dolce o salato e lo stesso uso, frullato o no. Dolce o salato e frullato o no li dice il piatto, non il pasto in cui si mangia. Il tofu vellutato, compatto, affumicato e alle erbe sono forme diverse; un prodotto senza categoria è una forma a sé. Un’altra marca della stessa forma non è uno scambio. Senza prova il motivo è **abbinamento da verificare**, e il prodotto non viene escluso da nient’altro.

Una variante salvata con uno scambio si ricontrolla prima di tornare fra le proposte, anche se votata; i pasti già in calendario e la ricetta salvata restano. Con la variante, o con il pasto, restano conteggi, fonti e versione del corpus, e la scheda del piatto dice su quante ricette approvate si basa lo scambio.

La prova si chiede:

- alle tecniche con le scorte che mettono un tipo di tofu al posto di un altro alimento. Le creme con il vellutato scritte con le loro dosi (compresa la pasta) restano, come le altre alternative riviste a mano (frutta, cereali, sughi);
- allo scambio che **Spesa** propone da sola, per ogni cambio di forma in una ricetta, un’idea, una tecnica o un piatto inventato.

Frecce ed elenco in **Spesa** mostrano il motivo accanto ai tofu non provati. I piatti composti pezzo per pezzo, le colazioni e i piatti per funzione nascono dagli abbinamenti e non sono scambi.

## Ricette vere

[Cookbook](../lib/dispensa/cookbook.ex) tiene le ricette dei siti e le ordina per quello che manca in casa. [Shelf](../lib/dispensa/cookbook/shelf.ex) sceglie quali prodotti valgono per un ingrediente: solo quelli semplici, mai uno condito o aromatizzato al posto di quello naturale. [Doses](../lib/dispensa/cookbook/doses.ex) decide i grammi. Un record può avere `amounts`, `{forma: grammi}` dell’intera ricetta: cereali e pasta a secco, legumi cotti e sgocciolati, verdura e frutta crude, 1 ml = 1 g; Dispensa li converte se il prodotto scelto è secco o già cotto (lo dice l’energia per 100 g). Con almeno due alimenti principali con una quantità, un solo fattore porta la ricetta all’energia del pasto e ogni alimento principale si può spostare di 0,8–1,26 (verdure 0,9–1,1), gratis fino a un rapporto di 1,25 fra due e mai oltre 1,6; se le proteine restano sotto il 75% anche così, il rapporto non supera 1,25: è inutile deformare la ricetta. La pasta, il riso e le altre basi non superano la porzione più grande dei menù. Condimenti (fascia Tocchi) come da ricetta, fino al massimo dell’app. I massimi per alimento, per due proteine o due basi insieme, il peso del piatto e le scorte riducono il fattore per tutti; un alimento che in casa basterebbe solo per meno di tre quarti dell’energia è da comprare. Il piatto composto ha `proportions` e nei menù cambia solo per intero (×0,8, ×1, ×1,25; olio mai in aumento, piadine e altri pezzi sempre interi).

Senza quantità prova le porzioni sensate di ogni prodotto, due prodotti alla volta, e tiene la combinazione più vicina a calorie e proteine del pasto: più energia vuol dire più pasta, più proteine vuol dire più ceci. Dove i prodotti sono poco proteici il piatto resta sotto l’obiettivo, e la scheda lo mostra. [Store](../lib/dispensa/cookbook/store.ex) conserva l’elenco nel database.

Gli abbinamenti che tornano spesso in quelle ricette e che la tabella non conosceva, come avocado e mais o carote e sedano, sono stati aggiunti a [pairings.json](../priv/pairings.json) dopo una rilettura. L’effetto sui menù è piccolo, perché un piatto a pezzi ha di solito una sola verdura: su 112 pranzi e cene simulati, prima e dopo, calorie e proteine medie non cambiano e i tipi di alimento passano da 53 a 56.

## Misure

```sh
MIX_ENV=test mix run --no-start scripts/verify_menu.exs --seeds 16
```

[Lo script](../scripts/verify_menu.exs) compone settimane intere per persone inventate, con il catalogo distribuito e la casa vuota, senza database e senza rete. Medie su 16 settimane per riga:

| Persona di prova | Prodotti | Confezioni | Prodotti a peso | Piatti diversi su 14 | Settimana | Giorno più lontano | Proteine del giorno più basso | Verdura fresca, fino a 15 minuti | Verdura fresca, con più tempo |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 2.450 kcal, Esselunga e Tigros | 25,6 | 37,8 | 6,5 | 13,7 | 0,4% | 2,8% | 91% | 0% | 86% |
| 2.100 kcal, Esselunga e Tigros | 24,6 | 34,9 | 5,9 | 13,1 | 0,5% | 3,7% | 87% | 0% | 83% |
| 2.450 kcal, solo Lidl | 25,1 | 34,6 | 8,3 | 13,2 | 0,7% | 2,8% | 85% | 0% | 96% |

Nella prova del 24 dicembre 2026 con 10.192 prodotti, tutte le 48 settimane hanno coperto 28 pasti. Lo scarto calorico massimo è stato dell’1,4% sulla settimana e del 7,4% in un singolo giorno. Il minimo giornaliero di proteine è sceso al 79% dell’obiettivo (2.100 kcal, seme 2). Con i 6.091 prodotti precedenti i valori erano 1,3%, 7,7% e 80%: il catalogo più grande non cambia la qualità media delle settimane. La seconda prova usa un profilo sedentario e verifica che la consulenza abbia accettato davvero le 2.100 kcal. La quota di verdura fresca considera i contorni classificati da [Greens](../lib/dispensa/greens.ex) a pranzo e a cena. Fra i pasti con più tempo sono compresi quelli senza limite di minuti.

«Prodotti» conta i codici distinti. «Confezioni» conta quelle necessarie per i formati noti. «Prodotti a peso» conta i codici per cui servono grammi o millilitri, compresi i legumi in scatola senza resa nota. Dalla seconda settimana la lista tiene conto di quello che è rimasto in casa. I test usano una ricerca più breve (`config :dispensa, Dispensa.Menu, steps: 600`) e controllano le regole. Le prove sulla qualità di una settimana stanno in [menu_search_test.exs](../test/dispensa/menu_search_test.exs) e usano la ricerca dell’app.

### Verifica dell’archivio Open Food Facts

Il 24 dicembre 2026 [ArchiveCatalog](../lib/dispensa/discovery/archive_catalog.ex) ha confrontato le 12.563 schede dell’[archivio](../README.md#archivio-open-food-facts) con l’estratto originale del 22 dicembre. Rispetto a `153ef10` restano invariate le 1.291 schede generate e si aggiungono 3.743 codici: 1.338 per le proposte automatiche e 2.405 per uso manuale. Questi ultimi hanno `manual_only: true` e nessun ruolo automatico, anche con voto 5 o scorte in casa. Le [letture delle confezioni](FONTI_RICETTE.md#verifiche-del-24-dicembre-2026) sono verifiche puntuali.

Il comando `--audit` dello [script di selezione](../scripts/promote_off.exs) assegna un solo esito a ogni codice. Il primo riesame (`f2bfd68`) aveva già recuperato 934 codici. La tabella mostra i **2.809 recuperi successivi** per causa di esclusione in quella versione, con un esempio per causa. L’ultima colonna conta le 7.072 schede rimaste fuori dopo quel riesame, prima della [seconda lettura](#seconda-lettura-delle-schede-escluse). Superato un controllo, una scheda può fermarsi a un altro.

| Primo ostacolo | Per i menù | Solo a mano | Esempio del riesame | Ancora fuori |
|---|---:|---:|---|---:|
| Forma o preparazione | 75 | 1.448 | Avocado Hass in grammi di polpa; patatine classiche da aggiungere a mano. | 1.474 |
| Ingredienti | 144 | 756 | Per La Super il produttore conferma i «pomodori semi dry» che OFF non riconosceva. | 2.480 |
| Identità | 65 | 182 | Muesli BIO Jordans ricercabile col codice OFF `11994211`, nocciole MD riconosciute dall’unico ingrediente. | 134 |
| Peso sgocciolato | 73 | 0 | Per i ceci Gustato si indicano i grammi da sgocciolati anche se manca la resa della lattina. | 8 |
| Possibile doppione | 27 | 0 | Il farro Coop `8001120722461` e `8001120599520` conserva due codici e due saldi separati. | 0 |
| Fonte discordante | 14 | 19 | Entità HTML in Ca’Bianca; per Combino 400 g di confezione, ignorata la porzione in ml. | 52 |
| Valori o soglie | 4 | 0 | Le foto correggono due tabelle Esselunga; per il cioccolato Otto conta il maltitolo. Il grattugiato da 4,4 g di sale per 100 g si usa in dosi da 5 o 10 g. | 794 |
| Avviso sulla scheda | 2 | 0 | Latte fra le possibili tracce del minestrone Tigros. Per Soya Classic resta l’avviso di OFF. | 2.130 |
| **Totale** | **404** | **2.405** | | **7.072** |

Fra le 2.480 schede fermate agli ingredienti, 2.182 non hanno una lista sufficiente, 202 contengono ingredienti non riconosciuti, 89 ricette richiedono conferma e 7 analisi mancano o sono discordanti. Fra le 794 fermate ai valori, 315 hanno calorie incoerenti, 311 superano la soglia interna di 3 g di sale per 100 g o ml, 95 superano la tolleranza sulla somma dei nutrienti e 73 hanno anomalie dei macro. Per gli otto legumi residui sono incerti la composizione o lo stato di preparazione.

Guardando anche oltre il primo ostacolo, 4.110 schede escluse non hanno la lista degli ingredienti, 3.884 non hanno l’unità e 4.499 non indicano il formato. I conteggi si sovrappongono. Fra le 1.102 schede senza ruolo, 192 hanno tutti gli otto campi controllati dallo script. Anche una scheda completa può richiedere una verifica della resa o della preparazione, ad esempio per infusi, polveri e capsule.

```sh
MIX_ENV=test mix run --no-start scripts/verify_off.exs tmp/piatti-off.jsonl
```

Lo [script](../scripts/verify_off.exs) chiede un prodotto alla volta a `Offers.find`, con dispensa vuota, spesa libera e nessun voto. Salva il primo piatto trovato con una dose positiva di quel codice. È una prova di utilizzo su richiesta: i vincoli di tempo dei pasti automatici restano attivi nella prova settimanale.

Prima della seconda lettura, su 5.491 codici in catalogo 3.084 hanno dato un piatto: tutti i 2.629 automatici generati e 455 dei 457 già presenti. In `153ef10` erano 1.713. Oltre ai 1.338 recuperi automatici sono diventati utilizzabili su richiesta 33 prodotti già presenti, tra cui udon secchi, pastina, creme da cucina e ravioli Mulan. Restano manuali il wrap `4056489983507` (peso unitario e ingredienti incerti) e le polpette `8445290574527` (esiste anche una versione con albume).

In 80 settimane simulate senza voti (16 semi per ciascuno dei tre profili sopra, più un profilo senza preferenze e uno solo MD), tutti i 2.240 pasti sono stati coperti. Dei 1.338 recuperi automatici, 584 sono entrati fra i candidati prima della ricerca e 98 sono stati scelti almeno una volta. Nessuna scheda manuale era fra i candidati. Fra tutti i 3.743 recuperi, 971 hanno un negozio esplicito, di cui 282 almeno uno fra Esselunga, KoRo, Lidl e Tigros. I restanti 2.772 rimangono «Altro»; il marchio da solo non assegna il negozio.

Con questi quattro negozi preferiti e un solo voto 5 alla volta, i falafel Vemondo, il contorno Gias e le cotolette Vemondo sono comparsi ciascuno in 16 settimane su 16, i tramezzini al tofu in 13. Senza voto sono comparsi i falafel in 11 settimane su 16 (5 su 16 con il vincolo solo Lidl) e le cotolette in una. Le cotolette con voto 4 sono comparse in 3 settimane. Limitando gli acquisti a Esselunga e Tigros, con 50 g in casa le cotolette sono rimaste fuori; con 100 g è entrata esattamente una porzione per simulazione.

In un piano da **1.800 kcal** e 95 g di proteine, Tigros ed Esselunga, il gazpacho con voto 5 è entrato in 12 settimane su 16, senza voto in nessuna. Si serve freddo con legumi, eventualmente pane, friselle o focaccia, senza un altro condimento. Le dosi da 100 e 150 g apportano 1,8 e 2,7 g di sale.

Misure precedenti al 25 dicembre 2026, quando il sale pesava di più nella ricerca. Nelle 23 giornate con gazpacho preferito, il sale dichiarato è stato in media 4,60 g, con 3 giornate sopra i 5 g e un massimo di 5,43 g. Nelle 45 giornate con falafel preferiti la media è stata 4,47 g, con una giornata sopra i 5 g e un massimo di 5,05 g. In tutte queste giornate manca almeno un dato sul sale: **il totale è un minimo**. Le prove usano dati sintetici e semi da 1 a 16, senza garanzie di frequenza o di rispetto degli obiettivi in una cucina reale.

### Seconda lettura delle schede escluse

[ArchiveRecovery](../lib/dispensa/discovery/archive_recovery.ex) rilegge i record originali delle 7.072 schede che `ArchiveCatalog` non ammette. Ignora gli avvisi scritti quando l’archivio è stato compilato e ricontrolla nome, prova vegana, valori, unità e forma. Separa due domande che prima erano una sola: se il prodotto si può registrare per peso o volume, e se ogni dato è letto senza deduzioni. Solo nel secondo caso può avere un ruolo nei menù.

Tutte le 7.072 schede sono state esaminate, nessuna di quelle già in catalogo è cambiata.

| Causa iniziale | Esaminate | Nuove per i menù | Nuove solo a mano | Ancora fuori |
|---|---:|---:|---:|---:|
| Ingredienti | 2.480 | 36 | 1.651 | 793 |
| Avviso sulla scheda | 2.130 | 63 | 617 | 1.450 |
| Forma o preparazione | 1.474 | 27 | 1.141 | 306 |
| Valori o soglie | 794 | 10 | 465 | 319 |
| Identità | 134 | 5 | 9 | 120 |
| Fonte discordante | 52 | 10 | 15 | 27 |
| Peso sgocciolato | 8 | 0 | 7 | 1 |
| **Totale** | **7.072** | **151** | **3.905** | **3.016** |

I recuperi sono arrivati in tre passaggi:

1. **Rilettura dei dati, 2.356 schede (108 per i menù).** L’unità è dedotta in grammi solo per i cibi solidi o con almeno 30 g di sostanza secca. L’energia si confronta anche contando le fibre dentro i carboidrati. Una [marca interamente vegana](FONTI_RICETTE.md#marche-e-foto-della-seconda-lettura) vale solo insieme alla dichiarazione vegana su quel codice.
2. **Dicitura vegana sulla confezione, 1.108 schede.** All’inizio tutte a mano, poi in parte [anche per i menù](#la-scritta-vegano-vale-anche-per-i-menù). Il tag generico `en:vegan` di OFF non basta: lo hanno anche il Frico con formaggio Montasio e un gelato con siero di latte. Serve la scritta leggibile sulla foto.
3. **Tabella nutrizionale in foto, 592 schede (43 per i menù).** La lettura vale se l’intestazione dice «per 100 g» o «per 100 ml», tutte le cifre principali sono nitide e kJ e kcal concordano entro il 3%. Sostituisce l’intera tabella di OFF e porta con sé l’unità.

Un nome prova da solo un alimento vegetale unicamente se nomina una sola pianta, come «Mandorle» o «Fiocchi di avena». «Crema di nocciole» può contenere altro e resta fuori senza una lista o un’altra prova.

Le letture delle foto stanno in due file ([diciture](../priv/discovery/off-photo-claims-20261224.json), [tabelle](../priv/discovery/off-photo-tables-20261224.json)) e valgono solo per il codice e la revisione OFF letti. [ArchiveRefusals](../lib/dispensa/discovery/archive_refusals.ex) elenca con il motivo le schede respinte dopo una lettura a mano.

La tabella si ferma a questi tre passaggi e precede la regola qui sotto. Le 3.016 schede rimaste sono scese a 2.078 con le scelte descritte sotto.

### La scritta «vegano» vale anche per i menù

Regola del proprietario, 24 dicembre 2026: se sulla confezione c’è scritto che il prodotto è vegano, è vegano. Vale per la scritta letta in foto, per «vegano» nel nome e per i marchi certificati, sempre insieme alla dichiarazione vegana su quel codice. La scheda conserva la prova in `vegan_claim` (`confezione` o `nome`) o in `vegan_mark`.

La scritta non dice però che cosa farne in cucina. Il ruolo viene dal nome riconosciuto da [ArchiveForms.labelled](../lib/dispensa/discovery/archive_forms.ex) e i valori devono rientrare nei limiti di quel ruolo. Sono passati ai menù **183 prodotti** che prima si potevano solo registrare: 155 dei 7.072 riletti e 28 che erano già in catalogo con il solo marchio. Sono soprattutto pasta di legumi, taralli e cracker, sughi e ragù vegetali, maionesi, seitan, tofu, burger, affettati, bevande vegetali e barrette. Nessun prodotto è uscito dal catalogo o dai menù.

Restavano a mano altri 1.399 prodotti con la scritta. Con le [regole del giorno dopo](#grammi-dedotti-e-piatti-pronti-nei-menù) sono scesi a 1.139.

Senza la lista completa, tutti questi prodotti restano fuori quando il piano evita un ingrediente qualsiasi. Per 176 su 183 il negozio non è noto: con dei negozi preferiti compaiono soprattutto se li hai in casa, li voti o li chiedi.

### Grammi dedotti e piatti pronti nei menù

Regole del proprietario, 25 dicembre 2026. Sono passati ai menù altri **500 prodotti**, 321 dei quali con l’unità dedotta:

- **Unità mancante: grammi.** La scheda continua a dire che l’unità è dedotta, ma questo non esclude più dai menù. Le altre deduzioni, come le fibre contate nei carboidrati, sì. Una bevanda in grammi resta a mano.
- **Peso della confezione mancante: non esclude.** Il motore propone una porzione, per esempio 75 g di burger, e la spesa la fai tu.
- **Gnocchi e piadine** hanno un loro ruolo e i loro limiti: gnocchi 110–200 kcal e almeno 20 g di carboidrati, piadine 210–390 kcal e almeno 30 g. Un burger ha almeno 7 g di proteine, altrimenti resta a mano.
- **Gelati, cornetti e dolci da forno, caramelle, shake** sono una merenda: 90, 50, 10 e 30 g, con frutta o con una bevanda. Per i primi tre e per i dessert la ricetta aggiunge «Va bene anche come dolce dopo cena». Non fanno mai parte di un pranzo o di una cena.

[ArchiveForms.finished](../lib/dispensa/discovery/archive_forms.ex) riconosce il prodotto dal nome della cosa che si mangia: «Gnocchi al ragù», «Hamburger rolls» e «Preparato per gelato» non passano. Se i valori non rientrano nei limiti del ruolo, il prodotto resta a mano. La fotografia della confezione ha corretto anche la scheda della piadina integrale La Biologica: OFF dichiara 4,75 g di sale, l’etichetta 1,91 g.

Nelle settimane simulate calorie e proteine restano in linea con l’obiettivo e i dolci compaiono circa una volta a settimana. Con il gazpacho votato «Preferito» il sale medio sale da 3,35 a 3,53 g al giorno. Per 440 prodotti su 500 il negozio non è noto: per vederli spesso conviene votarli o metterli in casa.

### Scelte del proprietario

Il 24 dicembre 2026 il proprietario ha riletto l’elenco delle 3.016 schede e ha dato regole per tipo di prodotto: acqua, sale, caffè, tè, marmellate, frutta e frutta secca si aggiungono sempre; per spezie e frutta fresca vanno bene i valori di tabella; gli alcolici si registrano ma non si propongono mai. Ne sono entrate 938, tutte solo a mano: 364 caffè, tè e infusi, 209 fra birre, vini e liquori, 152 acque, 55 frutti, 34 spezie, 24 marmellate, 19 sali e altri 81 prodotti.

[ArchiveChoices](../lib/dispensa/discovery/archive_choices.ex) legge le [scelte](../priv/discovery/owner-choices-20261224.json), una per codice e valida solo per la revisione OFF letta:

- **Valori.** Quelli dell’etichetta quando ci sono e tornano. Altrimenti una voce delle [tabelle CREA e USDA](FONTI_RICETTE.md#tabelle-per-le-scelte-del-proprietario): succede per 494 schede, segnate come stima con il nome della voce. Acqua e sale puro non hanno bisogno di una tabella.
- **Caffè, tè e tisane** sono la bevanda pronta, in millilitri e senza formato della confezione. Contare i grammi di polvere come se si mangiassero darebbe calorie false. I solubili restano in grammi di polvere.
- **Alcolici.** Per le birre valgono le calorie dell’etichetta, se ci sono. La scheda avvisa che l’app non le propone.
- **Regola vegana.** Un ingrediente animale nella lista esclude il prodotto anche se è stato scelto. Senza lista serve almeno la dichiarazione vegana su quel codice.

Delle 2.078 schede ancora fuori, 1.278 hanno un solo ostacolo fra questi: solo il tag vegano generico (520), energia incoerente (195), valori assenti (183), respinte a mano (125), nome assente o illeggibile (105), unità sconosciuta (62), sale, massa o base impossibili (88). Le altre hanno più ostacoli insieme oppure cause più rare.

`verify_off.exs` ha trovato un piatto per tutti i 151 nuovi prodotti dei menù e per i 183 aggiunti con la scritta sulla confezione e per i 500 del 25 dicembre. Il numero di piatti possibili non dice quanto spesso un prodotto compaia in una settimana.

## Prodotti e abbinamenti nuovi

Il catalogo cresce da solo. Un prodotto nuovo entra nei menù se il nome basta per dargli un ruolo e l’etichetta è completa. Alle 04:23 UTC [Refresh](../lib/dispensa/pairings/refresh.ex) chiede al modello piccolo:

1. un ruolo da un elenco chiuso e un nome di tutti i giorni per i prodotti con un nome insolito ([Roles](../lib/dispensa/discovery/roles.ex), al massimo 20 per notte). La risposta conta solo se l’etichetta la conferma;
2. i giudizi mancanti quando compare una famiglia mai vista.

Partono solo etichette pubbliche, con il consenso e il budget del proprietario. Senza chiave il prodotto resta neutro negli abbinamenti, o fuori dai piatti se non ha un ruolo.

## Limiti noti

- Gli abbinamenti e le dosi sono giudizi di un modello e regole scritte a mano. Nessun piatto è stato cucinato per prova.
- Le proteine del giorno più basso possono scendere sotto il 90% dell’obiettivo.
- Una colazione che piace può tornare tre o quattro volte in una settimana.
- Le catene con poche schede coprono i pasti con molti alimenti di base.
- Le scorte sono un saldo per prodotto, non per lotto.
- La forma di un cibo dipende dalle parole dei passaggi: un piatto scritto a mano senza passaggi non fa riconoscere il tofu a cubetti.
- Un piatto rifiutato è l’insieme dei suoi prodotti. Con un’altra marca può tornare: per escludere un cibo serve un gusto sul cibo.
