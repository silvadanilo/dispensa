# Cucina con le scorte

Stato del 24 dicembre 2026, con il modello compositivo. Descrive le tecniche usate quando un piatto si fa con le sole scorte. L’elenco che si vede nell’app, **Solo quello che ho in casa**, le unisce ai piatti a pezzi: [come si compone](MENU.md#scegli-un-altro-piatto). [Percorso per l’utente](../README.md#spesa-e-in-casa) · [Pianificatore settimanale](MENU.md) · [Fonti e limiti](FONTI_RICETTE.md).

## Un pasto, nessun acquisto richiesto

La richiesta riguarda una porzione per un giorno e un pasto. Si può scegliere un prodotto indispensabile e fissare un limite al tempo totale. I prodotti possono provenire da qualunque negozio perché sono già in casa. Valgono le stesse esclusioni automatiche del menù. L’acqua è l’unica risorsa data per presente oltre a utensili, energia e attrezzatura per la tecnica indicata.

Tre esempi riproducibili con prodotti del catalogo, senza obiettivi confermati.

- Con 85 g di pasta secca e 28 g di pesto vegano, senza pomodorini, è possibile preparare 70 g di pasta con 28 g di pesto. Il rapporto 100 a 40 determina la porzione. Servono circa 5 minuti attivi e 20 totali. Se il limite è 10 minuti il piatto rimane escluso.
- Con 90 g di pasta e due residui di ceci cotti da 43 e 55 g si può preparare una crema con parte dei ceci e acqua di cottura. Si raggiungono i 98 g minimi di legumi per la tecnica. Con 42 e 55 g il piatto rimane escluso. Le due confezioni conservano identificativi, valori nutrizionali, voti e prelievi separati.
- Quando lo yogurt è scaduto, 100 g di mela e 65 g di granola possono ancora dare una colazione senza cottura. Si usano la mela e 55 g di granola. L’app non propone lo yogurt neppure se selezionato come obbligatorio per quel giorno.

## Dalla richiesta alla conferma

1. Da **In casa** e dalla fine della spesa si apre l’elenco dei piatti in [TodayLive](../lib/dispensa_web/today_live.ex), per il prossimo pranzo o la prossima cena ancora da mangiare. [Offers](../lib/dispensa/offers.ex) lo ricalcola quando cambiano le scorte.
2. `Kitchen.stock_meal/6` in [Kitchen](../lib/dispensa/kitchen.ex), usata dalle prove e dagli script di verifica, compone una sola porzione e controlla data, pasto, scorte e vincoli. [Stock](../lib/dispensa/stock.ex) elimina dal saldo utilizzabile i prodotti con una scadenza attendibile precedente alla data. Una scadenza sconosciuta rimane tale. Solo una corrispondenza tra movimento attivo, unità e saldo corrente permette di usare la data dell’importazione. Non ci sono lotti separati per lo stesso codice prodotto.
3. [DynamicRecipes](../lib/dispensa/dynamic_recipes.ex) riconosce le forme utilizzabili attraverso [Ingredients](../lib/dispensa/dynamic_recipes/ingredients.ex), [PantryIngredients](../lib/dispensa/dynamic_recipes/pantry_ingredients.ex) e [PantryStaples](../lib/dispensa/dynamic_recipes/pantry_staples.ex). Il prodotto richiesto ha priorità prima di limitare le alternative e deve comparire tra gli ingredienti finali. Schede personali, manuali, segnalate come duplicate, in revisione, incomplete o incompatibili con i controlli vegani restano escluse. Lo stesso vale per un ingrediente con una stella. Un voto negativo sul piatto esclude anche una variante con gli stessi prodotti per quel pasto.
4. [Pantry](../lib/dispensa/dynamic_recipes/pantry.ex) parte da 27 tecniche comuni più 44 specifiche. Riconosce ruoli obbligatori, alternative con dosi proprie e gruppi di cui devono essercene almeno due. Sceglie tra le sole alternative disponibili e compatibili. Può omettere le guarnizioni mancanti o poco gradite. Non enumera tutti i sottoinsiemi delle scorte. [PantryInstructions](../lib/dispensa/dynamic_recipes/pantry_instructions.ex) compone titolo e passaggi per gli ingredienti effettivi, distinguendo [colazioni e merende](../lib/dispensa/dynamic_recipes/pantry_instructions/breakfast_and_snacks.ex) da [pranzi e cene](../lib/dispensa/dynamic_recipes/pantry_instructions/mains.ex). Una guarnizione omessa scompare anche dal procedimento.
5. Le 62 [ricette curate](../priv/recipes.json) sono state controllate per la presenza di ingredienti impliciti. Il campo `pantry` vuoto autorizza il procedimento originale. In 24 casi il campo contiene una variante delle istruzioni o del titolo per la dispensa. Una ricetta futura senza campo resta esclusa da questa modalità. La variante viene salvata solo sul pasto interessato e conserva l’ID per voti e storico.
6. [Portions](../lib/dispensa/portions.ex) e [Planner](../lib/dispensa/planner.ex) valutano le dosi effettive insieme a obiettivi, resto della giornata, voti e scadenze. Per ogni proposta si ricontrollano i quantitativi arrotondati, i filtri e il tempo. Se nessuna proposta è valida, la finestra può suggerire un cambio di modalità o la rimozione del limite solo dopo aver verificato che tale modifica sia sufficiente. Da **In casa**, con un prodotto obbligatorio, può anche suggerire un altro pasto dello stesso giorno compatibile con i filtri. Se il prodotto è privo di ruolo e di una ricetta verificata, lo segnala e indica la composizione manuale. La scelta resta esplicita.
7. L’elenco non scrive nella cucina. Scegliere un piatto fissa quel pasto con la porzione mostrata e salva con controllo di versione: se un altro dispositivo ha cambiato le scorte, l’elenco si chiude e non si salva niente. Il saldo resta invariato. Un avviso dice che cosa è entrato nella spesa per gli altri giorni, con **Annulla**. La registrazione scarica la quantità effettiva. Lo storno restituisce il prelievo.

Quando manca una proposta la schermata dice che cosa manca, per esempio una proteina, e lascia guardare anche i piatti con qualcosa da comprare. La spiegazione della dose insufficiente, presente fino al 22 dicembre 2026, è stata tolta con le nuove schermate.

### Dal prodotto al piatto con pochi ingredienti

Quando le tecniche curate non bastano interviene il modello compositivo, solo nella modalità con le sole scorte.

- [Forms](../lib/dispensa/dynamic_recipes/forms.ex) assegna a ogni prodotto una forma culinaria a partire da nome, ingredienti e stato di conservazione. Aromi dolci e salati non si scambiano, i surgelati entrano solo nelle forme che ne prevedono la cottura, i legumi secchi non passano per cotti. Un prodotto nuovo compatibile entra senza altre modifiche.
- [Components](../lib/dispensa/dynamic_recipes/components.ex) raccoglie i fatti di cucina per forma: dose, impegno, tempo, capacità di condire, cucina di appartenenza e frase del procedimento. Non contiene prodotti.
- [Composer](../lib/dispensa/dynamic_recipes/composer.ex) elenca le coppie ammesse, per esempio cereale e tofu, zuppa e pane, yogurt e frutta a guscio. Una coppia assente non viene mai proposta, qualunque siano i suoi valori. Gli extra sono al massimo uno per gruppo e non rendono il piatto più lungo. Un pranzo deve avere un componente che dia sapore. Soia, curry, pesto e salsa messicana non si mescolano.
- Le incompatibilità fra prodotti si controllano prima di limitare le alternative: una crema al mango e curry non nasconde la crema di olive adatta alla pasta. Se nessun prodotto di un gruppo va bene, si riprova senza quell’extra.

A parità di risultato il pianificatore preferisce le tecniche curate.

### Prova con ricette di tutti i giorni

Nove pasti semplici indicati da chi usa l’app, con quegli ingredienti e quelle quantità, hanno mostrato regole troppo rigide. Prima nessuno usciva per intero. Ora escono tutti, uno solo con la spunta [Usa per intero](#usa-per-intero), e sono [prove automatiche](../test/dispensa/everyday_meals_test.exs), con i prodotti reali indicati dopo la prima revisione. La zuppa di ceci Valfrutta mancava ed è stata aggiunta.

- La pasta si abbina anche a tofu e tempeh a pezzi, con una verdura. Accanto a proteina e verdura la dose di partenza è 80 g, quindi bastano 56 g. Le patate già cotte partono da 175 g.
- Tempeh e patate precotte, che sono già condite, contano come parte del sapore.
- Una ciotola di zuppa da 450 g può essere un pasto da sola. È leggero o completo secondo i valori del prodotto.
- Il ragù di legumi accetta anche pasta di legumi, funghi e lievito. Richiede ancora il pomodoro, perché l’app non presume ingredienti non registrati.
- Il purè proteico e i funghi misti surgelati richiedono cottura, come i falafel e i Mini Cake Vemondo e il minestrone senza patate Tigros [verificati sulle confezioni](FONTI_RICETTE.md#verifiche-del-24-dicembre-2026). Il campo `cooked_in_recipe` li ammette dopo una revisione della scheda, solo perché il loro unico ruolo comprende quella cottura.

#### Usa per intero

Le schede dei prodotti che si possono consumare per intero hanno la spunta **Usa per intero**, spenta in partenza. Serve per ciò che, una volta aperto, va a male, come una ratatouille da 375 g. La scelta è della singola cucina, nel campo `use_whole`. Vale per le proposte con le scorte, il menù settimanale, il riequilibrio e i piatti scelti a mano, non per i pasti già nel menù. Il calcolo è in [Portions](../lib/dispensa/portions.ex).

- Il prodotto spuntato ha una quantità fissa. Gli altri ingredienti restano nel loro intervallo, quindi la pasta può scendere a 60 g e il pianificatore bilancia il resto.
- Con le scorte si finisce prima la confezione aperta. Un avanzo troppo piccolo per una dose si unisce alla successiva. Le porzioni intere restano vincolanti anche con la spunta: per una cotoletta Vemondo servono 100 g, per i bastoncini di tofu 80 g a porzione (160 g con la spunta), per i tramezzini al tofu e i ravioli al vapore Mulan 150 g.
- Dove le dosi sono legate da un rapporto, gli altri ingredienti seguono. Se servirebbe uscire dal 70–130%, il piatto non viene proposto. Un piatto scelto a mano in questo caso mantiene la dose della ricetta.
- La spunta non compare oltre 600 g o 1.000 kcal, ad esempio per 500 g di pasta, né senza peso noto o sui prodotti personali. Nelle confezioni multiple si usa un pezzo se pesa almeno 100 g, altrimenti tutto.
- Se [Plates](../lib/dispensa/plates.ex) prevede una sola dose, la spunta è disponibile solo quando il formato coincide con quella dose. Vale anche per i prodotti riconosciuti dal nome e dagli ingredienti. Per esempio, una bottiglia da 150 ml di salsa di soia resta in dispensa per più pasti da 10 ml. Anche i condimenti liquidi senza un ruolo culinario riconosciuto restano senza spunta. Le vecchie spunte incompatibili vengono ignorate.
- La spunta è assente anche per le schede dell’archivio a uso manuale e per i prodotti con dosi specifiche: Mini Cake Vemondo da 75 g, gazpacho da 100 o 150 g e grattugiato vegetale da 5 o 10 g. Per esempio, con 140 g di gazpacho si propone la dose da 100 g. L’avanzo rimane in dispensa.

Con sei prodotti spuntati, e anche spuntando tutto il catalogo, tre settimane di prova restano complete e vicine alle calorie previste. Polpette e fagiolini diventano un pasto solo con la spunta, perché la dose normale di 100 g è troppo leggera.

Le preparazioni composte compaiono con le sole scorte e non nel menù settimanale automatico.

### Pasti completi, leggeri e spuntini

[MealKind](../lib/dispensa/meal_kind.ex) considera completo un pranzo o una cena con almeno 400 kcal e 15 g di proteine. Gli altri sono leggeri e l’anteprima lo scrive. È una soglia di prodotto e non un’indicazione clinica. I piatti composti sotto 200 kcal a colazione, 250 a pranzo o cena e 90 a merenda non vengono proposti. Le dosi minime delle tecniche esistenti sono invariate.

### Dopo un fuori menù

Un extra si segna dal **+** e conta nella giornata ([Extras](../lib/dispensa/extras.ex)). Se la giornata si allontana dal piano, **Oggi** propone di ricomporre i pasti ancora da mangiare con `Kitchen.adjust/5`. Il calcolo riguarda solo i pasti liberi di quel giorno, non tocca quelli fissati o segnati e viene proposto soltanto quando avvicina la giornata al piano di oltre 50 kcal.

Il menù cambia solo se la persona accetta, e **Annulla** lo riporta com’era. [Prove del motore](../test/dispensa/menu_test.exs) e [della schermata](../test/dispensa_web/today_live_test.exs).

## Dosi e casi limite

- Per i [prodotti verificati sulla confezione](FONTI_RICETTE.md#verifiche-del-24-dicembre-2026) contano la preparazione e il tempo specifici. I tramezzini si servono freddi; con 225 g di contorno Gias da cuocere in padella il piatto richiede 5 minuti. I ravioli al vapore Mulan si scaldano a bagnomaria nella versione da 150 g.
- Le quantità di pastina, cereali secchi, legumi secchi e proteine vegetali disidratate si pesano prima della cottura o reidratazione. Per ceci e fagioli secchi interi si parte la sera prima, con una stima totale di 14 ore. Per la pastina con legumi già cotti servono invece 170 g di legumi sgocciolati alla dose di partenza. Dei 360 g netti dei ceci Lidl, nelle scorte ne entrano 230 g.
- Quando il prodotto in acqua è identificato ma manca la resa, il saldo, la porzione e la spesa usano tutti i grammi sgocciolati. È il caso dei ceci Gustato MD `8019730009469` e dei borlotti Campo Largo `20009809`. Verifica che la tabella sulla lattina si riferisca al prodotto sgocciolato. Per le buste di legumi condite con olio non vale la stessa preparazione.
- Per l’avocado si pesano i grammi di polpa: 65 g nella colazione di partenza con pane e pomodori, 50–80 g nel piatto con insalata o pomodorini. Non si presume una resa per frutto. Il gazpacho viene servito freddo con i legumi, senza altri condimenti. Anche le sostituzioni proposte dalle frecce controllano questi abbinamenti.
- Nella dispensa si adatta la dose anche con profilo ancora da confermare. Si possono ridurre le quantità fino al 70% arrotondato per eccesso. Per le varianti dinamiche il massimo è il 130% arrotondato per difetto. L’arrotondamento non deve mai richiedere più del saldo. Per le ricette curate ridotte si mantiene un fattore comune. Le pizze curate conservano la dose prevista.
- Rapporti collegati proteggono, fra gli altri, avena e liquidi, banana e avena, impasto del french toast, preparato per ragù e pomodoro, gnocchi e condimento, pasta e pesto o crema di tofu. Una guarnizione ridotta non obbliga a ridurre l’intero piatto. Si tengono interi i formati riconosciuti, ad esempio un burger da 110 g, una piadina da 100 o 120 g e una marinara da 375 g.
- Per i cereali precotti una busta leggermente più piccola della dose di riferimento può bastare. A partire dal 90% della quantità indicata, si usa come dose iniziale la busta intera. Ad esempio 220 g di orzo cotto per un’insalata prevista da 240 g, senza aprire una seconda busta. L’adattamento successivo rispetta la nuova base.
- [Remainders](../lib/dispensa/dynamic_recipes/remainders.ex) può sommare al massimo due residui di prodotti distinti con lo stesso uso, nome culinario e unità. Ogni parte pesa almeno 10 g o ml. Sono ammessi solo legumi cotti, edamame, mais, bevande, pomodoro, carote e frutta compatibili. Sono esclusi i condimenti discordanti e i codici a barre uguali. Si preferisce una sola confezione sufficiente, salvo esplicita richiesta di un residuo o voto basso. Le quantità della singola confezione si arrotondano per difetto prima della somma. L’ID dipende dalla coppia ordinata e dalla dose di riferimento. Il pasto conserva la divisione reale tra i due prodotti.
- La selezione è limitata a 12 proposte per tecnica dopo la deduplicazione. Possono esistere ulteriori abbinamenti validi. Un solo alimento, prodotti sconosciuti, forme non supportate, quantità insufficienti o vincoli incompatibili possono lasciare la richiesta senza risposta. Non viene inventato alcun ingrediente per riempire il pasto.

## Tecniche aggiuntive per le scorte

Le [27 tecniche comuni](RICETTE_DINAMICHE.md#tecniche-e-quantità) accettano anche versioni ridotte o ruoli alternativi in dispensa. Le tabelle seguenti descrivono le altre 44. Quantità per una persona in grammi tranne dove indicato. I minuti stimati sono **attivi / totali**. Un cereale precotto da riscaldare riconosciuto nel ruolo `grain` aggiunge due minuti al totale. Controllare le istruzioni della confezione.

Tra le tecniche comuni, nel porridge si possono usare 35 g di datteri denocciolati al posto della frutta fresca e 20 g di frutta a guscio al posto della crema di arachidi. Per l’insalata di patate e legumi la salsa può essere a base di tahina 22, pesto vegano 25 o hummus 62. L’assenza di tutti i condimenti richiede almeno i pomodorini o i fagiolini.

### Colazione

| Tecnica | Modalità | Dosi base ed esempi di sostituzione | Minuti |
|---|---|---|---:|
| `cereali-bevanda` | Zero cucina | Cereali croccanti 70 e bevanda vegetale 220 ml. Frutta facoltativa. Con la bevanda al cacao si escludono i cereali ai frutti rossi e si ammette solo la banana come frutta. | 2 / 2 |
| `coppa-croccante` | Zero cucina | Base vegetale 225–240 g o ml, cereali 50 o biscotti 34 e un elemento croccante tra crispies, frutta secca e mix. | 3 / 3 |
| `coppa-frutta` | Zero cucina | Soia fermentata 220, frutta 110 e almeno una guarnizione croccante. Caffè solo con banana. | 4 / 4 |
| `fiocchi-freddi` | Zero cucina | Avena 60 adatta al consumo senza cottura, bevanda vegetale o yogurt, frutta, cacao o frutta secca. Anche la bevanda al cacao è sufficiente con l’avena. | 4 / 480 |
| `frutta-croccante` | Zero cucina | Frutta 135 o purea 105 e cereali 55. Si può sostituire il cereale con biscotti 35 solo insieme a frutta a guscio 16. Nessuno yogurt richiesto. | 5 / 5 |
| `frullato-avena` | Zero cucina | Frutta 110, bevanda vegetale 250–260 ml e avena, frutta a guscio o arachidi. Con la mela si evita il cacao. | 5 / 5 |
| `pane-caldo` | Con calma | Pane 90, mela o banana 140, base di soia o frutta secca. Frutta ammorbidita in padella. | 8 / 15 |
| `saraceno` | Con calma | Grano saraceno secco 70 e almeno due tra frutta, bevanda vegetale, frutta secca e cacao. | 10 / 30 |

### Pranzo e cena

| Tecnica | Modalità | Dosi base ed esempi di sostituzione | Minuti |
|---|---|---|---:|
| `bowl-kimchi` | Zero cucina | Riso precotto 220 o quinoa compatibile, kimchi vegano 55 e almeno uno tra edamame 130 e arachidi in polvere 16. Carote facoltative. | 5 / 7 |
| `burger-contorno` | Zero cucina | Burger vegetali da microonde 200 e almeno un contorno tra legumi, pomodorini, patate precotte e broccoli cotti. | 5 / 12 |
| `cereali-verdure` | Zero cucina | Cereale pronto 220–240, ortaggio e condimento. Con solo olio serve anche un elemento saporito come pomodorini o limone. | 5 / 8 |
| `curry-pronto` | Zero cucina | Ceci al curry 215 e riso o altro cereale già cotto 220–225 da preparare secondo etichetta. | 4 / 7 |
| `insalata-cremosa` | Zero cucina | Legumi o edamame 195–210, verdure o lievito alimentare e almeno uno tra tahina, hummus e limone. | 5 / 5 |
| `insalata-pesto` | Zero cucina | Legumi cotti 230 con pesto vegano 30 o crema salata 35. Facoltativi pomodorini 115, insalata 45 e pane 65. Esclusi piselli e fagioli neri. | 5 / 5 |
| `pane-legumi` | Zero cucina | Pane 120, legumi cotti 160 e almeno uno tra pomodorini, olive, limone, olio, pesto vegano 25 o crema salata 30. | 5 / 5 |
| `pane-pomodoro` | Zero cucina | Pane consistente 120 e pomodorini 170. Il succo dei pomodorini si mescola a olio 10 o pesto vegano 32. Facoltative olive e insalata. | 5 / 10 |
| `piadina` | Zero cucina | Una piadina con legumi o tofu rosso pronto e un condimento o una verdura. Anche il solo hummus può fungere da ripieno. | 5 / 7 |
| `gnocchi` | Veloce | Gnocchi freschi di patate 250 e una salsa fra pomodoro 170, pomodorini 180, sugo pronto 130 e pesto vegano 38. | 5 / 15 |
| `legumi-sugo` | Veloce | Legumi cotti 235 con sugo pronto 130 oppure passata 175 e soffritto 35. Pane 70 facoltativo. Con la passata servono 25 minuti totali. | 5 / 15–25 |
| `marinara` | Veloce | Marinara intera 375 al forno con insalata già lavata 50. | 5 / 25 |
| `pasta-carciofi` | Veloce | Pasta secca 100 e carciofi grigliati conditi 150. | 5 / 15–20 |
| `pasta-pomodoro` | Veloce | Pasta secca 100 con pomodoro 170, pomodorini freschi 180 o sugo pronto 130. | 5 / 15–20 |
| `piadina-falafel` | Veloce | Una piadina, falafel 100 da cuocere e almeno uno tra hummus, tahina, limone e pomodorini. | 5 / 15 |
| `piadipizza` | Veloce | Piadina intera, pomodoro 95 e almeno una farcitura tra tofu, carciofi e olive. | 5 / 18 |
| `secondo-hummus` | Veloce | Falafel o burger di soia 110, hummus 65 e un contorno tra insalata, pomodorini ed edamame. | 5 / 15 |
| `tempeh-contorno` | Veloce | Tempeh o tofu 145–170 e almeno due gruppi tra base precotta, verdura cotta e condimento. | 5 / 15 |
| `zuppa` | Veloce | Zuppa pronta 330 con pane 90, legumi cotti 115, ceci o fave tostati, granella tostata 22 o pesto vegano 20. | 5 / 15 |
| `couscous` | Con calma | Cous cous secco 85, legumi cotti 150 e verdura o condimento. | 8 / 15 |
| `curry-basmati` | Con calma | Basmati secco 85 e ceci al curry 215. Eventuali bocconcini di piselli da reidratare e cuocere. | 10 / 30 |
| `marinara-orto` | Con calma | Marinara intera 375 e funghi 150 cotti a parte con olio. | 10 / 30 |
| `padellata` | Con calma | Spinaci 180 o funghi 160 surgelati. Almeno due tra base di riso, pasta o patate, tofu o tempeh e olio. Per i funghi serve l’olio. | 12 / 35 |
| `pasta-limone` | Con calma | Pasta secca 95, succo di limone 12 ml e olio 10 o tahina 22. Facoltativi broccoli cotti e lievito alimentare. | 8 / 20–25 |
| `pasta-ragu-secco` | Con calma | Pasta secca 95, preparato 30 e pomodoro 300. Conservare il rapporto tra preparato e pomodoro. | 10 / 30 |
| `pasta-tofu` | Con calma | Pasta 95 con tofu 120 o vellutato 135. Il tofu neutro richiede olive 25, pesto vegano 25 o lievito alimentare 10. Il tofu affumicato o alle erbe può insaporire da solo la crema. | 8 / 20–25 |
| `patate-tofu` | Con calma | Patate fresche 340 al forno, tofu o tempeh e olio o limone. | 12 / 40 |

### Merenda

| Tecnica | Modalità | Dosi base ed esempi di sostituzione | Minuti |
|---|---|---|---:|
| `coppa` | Zero cucina | Base di soia 165 e almeno uno tra biscotti, frutta secca, crispies e cioccolato, con controllo dei sapori. | 3 / 3 |
| `datteri-ripieni` | Zero cucina | Datteri denocciolati 45 con una crema di frutta a guscio o arachidi 16, oppure frutta a guscio 14. Cioccolato facoltativo. | 4 / 4 |
| `frullato` | Zero cucina | Banana, mela o lamponi e bevanda vegetale 230 ml. Ingredienti e procedura variano con la frutta. | 4 / 4 |
| `frutta-crema` | Zero cucina | Frutta 120 con una copertura di arachidi o cioccolato, oppure frutta a guscio o mix croccante. | 3 / 3 |
| `frutta-yogurt` | Zero cucina | Base di soia 150, frutta 110 e frutta secca facoltativa. | 3 / 3 |
| `mix-frutta` | Zero cucina | Frutta a guscio 22 o soia tostata salata 30, con frutta essiccata 25 o cioccolato 15. | 2 / 2 |
| `spuntino-croccante` | Zero cucina | Almeno due tra legumi tostati (soia 32, fave 30 o ceci 35), frutta a guscio 17 e spremuta o succo d’arancia al 100% 180 ml. | 2 / 2 |
| `crema-cacao` | Con calma | Tofu vellutato 170, cacao 8, sciroppo d’acero 14. Facoltativi 85 di banana o lamponi freschi. Riposo in frigorifero. | 10 / 35 |
| `crema-fondente` | Con calma | Tofu vellutato 180, cioccolato fondente 24 e riposo in frigorifero. | 10 / 40 |

## Misure reali e stime

La scheda privata per annotare minuti, resa e consistenza è stata tolta con le nuove schermate del 23 dicembre 2026. Le prove già salvate restano nel documento della cucina e non vengono mostrate. Il gusto si esprime con il voto sul piatto.

Protocollo di verifica proposto per porridge, biscotti, pasta al pesto e tofu. Provare una dose base e poi gli estremi adattivi, annotando tempo attivo, attese incluse nel totale, peso edibile finale, consistenza e gradimento. Mantenere separati prodotto e metodo di cottura. Una singola osservazione personale non convalida i tempi di tutti. Al 22 dicembre sono stati collaudati il software e la raccolta delle misure con dati sintetici. Nessuna degustazione o misurazione reale è stata effettuata durante lo sviluppo.

## Riproduzione delle prove

```sh
MIX_ENV=test mix run --no-start scripts/verify_pantry.exs --scale --diagnose --products --additions
MIX_ENV=test mix run --no-start scripts/verify_pantry.exs --misses
MIX_ENV=test mix run --no-start scripts/verify_pantry.exs --samples-only --validation --typical
```

[Lo script](../scripts/verify_pantry.exs) parte da cucine sintetiche senza obiettivi confermati, voti o altri pasti. Per ogni ricetta del catalogo usa il primo pasto consentito e la modalità della ricetta. Toglie a turno un ingrediente e tenta un singolo pasto con le quantità rimaste. La prova con tempo libero è separata. Il confronto iniziale è stato eseguito con il codice e i dati di `7ad0907`. Nessun dato di utilizzo reale.

| Scorte di prova | Casi | `7ad0907` | `01dc3f6` | Con il modello compositivo |
|---|---:|---:|---:|---:|
| Tutte le dosi di base | 62 | 62 | 62 | 62 |
| Ogni quantità ridotta all’85% e arrotondata per eccesso | 62 | 0 | 54 | 55 |
| Un ingrediente assente, stessa modalità | 298 | 1 | 218 | 230 |
| Un ingrediente assente, Qualsiasi | 298 | 1 | 236 | 247 |

Nel terzo scenario le proposte sono tutte dinamiche. Sono coperte 68 colazioni su 84, 139 pranzi su 177 e 23 merende su 37. Dei 139 pranzi, 111 sono completi e 28 leggeri. Le cene condividono le tecniche dei pranzi e sono coperte da test separati. I casi dipendono dallo stesso ricettario usato per progettare alcune regole e non stimano la probabilità di successo in una casa reale. Per ogni esito positivo si verificano saldo invariato, lista della spesa vuota per la porzione, quantità sufficienti, idoneità, tempo e pasto.

Con `--diagnose`, per i 68 casi senza proposta nella modalità richiesta si ripete la prova sullo stesso pasto usando gli stessi codici. Si cambia un vincolo alla volta. Un controllo usa tempo libero, l’altro porta ogni quantità ad almeno 2.000 g o ml. Le quantità maggiorate sono sintetiche e rimangono nello script.

| Quando compare una proposta | Casi |
|---|---:|
| Solo allentando il tempo, a parità di quantità | 16 |
| Solo aumentando le quantità, a parità di tempo | 11 |
| Funziona ciascuna delle due modifiche per conto proprio | 1 |
| Occorrono entrambe le modifiche | 2 |
| Rimane un solo ingrediente | 6 |
| Nessuna combinazione trovata anche con entrambi i vincoli allentati e più di un ingrediente | 32 |

Questi risultati misurano il comportamento della ricerca limitata. Un insuccesso non dimostra l’impossibilità di cucinare con quei prodotti. I 16 casi più il caso in cui basta una delle due modifiche spiegano le 17 proposte aggiuntive con tempo libero.

### Dispense indipendenti dal ricettario

#### Campioni di verifica

`--validation` usa 200 cucine casuali con i semi 5001–5200. `--typical` ne costruisce altre 200 con i semi 6001–6200 prendendo un prodotto per ripiano, quindi più simili a una dispensa vera. Nessuno dei due gruppi è stato esaminato caso per caso durante lo sviluppo. La base è `01dc3f6`. Una cucina conta per il pasto completo se ottiene almeno un pranzo o una cena completi.

| Cucine su 200, prima → dopo | Almeno una proposta | Pasto completo | Colazione | Pranzo e cena | Merenda |
|---|---:|---:|---:|---:|---:|
| Casuali, 8 prodotti | 67 → 174 | 23 → 90 | 12 → 41 | 44 → 138 | 22 → 90 |
| Casuali, 16 prodotti | 154 → 200 | 71 → 178 | 49 → 127 | 99 → 195 | 76 → 171 |
| Casuali, 32 prodotti | 199 → 200 | 175 → 200 | 117 → 186 | 192 → 200 | 156 → 200 |
| Per ripiano, 8 prodotti | 114 → 196 | 62 → 161 | 16 → 58 | 92 → 183 | 39 → 87 |
| Per ripiano, 16 prodotti | 193 → 200 | 135 → 199 | 87 → 152 | 165 → 200 | 99 → 173 |

La revisione successiva, nata dalle [ricette di tutti i giorni](#prova-con-ricette-di-tutti-i-giorni), porta le cucine casuali da 8 prodotti a 179 con una proposta e 94 con un pasto completo. Gli altri valori cambiano di poche unità. I semi erano ormai noti.

La colazione con 8 prodotti resta il caso più difficile. Le cucine sono sintetiche: la tabella confronta due versioni del programma e non stima il successo in una casa reale. Il catalogo dopo comprende 12 prodotti in più, quindi le dispense dello stesso seme possono differire in qualche articolo.

#### Campioni storici

Le tabelle seguenti descrivono le 69 tecniche prima del modello compositivo. Sugli stessi semi, ormai noti, le cucine con almeno una proposta sono ora 90, 100 e 100 nel primo gruppo e 88, 99 e 100 nel secondo.

Per stimare la sensibilità a scorte piccole, `--sparse` sceglie prodotti indipendentemente dal ricettario. Per ciascuno dei 100 semi ordina i 631 ID per `:erlang.phash2({seme, id})` e ID. Prende i primi 8, 16 o 32 con una confezione ciascuno, oppure 250 g o ml di prova se manca il formato. Interroga i quattro pasti con tempo **Qualsiasi** a saldo invariato. Si contano le cucine con almeno una proposta senza pretendere di poter realizzare tutti i pasti insieme.

| Prodotti in casa | Almeno una proposta prima | Almeno una ora | Colazione | Pranzo | Cena | Merenda |
|---|---:|---:|---:|---:|---:|---:|
| 8 | 0 | 39 | 9 | 22 | 22 | 13 |
| 16 | 0 | 78 | 27 | 57 | 57 | 24 |
| 32 | 5 | 100 | 62 | 89 | 89 | 70 |

La tabella usa i semi 1–100. Con `--diagnose` si esegue anche la prova sui semi 1001–1100. In `36b942e`, dopo l’analisi degli abbinamenti mancanti del primo gruppo, le cucine con almeno una proposta erano rispettivamente 35, 76 e 100 nel primo gruppo e 27, 70 e 98 nel secondo. Dopo le tre nuove tecniche e le sostituzioni di `b5a42e0` si sono riesaminati entrambi i gruppi. I risultati precedenti erano già noti.

| Prodotti in casa | Almeno una prima di `36b942e` | Almeno una ora | Colazione | Pranzo | Cena | Merenda |
|---|---:|---:|---:|---:|---:|---:|
| 8 | 25 | 34 | 11 | 14 | 14 | 13 |
| 16 | 69 | 76 | 36 | 44 | 44 | 41 |
| 32 | 98 | 98 | 65 | 80 | 80 | 77 |

I due campioni comprendono anche prodotti non riconosciuti e assortimenti poco plausibili. Con 8 prodotti, per esempio, la maggior parte delle cucine rimane senza una combinazione valida. Una tecnica richiede almeno due ingredienti idonei in quantità sufficiente. Fra le 200 dispense da 8 prodotti, 18 contengono meno di due prodotti riconosciuti dal motore o dalle ricette verificate e 109 non danno proposte neppure provando scorte abbondanti degli stessi prodotti. I conteggi per numero di prodotti sono correlati perché le dispense più grandi comprendono quelle più piccole dello stesso seme.

### Copertura con tutte le scorte

Il 24 dicembre 2026, con 2.000 g o ml di ognuno dei 6.091 prodotti, `--samples-only --scale` ha trovato **94 tecniche in 1.016 varianti** (27 comuni, 44 aggiuntive e 23 del modello compositivo). La mediana di 11 ripetizioni del pranzo è stata di 3,6 secondi senza obiettivi confermati e 3,8 con obiettivi confermati. Le scorte sono volutamente sovradimensionate. Il test controlla la ripetibilità a parità di dati.

Nella stessa esecuzione con `--validation`, 105, 182 e 200 dispense casuali su 200 hanno dato almeno una proposta con 8, 16 e 32 prodotti. Per almeno un pranzo o una cena completi i risultati sono 60, 139 e 191. Con un prodotto per ripiano, 168 e 200 dispense su 200 hanno dato una proposta con 8 e 16 prodotti, di cui 143 e 194 con un pasto completo. I campioni includono le schede utilizzabili soltanto a mano: al cambiare del catalogo, gli stessi semi estraggono prodotti diversi.

#### Prove storiche su 643 prodotti

Le due prove impostavano in memoria 2.000 g o ml per ciascuno dei 643 prodotti.

- `--products` impone un prodotto riconosciuto alla volta e disattiva le ricette curate. Per tutti i **590 prodotti** riconosciuti, erano 274, esiste almeno un pasto che li usa davvero con queste scorte molto ampie. Il risultato dipende dalla presenza degli altri ingredienti.
- `--scale` ora rappresenta **90 tecniche** in 951 varianti. Con 2.000 g di ogni prodotto del catalogo il pranzo richiede circa 520 ms, contro circa 340 della base sulla stessa macchina condivisa. È un caso limite: con 16, 60 e 120 prodotti in casa le mediane sono 5, 26 e 64 ms. Prima del modello compositivo la prova controllava la rappresentazione delle **69 tecniche** in 701 varianti complessive e l’uguaglianza del pranzo in undici ripetizioni dopo un primo avvio. Mediane locali su macOS con Elixir 1.19.4 di 120,3 ms senza obiettivi confermati e 159,3 ms con obiettivi confermati. Su Linux ARM locale con Elixir 1.18.4 si misurano rispettivamente 118,3 e 157,5 ms. I tempi dipendono dalla macchina e dal carico.

Con `--additions` si sceglie una variante per tecnica in ordine di ID, con scorte abbondanti dei prodotti riconosciuti. Si individuano i sottoinsiemi minimi dei suoi ingredienti che danno ancora una proposta della stessa tecnica. A ciascun sottoinsieme si aggiungono, uno alla volta, 2.000 g o ml di ogni altro prodotto riconosciuto. In **102.658 aggiunte** sulle 90 tecniche è rimasta disponibile almeno una preparazione della tecnica in esame. Il test non vincola la scelta finale del pianificatore.

Le verifiche mirate includono [tutti i sottoinsiemi di un esempio per tecnica](../test/dispensa/pantry_test.exs), [usi a freddo e dosi](../test/dispensa/pantry_rules_test.exs), [doppi residui](../test/dispensa/remainders_test.exs) e [interazioni LiveView](../test/dispensa_web/pantry_live_test.exs).
