# Generazione dinamica delle ricette

Stato locale del 22 dicembre 2026. Vedi anche [guida utente](../README.md#piatti-composti-dal-catalogo), [decisioni e prossime tappe](PIANO_RICETTE.md), [ricette pubblicate e condizioni d’uso](FONTI_RICETTE.md) e [verifiche di integrazione](CODEX_HANDOFF.md).

## Come nasce un piatto

1. [Kitchen](../lib/dispensa/kitchen.ex) individua pasti da proporre, routine, eccezioni e pasti da conservare. [Costs](../lib/dispensa/costs.ex) ricava segnali datati della cucina. La data di riferimento è quella italiana dell’azione.
2. [Ingredients](../lib/dispensa/dynamic_recipes/ingredients.ex) riconosce usi compatibili dal nome italiano e dagli ingredienti. Controlla unità, stato di preparazione, fonte, formato se presente e coerenza di energia e macro. Usa i controlli del planner e del catalogo. Esclude schede personali, duplicati segnalati, voci manuali o in revisione, seitan, segnali animali e prodotti con avvertenze di cottura obbligatoria. Un solo bollino vegan senza ingredienti è insufficiente. Le stime ammesse sono indicate nel dettaglio.
3. [Templates](../lib/dispensa/dynamic_recipes/templates.ex) descrive tecnica, ruoli, porzione, tempo e abbinamenti. Una bevanda di avena da 100 ml ha valori riferiti al volume. I fiocchi sono pesati in grammi. Nel porridge il motore richiede entrambi i ruoli e costruisce le istruzioni in base alla frutta effettiva. Un nuovo prodotto riconoscibile entra nel confronto senza modificare [le ricette curate](../priv/recipes.json).
4. [DynamicRecipes](../lib/dispensa/dynamic_recipes.ex) genera un insieme limitato di varianti. In pianificazione salta le tecniche inutilizzabili per i pasti richiesti. Nella scelta diretta l’utente può cercare per nome o ingrediente fra i piatti disponibili per quel pasto, anche di un’altra modalità. La scelta esplicita fissa il piatto.
5. [Portions](../lib/dispensa/portions.ex) e [Planner](../lib/dispensa/planner.ex) valutano insieme piatti composti e ricette curate. I valori derivano dalle quantità finali e dalle singole schede per 100 g o 100 ml. Restano distinti i dati sconosciuti, inclusi sale e fibre. Pasti già registrati e fissati partecipano ai totali. Le porzioni registrate sono già state scaricate dalle scorte.

## Tecniche e quantità

Dosi iniziali per una persona. Quantità in grammi salvo indicazione in ml. I tempi **attivi / totali** in minuti sono stime di sviluppo per una porzione. Rispettare le istruzioni del prodotto. I nomi delle tecniche identificano famiglie di piatti. Le varianti sono quelle prodotte con `Kitchen.initial()` e il catalogo incluso, prima di applicare le preferenze di una cucina specifica.

| Famiglia e varianti | Pasto e modalità | Quantità di partenza e tecnica | Minuti |
|---|---|---|---:|
| `yogurt` · 12 | Colazione, Zero cucina | Base di soia 200, granola o muesli 65, frutta 100. Cereali per ultimi. Mango e frutti di bosco escludono cacao, cioccolato e caffè. | 3 / 3 |
| `pane-frutta` · 12 | Colazione, Zero cucina | Pane 90, crema di arachidi 25, frutta 100, bevanda di soia o avena 200 ml. Fette guarnite a freddo. | 4 / 4 |
| `porridge` · 4 | Colazione, Con calma | Fiocchi di avena 65, bevanda 240 ml, mela o banana 110, crema di arachidi 18. Frutta dorata a parte. | 8 / 15 |
| `tofu-strapazzato` · 8 | Colazione, Con calma | Tofu al naturale o affumicato 150, pane 100, pomodorini 100, olio 7. Tofu sbriciolato sul pane tostato. | 8 / 15 |
| `tartine` · 12 | Spuntino, Zero cucina | Pane 60, hummus 65, pomodorini 80. Copertura salata e pomodorini scolati. | 4 / 4 |
| `crema-legumi` · 8 | Spuntino, Zero cucina | Ceci o cannellini pronti 125, carote 80, limone 10 ml, olio 4, pane 45. Crema rustica da raccogliere con le verdure e il pane. | 5 / 5 |
| `biscotti` · 2 | Spuntino, Con calma | Avena 40, polpa di banana 80, nocciole o mandorle 14. Breve riposo e cottura in forno. | 8 / 30 |
| `french-toast` · 12 | Spuntino, Con calma | Pane consistente 65, banana 60, bevanda di soia o avena 35 ml, frutta a guscio 10, olio 4. Fette dorate in padella. | 8 / 12 |
| `bowl` · 12 | Pranzo o cena, Zero cucina | Quinoa o basmati cotti 160, ceci o lenticchie sgocciolati 140, pomodorini 100, hummus 50. Edamame pronti 100 facoltativi. | 5 / 5 |
| `insalata-farro` · 4 | Pranzo o cena, Zero cucina | Farro già cotto 250, legumi sgocciolati 150, fagiolini cotti 100, olive denocciolate 25, succo di limone 12 ml, olio 7. | 5 / 5 |
| `panino-edamame` · 4 | Pranzo o cena, Zero cucina | Pane 130, edamame già cotti 130, insalata già lavata 30, pomodorini 100, limone 12 ml, olio 10. Gli edamame si schiacciano e si condiscono a freddo. | 5 / 5 |
| `pasta-pesto` · 12 | Pranzo o cena, Veloce | Pasta secca 100, pesto vegano 40, pomodorini 125. Condimento fuori dal fuoco. | 5 / 20 |
| `pasta-legumi` · 12 | Pranzo o cena, Con calma | Pasta secca 90, legumi sgocciolati 140, pomodoro 150, soffritto surgelato 40, olio 8. Si evita la crema dello stesso legume presente nella pasta. | 10 / 25 |
| `pasta-ragu` · 12 | Pranzo o cena, Con calma | Pasta secca 90, tofu 130, pomodoro 160, soffritto surgelato 45, olio 8. Tofu sbriciolato e rosolato prima di aggiungere il pomodoro. | 12 / 30 |
| `riso-tofu` · 4 | Pranzo o cena, Con calma | Basmati secco 85, tofu 150, carote o broccoli cotti 160, crema di arachidi 20, tamari o salsa di soia 10 ml e limone 10 ml. | 12 / 30 |

Veloce comprende anche Zero cucina. Qualsiasi comprende tutte le modalità. La presenza di una tecnica richiede che ogni ruolo obbligatorio trovi un prodotto utilizzabile. Un cereale pronto e uno secco si riconoscono separatamente. La sola densità energetica non basta.

## Selezione, filtri e porzioni

- I vincoli di un singolo ruolo si applicano prima del limite di ricerca. Un pane aromatizzato con pomodori e rosmarino può entrare nelle tartine e rimane escluso dalle preparazioni dolci. Una lista di ingredienti troncata o l’indicazione di un prodotto surgelato esclude l’impiego a freddo. Il soffritto surgelato ha un ruolo specifico nelle preparazioni cotte.
- Per ruolo e gruppo di sapore si considerano al massimo quattro prodotti. Prima si separano disponibilità ed esclusioni, poi si privilegiano etichette diverse all’interno di ogni livello. Così una serie di granole al cacao non nasconde il solo cereale compatibile con il mango. Una seconda confezione può servire dopo un voto negativo sulla variante, per un cambio o per completare una porzione con le sole scorte.
- La graduatoria tiene conto di negozi, voti, scorte utilizzabili, urgenza, eventuale superamento del budget, obiettivo proteico confermato, data d’ingresso e ID stabile. A condizioni equivalenti si favorisce un prodotto che riduca il deficit di proteine per kcal. Il valore per l’intero pasto e la settimana viene valutato dal planner.
- Per la bowl si prova al massimo un tipo di edamame e si mantiene la possibilità di ometterlo. Le varianti vengono deduplicate per combinazione di etichette e limitate a 12 per famiglia. Con 15 famiglie il limite è 180 candidati dinamici. La ricerca può omettere ulteriori soluzioni valide.
- Le esclusioni possono servire a spiegare un vuoto. Il planner riapplica l’idoneità, il filtro esclusivo, i voti, il tipo di pasto e il tempo. Una stella esclude, due riservano la scelta ai casi senza alternative migliori. Lo scambio automatico evita l’ID corrente. La modalità con sole scorte controlla ogni quantità dopo gli arrotondamenti e consente prodotti già posseduti di altri negozi.
- Con obiettivi confermati il planner prova anche porzioni adattate. Per le varianti dinamiche ogni ingrediente resta fra il 70% e il 130% della quantità iniziale. Porridge, biscotti, french toast e pasta al pesto conservano un fattore comune prima dell’arrotondamento per proteggere consistenza e proporzioni.
- Cinque passaggi deterministici del planner confrontano le alternative per pasto. Oltre agli obiettivi, ai voti e alla ripetizione del singolo piatto, pesa la frequenza della tecnica nello stesso giorno, nei giorni adiacenti e nel resto della settimana. Sono preferenze morbide. Il seme, i dati, la data e i vincoli a parità di versione rendono la prova riproducibile. Una rigenerazione esplicita cambia il seme.

## Scorte, costo e scadenza

[Stock](../lib/dispensa/stock.ex) calcola per ogni alimento la quantità ancora disponibile e la quantità da comprare. La data si considera attendibile solo per un movimento attivo con scadenza valida, unità corrispondente e saldo positivo identico al saldo dopo il movimento. Si usa il giorno più tardo fra oggi e il pasto. Una confezione in scadenza nei prossimi due giorni o in giornata riceve priorità se utilizzabile. Dopo la scadenza il prodotto rimane acquistabile. Il saldo originale resta a disposizione dei pasti entro la scadenza.

La lista esclude i pasti registrati e arrotonda il fabbisogno cumulato a confezioni intere. Con 180 g disponibili fino a martedì e pasti da 140 g martedì, 260 g mercoledì e 150 g domenica, mancano 410 g. Se il formato è da 400 g occorrono due confezioni. Il risultato è indipendente dall’ordine di visita dei pasti. Il calcolo attenua anche i residui numerici delle quantità decimali.

Con budget impostato, il costo marginale degli acquisti oltre il residuo influisce sul punteggio. Il riferimento è il prezzo netto medio ponderato di scontrini privati collegati a formati confermati e confrontabili. Un prezzo ignoto rimane segnalato e non offre un vantaggio economico. Senza budget si considerano comunque scorte e spreco di confezioni. Nessuna riserva modifica la giacenza reale. La sostituzione con sole scorte verifica una porzione sul saldo presente, senza bloccare la quantità per tutto il calendario.

La scorta è aggregata. Se esistono più movimenti o il saldo è cambiato non si ricostruiscono i lotti. La pianificazione su settimane già concluse non ricava scadenze o prezzi futuri. Dopo mezzanotte la prima interazione ricalcola le quantità. Se la riga da confermare è cambiata, il primo clic mostra la lista aggiornata e conserva le scorte. Il diario continua a registrare e stornare il prelievo con le regole della cucina.

## Identità, conservazione e conflitti

Ogni ID combina famiglia, versione e impronta SHA-256 della lista ordinata di prodotti e quantità base. I numeri di versione sono indipendenti per tecnica. Per cambiare un procedimento, la semantica dei ruoli o i tempi, incrementare `version` nella relativa definizione (predefinita 1). Voti, seme e porzione scelta non modificano l’ID. Due esempi di yogurt e bowl del primo motore sono fissati nei [test di compatibilità](../test/dispensa/dynamic_recipes_test.exs).

La cucina archivia soltanto le varianti effettivamente salvate o votate, con nome, quantità iniziali, tempi e istruzioni. Il pasto generato conserva anche le quantità effettive. Una scelta diretta a dose base può fare riferimento all’archivio tramite ID. L’archivio rende leggibile una variante uscita dalla selezione, senza riabilitarla automaticamente. Le etichette nutrizionali restano nel catalogo condiviso, referenziate per ID.

Il riempimento di una settimana parziale conserva ciò che è già presente, comprese le porzioni e le eccezioni. Un tentativo a vuoto non cambia il seme. Un voto da una stella rimuove i soli suggerimenti coinvolti da oggi in avanti. In caso di conflitto LiveView rilegge la versione salvata e mostra l’avviso. La conferma viene mostrata solo dopo il salvataggio.

## Risultati riproducibili

Eseguire dopo il setup di test isolato dalla radice del progetto.

```sh
MIX_ENV=test mix run --no-start scripts/verify_recipes.exs --stores --scale
```

[Lo script](../scripts/verify_recipes.exs) usa i 631 prodotti inclusi e 62 ricette curate. Nessun accesso al database o a servizi esterni durante la misura. La prova iniziale sul codice di `d70e45d` produceva 24 varianti con 19 prodotti, di cui 12 assenti dalle ricette curate. Con le stesse impostazioni si ottengono **130 varianti con 56 prodotti distinti, di cui 39 assenti dal ricettario statico**. Sono candidati, la loro selezione dipende dal menù. Un test separato in [CookingTest](../test/dispensa/cooking_test.exs) esclude il ricettario statico e copre tutti i 28 pasti in ciascuna modalità sul campione con tre negozi.

Per ogni modalità si provano quattro settimane indipendenti dal 21/12/2026 e tre profili sintetici. Le terne kcal, proteine in g e grassi in g sono 1800/90/60, 2400/130/80 e 3000/150/100. I carboidrati coprono l’energia rimanente nel calcolo di prova. Scorte e voti vuoti, porzioni adattive, Lidl, Esselunga e Tigros esclusivi oltre ai prodotti Base. I profili sintetici servono a verificare il software.

**48 menù completi, 1.344 pasti**, ognuno verificato per tipo, tempo, idoneità automatica e filtro negozi. Gli intervalli sono minimi e massimi su 12 menù per modalità. I piatti sono distinti per ID, le famiglie per tecnica dinamica.

| Modalità | Piatti prima | Piatti ora | Pasti dinamici ora | Famiglie ora |
|---|---:|---:|---:|---:|
| Qualsiasi | 14–22 | 19–24 | 8–17 | 6–10 |
| Zero cucina | 11–19 | 17–23 | 13–18 | 6–7 |
| Veloce | 14–21 | 18–24 | 9–16 | 5–8 |
| Con calma | 6 | 20–22 | 15–19 | 7 |

Scostamento percentuale assoluto del totale settimanale dall’obiettivo, mediato sui 12 menù. Ogni cella indica **prima → ora**. L’indicatore non descrive lo scostamento massimo della singola giornata.

| Modalità | Energia | Proteine | Carboidrati | Grassi |
|---|---:|---:|---:|---:|
| Qualsiasi | 0,66 → 0,41 | 2,54 → 1,27 | 7,99 → 6,45 | 1,89 → 1,71 |
| Zero cucina | 0,57 → 0,67 | 4,68 → 3,40 | 11,30 → 9,71 | 5,02 → 2,28 |
| Veloce | 0,61 → 0,63 | 3,14 → 2,24 | 9,79 → 8,53 | 3,21 → 1,88 |
| Con calma | 0,70 → 0,41 | 2,91 → 1,47 | 7,62 → 5,79 | 3,73 → 1,90 |

La tabella seguente usa i totali **giornalieri**. Le percentuali sono medie degli scostamenti assoluti per ciascuna delle 84 giornate per modalità. L’ultima colonna conta le giornate in cui pranzo e cena provengono dalla stessa tecnica dinamica, anche con varianti diverse. Il conteggio esclude i pasti curati ed è insensibile alla ripetizione di uno stesso ingrediente in tecniche diverse.

| Modalità | Energia % | Proteine % | Carboidrati % | Grassi % | Tecnica ripetuta prima → ora |
|---|---:|---:|---:|---:|---:|
| Qualsiasi | 0,99 | 2,71 | 6,50 | 5,24 | 8 → 0 |
| Zero cucina | 1,24 | 3,88 | 9,95 | 6,58 | 31 → 0 |
| Veloce | 1,15 | 3,35 | 8,57 | 5,45 | 21 → 0 |
| Con calma | 1,13 | 3,12 | 6,84 | 6,48 | 0 → 0 |

Con Zero cucina e Veloce l’errore energetico settimanale medio aumenta di 0,10 e 0,02 punti percentuali. Resta più elevato lo scostamento sui carboidrati. Gli scarti dipendono anche dai valori dichiarati o stimati e dalla copertura del catalogo. Nessuna garanzia di un ottimo o di gradimento.

### Un supermercato alla volta

L’opzione `--stores` prova i 22 negozi selezionabili in modalità esclusiva con i prodotti Base, per la settimana del 21 dicembre, nelle quattro modalità e con le dosi iniziali. Controlla ogni proposta e riprova il riempimento senza alterare la settimana.

- Esselunga, KoRo, Lidl e Tigros coprono singolarmente 28 pasti in tutte le modalità. La prova precedente all’introduzione delle quattro tecniche aggiuntive lasciava, per esempio, 7 posti vuoti per Esselunga in Zero cucina e 21 per Lidl in Con calma.
- Negli altri 18 casi il catalogo incluso permette le sette colazioni e lascia vuoti gli altri 21 pasti. Questo dato riguarda le schede disponibili nell’applicazione. La presenza dei prodotti sugli scaffali rimane da verificare.

### Tempi di calcolo

Mediana di 11 esecuzioni dopo una prova di riscaldamento, con catalogo in memoria, in millisecondi. I tempi della settimana includono la composizione e l’ottimizzazione tramite `Kitchen.generate`. Misure indicative su host di sviluppo, soggette al carico della macchina, separate dai tempi del browser e del database.

| Ambiente | Candidati | Settimana a dosi base | Settimana adattiva |
|---|---:|---:|---:|
| macOS, Elixir 1.19.4, prima | 3,9 | 24,9 | 47,2 |
| macOS, Elixir 1.19.4, ora | 13,2 | 31,0 | 78,5 |
| Linux ARM64, Elixir 1.18.4, ora | 13,5 | 28,9 | 80,0 |

Il costo della settimana adattiva sul Mac è aumentato di circa 31 ms rispetto alla prima versione. A parità di 15 tecniche è sceso da circa 118 a 79 ms verificando l’idoneità di ciascun prodotto una volta per insieme di ricette e prelevando i formati prima dei cinque passaggi del pianificatore. L’insieme dei prodotti ammessi è locale alla richiesta.

L’opzione `--scale` aggiunge in memoria 4 o 40 copie sintetiche per prodotto riconoscibile, con ID diversi, per misurare il caso oneroso di molti prodotti compatibili. Il catalogo ordinario filtra i duplicati all’ingresso. Sul Mac, 1.079 schede hanno richiesto 43,3 ms e 5.111 schede 334,5 ms per generare le varianti. In entrambi i casi le varianti sono rimaste 130 e le esecuzioni ripetute hanno dato risultati identici. Vedi il [piano](PIANO_RICETTE.md) per le priorità.
