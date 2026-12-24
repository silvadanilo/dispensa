# Generazione dinamica delle ricette

> **Dal 23 dicembre 2026 la settimana nasce dal [nuovo motore dei menù](MENU.md).** Le tecniche descritte qui forniscono ricette intere per i quattro pasti e varianti per le sole scorte. Il motore genera a parte i piatti a pezzi e le combinazioni di [Breakfasts](../lib/dispensa/breakfasts.ex), saltando le tecniche che queste ultime sostituiscono. Le misure del vecchio motore settimanale sono storiche: lo script `verify_recipes.exs` è stato sostituito da `verify_menu.exs`.

Stato locale del 24 dicembre 2026. Vedi anche [guida utente](../README.md#come-nasce-la-settimana), [decisioni e prossime tappe](PIANO_RICETTE.md), [ricette pubblicate e condizioni d’uso](FONTI_RICETTE.md) e [pasto dalle sole scorte](CUCINA_CON_LE_SCORTE.md).

## Come nasce un piatto

1. [Kitchen](../lib/dispensa/kitchen.ex) individua pasti da proporre, routine, eccezioni e pasti da conservare. [Costs](../lib/dispensa/costs.ex) ricava segnali datati della cucina. La data di riferimento è quella italiana dell’azione.
2. [Ingredients](../lib/dispensa/dynamic_recipes/ingredients.ex) riconosce gli usi compatibili dal nome, dagli ingredienti e dai ruoli verificati in catalogo. Controlla unità, stato di preparazione, fonte, formato se presente e coerenza di energia e macro. Esclude schede personali, duplicati segnalati, voci manuali o in revisione, segnali animali e prodotti che richiedono una cottura non prevista dalla ricetta. Per le liste mancanti valgono le [regole dell’archivio](../README.md#archivio-open-food-facts). Le stime ammesse sono indicate nel dettaglio.
3. [Templates](../lib/dispensa/dynamic_recipes/templates.ex) descrive tecnica, ruoli, porzione, tempo e abbinamenti. Una bevanda di avena da 100 ml ha valori riferiti al volume. I fiocchi sono pesati in grammi. Nel porridge il motore richiede entrambi i ruoli e costruisce le istruzioni in base alla frutta effettiva. Un nuovo prodotto riconoscibile entra nel confronto senza modificare [le ricette curate](../priv/recipes.json).
4. [DynamicRecipes](../lib/dispensa/dynamic_recipes.ex) genera un insieme limitato di varianti. In pianificazione salta le tecniche inutilizzabili per i pasti richiesti. Nella scelta diretta l’utente può cercare per nome o ingrediente fra i piatti disponibili per quel pasto, anche di un’altra modalità. La scelta esplicita fissa il piatto.
5. [Portions](../lib/dispensa/portions.ex) e [Planner](../lib/dispensa/planner.ex) valutano insieme piatti composti e ricette curate. I valori derivano dalle quantità finali e dalle singole schede per 100 g o 100 ml. Restano distinti i dati sconosciuti, inclusi sale e fibre. Pasti già registrati e fissati partecipano ai totali. Le porzioni registrate sono già state scaricate dalle scorte.

## Tecniche e quantità

Dosi iniziali per una persona. Quantità in grammi salvo indicazione in ml. I tempi **attivi / totali** in minuti sono stime di sviluppo per una porzione. Rispettare le istruzioni del prodotto. Dove il totale ha due valori, il primo vale con la pasta di legumi. Le 27 tecniche comuni richiedono tutti gli ingredienti indicati, salvo quelli esplicitamente facoltativi. In [dispensa](CUCINA_CON_LE_SCORTE.md) si possono omettere o sostituire alcune parti e si aggiungono 44 tecniche. Le varianti sono quelle prodotte con `Kitchen.initial()` e il catalogo incluso, prima di applicare le preferenze di una cucina specifica.

| Famiglia e varianti | Pasto e modalità | Quantità di partenza e tecnica | Minuti |
|---|---|---|---:|
| `yogurt` · 12 | Colazione, Zero cucina | Base di soia 200, granola o muesli 65, frutta 100. Cereali per ultimi. Mango e frutti di bosco escludono cacao, cioccolato e caffè. | 3 / 3 |
| `pane-frutta` · 12 | Colazione, Zero cucina | Pane 90, crema di arachidi 25, frutta 100, bevanda di soia o avena 200 ml. Fette guarnite a freddo. | 4 / 4 |
| `porridge` · 12 | Colazione, Con calma | Fiocchi di avena 65, bevanda 240 ml, mela o banana 110, crema di arachidi 18. Frutta dorata a parte. | 8 / 15 |
| `tofu-strapazzato` · 8 | Colazione, Con calma | Tofu al naturale o affumicato 150, pane 100, pomodorini 100, olio 7. Tofu sbriciolato sul pane tostato. | 8 / 15 |
| `tartine` · 12 | Spuntino, Zero cucina | Pane 60, hummus 65, pomodorini 80. Copertura salata e pomodorini scolati. | 4 / 4 |
| `crema-legumi` · 8 | Spuntino, Zero cucina | Ceci o cannellini pronti 125, carote 80, limone 10 ml, olio 4, pane 45. Crema rustica da raccogliere con le verdure e il pane. | 5 / 5 |
| `biscotti` · 4 | Spuntino, Con calma | Avena 40, polpa di banana 80, nocciole o mandorle 14. Breve riposo e cottura in forno. | 8 / 30 |
| `french-toast` · 12 | Spuntino, Con calma | Pane consistente 65, banana 60, bevanda di soia o avena 35 ml, frutta a guscio 10, olio 4. Fette dorate in padella. | 8 / 12 |
| `bowl` · 12 | Pranzo o cena, Zero cucina | Quinoa o basmati cotti 160, ceci o lenticchie sgocciolati 140, pomodorini 100, hummus 50. Edamame pronti 100 facoltativi. | 5 / 5–7 |
| `insalata-farro` · 4 | Pranzo o cena, Zero cucina | Farro già cotto 250, legumi sgocciolati 150, fagiolini cotti 100, olive denocciolate 25, succo di limone 12 ml, olio 7. | 5 / 5 |
| `panino-edamame` · 12 | Pranzo o cena, Zero cucina | Pane 130, edamame già cotti 130, insalata già lavata 30, pomodorini 100, limone 12 ml, olio 10. Gli edamame si schiacciano e si condiscono a freddo. | 5 / 5 |
| `pastina-legumi` · 8 | Pranzo o cena, Veloce | Pastina secca 60, legumi già cotti e sgocciolati 170, olio 8. Si schiaccia metà dei legumi in acqua e si cuoce la pastina nel brodo così ottenuto. | 5 / 20 |
| `pasta-cremosa` · 12 | Pranzo o cena, Veloce | Pasta secca 90, broccoli già cotti 150, crema vegetale da cucina 50 ml. Scaldare la crema con i broccoli a fuoco dolce. | 5 / 15–20 |
| `pasta-pesto` · 12 | Pranzo o cena, Veloce | Pasta secca 100, pesto vegano 40, pomodorini 125. Condimento fuori dal fuoco. | 5 / 15–20 |
| `pasta-legumi` · 12 | Pranzo o cena, Con calma | Pasta secca 90, legumi sgocciolati 140, pomodoro 150, soffritto surgelato 40, olio 8. Si evita la crema dello stesso legume presente nella pasta. | 10 / 20–25 |
| `pasta-ragu` · 12 | Pranzo o cena, Con calma | Pasta secca 90, tofu 130, pomodoro 160, soffritto surgelato 45, olio 8. Tofu sbriciolato e rosolato prima di aggiungere il pomodoro. | 12 / 30 |
| `riso-tofu` · 12 | Pranzo o cena, Con calma | Basmati secco 85, tofu 150, carote o broccoli cotti 160, crema di arachidi 20, tamari o salsa di soia 10 ml e limone 10 ml. | 12 / 30 |
| `gallette` · 8 | Spuntino, Zero cucina | Gallette di riso 40, crema di arachidi 22 e confettura 25. Preparare subito prima di servire. | 3 / 3 |
| `mele-calde` · 12 | Spuntino, Con calma | Mela 160, frutta a guscio 18 e bevanda vegetale 90 ml. Tostare la frutta a guscio e cuocere la mela in padella. | 7 / 12 |
| `insalata-cereali` · 12 | Pranzo o cena, Zero cucina | Cereale già cotto 240, legumi sgocciolati 160, pomodorini 120, limone 12 ml e olio 7. | 5 / 5–7 |
| `riso-mais` · 12 | Pranzo o cena, Zero cucina | Riso da riscaldare 200, legumi sgocciolati 150, mais 100, tahina 20 e limone 12 ml. | 5 / 7 |
| `panino-hummus` · 12 | Pranzo o cena, Zero cucina | Pane 125, hummus 100, pomodorini 90, carote 75 e insalata già lavata 25. | 5 / 5 |
| `panino-burger` · 12 | Pranzo o cena, Veloce | Pane 110, burger di soia 110 da cuocere, hummus 50, pomodorini 90 e insalata 35. | 5 / 15 |
| `pasta-hummus` · 12 | Pranzo o cena, Veloce | Pasta secca 95, hummus 75, pomodorini 90 e limone 8 ml. Stemperare con acqua di cottura. | 5 / 15–20 |
| `patate-legumi` · 4 | Pranzo o cena, Con calma | Patate 300, legumi 160, pomodoro 150, soffritto 35 e olio 8. Patate a dadini in umido. | 12 / 40 |
| `riso-legumi` · 12 | Pranzo o cena, Con calma | Riso 85, legumi cotti 150, verdure 140, pomodoro 120, soffritto 35 e olio 8. | 10 / 30 |
| `insalata-patate` · 8 | Pranzo o cena, Zero cucina | Patate cotte al rosmarino 250 da riscaldare, legumi sgocciolati 150, fagiolini cotti 130 e limone 12 ml. | 5 / 10 |

Alle 27 si aggiungono quattro tecniche della dispensa che riescono anche con i soli prodotti Base: `pasta-pomodoro`, `pasta-ragu-secco`, `zuppa` e `frutta-crema`. Dosi e tempi sono nella [guida alle scorte](CUCINA_CON_LE_SCORTE.md#tecniche-aggiuntive-per-le-scorte). Nel menù settimanale richiedono tutti gli ingredienti e servono a riempire le catene con pochi prodotti.

Zero cucina ammette l’assemblaggio e il riscaldamento. Per i cereali precotti riconosciuti come da riscaldare si aggiungono due minuti al totale e un passaggio nelle istruzioni. Veloce comprende anche Zero cucina. Qualsiasi comprende tutte le modalità. La presenza di una tecnica richiede che ogni ruolo obbligatorio trovi un prodotto utilizzabile. Un cereale pronto e uno secco si riconoscono separatamente. Per orzo e avena in chicchi pronti da consumare freddi si possono usare le buste verificate. Il mix di tre cereali richiede il riscaldamento. La dicitura «al vapore» da sola non rende le patate pronte da servire. Vedi i [riscontri sulle confezioni](FONTI_RICETTE.md#riscontri-sulle-confezioni).

## Selezione, filtri e porzioni

- I vincoli di un singolo ruolo si applicano prima del limite di ricerca. Un pane aromatizzato con pomodori e rosmarino può entrare nelle tartine e rimane escluso dalle preparazioni dolci. Una lista di ingredienti troncata o l’indicazione di un prodotto surgelato esclude l’impiego a freddo. Il soffritto surgelato ha un ruolo specifico nelle preparazioni cotte.
- Per ruolo e gruppo di sapore si considerano al massimo quattro prodotti. Prima si separano disponibilità ed esclusioni, poi si privilegiano etichette diverse all’interno di ogni livello. Così una serie di granole al cacao non nasconde il solo cereale compatibile con il mango. Una seconda confezione può servire dopo un voto negativo sulla variante, per un cambio o per completare una porzione con le sole scorte.
- La graduatoria tiene conto di negozi, voti, scorte utilizzabili, urgenza, eventuale superamento del budget, obiettivo proteico confermato, data d’ingresso e ID stabile. A condizioni equivalenti si favorisce un prodotto che riduca il deficit di proteine per kcal. Il valore per l’intero pasto e la settimana viene valutato dal planner.
- Per la bowl si prova al massimo un tipo di edamame e si mantiene la possibilità di ometterlo. Le varianti vengono deduplicate per combinazione di etichette e limitate a 12 per famiglia. Con 31 famiglie il limite è 372 varianti. Quando si indica un prodotto preciso, la confezione richiesta ha la precedenza prima di raggruppare le varianti, anche con la spesa. La ricerca può omettere ulteriori soluzioni valide.
- Le esclusioni possono servire a spiegare un vuoto. Il planner riapplica l’idoneità, il filtro esclusivo, i voti, il tipo di pasto e il tempo. Una stella esclude, due riservano la scelta ai casi senza alternative migliori. Lo scambio automatico evita l’ID corrente. La modalità con sole scorte controlla ogni quantità dopo gli arrotondamenti e consente prodotti già posseduti di altri negozi.
- Per il ruolo di cereale già cotto, se una busta intera copre almeno il 90% della quantità indicata e pesa meno della dose iniziale, la quantità di partenza coincide con la busta. Per esempio, un’insalata può partire da 220 g di orzo usando una sola busta, evitando di aprirne due per 240 g. La regola richiede un peso intero in grammi e non si applica ai cereali secchi.
- Con obiettivi confermati il planner prova anche porzioni adattate. Per le varianti dinamiche ogni ingrediente resta fra il 70% e il 130% della quantità iniziale. Porridge, biscotti, french toast e pasta al pesto conservano un fattore comune prima dell’arrotondamento per proteggere consistenza e proporzioni. I pezzi riconosciuti come interi rimangono tali. Con le sole scorte si può ridurre la porzione anche prima della conferma del profilo.
- Cinque passaggi deterministici del planner confrontano le alternative per pasto. Oltre agli obiettivi, ai voti e alla ripetizione del singolo piatto, pesa la frequenza della tecnica nello stesso giorno, nei giorni adiacenti e nel resto della settimana. Se a pranzo e a cena il medesimo prodotto apporta più energia degli altri, si aggiungono 2 punti di penalità anche fra preparazioni diverse. Sono preferenze morbide. Il seme, i dati, la data e i vincoli a parità di versione rendono la prova riproducibile. Una rigenerazione esplicita cambia il seme.
- Per obiettivi confermati e più di un giorno equivalente già assegnato, il punteggio settimanale divide gli scarti di energia, proteine, carboidrati e grassi per il 3%, 6%, 10% e 10% dei rispettivi obiettivi giornalieri prima di elevarli al quadrato e normalizzare per la frazione di settimana. Le scale giornaliere e quelle per il profilo non confermato restano 5,5%, 13%, 23%, 30%. Sono pesi del confronto, senza effetto sui valori mostrati o sui limiti del profilo.

### Voti e diario

[Taste](../lib/dispensa/taste.ex) ricava le preferenze da voti e diario a ogni calcolo e non salva nulla. Per questo è reversibile: tolto un voto, sparisce anche il suo effetto.

- Un voto su un piatto si estende ai piatti con gli stessi due prodotti principali e, più debolmente, alla stessa tecnica. Con pochi voti il segnale è attenuato e l’effetto totale è limitato a un punto. Una stella continua a escludere solo ciò che è stato votato.
- Nei 14 giorni precedenti un piatto già registrato e, meno, la sua tecnica perdono precedenza. Conta il diario e non il menù proposto.
- L’anteprima con le scorte mostra il motivo quando un voto o il diario hanno inciso.
- Senza voti né diario il risultato coincide con quello del solo pianificatore.

I pesi sono scelte di progetto. Non esistono ancora dati d’uso su cui calibrarli.

## Scorte, costo e scadenza

[Stock](../lib/dispensa/stock.ex) calcola per ogni alimento la quantità ancora disponibile e la quantità da comprare. La data si considera attendibile solo per un movimento attivo con scadenza valida, unità corrispondente e saldo positivo identico al saldo dopo il movimento. Si usa il giorno più tardo fra oggi e il pasto. Una confezione in scadenza nei prossimi due giorni o in giornata riceve priorità se utilizzabile. Dopo la scadenza il prodotto rimane acquistabile. Il saldo originale resta a disposizione dei pasti entro la scadenza.

La lista esclude i pasti registrati e arrotonda il fabbisogno cumulato a confezioni intere. Con 180 g disponibili fino a martedì e pasti da 140 g martedì, 260 g mercoledì e 150 g domenica, mancano 410 g. Se il formato è da 400 g occorrono due confezioni. Il risultato è indipendente dall’ordine di visita dei pasti. Il calcolo attenua anche i residui numerici delle quantità decimali.

Con budget impostato, il costo marginale degli acquisti oltre il residuo influisce sul punteggio. Il riferimento è il prezzo netto medio ponderato di scontrini privati collegati a formati confermati e confrontabili. Un prezzo ignoto rimane segnalato e non offre un vantaggio economico. Senza budget si considerano comunque scorte e spreco di confezioni. Nessuna riserva modifica la giacenza reale. La sostituzione con sole scorte verifica una porzione sul saldo presente, senza bloccare la quantità per tutto il calendario.

La scorta è aggregata. Se esistono più movimenti o il saldo è cambiato non si ricostruiscono i lotti. La pianificazione su settimane già concluse non ricava scadenze o prezzi futuri. Dopo mezzanotte la prima interazione ricalcola le quantità. Se la riga da confermare è cambiata, il primo clic mostra la lista aggiornata e conserva le scorte. Il diario continua a registrare e stornare il prelievo con le regole della cucina.

## Identità, conservazione e conflitti

Ogni ID combina famiglia, versione e impronta SHA-256 della lista ordinata di prodotti e quantità base. I numeri di versione sono indipendenti per tecnica. Per cambiare un procedimento, la semantica dei ruoli o i tempi, incrementare `version` nella relativa definizione (predefinita 1). Voti, seme e porzione scelta non modificano l’ID. Due esempi di yogurt e bowl del primo motore sono fissati nei [test di compatibilità](../test/dispensa/dynamic_recipes_test.exs).

I piatti che richiedono il passaggio aggiuntivo di riscaldamento del cereale passano alla versione 2. Lo stesso vale per le coppe `coppa-frutta` e il porridge di grano saraceno con frutta fresca dopo la distinzione tra polpa grattugiata e schiacciata. Per la stessa tecnica, con gli stessi prodotti e dosi di base, si rispettano i veti delle versioni precedenti e il cambio pasto evita di restituire la stessa combinazione aggiornata. Con due confezioni complementari l’identità comprende entrambi i codici di prodotto in ordine stabile. Il prelievo effettivo viene memorizzato sul singolo pasto.

La cucina archivia soltanto le varianti effettivamente salvate o votate, con nome, quantità iniziali, tempi e istruzioni. Il pasto generato conserva anche le quantità effettive. Una scelta diretta a dose base può fare riferimento all’archivio tramite ID. L’archivio rende leggibile una variante uscita dalla selezione, senza riabilitarla automaticamente. Le etichette nutrizionali restano nel catalogo condiviso, referenziate per ID.

Il riempimento di una settimana parziale conserva ciò che è già presente, comprese le porzioni e le eccezioni. Un tentativo a vuoto non cambia il seme. Un voto da una stella rimuove i soli suggerimenti coinvolti da oggi in avanti. In caso di conflitto LiveView rilegge la versione salvata e mostra l’avviso. La conferma viene mostrata solo dopo il salvataggio.

## Risultati riproducibili

Il 24 dicembre 2026, `DynamicRecipes.candidates(Kitchen.catalog("catalog"), Kitchen.initial())` ha prodotto 328 varianti di 31 famiglie con 107 prodotti distinti, 91 dei quali assenti dal ricettario curato. Per la prova sui singoli prodotti e sui menù effettivamente scelti vedi [Verifica dell’archivio Open Food Facts](MENU.md#verifica-dellarchivio-open-food-facts).

Per ripetere le prove con le scorte, dalla radice del progetto dopo la preparazione dell’ambiente di test isolato:

```sh
MIX_ENV=test mix run --no-start scripts/verify_pantry.exs --scale --diagnose --products --additions
```

### Confronto storico del 22 dicembre

Lo script settimanale, ora rimosso, usava 631 prodotti e 62 ricette curate. Confronto con `7ad0907` rieseguito con lo stesso metodo, usando per ogni revisione il suo codice e i relativi dati. Cambiano anche le schede e i negozi, quindi il confronto misura l’effetto dell’insieme delle modifiche. I profili sono sintetici e servono unicamente a testare il software.

| Menù con `Kitchen.initial()` | Tecniche | Varianti | Prodotti distinti | Di cui assenti nel ricettario curato |
|---|---:|---:|---:|---:|
| Prima | 15 | 130 | 56 | 39 |
| Ora | 25 | 220 | 74 | 55 |

La selezione finale dipende dalla cucina e dal giorno. [CookingTest](../test/dispensa/cooking_test.exs) verifica anche il caso con le sole proposte dinamiche e tre negozi, 28 pasti in ciascuna modalità. Per un singolo pasto senza acquisti si usano regole ulteriori, verificate con [scorte incomplete e assortimenti indipendenti](CUCINA_CON_LE_SCORTE.md#riproduzione-delle-prove).

### Primo campione

Quattro settimane indipendenti dal 21/12/2026, tre profili con terne kcal, proteine in g e grassi in g di 1800/90/60, 2400/130/80 e 3000/150/100. I carboidrati coprono l’energia rimanente nel calcolo di prova. Scorte e voti vuoti, porzioni adattive, Lidl, Esselunga e Tigros esclusivi oltre ai prodotti Base. **48 menù completi, 1.344 pasti**, verificati per tipo, tempo, idoneità automatica e filtro negozi.

Intervalli osservati su 12 menù per modalità. I piatti sono distinti per ID, le famiglie per tecnica dinamica.

| Modalità | Piatti prima | Piatti ora | Pasti dinamici ora | Famiglie ora |
|---|---:|---:|---:|---:|
| Qualsiasi | 19–24 | 19–25 | 8–20 | 5–13 |
| Zero cucina | 17–23 | 16–23 | 13–23 | 6–10 |
| Veloce | 18–24 | 16–23 | 9–20 | 5–10 |
| Con calma | 20–22 | 19–26 | 14–20 | 7–10 |

Scarto percentuale assoluto fra totale della settimana e obiettivo settimanale, mediato sui menù. Le frecce indicano prima e dopo. Δ è lo scarto **con segno** del menù attuale tra kcal delle schede e kcal calcolate come `4 × (proteine + carboidrati) + 9 × grassi`, diviso per sette. L’ultima colonna conta i giorni su 84 in cui lo stesso prodotto dà il maggiore apporto di energia sia a pranzo sia a cena.

| Modalità | Energia % | Proteine % | Carboidrati % | Grassi % | Δ kcal/giorno | Giorni con prodotto ripetuto |
|---|---:|---:|---:|---:|---:|---:|
| Qualsiasi | 0,41 → 0,76 | 1,27 → 0,98 | 6,45 → 4,71 | 1,71 → 1,96 | 92,50 | 9 → 0 |
| Zero cucina | 0,67 → 1,15 | 3,40 → 2,56 | 9,71 → 7,87 | 2,28 → 1,67 | 146,13 | 0 → 0 |
| Veloce | 0,63 → 0,84 | 2,24 → 1,50 | 8,53 → 6,16 | 1,88 → 1,41 | 111,43 | 2 → 0 |
| Con calma | 0,41 → 0,71 | 1,47 → 1,02 | 5,79 → 5,06 | 1,90 → 1,87 | 94,82 | 14 → 3 |

Nel totale dei 336 giorni la ripetizione del prodotto principale scende da 25 a 3 casi. Una delle tre ripetizioni residue coinvolge due tecniche dinamiche differenti. Il numero minimo di piatti distinti scende di uno in Zero cucina e Con calma, di due in Veloce. La varietà ha un peso nel confronto e non garantisce un minimo.

Scarti **giornalieri** medi attuali, calcolati prima di sommare le giornate.

| Modalità | Energia % | Proteine % | Carboidrati % | Grassi % |
|---|---:|---:|---:|---:|
| Qualsiasi | 1,38 | 2,66 | 5,76 | 6,76 |
| Zero cucina | 2,15 | 4,21 | 8,37 | 8,22 |
| Veloce | 1,70 | 3,73 | 6,84 | 6,11 |
| Con calma | 1,75 | 4,16 | 6,29 | 5,94 |

### Secondo campione

Con `--validation` si provano altre quattro settimane dal 08/03/2027, gli stessi negozi più KoRo e i profili 1650/83/55, 2150/95/78, 2650/158/85 e 3200/165/108. **64 menù completi, 1.792 pasti**. Stesse metriche settimanali, 16 menù e 112 giorni per modalità.

| Modalità | Energia % | Proteine % | Carboidrati % | Grassi % | Δ kcal/giorno | Giorni con prodotto ripetuto |
|---|---:|---:|---:|---:|---:|---:|
| Qualsiasi | 0,40 → 0,59 | 0,73 → 0,60 | 4,27 → 3,44 | 4,10 → 1,98 | 71,97 | 16 → 0 |
| Zero cucina | 0,56 → 0,82 | 0,98 → 0,83 | 6,17 → 4,45 | 4,11 → 2,67 | 97,30 | 4 → 0 |
| Veloce | 0,49 → 0,71 | 0,79 → 0,65 | 5,49 → 3,90 | 3,62 → 2,42 | 84,85 | 3 → 0 |
| Con calma | 0,47 → 0,73 | 0,99 → 0,76 | 4,31 → 4,29 | 4,10 → 2,74 | 93,43 | 22 → 0 |

### Interpretazione e scelta dei pesi

In entrambi i campioni lo scarto energetico medio settimanale aumenta in tutte le modalità. Gli scarti su proteine e carboidrati diminuiscono. Quello sui grassi peggiora in modalità Qualsiasi nel primo campione. In Zero cucina la differenza tra energia delle schede e dei tre macro è particolarmente ampia. Centrare simultaneamente i quattro obiettivi può risultare impossibile. Il programma conserva i valori dichiarati e le eventuali stime. La differenza da sola non identifica un errore in una scheda.

Una prova intermedia con 24 tecniche, prima dell’insalata di patate, con scale settimanali 5%, 8%, 12%, 16% per energia, proteine, carboidrati e grassi portava lo scarto sui carboidrati di Zero cucina al 6,71%, con scarti di 1,60%, 3,12% e 2,05% sugli altri tre valori. A parità di tecniche, la combinazione scelta di 3%, 6%, 10%, 10% portava rispettivamente gli scarti a 7,59% sui carboidrati e a 1,09%, 2,67%, 1,98% sugli altri valori. Si è preferito contenere lo scarto energetico mantenendo il miglioramento sui tre macro rispetto alla base. I prospetti sopra includono anche la venticinquesima tecnica e i nuovi formati. Ulteriori passaggi sulle sole dosi e modifiche di pochi grammi hanno spostato parte dello scarto su altri valori senza un vantaggio complessivo convincente. I risultati si riferiscono a questi cataloghi e profili, senza garanzie per la singola persona.

### Fibre e carboidrati

L’energia in etichetta attribuisce circa 2 kcal a ogni grammo di fibra, che però non figura tra i carboidrati. Un piatto ricco di legumi e cereali integrali centra quindi l’energia e resta sotto sui carboidrati. Con la revisione attuale, sul primo campione:

| Scarto settimanale medio, % | Energia | Proteine | Carboidrati | Carboidrati con le fibre note | Grassi |
|---|---:|---:|---:|---:|---:|
| Qualsiasi | 0,71 | 1,01 | 4,55 | 0,57 | 1,77 |
| Zero cucina | 1,04 | 2,70 | 7,76 | 1,17 | 1,85 |
| Veloce | 0,83 | 1,74 | 6,21 | 0,67 | 1,68 |
| Con calma | 0,63 | 1,07 | 4,67 | 0,84 | 2,16 |

Sul secondo campione i carboidrati con le fibre restano fra 0,40% e 1,47%. La colonna converte in carboidrati equivalenti l’energia delle sole fibre dichiarate.

Si è provato a usare questa conversione nel punteggio. In Zero cucina energia, proteine e grassi miglioravano a 0,38%, 1,5% e 0,52%, ma lo scarto dei carboidrati mostrati all’utente saliva all’11,81%. La modifica è stata scartata: il totale visibile si sarebbe allontanato dall’obiettivo dichiarato. Pesi e valori mostrati restano invariati e lo script misura entrambe le letture. Il passaggio da 9,71% a 7,87% della revisione precedente va letto così: era in gran parte uno scarto contabile, pagato con un piccolo aumento dello scarto energetico.

### Un supermercato alla volta

Con le quattro tecniche Base e i [prodotti a marchio](FONTI_RICETTE.md#prodotti-a-marchio) tutte le 22 catene riempiono i 28 pasti in Qualsiasi e Veloce. Prima alle altre 17 riuscivano solo le colazioni. Le catene complete in tutte e quattro le modalità restano cinque: Bennet, Esselunga, KoRo, Lidl e Tigros. Ogni cella riporta pasti coperti e, tra parentesi, piatti distinti.

| Catena | Qualsiasi | Zero cucina | Veloce | Con calma |
|---|---:|---:|---:|---:|
| Bennet | 28 (13) | 28 (11) | 28 (10) | 28 (9) |
| Carrefour | 28 (8) | 28 (5) | 28 (7) | 21 (5) |
| Conad | 28 (8) | 14 (3) | 28 (5) | 21 (5) |
| Coop | 28 (9) | 28 (4) | 28 (6) | 21 (5) |
| Despar | 28 (8) | 28 (4) | 28 (7) | 21 (5) |
| Esselunga | 28 (11) | 28 (9) | 28 (8) | 28 (10) |
| Eurospin, Famila | 28 (9) | 14 (4) | 28 (6) | 21 (5) |
| KoRo | 28 (12) | 28 (6) | 28 (10) | 28 (9) |
| Lidl | 28 (14) | 28 (17) | 28 (14) | 28 (13) |
| Pam | 28 (8) | 14 (4) | 28 (6) | 21 (5) |
| Tigros | 28 (13) | 28 (14) | 28 (14) | 28 (10) |
| Aldi, Crai, In’s, Iper, Iperal, MD, NaturaSì, Penny, Prix, Unes | 28 (7) | 14 (3) | 28 (5) | 21 (3) |

**La copertura non è varietà.** Le dieci catene dell’ultima riga usano solo prodotti Base e ripetono al massimo sette piatti. In Zero cucina, dove mancano legumi e cereali pronti della catena, restano scoperti pranzi o cene. In Con calma mancano le merende.

I risultati seguenti sono quelli della revisione precedente.

La prova `--stores` usa il profilo iniziale, una sola catena più Base, nessuna scorta e la settimana dal 21/12/2026. Controlla idoneità e idempotenza del riempimento. **5 catene su 22** coprono tutti i 28 pasti in ognuna delle quattro modalità, rispetto a 4 nella revisione precedente. La tabella riporta il numero di piatti distinti tra i 28.

| Catena | Qualsiasi | Zero cucina | Veloce | Con calma |
|---|---:|---:|---:|---:|
| Bennet | 13 | 10 | 10 | 8 |
| Esselunga | 10 | 8 | 7 | 9 |
| KoRo | 12 | 6 | 10 | 7 |
| Lidl | 14 | 11 | 14 | 11 |
| Tigros | 15 | 15 | 14 | 12 |

Il risultato Bennet combina [dieci corrispondenze verificate](FONTI_RICETTE.md#riscontri-sulle-confezioni) e nuove tecniche. Per le altre 17 catene il catalogo disponibile con Base copre solo le sette colazioni con uno o due piatti distinti. Una scheda commerciale non assicura la presenza sullo scaffale. Un collegamento a uno specifico formato richiede riscontri sullo stesso prodotto.

### Tempi di calcolo

Nella revisione attuale, misurata in un container condiviso con quattro core insieme alla base `01dc3f6`, la generazione delle varianti passa da 31 a 51 ms, la settimana base da 108 a 139 ms e quella adattiva da 360 a 431 ms. L’aumento viene dal riconoscimento di più prodotti e dalle nuove tecniche. La tabella è storica e non confrontabile con questi valori.

Mediane in millisecondi di 11 esecuzioni dopo una prova iniziale. Il test di scala aggiunge in memoria 4 o 40 copie dei prodotti con un ruolo settimanale, con nuovi ID. La generazione produce ancora 220 candidati e rispetta il limite. Confronto su macOS ed ambiente Linux locale ARM, OTP 27. I risultati numerici dei due script coincidono a parte i tempi.

| Ambiente locale | Varianti, 631 prodotti | Settimana base | Settimana adattiva | Varianti, 1.251 prodotti | Varianti, 6.831 prodotti |
|---|---:|---:|---:|---:|---:|
| macOS, Elixir 1.19.4 | 20,2 | 62,9 | 183,5 | 61,6 | 447,5 |
| Linux, Elixir 1.18.4 | 17,1 | 59,0 | 193,1 | 55,5 | 439,4 |

Queste misure isolano il calcolo locale ed escludono rete, rendering e salvataggio. La crescita sul catalogo sintetico suggerisce di rivalutare un indice dei ruoli comuni se il catalogo si amplia. I filtri privati e l’ordine delle proposte rimangono specifici della cucina.
