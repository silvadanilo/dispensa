# Dispensa — passaggio a Codex Cloud

Ultima verifica del 23 dicembre 2026. Questa pagina integra il [README](../README.md). Verificare sempre i riferimenti Git prima di riprendere il lavoro. Le sezioni numerate riportano lo storico.

## Rotazione dei prodotti preferiti, 23 dicembre 2026

Ramo locale `feat/rotazione-prodotti-preferiti`, commit `83df604` su `4880ad0` (PR 21). Nessun push o deploy. [Regole e confronto prima/dopo](MENU.md#rotazione-dei-prodotti-preferiti). Il voto 5 al prodotto da solo può portarlo nel menù anche a dispensa vuota. Per le Vemondo vale `cotolette-vemondo` (EAN `4056489892106`); l’altra scheda resta manuale. I quattro negozi della prova sono i valori iniziali di `Stores.defaults(:home)`. Il piano accettato e le impostazioni possono cambiarli.

Nel test con un’unica proteina acquistabile solo fuori dai negozi consentiti, due cotolette in casa bastavano al motore per proporre tre pasti. Ora [Menu](../lib/dispensa/menu.ex) riserva le scorte per i pasti conservati e controlla ogni proposta dopo aver contato anche le porzioni di «Cucino doppio». I preferiti possono comunque mancare se la combinazione è sfavorevole; nella prova con cinque impanati i nuggets Coop restano fuori per tutte le 12 settimane consecutive.

Verifiche locali: 74 test mirati, 749 nell’intera suite (seme 766627), zero errori con PostgreSQL isolato, Elixir 1.19.4, OTP 27.3.4 e avvisi come errori. Controllati anche dipendenze bloccate, compilazione, formato su 1.18.4 in Docker e 1.19.4, diff e [48 settimane di riferimento](MENU.md#misure), tutte con 28 pasti. Nessuna modifica a cataloghi, associazioni dei negozi, Amazon o dati reali.

## Marca nei risultati di «Quantità», 23 dicembre 2026

Ramo `feat/marca-nei-risultati`, unito in `master` con la [PR 21](https://github.com/silvadanilo/dispensa/pull/21) dopo il via libera; l’esito del deploy è nelle run di GitHub Actions. Nella ricerca di **Quantità → Aggiungi un prodotto** comparivano pulsanti con lo stesso nome per prodotti diversi. Ora ogni risultato ha sotto il nome la marca, o il negozio se manca, e il formato quando nome e marca coincidono. La scheda scelta, nell’elenco sopra, mostra ancora solo il nome.

Restano due schede Vemondo per le cotolette: `off-4056489469087` («Cotolette vegetali», `manual_only`, mai proposta dalle frecce) e `cotolette-vemondo`. Se le scorte sono sulla vecchia, vanno spostate a mano sulla nuova.

## Limite di tempo di un test lento, 23 dicembre 2026

Ramo `fix/timeout-cooking-test`, unito in `master` con la [PR 20](https://github.com/silvadanilo/dispensa/pull/20) dopo il via libera; l’esito del deploy è nelle run di GitHub Actions. Anche la run su `5792e5a` (51389678970) è fallita per lo stesso timeout, quindi la ricerca al singolare è in `master` ma non in produzione. Il test «a single well-stocked retailer…» ha ora 180 secondi invece di 60: le verifiche non cambiano. Resta aperto capire quanto tempo richiede la generazione di una settimana con il catalogo ampliato.

## Ricerca al singolare, 23 dicembre 2026

Ramo `fix/ricerca-singolare`, unito in `master` con la [PR 19](https://github.com/silvadanilo/dispensa/pull/19) dopo il via libera; l’esito del deploy è nelle run di GitHub Actions. Il primo controllo su `master` (`8d4e0ff`, run 51387969336) è fallito per il limite di 60 secondi di un test lento, `CookingTest` «a single well-stocked retailer…», che genera 20 settimane e non usa la ricerca; lo stesso codice era passato nella run della PR (743 test). Il controllo è ripetuto con questo commit di sole note. Se si ripete, va deciso come alleggerire quel test o alzarne il limite. In **Quantità → Aggiungi un prodotto** «cotoletta» non trovava nulla, perché la ricerca confrontava solo le lettere scritte: ora vale anche una parola intera con la stessa radice. Restano solo i primi otto risultati, ordinati per presenza in casa e lunghezza del nome: con una marca («vemondo») un nome lungo resta escluso.

## Integrazione catalogo OFF, negozi e Amazon, 23 dicembre 2026

Per `master` dopo il via libera: `feature/scoperte-amazon-prodotti` `f106aa6` integrato con `4ca8d93` in `e93e73b`, poi con `2f94778` (PR 18). Conservati la seconda proteina, i tempi per prodotto e le cotolette Vemondo intere. La preparazione delle verdure fresche comprende il taglio. Totale: 2.347 schede, 2.301 con ruolo idoneo. La [migrazione dei negozi](../priv/repo/migrations/20261223000002_restore_off_shops.exs) è l’unica nuova; la scansione Amazon rimane disattivata per impostazione predefinita. Per il rilascio verificare [GitHub Actions](https://github.com/silvadanilo/dispensa/actions/workflows/dokku-deploy.yml).

Dopo la PR 18: 65 test mirati e 742 nell’intera suite, tutti superati con PostgreSQL locale isolato, Elixir 1.19.4, OTP 27.3.4 e avvisi come errori (seme 895260). Controllati anche formato su 1.18.4 e 1.19.4, dipendenze bloccate, compilazione, rigenerazione OFF con `--check`, diff e [48 settimane simulate](MENU.md#misure). La cottura dell’orzo è verificata con `Plates.minutes/2`. Build Docker completata con impronte di catalogo OFF, negozi, migrazione e schede Amazon uguali ai file locali. Le verifiche sui singoli rami sotto precedono questa integrazione.

## Cotolette a pezzi, 23 dicembre 2026

Ramo `feat/cotolette-a-pezzi`, unito in `master` con la [PR 18](https://github.com/silvadanilo/dispensa/pull/18) dopo il via libera; l’esito del deploy è nelle run di GitHub Actions. La confezione ha due cotolette da 100 g: la scheda lo dice nel nome e ha `whole_pieces`, quindi le porzioni sono 100 o 200 g e a mano se ne aggiunge una. Vale solo per i prodotti con quel campo.

## Cotolette impanate Vemondo, 23 dicembre 2026

Ramo `feat/cotolette-vemondo`, unito in `master` con la [PR 17](https://github.com/silvadanilo/dispensa/pull/17) dopo il via libera; l’esito del deploy è nelle run di GitHub Actions. Scheda nuova in [catalog.json](../priv/catalog.json) dai dati dell’etichetta: codice 4056489892106, 273 kcal e 10 g di proteine per 100 g. È un prodotto diverso da `off-4056489469087`, che resta solo a mano. Va cotta (`requires_cooking`, `cooked_in_recipe`) ma è pronta in fretta: `minutes: 5`, così entra nei menu automatici e nei pasti da 5 minuti.

## Seconda proteina a mano, 23 dicembre 2026

Ramo `feat/seconda-proteina`, unito in `master` con la [PR 16](https://github.com/silvadanilo/dispensa/pull/16) dopo il via libera; l’esito del deploy è nelle run di GitHub Actions. Danilo mangia anche due proteine diverse nello stesso pasto: a mano il pulsante è ora «Un’altra proteina», con qualsiasi proteina accanto a quella che c’è, anche se è un legume. La seconda ha circa mezza porzione; una proteina principale aggiunta accanto a soli legumi tiene la sua. I menu automatici non cambiano: affiancano solo i legumi ([Pieces](../lib/dispensa/pieces.ex)).

## Contorno di legumi, 23 dicembre 2026

Ramo `feat/contorno-proteico`, unito in `master` con la [PR 15](https://github.com/silvadanilo/dispensa/pull/15) dopo il via libera; l’esito del deploy è nelle run di GitHub Actions. La correzione degli abbinamenti degli edamame (ratatouille, purè) è già in produzione con la [PR 14](https://github.com/silvadanilo/dispensa/pull/14).

- **Che cosa cambia.** A pranzo e cena, accanto a una proteina e a una verdura può stare una piccola porzione di legumi (edamame, ceci, lupini, fagioli, lenticchie). Vale per i menu automatici, per «Scegli un altro piatto» e a mano, con «Un legume di contorno». Il nome del piatto cita entrambe le proteine.
- **Scelta.** Non è una quarta categoria del catalogo: il legume occupa nel piatto la posizione `L` solo quando accompagna un’altra proteina ([Plates](../lib/dispensa/plates.ex), [Menu](../lib/dispensa/menu.ex)).
- **Misura.** Su tre settimane di prova, da 2 a 5 pasti principali su 14 hanno due proteine.
- **Limite noto.** La cotoletta Vemondo del catalogo è `manual_only` e `requires_cooking`: i menu automatici non la propongono da soli. Le cotolette Kioene sì.
- **Verifiche.** `mix format --check-formatted` e `mix test` in CI: 690 test, 0 fallimenti. Nessuna prova su telefono.

## Inventa un piatto, 23 dicembre 2026

Ramo `claude/project-thread-16ryzh`, da rivedere nella [PR 13](https://github.com/silvadanilo/dispensa/pull/13). Danilo ha votato alla cieca i piatti di quattro modelli, poi un secondo giro con Sol: 7 «Subito» e 5 «Sì» su 12. Ha chiesto una chat breve che dia tre proposte già alla prima risposta. [Come funziona](../README.md#inventa-un-piatto).

- **Codice.** [Invention](../lib/dispensa/invention.ex) (prodotti ammessi, richiesta, controlli), [InventionLive](../lib/dispensa_web/invention_live.ex) su `/inventa`. [Talk](../lib/dispensa/talk.ex) è il salvataggio delle conversazioni, prima dentro `Consultation`. Nessuna migrazione: la riga ha chiave `piatto:` più la cucina.
- **Edamame Lidl.** Due lattine da 130 g, come dice l’etichetta: un piatto può usarne una.
- **Confronto.** [compare_inventions.exs](../scripts/compare_inventions.exs) prova i modelli fuori dall’app. I dati personali restano fuori dal repository.
- **Fuori da questa versione.** Colazione e merenda, messaggi vocali, un menù che si ricompone da solo per finire una confezione aperta.

## Minuti dei piatti, 23 dicembre 2026

Ramo `claude/project-thread-171brj` da `6ec8834`, da rivedere in pull request. I sedanini di lenticchie con tofu e ratatouille risultavano da 20 minuti invece di 15. Le cotture erano già contate in parallelo, ma ogni pasta valeva 20 minuti. Nessuna migrazione, dipendenza o chiamata esterna nuova.

- **Un tempo per cibo.** `Components.minutes/2` guarda il nome e non solo il ruolo. Lo stesso scarto c’era per burger, polpette e falafel, verdure surgelate, quinoa, lenticchie decorticate e polenta istantanea, contata 50 minuti. [Tabella](MENU.md#i-minuti-di-un-piatto), [fonti](FONTI_RICETTE.md#tempi-di-cottura).
- **Un tempo per piatto.** `Components.together/1` prende il cibo più lento e aggiunge cinque minuti quando ce ne sono due da affettare. Menù, elenco e frecce usano la stessa regola.
- **Tecniche già scritte.** Pasta, gnocchi, cous cous, falafel, tempeh con contorno e secondo con hummus avevano da 5 a 10 minuti in più degli stessi piatti composti a pezzi.
- **Nomi.** Zucchine e melanzane grigliate si chiamavano funghi, il kimchi sottaceti. Un piatto rimasto senza proteina ripeteva la verdura: «Zucchine con zucchine».

**Verifiche.** Elixir 1.18.4, OTP 27, PostgreSQL locale isolato, quattro partizioni: 672 test superati. Le prove nuove, eseguite sul codice pubblicato, falliscono dove devono. Con una dispensa finta di sedici prodotti i piatti possibili in 15 minuti passano da 12 a 44. Nelle [misure del menù](MENU.md#misure) prodotti, confezioni e varietà cambiano di poco, il giorno più lontano dall’obiettivo passa da 3,7% a 2,5% per la persona di riferimento. Chromium a 412 px con dati sintetici: i sedanini sono il primo piatto dell’elenco, 15 minuti, nessun errore in console. Nessun piatto è stato cucinato per prova.

## Scoperte in Prodotti, 23 dicembre 2026

`feature/scoperte-amazon-prodotti`, commit `4acae5b` da `feature/negozi-archivio-off` `7533d3e`. Include la selezione OFF sotto. Riprende `310d539` dalla vecchia interfaccia e lo adatta a [ProductsLive](../lib/dispensa_web/products_live.ex), `Board` e alla cache di [Discovery](../lib/dispensa/discovery.ex). Il vecchio ramo `feature/scoperte-amazon` resta separato. Per uso e calendario vedi [README](../README.md#scoperte-su-amazon). Nessuna nuova migrazione o dipendenza per Amazon.

- `Discovery.run/2` riserva la settimana tramite `Kitchen.save/2` prima di chiamare [Amazon.scan/3](../lib/dispensa/discovery/amazon.ex). `catalog.v1.amazon` conserva risultati, cursore e ultimi 120 ASIN controllati. I voti `amazon-<ASIN>` e le copie personali vivono nella cucina. Prima di attivare la scansione concordare il limite proposto di 5 richieste settimanali per installazione. Il servizio gratuito ha una quota per IP. Nessuna scansione all’avvio.
- [Cinque schede Amazon.it](../priv/discovery/amazon.json) verificate su pagine pubbliche tramite Anakin senza credenziali. Il riepilogo può ripetere gli ingredienti e l’ASIN può apparire in tabella o su più righe. Le prove automatiche usano dati sintetici. La scansione cerca anche seitan al naturale, da completare a mano se trovato. Per i menù ci sono sei prodotti OFF. Per Fresh le ricerche pubbliche di tofu e seitan al naturale hanno risposto HTTP 200 con «Nessun risultato per la ricerca in Amazon Fresh». Verificare su un’offerta reale il venditore esplicito legato all’ASIN prima di dare per confermata la copertura. Nessun indirizzo di consegna usato.
- [Energy Feelings B09NMLP5J2](https://www.amazon.it/dp/B09NMLP5J2): il [negozio del produttore](https://medsuperfoods.com/products/levadura-nutricional-copos.js) associa `F17030D` da 1 kg a `8436565922716`, senza un collegamento verificato all’ASIN. La [scheda tecnica del 17 giugno 2024](https://docs.google.com/document/d/1FG--zIVKDVPR0lt9GBWHGnz_j3jxWqvHvLJe6u2dzPM/export?format=txt) riporta 47 g di proteine, 5 g di grassi, 39 g di carboidrati e 20 g di fibre per 100 g. Le 349 kcal dichiarate tornano se i 39 g comprendono anche le fibre, ipotesi da confermare sulla confezione. Nessuna correzione automatica, nessun EAN assegnato.

- Verifiche su `4acae5b` con PostgreSQL locale isolato, Elixir 1.19.4 e OTP 27.3.4: 100 test mirati e 714 nell’intera suite (seme 242669), tutti superati con avvisi trattati come errori. Chromium a 320 e 390 px con cucina sintetica: filtri, stato vuoto Fresh, voto e ripristino, ricerca per marca e link, bozza senza stime, errore sul codice, salvataggio a 390 px, riapertura e preferenze. Con «soia» tra le esclusioni rimangono chia e canapa. Controllati anche `--check` del catalogo OFF, dipendenze bloccate, compilazione, formato anche con Elixir 1.18.4, diff e build Docker con impronte di entrambi i file dati uguali a quelle locali. Resta l’avviso su Plug riportato sotto. Nessun push, deploy o intervento sulla VPS.

## Selezione automatica dall’archivio OFF, 23 dicembre 2026

`feature/negozi-archivio-off`. Selezione iniziale `b3f1377`, estensione `dfeefff`, integrazione di `origin/master` `6ec8834` in `d578c56`, proposte e stato delle schede `59a5a18`. Nessuna migrazione per la selezione. Il ramo comprende la migrazione negozi descritta sotto. Per l’uso e i comandi vedi [README](../README.md#archivio-open-food-facts).

- [Selettore](../lib/dispensa/discovery/archive_catalog.ex) e [script](../scripts/promote_off.exs): confronto per EAN con i campi originali del 22 dicembre. In questo checkout `tmp/off-20261222/examples.jsonl` è una copia locale esclusa da Git e Docker (SHA-256 `eccffd1df53632fd3b6199571a72d28baf48b81119121d92cd6dec48c21a273b`). Serve per rigenerare e verificare il risultato. Il [catalogo generato](../priv/products/off_auto.json) pesa 711.224 byte (SHA-256 `c0e6a2e83f9d3348fa0e94b3cd2500beea142e08bde6b80a64ee9d89fcafb52e`). La base OFF resta fuori dalla VPS.
- Prima causa per codice: 457 già presenti, 1.291 aggiunti (tutti i 656 iniziali più 635), 2.132 con avvisi, 1.733 con identità incompleta, 590 con dati nutrizionali inaffidabili, 3.173 con evidenza vegana o ingredienti insufficienti, 93 discordanti con la fonte, 2.997 senza forma o dose utilizzabile, 81 con peso sgocciolato incerto, 16 possibili doppioni. Per estendere [ArchiveForms](../lib/dispensa/discovery/archive_forms.ex) servono riscontri su forma, peso e preparazione. Esempi esclusi: orzo Karisma `8019730096971` (porzione da 3 g, uso in chicchi incerto) e olio Anforale `8056249419846` (bottiglia da un litro, valori da 100 g).
- 51 ruoli: 641 basi, 78 proteine, 69 verdure, 309 tocchi, 11 piatti completi e 183 prodotti per colazione o spuntino. Controllati i negozi di tutte le schede generate: 396 con negozi da OFF, 6 con la sola indicazione SpesaVeg, 889 «Altro». Gli indizi di marchio restano separati. Per il seitan riprese le modifiche pertinenti di `770aa24` anche nelle ricerche e nel recupero degli scontrini.
- Le 175 unità dedotte (170 g, 5 ml) sono stime. Le liste mancanti restano vuote. [Plan.containing/2](../lib/dispensa/plan.ex) esclude i 30 prodotti con il solo marchio specifico quando il piano contiene ingredienti da evitare. Vale anche per i suggerimenti di Prodotti, le scorte e le ricette automatiche cercate per nome. La ricerca manuale resta disponibile.
- Verificati `--check`, seconda scrittura identica, valori e ingredienti rispetto all’archivio, dipendenze bloccate e compilazione con avvisi come errori su Elixir 1.19.4, formato anche su 1.18.4. PostgreSQL locale: 256 test mirati, poi 67 mirati e 694 nell’intera suite dopo l’aggiunta dello stato delle schede (seme 803117), tutti passati. Build Docker completata con la stessa impronta del catalogo. Chromium a 320 e 390 px con cucina sintetica: filtro MD, pagina vuota, bozze ed errori, marchio, unità dedotta, formato sconosciuto, glutine e peso sgocciolato. Resta l’avviso su Plug riportato sotto.
- [48 settimane simulate](MENU.md#misure) con la ricerca completa. Prova separata **Solo MD** con alimenti di base: 28 pasti e 13 pranzi o cene diversi sia prima sia dopo «Mai» sui borlotti `8019730009865` (960 g previsti prima, assenti dopo anche con 960 g in casa). Prova con le scorte: usati 749 g su 750 di ratatouille e tutti i 540 g di tofu affumicato. Nessuna modifica alle cucine reali.

## Negozi nell’archivio OFF, 23 dicembre 2026

`feature/negozi-archivio-off`, commit `3cc3a60` da `origin/master` `221c414`. Per il filtro e la distinzione tra archivio e catalogo vedi [README](../README.md#archivio-open-food-facts).

- [Estrazione](../scripts/off_shops.py) eseguita sui dati locali del 22 dicembre: `python3 scripts/off_shops.py <examples.jsonl>` richiede `barcode` e `raw.stores_tags` per tutti i 12.563 codici. Le marche vengono dall’archivio già distribuito. Confronto per etichette intere e varianti esplicite: «Netto MD» non identifica MD. I nomi ambigui e i refusi restano esclusi.
- La [migrazione reversibile](../priv/repo/migrations/20261223000002_restore_off_shops.exs) usa il [supplemento](../priv/discovery/off-shops-20261222.json) di 16.422 byte: 287 associazioni su 274 schede, più 378 schede con il solo marchio. Nessun file grezzo richiesto sul server. Conservare entrambi gli estratti immutati per le migrazioni successive. In `archivio.json` aggiunti 11 collegamenti su 8 prodotti esistenti con codice, unità e formato coincidenti.
- PostgreSQL locale: confronto di tutte le righe con l’estratto iniziale, rollback e riapplicazione con impronte identiche ai rispettivi stati. Passati 24 test mirati, 625 nella suite, controllo dipendenze bloccate, compilazione, formato e diff. Chromium a 320 e 390 px con cucina sintetica: accesso, filtro, pagine, nessun risultato, avviso sul marchio, errore di compilazione della scheda e apertura del prodotto esistente. Hex segnala un avviso di gravità bassa su Plug 1.20.6 (`GHSA-98gh-x2cw-f3v8`), dipendenze invariate.

## Correzioni dopo la prima prova, 23 dicembre 2026

Pubblicate con la [PR 11](https://github.com/silvadanilo/dispensa/pull/11) (`6ec8834`). Cinque problemi trovati usando l’app pubblicata. Nessuna migrazione o dipendenza, nessuna chiamata esterna nuova.

- **Istruzioni di un altro piatto.** Un piatto con le carote parlava di broccoli. [Plates](../lib/dispensa/plates.ex) sceglie le frasi dal prodotto, `reword/2` corregge alla lettura i piatti già salvati e una prova controlla tutti i prodotti del catalogo.
- **Barre e numeri.** In alto restano i valori del pasto e una frase sulla giornata. Le barre stanno in **La giornata** e hanno la stessa lunghezza dei loro numeri.
- **Togliere un pezzo.** Ogni fascia ha una ×, con **Annulla**. L’ultimo pezzo resta.
- **Un piatto preferito che non tornava mai.** I piatti votati «Preferito» o «Spesso» contano nella ricerca della settimana. Una combinazione nota vale 6 punti invece di 4. [Come si pesa](MENU.md#che-cosa-si-pesa).
- **Solo quello che ho in casa.** [Offers](../lib/dispensa/offers.ex) e [DishSheet](../lib/dispensa_web/dish_sheet.ex) sostituiscono la finestra di **In casa** e i cinque **altri piatti**. Il campo `home_only` della cucina conserva l’interruttore. [Come si compone l’elenco](MENU.md#scegli-un-altro-piatto).

`Kitchen.stock_meal/6` non è più usata da nessuna schermata. Resta perché le prove delle tecniche di dispensa passano di lì: si può togliere quando quelle prove useranno `Kitchen.ideas/7`.

**Verifiche.** Elixir 1.18.4, OTP 27, PostgreSQL locale isolato, quattro partizioni con database separati: 664 test superati, formattazione e `git diff --check` puliti. Le prove nuove, eseguite sul codice pubblicato, falliscono dove devono. Chromium con dati sintetici: 412 e 360 px, tema scuro e chiaro, 1280 px, dispensa vuota, colazione e merenda, negozi esclusivi, arrivo da **In casa**, pezzo tolto e rimesso, piatto cercato, scelto e votato. Nessun errore in console. Con le nove scorte dei piatti che hanno dato origine alla segnalazione ognuno esce per primo. In 24 settimane sintetiche il piatto votato «Preferito» torna in tutte, senza voto in 4. L’elenco arriva in 0,1–0,7 secondi. Le misure del menù sono in [MENU.md](MENU.md#misure). Nessuna chiamata a pagamento, nessun dispositivo fisico, nessun dato reale.

## Nuova Dispensa, 23 dicembre 2026

Pubblicata con la [PR 9](https://github.com/silvadanilo/dispensa/pull/9) (`8974362`) e la [PR 10](https://github.com/silvadanilo/dispensa/pull/10) (`221c414`): dopo una cautela del consulente il piano a mano non propone più una stima. Cambia il punto di partenza dell’app: prima la consulenza, poi il piano, e sul piano i menù. [Uso](../README.md), [motore](MENU.md). Nessuna dipendenza nuova.

### Che cosa cambia

- **Consulenza.** [Consultation](../lib/dispensa/consultation.ex) conversa con Astra e propone un piano strutturato. [Plan](../lib/dispensa/plan.ex) lo riporta nei limiti di [Wellness](../lib/dispensa/wellness.ex). Sostituisce `Profile`, `Interview` e le loro pagine. La conversazione ora è salvata, una riga per cucina, e si elimina dall’app.
- **Motore.** [Menu](../lib/dispensa/menu.ex) sostituisce `Planner` per la settimana, per un singolo pasto e per **Altro piatto**. Il vecchio generatore resta per le sole scorte. [verify_menu.exs](../scripts/verify_menu.exs) sostituisce `verify_recipes.exs`.
- **Schermate.** Una LiveView per sezione al posto di `HomeLive`: `today`, `week`, `shop`, `pantry`, `products`, `trend`, `happened`, `plan`, `consultation`, `settings`. Il comportamento comune sta in [Board](../lib/dispensa_web/board.ex): se un altro dispositivo ha salvato prima, la pagina ricarica la cucina e con `start_over/1` lascia cadere quello che aveva preparato con i dati vecchi. Importa, Preparazioni e Inviti hanno solo il nuovo aspetto.
- **Catalogo.** 1.055 schede. 378 scelte dall’archivio OFF in [archivio.json](../priv/products/archivio.json) e 33 voci di frutta e verdura fresca con valori CREA in [fresco.json](../priv/products/fresco.json). Nessuna promozione automatica dall’archivio.
- **Migrazione.** [20261223000001](../priv/repo/migrations/20261223000001_create_consultations_and_pairings.exs) aggiunge `consultations` e `pairing_scores`. Non tocca le cucine. Una cucina che esiste già conserva scorte, voti e diario. Al primo accesso trova la consulenza, oppure tiene i suoi valori con **Tengo questi valori**.

### Che cosa è stato tolto

`HomeLive`, `ChangesLive`, `OffMenuLive`, `ProfileLive`, il pannello **Prove in cucina**, i comandi scritti di correzione (li sostituisce il **+**) e i relativi stili. I dati già salvati dalle prove in cucina non vengono cancellati. Gli indirizzi `/profilo`, `/correzioni` e `/fuori-menu` non esistono più.

### Da fare o da verificare

1. **Astra vero.** Tutta la consulenza è stata provata con risposte finte. Vanno verificati, con autorizzazione e dati sintetici, qualità della conversazione, tempi e costi reali. Lo stesso vale per i ruoli e gli abbinamenti chiesti di notte.
2. **Ricette da siti vegani.** La richiesta è un misto di ricette fisse e ricette create dall’algoritmo, anche con l’aiuto di siti di ricette vegane. Oggi il misto c’è, l’importazione da siti no. Primo passo consigliato: importare una ricetta alla volta da un indirizzo, leggendo i dati `schema.org/Recipe`.
3. **Anakin.** [anakin.io](https://anakin.io/) ha un connettore per Esselunga (elenco per categoria e scheda prodotto) e per alcuni siti di ricette in inglese. Servono un account e una chiave. Da verificare se le schede riportano ingredienti e codice EAN.
4. **Casa condivisa.** Rimandata, da discutere prima di progettarla.
5. **Spesa senza rete.** La lista richiede la connessione, come il resto dell’app.
6. **Prova in cucina** di dosi e tempi, a partire dai piatti che tornano più spesso.
7. **Ricerca negli scontrini.** Le 12.563 schede dell’archivio restano fuori dal collegamento automatico delle righe.

### Verifiche

Elixir 1.18.4, OTP 27, PostgreSQL locale isolato, quattro partizioni con database separati. 622 test superati con avvisi trattati come errori, formattazione, dipendenze bloccate e `git diff --check` verificati. Prova in Chromium con dati sintetici a 390 e 1280 px, tema chiaro e scuro: primo accesso, consulenza, accettazione del piano, settimana, tempi, altro piatto, spesa, scorte, prodotti, andamento, **+**, impostazioni, accesso. Nessuna chiamata a pagamento, nessun dispositivo fisico, nessun dato reale.

Prova di aggiornamento: una cucina sintetica scritta con `47a606b` (due settimane, tempi con i vecchi nomi, 21 pasti segnati, scorte, voti, un prodotto personale, due pesate) è stata migrata e aperta con questa versione. Tutte le pagine rispondono, diario, scorte e voti sono rimasti, i pasti futuri sono stati ricomposti dopo la conferma dei valori.

## Archivio prodotti, 23 dicembre 2026

Rilascio mirato da `cc76e49` su `feature/archivio-prodotti-off`. [Uso e fonti](../README.md#archivio-open-food-facts). Il [file compresso](../priv/discovery/off-20261222.json.gz) contiene le identità ricavate localmente dalla [revisione OFF del 22 dicembre](https://huggingface.co/datasets/openfoodfacts/product-database/tree/48f366d610f13e12a03eaa9652b49cd44e265749) e incrociate con SpesaVeg. Dei 12.641 candidati italiani con marchio o analisi vegan, 78 restano esclusi. Le 12.563 schede includono 84 riferimenti al seitan e 13 riesaminati per tracce, negazioni o origine incerta. Nessuna promozione automatica. L’estratto omette campi con possibili contatti, valori incoerenti e micronutrienti incerti. I 176 identificativi non validi come EAN restano consultabili.

La [migrazione](../priv/repo/migrations/20261222000001_create_off_products.exs) verifica SHA-256 e conteggio nella transazione di predeploy. Conservare il file per le nuove installazioni. Per aggiornamenti futuri usare una nuova migrazione. [Archive](../lib/dispensa/discovery/archive.ex) interroga solo `off_products`, fuori da `Discovery.snapshot/0`. Il rollback dell’app può lasciare la tabella inutilizzata. Il ramo separato `feature/cataloghi-supermercati` contiene modifiche alle scansioni e ai filtri di importazione escluse da questo rilascio. Resta da integrare la ricerca diretta negli scontrini.

Prove locali con PostgreSQL isolato: migrazione, rollback, nuova applicazione e ripetizione senza modifiche, 54 test mirati e 591 complessivi superati, formattazione e dipendenze bloccate verificate. Chromium a 320 e 390 px: filtri, pagine, stati vuoti, avvisi e unità sconosciuta; salvataggio personale a 390 px. `47a606b` pubblicato con [workflow riuscito](https://github.com/silvadanilo/dispensa/actions/runs/51192824521), `/health` ha risposto `ok` e `/` ha reindirizzato a `/login`.

## Ricette di tutti i giorni, 22 dicembre 2026

Ramo `claude/project-thread-57kqak` da `89961a8`, da rivedere in pull request. [Regole corrette](CUCINA_CON_LE_SCORTE.md#prova-con-ricette-di-tutti-i-giorni) partendo da nove pasti reali, ora tutti proposti. [Usa per intero](CUCINA_CON_LE_SCORTE.md#usa-per-intero) è una scelta per prodotto, spenta in partenza. Le scorte si indicano anche in confezioni. 586 test superati, script di verifica rieseguiti. Nessuna migrazione o dipendenza.

## Evoluzione del generatore, 22 dicembre 2026

Integrata in `master` con `89961a8` e pubblicata. Nessuna migrazione, dipendenza, chiamata esterna o modifica ai pasti salvati.

- **Poche scorte.** [Forme, componenti e coppie ammesse](CUCINA_CON_LE_SCORTE.md#dal-prodotto-al-piatto-con-pochi-ingredienti). I prodotti riconosciuti passano da 274 a 586. [Prima e dopo](CUCINA_CON_LE_SCORTE.md#campioni-di-verifica) su campioni nuovi.
- **Preferenze.** [Voti e diario](RICETTE_DINAMICHE.md#voti-e-diario) senza nuovo stato.
- **Negozi.** [Copertura e limiti](RICETTE_DINAMICHE.md#un-supermercato-alla-volta), con [12 prodotti verificati](FONTI_RICETTE.md#prodotti-a-marchio).
- **Nutrizione.** [Le fibre spiegano lo scarto dei carboidrati](RICETTE_DINAMICHE.md#fibre-e-carboidrati). Pesi invariati.
- **Verifiche.** Formattazione, compilazione con avvisi come errori e 564 test su Linux con Elixir 1.18.4, OTP 27 e PostgreSQL locale in quattro partizioni con database separati. Eseguiti i due script completi. Anteprima con le scorte e alternative provate in Chromium a 390 px con dati sintetici. Nessun dispositivo fisico e nessuna prova in cucina.

[Decisioni e priorità](PIANO_RICETTE.md#evoluzione-del-generatore-revisione-del-piano).

## Nuove schermate da telefono, 22 dicembre 2026

Ramo `claude/project-thread-gy2wfw` da `a414e60`, da rivedere in pull request. Cambiano Menù, Cambia pasto, Scopri e In casa. [Uso](../README.md#oggi-e-settimana). La Spesa della settimana corrente parte da oggi tramite `Kitchen.upcoming/2`, usata anche per il budget. Gli stili sono in `priv/static/pages.css`.

## Cucina con le scorte su `master`, 22 dicembre 2026

Integrata la revisione `d50bfba` di `feature/ricette-dinamiche` su `master` a partire da `2ae317e`, con le colazioni di `a3f7b5b` e la separazione fra code dei test e dei deploy. Nessuna nuova migrazione o dipendenza. Sul merge locale sono passati il controllo delle dipendenze bloccate, la formattazione e 541 test con avvisi trattati come errori, seme 44 e PostgreSQL 17.7 isolato.

Il push autorizzato avvia il [workflow di rilascio](https://github.com/silvadanilo/dispensa/actions/workflows/dokku-deploy.yml?query=branch%3Amaster+event%3Apush). Per l’esito di test, invio a Dokku e controllo HTTPS consultare la run associata al commit di merge. Il collaudo dei percorsi autenticati riportato qui è locale e usa dati sintetici.

- [Uso](../README.md#spesa-e-in-casa) e [criteri del generatore](CUCINA_CON_LE_SCORTE.md). Dopo la prima anteprima in `4d6fcee` sono arrivati i residui compatibili in `c2ae47c`, il confronto fra prova privata in cucina e stime in `72943bb`, il riequilibrio dopo un fuori menù in `e76a5da`, le ultime tre tecniche in `b5a42e0` e l’indicazione di dose insufficiente in `eb4adaa`. L’anteprima non scrive nella cucina. La conferma fissa la porzione e solo la registrazione scarica le scorte.
- [Prove con dispense sintetiche](CUCINA_CON_LE_SCORTE.md#riproduzione-delle-prove). Con un ingrediente mancante le 69 tecniche trovano una proposta in 218 casi su 298 mantenendo la modalità e in 236 a tempo libero. Con otto prodotti estratti dal catalogo i due campioni danno almeno un’idea in 39 e 34 cucine su 100. In 36.090 aggiunte di un prodotto alle combinazioni minime esaminate, nessuna tecnica ha perso tutte le varianti.
- [Menù settimanale](RICETTE_DINAMICHE.md#risultati-riproducibili). 25 tecniche, 220 varianti e 62 ricette curate. Su 48 menù lo scarto settimanale medio dei carboidrati in Zero cucina scende dal 9,71% al 7,87%. Quello energetico sale dallo 0,67% all’1,15%. Il campione di 64 menù conferma la direzione. Cinque catene su 22, ciascuna con Base, coprono tutti i pasti in tutte le modalità.
- Verificati dipendenze bloccate con cache locale, formattazione anche degli script, compilazione e suite con avvisi trattati come errori. Su macOS con Elixir 1.19.4, OTP 27.3.4 e PostgreSQL 17.7 sono passati 225 test mirati con seme 44 e 541 della suite con seme 986531. Su Linux ARM locale con Elixir 1.18.4, OTP 27.3.4.1 e PostgreSQL 18.7 sono passati 541 test con seme 44. I due script danno gli stessi risultati salvo i tempi. Database isolati e dati sintetici, nessuna chiamata a pagamento.
- Chromium locale a 320, 360 e 390 px con tema chiaro e scuro. Verificati stati vuoti, filtri, dosi insufficienti, alternative, conferma, registrazione, prova in cucina, storno, due residui e fuori menù. Una ricarica immediata dopo la chiusura poteva essere interrotta dal ritorno nella cronologia. Con `c5be1ca` sono passati i sei percorsi e 36 ripetizioni di chiusura, ricarica e tasto Indietro. Nessun dispositivo fisico.

[Prossimi interventi](PIANO_RICETTE.md#sviluppi-successivi-in-ordine-di-priorità) dopo il collaudo software. Restano da misurare tempi, resa e gradimento in cucina. Per estendere il catalogo privilegiare abbinamenti con pochi ingredienti e riscontri puntuali per i negozi meno coperti. Le scorte restano aggregate per prodotto. Le [fonti editoriali](FONTI_RICETTE.md) sono riferimenti per preparazioni originali. Nessun archivio esterno importato.

Le indicazioni di ripresa e i collaudi riportati sotto sono storici. Per lo stato corrente usare questa sezione e verificare i riferimenti Git prima di intervenire.

## Colazioni e ricette dinamiche, collaudo precedente del 22 dicembre 2026

Lavoro locale su `feature/ricette-dinamiche`. La base verificata è `7eefb9a`. La correzione indipendente dei filtri di importazione ha aggiornato anche il ramo di lavoro durante il collaudo. Il confronto con `origin/feature/colazioni-automatiche` (`a3f7b5b`) ha dato 0 commit esclusivi della feature e 12 della base. Sono già presenti la correzione del cambio di data `2200f72`, il primo motore `910662a` e la documentazione `d70e45d`. Per questo sviluppo nessun push, merge su master, accesso alla produzione o deploy.

- **Colazioni.** Eseguite le suite di `a3f7b5b` (363 test) e `d70e45d` (374), entrambe verdi. Corretti i casi in cui il limite di selezione nascondeva l’unico cereale compatibile o una confezione con quantità sufficiente. Un voto negativo preserva giorni passati e pasti fissati o registrati. I conflitti di versione non mostrano conferme di salvataggio.
- **Motore.** [Flusso e misure](RICETTE_DINAMICHE.md) per 15 tecniche, 130 varianti e 62 ricette curate. Le prove con un arrivo sintetico coprono sia una colazione fredda sia il porridge. [Stock](../lib/dispensa/stock.ex) calcola la copertura delle scorte per data e la spesa in confezioni. Al cambio di giorno LiveView ricalcola la lista prima di registrare un acquisto. Nessuna modifica allo schema, ai prodotti, al ricettario statico o alle dipendenze.
- **Ricerca.** [Fonti, licenze e limiti](FONTI_RICETTE.md) con esempi pubblicati per ogni tecnica. Nessuna raccolta importata e nessuna chiamata a pagamento. Le istruzioni e le dosi sono locali.
- **Priorità successive.** [Piano e motivazioni](PIANO_RICETTE.md). Verificare in cucina le dosi e i tempi stimati, migliorare Zero cucina e la disponibilità per singolo negozio. Il saldo delle scorte rimane aggregato. Una pubblicazione richiede autorizzazione esplicita.

### Collaudo del ramo di sviluppo

| Prova | Risultato |
|---|---|
| macOS, Elixir 1.19.4, OTP 27.3.4, PostgreSQL 17.7 | 153 test mirati superati (seme 44). Suite completa con avvisi trattati come errori, 400 test superati sia con seme 0 sia con seme 41. |
| Container Linux ARM64 locali, Elixir 1.18.4, OTP 27.3.4.1, PostgreSQL 18.7 | Ultima esecuzione con seme 41, 400 test superati. Vedi la nota sull’orologio. Versioni della CI, nessuna esecuzione su GitHub Actions per questo sviluppo. |
| Prova riproducibile, script ora rimosso | 48 menù adattivi completi su entrambi gli ambienti. Sul Mac anche 88 prove con un solo negozio, tutte con 7 colazioni, e misure sintetiche fino a 5.111 prodotti. |
| Chromium locale a 320, 360 e 390 px con dati sintetici | Accesso, errore per filtro esclusivo senza negozi, pasti mancanti e ripristino, ricerca con e senza risultati, scelta, dettaglio, istruzioni e sblocco per tutte le 15 tecniche. Controllate lista della spesa e conferma di acquisto a 390 px. Nessun errore JavaScript o scorrimento orizzontale osservato. Nessun dispositivo fisico. |

Verificati `mix deps.get --check-locked` nel setup, `mix format --check-formatted` anche sullo script, collegamenti locali e `git diff --check`. Database locali distinti per sviluppo e test. Nessun dato di una cucina reale.

**Intermittenza Linux locale.** Durante alcune esecuzioni LiveView ha restituito una sessione invalida o un rinvio al login. Una prima esecuzione dei 400 test ha avuto un errore in `ImportIdentityLiveTest`. Anche il codice originale di `7eefb9a` ha mostrato il problema in test diversi. Una sonda temporanea nella sola copia di collaudo della base ha misurato tre arretramenti dell’orologio della macchina virtuale di 99 ms, a intervalli di dieci secondi, uno in corrispondenza dell’errore. È una causa plausibile. Nessuna modifica all’autenticazione, ai test di importazione o all’orologio. Se ricapita, controllare la sincronizzazione della macchina virtuale e ripetere su un host con orologio stabile.

## Colloquio con Astra, 22 dicembre 2026

Ramo locale `feature/colloquio-astra`, worktree `dispensa-colloquio-astra` creato da `origin/master` a `b9ba164`. Nessun push o deploy. [Flusso, consenso e tariffe](../README.md#intelligenza-artificiale). La revisione usa la stima di `Wellness` e uno schema di sola lettura. Per Astra il conteggio preventivo è obbligatorio per contenere la prenotazione e restare nella fascia di prezzo per contesti brevi. L’uso di Mini per le foto e la trascrizione restano separati.

Elixir 1.19.4, OTP 27 e PostgreSQL locale isolato: 55 test mirati superati (seed 661711), 397 complessivi superati (455723). Chromium a 320, 360 e 390 px con trasporto simulato: consenso, chat vuota, errore 429 e nuovo invio, stima, revisione e cancellazione. Nessuna chiamata a pagamento. Ancora da verificare con autorizzazione e dati sintetici: accesso effettivo del progetto API ad Astra, qualità del colloquio, tempi e consumi reali.

## Audit, fix di sicurezza/dominio/UX e tema scuro (`feature/audit-fixes-ux`), 22 dicembre 2026

Branch locale `feature/audit-fixes-ux` creato a partire da `master` (`7eefb9a`) senza modificare la working tree di `feature/ricette-dinamiche` (affidata a un altro agente). **Non pushato, non unito a `master`, non distribuito.**

### Interventi completati (Fasi 1–5, escluso ambito ricette dinamiche)
1. **Sicurezza, sessioni LiveView, budget AI e profilo (`ad4c683`):**
   - `DispensaWeb.Auth.Session` + `on_mount(:require_kitchen | :require_ready)` + hook `:verify_session` su `handle_event`, rimozione token raw `session["access"]` dagli assigns LiveView, fiducia selettiva su `X-Forwarded-For` solo da proxy loopback/RFC1918, limiti password owner ≤ 256 byte, bucket `:invalid` e `:ai_config` in `Accounts`, probe DB su `/health`, `force_ssl` con esclusione `/health`, header `x-frame-options: DENY` e `referrer-policy: same-origin`.
   - `Dispensa.TaskSupervisor` + `AiAccess.run/1` (evita hold orfani su disconnect/`cancel_async`), rimborso tentativo su preflight `:budget`, `AiClient` con `{:connect_error, _}` non addebitato e iodata/streaming sicuro, `Oban.Plugins.Lifeline`, `POOL_SIZE=10`, CI anche su PR con `mix format --check-formatted`, immagine Debian fissata in `Dockerfile`.
   - `Interview` anti-falso-positivo su frasi di cautela vegana, parsing decimale rigoroso (`Product.number/3`), età intera in `Profile`/`Wellness`, disattivazione automatica `stores.strict` quando si svuotano i supermercati preferiti.
2. **Dominio cucina, scorte, costi e comandi (`acd5109`):**
   - Protezione dei giorni passati della settimana corrente in `Kitchen.generate/6`, normalizzazione float (`Product.round_qty/1`) in `Kitchen`/`Preparations`, potatura `body["recipes"]` non referenziate (`prune_dynamic_recipes/1`), formattazione importi negativi in `Costs.amount/1`, supporto articoli elisi (`l’`) ed esclusione `duplicate_of` in `MealChanges`.
3. **Importazioni scontrini, OCR/Vision, screening vegano e OFF (`975747d`):**
   - Blocco doppio link su prodotto già caricato in `Imports.link/7`, `Imports.set_date/3` e `Imports.forget_alias/2`, finestra temporale/negozio in `Imports.similar/4`, ricerca accent-insensitive in `Review.search/4`.
   - Fix screening vegano/glutine (`Barcode` singolari vegetali, `gr`/`grammo`/`℮`, glutine `nil` senza ingredienti; `Discovery.Screen` `mono- e digliceridi` e controllo `seitan` completo; KoRo glutine ed entità HTML; `Discovery.Off` isolamento `:format` e conservazione `paused_until`; `Discovery.Client` streaming Mint con limite 4 MB).
   - Fix `Scan` `@sensitive` strutturale (accetta es. `"Via Verde Bio"`), `Vision` tollerante, `Jpeg` `0xFF 0xFF`, `ReceiptDate` anni `2020..2099`, `LocalImage` budget/cleanup processi orfani e `:busy`.
4. **PWA, hook JS, specificità CSS, form LiveView e accessibilità (`b2eae38`):**
   - Icone PWA raster (`icon-192.png`, `icon-512.png`, `icon-maskable-512.png`, `apple-touch-icon.png`), `manifest.webmanifest`, `sw.js` con `skipWaiting`/`clients.claim`/fallback dark-aware, digest `?v=` anche sui JS vendor Phoenix/LiveView, `<.live_title>`.
   - Scoping CSS `.veil > article` e `.dish-text strong, .food strong`, fix `.fields`/`.progress-panel`/`#pop-times` media query e `var(--grey)`.
   - Fix hook `Kitchen` (focus trap + `inert` + scroll su cambio tab), `Profile` (no scroll jump su banner), `Voice` (lock upload + rilascio MediaStream in `onstop`/`onerror`), `Capture`/`PackScan` (MIME vuoto, live crop `oninput`, lock invio, reply `{ok: true}` su `prepare`).
   - Form ID stabile in `new_product` (nessuna perdita campi su lookup fallito) + conservazione barcode manuale, `push_navigate` su `:stale` in `ChangesLive`/`ProfileLive`, flash live-region accessibile (`<.flash_banner>`), orari in ora italiana.
5. **Tema scuro, UX mobile-first, navigazione URL e refactoring (`89c8ddc` + fix selettore barre macro):**
   - Sistema completo di token CSS (`:root`) + **tema scuro automatico** `@media (prefers-color-scheme: dark)` con 37/37 coppie di contrasto verificate WCAG AA/AAA, `@media (prefers-reduced-motion: reduce)`, target touch ≥ 44 px, toast mobile in alto, safe-area complete, layout 320–380 px.
   - `HomeLive` URL-backed (`?tab=` e `?date=` via `handle_params`/`push_patch`), stack di ritorno tra modali (`← Torna al pasto`), caching `DynamicRecipes.expand/3` in `HomeLive.refresh/2`, `discover/2` ottimizzato $O(R+F)$, lista della spesa sopra le stime di costo + annullamento rapido (`undo-buy`), ricerca su `<select>` di `ChangesLive` e `meal_editor`, `set-date` e gestione abbreviazioni salvate in `ImportLive`, estrazione di `DispensaWeb.ImportComponents` e `<.app_header>`.

### Verifiche locali eseguite
- `mix deps.get --check-locked`, `mix format --check-formatted`, `git diff --check`: superati.
- `mix test` completo su PostgreSQL locale isolato (`dispensa_test_audit`, Elixir 1.19.4 / OTP 27.3.4): **392 test, 0 fallimenti**.
- Collaudo Chromium headless su server locale isolato (`dispensa_dev_audit`) in **tema chiaro e tema scuro** a **320, 360, 390 e 1280 px**: 40/40 viste e flussi autenticati verificati (login errore+accesso, menù, `#pop-times`, `#pop-meal` → `#pop-product` → ritorno, spesa con checklist sopra costi e toast `Annulla` in alto, scopri, in casa, preferenze, importa, profilo, correzioni, preparazioni, inviti, manifest e icone PNG), zero overflow orizzontale, zero errori JS di pagina.

### Punti aperti prima della promozione
- **Coordinamento con `feature/ricette-dinamiche`:** al termine del lavoro dell'altro agente, fare rebase/merge ordinato prima dell'eventuale promozione autorizzata su `master`.
- **IP VPS in workflow CI:** valutare lo spostamento dell'IP hardcoded in `.github/workflows/dokku-deploy.yml` in un secret/variabile GitHub `DOKKU_HOST` (non cambiato ora per non rompere il deploy finché il secret non è configurato su GitHub).

## Filtri di importazione, 22 dicembre 2026

Correzione preparata per `master` a partire da `d70e45d`. In `ImportLive` il clic invia `phx-value-filter`: il client LiveView sovrascriveva `phx-value-value` con il valore vuoto del pulsante. Il test di regressione in `import_live_test.exs` riproduce il problema e verifica i sei filtri e la conservazione dei dati. Per l’esito della pubblicazione consultare il [workflow di deploy](https://github.com/silvadanilo/dispensa/actions/workflows/dokku-deploy.yml) del commit «Ripristina i filtri di Collega al catalogo».

Verifiche sul ramo con le modifiche locali preesistenti alle ricette, Elixir 1.19.4/OTP 27 e PostgreSQL locale: 44 test LiveView di importazione e 385 test complessivi superati. Chromium con dati sintetici a 320, 360 e 390 px: filtri del ripiano, elenco vuoto e ritorno a «Tutti». Verificati anche la correzione di un totale errato e il filtro «Solo spesa» nello scontrino a 390 px.

## 1. Stato del lavoro al 21 dicembre 2026

Su `feature/colazioni-automatiche`, il merge `dae9891` integra la documentazione fino a `b33a94d` sopra `a3f7b5b`. Il commit `2200f72` risolve il cambio di giorno. I quattro criteri delle colazioni risultano superati in locale. Nessun merge su master o deploy.

Il ramo successivo `feature/ricette-dinamiche` parte da `b85179e` e integra le priorità di `origin/docs/codex-handoff` (`2895861`) con il merge `593b7c7`. Il primo sviluppo applicativo è in `910662a`. Vedi §6 per le decisioni e §7 per l'esito. Entrambi i branch di sviluppo sono locali. Nessun push, modifica a master o deploy.

### Riferimenti remoti e audit precedente
- Repository privato: [silvadanilo/dispensa](https://github.com/silvadanilo/dispensa). Ramo di produzione `master`, commit [81dda20e](https://github.com/silvadanilo/dispensa/commit/81dda20eedca83154f0afc5858ea437708980da9), 21/12, settimana tipo ed eccezioni per giorno/data e pasto.
- [GitHub Actions run 50828124727](https://github.com/silvadanilo/dispensa/actions/runs/50828124727): job test riuscito, log 356 test / 0 errori; job deploy riuscito (invio a Dokku e controllo HTTPS /health). Terminato alle 16:00 circa ora italiana. Produzione [dispensa.html5.it](https://dispensa.html5.it). Non verificata in questa ricognizione una sessione autenticata.
- [feature/colazioni-automatiche](https://github.com/silvadanilo/dispensa/tree/feature/colazioni-automatiche) a [a3f7b5b8](https://github.com/silvadanilo/dispensa/commit/a3f7b5b8d7b7fa39b0934f326d9fab4874564634): 1 commit avanti, 0 indietro rispetto al master verificato; 12 file cambiati, nessuna run push associata e nessuna PR aperta al momento dell'audit. NON in produzione. Vedi §2.
- `feature/tempi-per-pasto` identico a master; `feature/identita-prodotti` 2 commit indietro; `feature/receipt-product-recovery-e7d0d51` 6 indietro; nessun commit esclusivo di quei tre branch. Non eliminarli automaticamente.
- Verificato l'albero remoto completo: prima della migrazione l'unico documento di progetto Markdown era il README (circa 29 KB); nessun AGENTS.md esistente. La documentazione è stata salvata su `docs/codex-handoff`, senza modifiche applicative, migrazioni DB, merge su master o deploy.

## 2. Verifica delle colazioni automatiche
Richiesta utente del 21/12: non vengono più generate automaticamente le colazioni. Il lavoro precedente ha individuato due cause (resoconto della chat e diff coerente): tutte le ricette breakfast precedenti richiedevano KoRo; una settimana salvata non tentava di completare i vuoti dopo il cambio del filtro.
Il commit a3f7b5b8 aggiunge:
- cinque ricette senza KoRo, incluso Sojasun limone + Cruesli, in priv/recipes.json;
- `Kitchen.fill_missing/5`: tenta soltanto slot assenti da oggi in avanti, lasciando intatti piatti/porzioni, scorte, routine ed eccezioni, non salva se nessuna differenza;
- richiamo su apertura settimana, salvataggio supermercati e rimozione voto di una stella; spiegazioni dei vuoti per catalogo, voti, negozi e tempo; update README/UI;
- test Kitchen, Stores e HomeLive.

### Risultati locali

| Revisione | Esecuzione ExUnit | Test | Fallimenti | Seed |
|---|---|---:|---:|---:|
| `81dda20` (master in worktree separato, HEAD scollegato) | Suite completa | 356 | 0 | 911884 |
| `dae9891` (stesso codice della feature `a3f7b5b`) | Kitchen, Stores, HomeLive | 46 | 0 | 303367 |
| `dae9891` | Suite completa, inclusi i 46 mirati | 363 | 0 | 37047 |
| `2200f72` | HomeLive con cambio di data | 27 | 0 | 359786 |
| `2200f72` | Suite completa | 364 | 0 | 945968 |

1. **Superato.** Il confronto diretto con il catalogo incluso, filtro esclusivo Lidl, Esselunga e Tigros e settimana del 21/12/2026 dà lo stesso risultato in Qualsiasi, Zero cucina, Veloce e Con calma. Su master si ottengono 21 pasti e 0 colazioni, sulla feature 28 pasti e 7 colazioni. Tutte le proposte superano `Planner.suggestible?/2` e `Stores.outside_items/3` restituisce una lista vuota. Gli alimenti Base restano ammessi.
2. **Superato.** `Kitchen.fill_missing/5` conserva piatti scelti, fissati e registrati, porzioni, scorte, routine, eccezioni e giorni passati. Riaprire la settimana o salvare di nuovo le stesse preferenze senza modifiche non ha incrementato la versione. Due schede concorrenti hanno prodotto l'avviso di conflitto senza sovrascrivere il primo salvataggio. Vedi sotto per il cambio di data.
3. **Superato.** Con dati sintetici e filtro Crai, la scheda spiega le esclusioni per negozi, voti o tempo. Verificati l'apertura del pannello di scelta manuale, il ritorno alle preferenze, il cambio di tempo e il recupero della colazione Cruesli togliendo il voto di una stella. Il caso senza catalogo è stato verificato a livello di `Planner.missing_reason/5` (risultato `:catalog`).
4. **Superato in locale.** Controllati il diff del README, la formattazione e gli spazi nel diff. Playwright con Chromium headless, sessione autenticata su localhost e larghezze di 320, 360 e 390 px ha verificato menù vuoto e completo, pannello di sostituzione, tempi, preferenze ed errore del filtro esclusivo senza negozi. Nessuno scorrimento orizzontale della pagina. Nessun dispositivo fisico o ambiente di produzione coinvolto. La [CI](../.github/workflows/dokku-deploy.yml) parte solo su push a master. La run storica del §1 riguarda master.

### Cambio di data risolto

In una sessione simulata rimasta aperta da domenica 20 a lunedì 21 dicembre, salvare i negozi senza rigenerare completava i vuoti della domenica passata. Il test di regressione falliva su `dae9891`. Ora `HomeLive.handle_event/3` aggiorna la data italiana prima dell'azione. Il test verifica che il cambio da Crai a Lidl, Esselunga e Tigros venga salvato senza alterare la settimana conclusa.

## 3. Mappa tecnica

| Area | Punto d'ingresso |
|---|---|
| Inventa un piatto, conversazioni salvate | lib/dispensa/invention.ex, talk.ex, lib/dispensa_web/invention_live.ex |
| Consulenza, piano, limiti | lib/dispensa/consultation.ex, plan.ex, wellness.ex, balance.ex |
| Motore dei menù | lib/dispensa/menu.ex, plates.ex, bands.ex, pairings.ex, breakfasts.ex, season.ex, priv/pairings.json, priv/recipes.json |
| Porzioni con le sole scorte | lib/dispensa/planner.ex, portions.ex, dynamic_recipes.ex, dynamic_recipes/ |
| Stato della cucina versionato, pasti, scorte | lib/dispensa/kitchen.ex, dishes.ex, pieces.ex, swaps.ex, extras.ex, happened.ex, undo.ex, preparations.ex |
| Catalogo statico e dinamico, fonti, codici | priv/catalog.json, priv/products/, lib/dispensa/discovery/, barcode.ex |
| Importazioni e corrispondenze degli scontrini | lib/dispensa/imports.ex, lib/dispensa/imports/, lib/dispensa_web/import_live.ex |
| Schermate | lib/dispensa_web/*_live.ex, board.ex, parts.ex, priv/static/app.js, app.css, today.css, week.css, lists.css, talk.css |
| Account e AI | accounts.ex, ai_access.ex, ai_client.ex, ai_pricing.ex |
| Configurazione e rilascio | mix.exs, mix.lock, config/, Dockerfile, app.json, .github/workflows/dokku-deploy.yml |
| Regressioni | test/dispensa/, test/dispensa_web/, scripts/verify_menu.exs, scripts/verify_pantry.exs |

## 4. Ambiente di sviluppo verificato

- Elixir 1.18.4 ed Erlang/OTP 27.3.4.1 estratti dall'immagine di build del [Dockerfile](../Dockerfile). Hex 2.8.0, Rebar3 3.22.0, compilatori C/C++, Git e certificati CA. Disponibili anche Tesseract italiano e inglese, ZBar, djpeg, ImageMagick e util-linux. Gli asset Phoenix non richiedono Node.
- PostgreSQL 18.7 in Docker locale con porta 5432 vincolata a 127.0.0.1. Database separati `dispensa_dev` e `dispensa_test`, entrambi con le migrazioni `create_kitchen` e `add_accounts` applicate. Dati sintetici, nessuna chiave OpenAI, credenziale VPS o copia di dati reali.
- In questa VM le variabili sono in `.env` locale ignorato da Git. Da una nuova shell nello stesso clone eseguire i comandi seguenti. Se il container è fermo, riavviarlo prima con `docker start dispensa-db`.

```sh
cd /workspace/Dispensa
. ./.env
elixir --version
docker exec dispensa-db pg_isready -U postgres
mix deps.get --check-locked
mix setup
mix format --check-formatted
mix test test/dispensa/kitchen_test.exs test/dispensa/stores_test.exs test/dispensa_web/home_live_test.exs
MIX_ENV=test mix test
git diff --check
```

Per l'avvio usare `mix phx.server` e [localhost:4000](http://localhost:4000) come nel [README](../README.md#avvio-locale). Usare il nome localhost anche nel browser per il controllo di origine del WebSocket.

Su una VM nuova predisporre il runtime e un ruolo PostgreSQL locale abilitato alla creazione dei due database e alle migrazioni. Impostare `DATABASE_URL`, `TEST_DATABASE_URL` e `DISPENSA_PASSWORD` solo per lo sviluppo. Installare Hex e Rebar con `mix local.hex --force` e `mix local.rebar --force` prima di recuperare le dipendenze.

Qui il client HTTP di Mix ha ricevuto 503. Sono stati usati gli archivi ufficiali via HTTPS con verifica SHA-512, un intermediario temporaneo su loopback per inoltrare i metadati firmati di Hex e i pacchetti, e il binario di LazyHTML 0.1.17 con SHA-256 verificato. Il file `mix.lock` è invariato. L'intermediario è stato arrestato. La shell configurata usa la cache offline associata al mirror locale. Per scaricare nuove dipendenze con accesso diretto funzionante, rimuovere dalla shell `HEX_OFFLINE` e `HEX_MIRROR`.

Far approvare la revisione prima di un eventuale push o merge su master. Valutare a parte una CI di sola verifica per le PR, senza modificare il deploy.

## 5. Contesto recuperato e limiti
- Fonte utente, conversazione "Creare un app vegan" del 19–21/12/2026, estratti recuperati: VPS esistente con Ananda/PostgreSQL; Elixir e repo privato approvati; catalogo vegano, importazioni/proposte vegane e aggiunta personale manuale libera; budget OpenAI cumulativo 10 USD/account; tempo per singolo pasto, settimana ricorrente e eccezioni puntuali. Implementazione riscontrabile nel README e codice.
- Chat precedente riportava funzioni di import foto/scontrini, catalogo, avanzi, correzioni, budget e scadenze. Il README attuale è più preciso delle cifre storiche sui prodotti; non assumere quantità in produzione da conteggi precedenti.
- Notion: controllata guida, ricerca Dispensa, vegan, specifiche e destinazioni private Documenti/Memories; non trovato documento Dispensa esistente. Gli estratti ricordano una specifica e un archivio prodotti ma non sono stati reperiti nel workspace: non considerarli verificati né copiare dati alimentari personali. Se recuperata la chat completa, confrontare con il README e integrare solo requisiti ancora validi e non duplicati.
- Non disponibili: working tree non committati della chat precedente, eventuali decisioni non emerse dagli estratti, stato effettivo di accesso autenticato in produzione. Non assumere che tutto sia stato recuperato. Richiedere soltanto chiarimenti che cambiano il task; non inventare roadmap.

## 6. Roadmap prioritaria — generazione dinamica delle ricette (decisione del 21/12/2026)

**Requisito approvato da Danilo:** i piatti devono essere generati dinamicamente in base ai prodotti disponibili; non limitarsi alle ricette statiche. È una funzionalità fondamentale, priorità alta subito dopo la verifica della correzione delle colazioni. L'ampliamento del catalogo deve tradursi in nuove proposte utilizzabili senza aggiungere manualmente una ricetta per ogni prodotto. Esplorare anche gli archivi di cucina vegana per ispirarsi a combinazioni e preparazioni realmente pubblicate, adattandole agli obiettivi individuali. La direzione seguente è la proposta del 21/12. Il §7 distingue quanto implementato dalle estensioni future.

### Direzione tecnica proposta
- Conservare ricette curate esistenti come baseline/fallback, affiancarle a un generatore di ricette compatibili con ingredienti reali, non un elenco di combinazioni codificate prodotto per prodotto.
- Classificare gli alimenti per ruolo culinario, compatibilità, modalità di preparazione, unità e stato (pronto, crudo, secco, cotto, ecc.). Modellare template riutilizzabili (colazione yogurt/cereali, porridge, bowl, pasta, wrap, zuppa, insalata, piatto pronto con accompagnamento), rapporti e intervalli di quantità, ingredienti essenziali/facoltativi, sostituzioni consentite e regole di gusto/tecnica; distinguere il tempo attivo da quello totale. Gestire metadati insufficienti senza inventare classificazioni o valori nutrizionali.
- Generare candidati dal catalogo vegano verificato e idoneo (inclusi nuovi arrivi), rispettando scorte, negozi, disponibilità per pasto, preferenze/voti, unità, formati, scadenze e vincoli esistenti. Non affermare giacenza in negozio in assenza di evidenza. In modalità sole scorte utilizzare soltanto quantità effettive disponibili secondo la semantica già documentata; nessun consumo anticipato. Mantenere separati i prodotti manuali non idonei alle proposte automatiche.
- Integrare in modo incrementale il planner e le porzioni deterministiche già esistenti: calcolo di energia/macronutrienti dai valori del prodotto selezionato, ottimizzazione del totale settimanale, varietà e utilizzo confezioni, con quantità culinarie realistiche. Non cambiare arbitrariamente i target o promettere corrispondenza esatta. La qualità culinaria è un criterio esplicito, non solo il punteggio nutrizionale.
- Controllare esplosione combinatoria con filtri preliminari, generazione limitata e ranking riproducibile; preservare identità stabile e snapshot/versione di ingredienti/porzioni/istruzioni per pasti salvati. Nessun cambiamento retroattivo ai pasti esistenti, scorte o diario. Prototipare dapprima colazioni e bowl/ricette semplici, poi estendere alle altre famiglie; eventuali chiamate AI solo opzionali, con i consensi e budget esistenti, mai indispensabili per generare il menù.
- Introdurre feedback su piatti/varianti e test su qualità e ripetitività. Usare ingredienti e sostituzioni coerenti: non creare combinazioni casuali solo per raggiungere calorie/proteine.

### Fonti di ispirazione individuate il 21 dicembre

La [verifica del 22 dicembre](FONTI_RICETTE.md) aggiorna questa prima lista con i limiti riscontrati e altre fonti.
Prima ricognizione web del 21/12/2026; non è stata effettuata alcuna importazione né verificata una licenza generale di riutilizzo.
- [Vegolosi — ricette vegane](https://www.vegolosi.it/ricette-vegane/): archivio italiano con oltre 2.500 ricette dichiarate testate e fotografate, categorie per ingrediente e tipo di piatto.
- [Cucina Botanica](https://www.cucinabotanica.com/): preparazioni vegetali semplici, tempi, ingredienti e suggerimenti di sostituzione; utile per il mercato italiano.
- [Pick Up Limes — ricette pubbliche ricche di proteine](https://www.pickuplimes.com/recipe/?public=on&sb=protein): spunti per piatti proteici, colazioni e cucina internazionale; separare contenuti pubblici e premium.
- [The Vegan Society](https://www.vegansociety.com/lifestyle/recipes): idee per categorie e preparazioni; il sito specifica che le ricette appartengono agli autori, richiedere autorizzazione per ripubblicarle.
- [Wikibooks Cookbook](https://en.wikibooks.org/wiki/Cookbook:Table_of_Contents): possibile fonte aperta, da verificare a livello di singola pagina e licenza/attribuzione. Valutare altre fonti con API, licenze aperte o accordi espliciti prima di importazioni sistematiche.

Nel task di ricerca confrontare copertura, veganismo effettivo, tempi, unità/ingredienti, nutrienti disponibili e qualità/tracciabilità; registrare fonte URL, autore, data, licenza e modifiche. Usare idee/tecniche generali, scrivere istruzioni originali e collegare le fonti; non copiare sistematicamente foto, testo, database o contenuti premium senza autorizzazione; rispettare termini, licenze e limiti di accesso. I valori nutrizionali vanno ricalcolati dopo ogni adattamento sulla base dei prodotti effettivi, non trasferiti dalla ricetta fonte. Le ricette pubblicate sono fonte d'ispirazione, non garanzia di gusto o idoneità individuale.

### Criteri di accettazione iniziali
1. Aggiungere al catalogo di test un nuovo prodotto vegano compatibile con un template, senza modificare priv/recipes.json: il prodotto diventa candidabile e può apparire in una nuova proposta valida.
2. Cambiare supermercati o scorte (incluse incompatibilità/esclusioni): rigenerare candidati coerenti senza violare i filtri. Se non esistono alternative, spiegare il motivo; non introdurre prodotti non vegani o manual-only.
3. Produrre più varianti sensate per ogni famiglia supportata; calcolare i totali dai singoli prodotti e quantità, mantenere varietà e tempi reali, conservare snapshot dei pasti fissati/registrati e rispettare eccezioni.
4. Test deterministici, regressione rispetto alle ricette statiche, convalida su casi sintetici realistici e verifica mobile; nessuna chiamata a pagamento necessaria. Prima misurare qualità dei candidati e costo computazionale, poi estendere progressivamente.

## 7. Primo sviluppo delle ricette dinamiche in `910662a` (storico)

[Dettagli, misure e fonti](RICETTE_DINAMICHE.md) · [Guida utente](../README.md#come-nasce-la-settimana)

- Il generatore locale affianca due famiglie alle ricette curate. I nuovi prodotti del catalogo comune diventano candidabili in base alle loro caratteristiche. Nessuna modifica a `priv/recipes.json`, schema DB, dipendenze o budget OpenAI.
- Verificato con una scheda sintetica di yogurt di soia ai mirtilli inserita nello stato condiviso di test. La notifica rende disponibile un'idea senza scrivere nella cucina. Cambiare filtro invalida la vecchia scelta e ripristinarlo permette di fissarla. Verificati anche dati mancanti, unità errate, prodotti manuali o esclusi, soli ingredienti disponibili, eccezioni, quantità adattate e conservazione di pasti fissati e registrati.
- Chromium headless su localhost a 320, 360 e 390 px con dati sintetici. Verificati i pannelli di sostituzione e dettaglio, scelta, voto e riapertura di una colazione e una bowl, stato vuoto, errore per filtro esclusivo senza negozi e successivo recupero. Nessuno scorrimento orizzontale della pagina. Nessun test su dispositivi fisici.
- Il catalogo di prova produce 24 varianti. I 48 menù adattivi di prova hanno rispettato filtri e tempi. Resta alta la ripetitività con cottura. Prima di estendere i modelli oltre colazioni e bowl valutare la varietà culinaria, i tempi di cottura reali e i dati necessari per distinguere peso crudo e cotto. Nessuna importazione da archivi esterni.
- Test locali su PostgreSQL isolato. 79 test mirati superati (seed 560014), poi suite di 374 test superata (384764). Dopo il miglioramento del messaggio per una scelta ormai incompatibile, ripetuti il caso LiveView del nuovo arrivo (445894) e la suite completa su `910662a` (973729, 374 test, 0 fallimenti). Superati anche `mix deps.get --check-locked`, `mix format --check-formatted`, controllo dei link locali e `git diff --check`. Nessuna run CI o chiamata a pagamento.
