# Come nasce un menù

Descrive il motore dei menù introdotto il 23 dicembre 2026. [Uso](../README.md#come-nasce-la-settimana). Le tecniche del generatore precedente restano per alcune colazioni e spuntini e per i piatti fatti solo con le scorte: vedi [Cucina con le scorte](CUCINA_CON_LE_SCORTE.md) e [Generazione dinamica](RICETTE_DINAMICHE.md).

## I moduli

| Modulo | Che cosa decide |
|---|---|
| [Plan](../lib/dispensa/plan.ex) | Il piano: energia, macro, divisione dei pasti, tempi, gusti, negozi. Traduce tutto in richieste per il motore. |
| [Bands](../lib/dispensa/bands.ex) | Che pezzo è un prodotto: proteina, verdura, base, tocco, piatto già completo. Ruolo, nome di tutti i giorni, famiglia per gli abbinamenti, idoneità. |
| [Plates](../lib/dispensa/plates.ex) | Le dosi di ogni pezzo, i minuti, il nome del piatto, il procedimento. |
| [Pairings](../lib/dispensa/pairings.ex) | Che cosa sta bene con che cosa, da −3 a 3, e 83 piatti che funzionano come insieme. |
| [Breakfasts](../lib/dispensa/breakfasts.ex) | 30 combinazioni di colazione e spuntino, riempite con pochi prodotti per settimana. |
| [Season](../lib/dispensa/season.ex) | I mesi della frutta e della verdura fresca. |
| [Menu](../lib/dispensa/menu.ex) | La ricerca della settimana intera, di un pasto, di altri piatti. |
| [Offers](../lib/dispensa/offers.ex) | I piatti che si possono scegliere per un pasto: con le scorte, con più tempo, con la spesa, dal ricettario. |
| [Pieces](../lib/dispensa/pieces.ex) | Che cosa può prendere il posto di un pezzo, e in che quantità. |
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
| Tofu, tempeh, burger, polpette, falafel, impanati | 15 | Padella calda, 6–10 minuti |
| Verdure surgelate · fagiolini | 15 · 20 | 8–10 minuti · 13–18 |
| Verdure fresche | 10, 15 o 20 | Spinaci e germogli · zucchine, funghi, broccoli, asparagi, bieta, porri · le altre |

I fuochi lavorano insieme, quindi in un piatto conta il cibo più lento (`Components.together/1`). Le mani no: con due cibi da affettare, come tempeh e funghi freschi, il secondo arriva cinque minuti dopo. Nel procedimento va per primo quello che richiede più tempo e, a pari minuti, la base, perché l’acqua deve scaldarsi mentre si taglia il resto. I minuti dei piatti già in programma si ricalcolano alla lettura. Le frecce non allungano un piatto oltre il tempo del pasto.

Le [fonti dei tempi](FONTI_RICETTE.md#tempi-di-cottura) sono le confezioni di alcuni prodotti. Il resto è una stima.

## Regole che non si scambiano con altro

- Regola vegana, voto «Mai» su prodotti e piatti, alimenti evitati nel piano.
- Minuti del pasto. Se niente ci sta, il pasto resta vuoto e la schermata lo spiega.
- Filtro **Solo questi negozi**, con gli alimenti di base sempre ammessi.
- Coppie giudicate −2 o −3, salvo un piatto votato 4 o 5 dalla persona.
- Pasti fissati, segnati o passati. Una cena doppia e il pranzo che ne deriva cambiano insieme.

## Che cosa si pesa

Tutto è nella stessa unità. Un prodotto in più da comprare vale 10 punti.

| Voce | Come |
|---|---|
| Energia | Scarto di ogni giorno su una tolleranza del 5,5% e della settimana sul 2,5%. |
| Proteine | Pesa più restare sotto che andare sopra: 10% e 20% nel giorno, 5% e 12% nella settimana. |
| Carboidrati, grassi, sale, fibre | Tolleranze più larghe. Il sale conta solo sopra il limite, le fibre solo sotto. |
| Verdura e frutta | Solo sotto i 400 g al giorno indicati dall’OMS. |
| Confezioni | Prodotti diversi, confezioni, prezzo se il piano ha un budget, deperibili che restano aperti, scadenze vicine. |
| Gusto | Abbinamenti, voti ai prodotti e ai piatti, gusti detti nella consulenza. Ogni gusto trovato nei negozi arriva in tavola almeno una volta. Una delle 83 combinazioni note vale 6 punti in più dei suoi abbinamenti. |
| Prodotti preferiti | Oltre al voto normale, la prima presenza di un prodotto con voto 5 vale fino a 48 punti. Altri due preferiti possono valere 16 punti ciascuno. Le ripetizioni mantengono il peso ordinario. |
| Piatti preferiti | La settimana che dimentica un piatto votato «Preferito» paga 60 punti, circa quanto due prodotti comprati fuori dai negozi preferiti. Con più preferiti il seme ne sceglie tre: il primo vale 60 punti, gli altri 16. Un piatto «Spesso» ne vale 9. Il condimento può cambiare. |
| Varietà | Stessa proteina, verdura o base in due pasti vicini, stesso piatto due volte, quante volte torna una famiglia. Il piano sceglie tra bassa, media e alta. |
| Stagione | I prodotti freschi fuori stagione restano possibili, ma vengono dopo. |

La ricerca è una ricottura simulata con un numero fisso di passi e un seme, seguita da una rifinitura sistematica. Per ogni piatto a pezzi il motore prova anche a usare una porzione di un deperibile in casa. Se il piatto si ripete, cerca una variante con le proteine, le verdure e le basi già previste nella settimana. La stessa richiesta dà sempre lo stesso menù. Il risultato dipende dal tempo di ricerca e dai prodotti disponibili.

### Rotazione dei prodotti preferiti

Quando restano almeno tre giorni con pasti da comporre, [Menu](../lib/dispensa/menu.ex) considera i prodotti votati 5 acquistabili secondo il filtro sui negozi e candidati in almeno un pasto libero. Contano sia i pezzi sia gli ingredienti delle ricette intere. Se il prodotto è già presente in un pasto conservato, anche mangiato, ha già avuto il suo turno. Fra gli altri vengono prima quelli assenti dal menù della settimana precedente; a parità decide il seme. Il peso aggiuntivo è proporzionale ai giorni ancora da comporre su sette. Durante la rifinitura si provano anche sostituzioni in un solo piatto per far posto a un preferito ancora assente.

Il primo utilizzo può giustificare una tappa in più: comprare un prodotto costa di solito 10 punti, uscire dai negozi preferiti ne costa altri 22 e aggiungere un negozio 18. Le sostituzioni di un singolo pasto e la ricerca manuale mantengono i pesi precedenti.

Con **Solo questi negozi** un prodotto di un altro negozio già in casa mantiene la precedenza delle scorte, senza il nuovo incentivo all’acquisto. Per ogni proposta il motore conta tutte le porzioni della settimana, comprese le cene doppie, e verifica che le scorte bastino fino al giorno di utilizzo. Prima riserva le quantità dei pasti già previsti, escludendo quelli passati o registrati. La ricerca **Solo quello che ho in casa** continua a mostrare che cosa si può cucinare adesso.

Prova locale del 23 dicembre 2026 con la ricerca dell’app, prima e dopo la modifica. Sedici simulazioni indipendenti della settimana dell’11 gennaio 2027, semi iniziali da 1 a 16, [profilo di prova](../test/support/kitchens.ex) da 2.450 kcal, casa vuota, nessun voto ai piatti. Con i quattro negozi [predefiniti per la cucina del proprietario](../lib/dispensa/stores.ex) (Esselunga, KoRo, Lidl e Tigros), le cotolette Vemondo `4056489892106` compaiono in queste settimane:

| Voto al prodotto | Prima | Dopo |
|---|---:|---:|
| Nessun voto | 0/16 | 0/16 |
| 4 · Spesso | 10/16 | 10/16 |
| 5 · Preferito | 12/16 | 16/16 |

Con voto 5, i pasti con quel prodotto passano da 32 a 46 su 224 pranzi e cene. La media dei piatti principali diversi passa da 13,0 a 13,1 su 14. Lo scarto medio sulle calorie settimanali passa dallo 0,38% allo 0,41%; nel giorno più basso le proteine passano in media dall’89% all’86% dell’obiettivo.

In una seconda prova, per 12 settimane consecutive dall’11 gennaio 2027, ogni lunedì `Kitchen.compose/5` ha trovato i menù precedenti e la dispensa vuota. Con sette preferiti (cotolette Vemondo, farro, seitan, patate grigliate, avena, ratatouille e tempeh) i prodotti usati almeno una volta passano da quattro a sette. Con cinque preferiti tutti fra gli impanati passano da tre a quattro: i nuggets Coop restano fuori. Quando il solo voto 5 è quello delle Vemondo, le cotolette compaiono in tutte e 12 le settimane sia prima sia dopo. Il voto dà una priorità, senza garantire una frequenza.

## Scegli un altro piatto

`Menu.choices/4` usa una ricerca diversa. Per una dozzina di proteine, per i piatti votati 4 o 5 e per le combinazioni note costruisce il piatto migliore intorno al resto della settimana. Poi ordina le proposte in modo che due vicine non si somiglino. I piatti «Preferito» vengono prima di tutti.

[Offers](../lib/dispensa/offers.ex) la interroga in parallelo, fuori dalla pagina, e restituisce quattro elenchi:

- **Hai già tutto in casa**, fino a 150 piatti, così il numero mostrato è quello vero;
- **Hai già tutto, con più tempo**, quando il pasto ha un limite;
- **Con qualcosa da comprare**, al massimo 18, ognuno con i prodotti che mancano. Un piatto già possibile con le scorte non si ripete qui con una dose più grande, solo se con un altro prodotto è più veloce;
- **Dal ricettario**, solo per una ricerca: ricette fisse e piatti della persona con quelle parole.

Chi chiede un prodotto o scrive qualche parola vede anche i piatti che superano il tempo del pasto, con i minuti, e quello che il pasto ha già, segnato «già in programma». Ogni parola deve trovarsi nel nome del piatto o in un suo prodotto. Una parola che nessuno ha scritto così perde l’ultima lettera: «carota» trova le carote. Se non esce niente per una scelta fatta in passato, come un voto «Mai» o **Solo questi negozi**, la schermata lo dice.

Con le sole scorte (`home: true`):

- entrano solo prodotti presenti, in porzioni che ci stanno. Un avanzo vale come porzione se arriva all’80% della dose minima. Piadine, burger di soia e marinara si contano a pezzi interi;
- valgono anche le tecniche riservate alla dispensa. A colazione e merenda ci sono pure le [composizioni con pochi ingredienti](CUCINA_CON_LE_SCORTE.md#dal-prodotto-al-piatto-con-pochi-ingredienti), a pranzo e cena bastano i piatti a pezzi;
- quello che scade prima del giorno del pasto non conta (`Offers.counted/4`). La stessa regola vale per le frecce, per la scritta «in casa» e per quello che la pagina dice che manca;
- una proteina con una base è un piatto anche senza verdura, tofu e lievito da soli no;
- un prodotto che serve a un pasto dei prossimi 14 giorni resta disponibile, ma a parità di piatto passa dopo. Se il piatto scelto lo toglie a un altro pasto, l’app lo rimette nella lista della spesa e lo dice;
- l’olio si considera in casa finché la persona non lo conta, anche a zero (`Stock.with_staples/1`).

La pagina ripete la ricerca quando cambia qualcosa nella cucina. Non salva niente finché non si sceglie un piatto.

## Misure

```sh
MIX_ENV=test mix run --no-start scripts/verify_menu.exs --seeds 16
```

[Lo script](../scripts/verify_menu.exs) compone settimane intere per persone inventate, con il catalogo distribuito e la casa vuota, senza database e senza rete. Medie su 16 settimane per riga:

| Persona di prova | Prodotti | Confezioni | Piatti diversi su 14 | Settimana | Giorno più lontano | Proteine del giorno più basso |
|---|---:|---:|---:|---:|---:|---:|
| 2.450 kcal, Esselunga e Tigros | 25,3 | 48,1 | 13,4 | 0,3% | 3,0% | 89% |
| 2.100 kcal, Esselunga e Tigros | 24,6 | 45,3 | 12,9 | 0,5% | 3,3% | 89% |
| 2.450 kcal, solo Lidl | 25,4 | 43,8 | 13,4 | 0,6% | 2,5% | 84% |

Nella prova del 23 dicembre 2026 con 2.347 prodotti, tutte le 48 settimane hanno coperto 28 pasti. Lo scarto calorico massimo è stato dell’1,0% sulla settimana e del 9,6% in un singolo giorno. Il minimo giornaliero di proteine è sceso al 72% dell’obiettivo (prima riga, seme 8).

Lo script conta come una confezione ogni prodotto sfuso o di peso ignoto. Molti prodotti si vendono in buste o vasetti da una porzione. Dalla seconda settimana la lista tiene conto di quello che è rimasto in casa. I test usano una ricerca più breve (`config :dispensa, Dispensa.Menu, steps: 600`) e controllano le regole. Le prove sulla qualità di una settimana stanno in [menu_search_test.exs](../test/dispensa/menu_search_test.exs) e usano la ricerca dell’app.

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
