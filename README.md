# Dispensa

Applicazione privata, su invito. Tutto parte da una consulenza alimentare: ne esce un piano, e sul piano nascono i menù vegani della settimana, la lista della spesa e le scorte di casa.

| Sezione | A che cosa serve |
|---|---|
| **Oggi** | Il prossimo piatto, a pezzi: proteina, verdura, base, tocco. Ogni pezzo si cambia, si aggiunge o si toglie da solo. Accanto alla proteina può starne una seconda, in porzione più piccola: a mano una qualsiasi, nei menu automatici un contorno di legumi, per esempio edamame con una cotoletta. Dal calendario in alto si apre la **Settimana**. |
| **Spesa** | Che cosa comprare da oggi in avanti, negozio per negozio. |
| **+** | Una riga per tutto quello che succede: «pizza e una birra», «finito il lievito», «peso 78,1». |
| **In casa** | Le scorte, e tutti i piatti che si possono fare adesso. Da qui si aprono i **Prodotti**. |
| **Andamento** | Il peso di fondo, le medie e una correzione del piano alla volta. Da qui si aprono **Piano** e **Impostazioni**. |

## Consulenza e piano

Al primo accesso si apre la consulenza con Astra, un modello di OpenAI. Racconti com’è una tua settimana, che cosa vuoi ottenere, quanto tempo hai per cucinare, che cosa ami e che cosa eviti. Si può scrivere o dettare. Quando ha capito abbastanza, il consulente propone una scheda con calorie al giorno e alla settimana, proteine, grassi e carboidrati, come dividere i pasti, i minuti per ogni pasto nei giorni di lavoro e nel fine settimana, gusti, negozi, budget e quando risentirsi. Si può discutere e correggere. I menù cambiano solo quando la accetti.

L’ultima parola sui numeri ce l’ha il server. [Plan](lib/dispensa/plan.ex) riporta ogni valore negli intervalli prudenti calcolati da [Wellness](lib/dispensa/wellness.ex) per la stessa persona e dice che cosa ha dovuto correggere. Nessun piano scende sotto le 1.500 kcal. Se nella conversazione emergono gravidanza, disturbi alimentari, patologie o altre situazioni che chiedono un professionista, la consulenza si ferma e propone di inserire i **valori concordati** con chi ti segue.

La conversazione è salvata nella tua cucina, così la riprendi quando cambia qualcosa, e si elimina con un tocco. Senza AI, o senza volerla usare, **Preferisco fare da me** compila lo stesso piano a mano, con gli stessi controlli. Chi usava una versione precedente può tenere i propri valori con **Tengo questi valori**.

## Come nasce la settimana

Se più schede chiedono contemporaneamente la stessa settimana, [MenuRuns](lib/dispensa/menu_runs.ex) condivide il calcolo automatico in corso sullo stesso nodo solo per la stessa cucina, versione e dati di partenza. Ogni scheda verifica ancora la versione al salvataggio. Se la prima si chiude durante il calcolo, un’altra può riprenderlo da capo. Al termine il coordinatore non conserva il menù.

Il motore [Menu](lib/dispensa/menu.ex) non sceglie 28 piatti separati: cerca poche confezioni che si combinano in tanti piatti diversi.

- **Pranzi e cene** possono essere piatti a pezzi, ricette del [ricettario](priv/recipes.json) o preparazioni come la pastina con legumi e la pasta con broccoli e crema vegetale. Per colazioni e spuntini ci sono [35 combinazioni](lib/dispensa/breakfasts.ex) oltre alle ricette. Per esempio, pane con avocado e pomodori, purea di frutta e noci, friselle con pomodoro e hummus.
- **Le idee.** Un [libro di 56 piatti](priv/ideas.json) scritti come li scriverebbe un cuoco, per esempio «Pinsa bianca con porri stufati e cotoletta a strisce». Ogni idea nomina i prodotti e [Ideas](lib/dispensa/ideas.ex) la adatta: se un prodotto non è nei tuoi negozi, o il suo negozio non è noto, ne prende un altro dello stesso tipo. Quando non ne trova, l’idea resta fuori. Una settimana intera punta a tre idee (due con varietà bassa, quattro con varietà alta), ognuna al massimo una volta. In **Oggi** puoi scorrere le altre marche dello stesso prodotto: nome e passaggi restano. In molte idee si scorre anche la verdura, per esempio broccoli al posto dei finocchi: nome e passaggi si adattano. Quattordici idee si preparano in cinque minuti, senza padella, con ingredienti già cotti. Altre quindici si cuociono quasi da sole, senza verdure da pulire. Il voto vale per l’idea, con qualunque marca. Nessuna idea usa l’AI.
- **I piatti per funzione.** [Schemi](priv/schemes.json) come «una base, un sugo pronto, una proteina saporita, qualcosa di fresco». [Functions](lib/dispensa/functions.ex) dice che cosa può fare ogni tipo di alimento, così un prodotto nuovo entra nei piatti senza scrivere altre ricette. Vedi [come funzionano](docs/MENU.md#piatti-per-funzione).
- **I pezzi** vengono dal catalogo: ogni prodotto idoneo ha un ruolo, una dose sensata e un nome di tutti i giorni ([Bands](lib/dispensa/bands.ex), [Plates](lib/dispensa/plates.ex)).
- **Gli abbinamenti** sono oltre 2.000 giudizi tra tipi di prodotto, da −3 a 3, scritti da un modello linguistico e distribuiti con l’app in [pairings.json](priv/pairings.json). Quando nel catalogo arriva un tipo di prodotto nuovo, l’app chiede di notte solo i giudizi che mancano. Fino ad allora il prodotto è neutro.
- **I piatti che ti piacciono tornano.** Un pranzo o una cena con voto «Preferito» c’è ogni settimana, se il tempo e i negozi lo permettono. Quando i preferiti sono tanti fanno a turno. «Spesso» conta un po’ meno. Il menù della settimana prossima, se è già composto, non cambia da solo: dopo il voto la pagina lo dice.
- **Puoi votare anche il singolo prodotto.** Con «5 · Preferito», se restano almeno tre giorni da comporre, Dispensa cerca di usarlo almeno una volta, anche se devi comprarlo. Gli abbinamenti possono cambiare. Fra più preferiti dà precedenza a quelli assenti la settimana prima. Se consenti altri negozi, può aggiungere una tappa alla spesa. Con **Solo questi negozi** usa i prodotti degli altri negozi solo finché bastano le scorte. Per applicare il voto a un menù già pronto usa **Settimana → Rifai la settimana**.
- **Si pesano insieme** le calorie di ogni giorno e della settimana, le proteine, quante confezioni comprare, che cosa resterebbe aperto, i voti, la stagione della frutta e della verdura, la verdura fresca se c’è tempo o già pronta se ce n’è poco, la varietà tra un pasto e l’altro e quello che hai mangiato fuori menù.
- **Freschi a turno.** Ogni settimana l’app dà la precedenza a tre alimenti sfusi di stagione, diversi da una settimana all’altra: uno da cuocere, uno da insalata, uno fra patate, patate dolci e avocado. Chi ha poco tempo continua a ricevere verdure già pronte. I pesi sono in [docs/MENU.md](docs/MENU.md).
- **Non si scambiano mai con altro** i pasti fissati o già mangiati, i giorni passati, i voti «Mai», la regola vegana, il tempo del pasto e il filtro sui negozi.

In 16 settimane simulate con un piano da 2.450 kcal, senza niente in casa e con Esselunga e Tigros, servono in media 29 prodotti: circa 36 confezioni più 8 prodotti a peso. I piatti diversi sono quasi 14 su 14 pranzi e cene. Lo scarto medio dal piano è dello 0,4% sulle calorie della settimana e del 3,0% nel giorno più lontano dall’obiettivo. Nel giorno più basso le proteine arrivano in media all’87% dell’obiettivo. [Regole, misure e limiti](docs/MENU.md#misure).

## Oggi e Settimana

**Oggi** mostra il prossimo pasto da segnare. In alto ci sono i valori di quel pasto e una frase sulla giornata intera. Le barre di calorie e proteine stanno più in basso, in **La giornata**: mostrano quello che hai mangiato, quello previsto e la linea del piano.

Le frecce su ogni pezzo propongono un’alternativa che tiene conto di quello che hai in casa e della spesa, con una quantità che conserva l’energia del pasto. **Un tocco** aggiunge un condimento, la × toglie un pezzo.

In un piatto scritto (ricetta, idea, tecnica) un altro tipo di tofu al posto di quello previsto porta **abbinamento da verificare** se nessuna [ricetta approvata](docs/MENU.md#quando-uno-scambio-è-provato) lo mette con gli stessi ingredienti: resta una scelta tua, da provare. Lo stesso vale per i sostituti in **Spesa**. L’app non lo fa da sola.

Contano come prova anche alcune ricette di altri siti, riviste una per una: di ognuna si tengono solo ingredienti, tipo di piatto e il link originale, mostrato nella scheda del piatto. I siti e i permessi dichiarati sono in [sources.json](priv/sources.json). `mix dispensa.sources` legge i dati ricetta dei siti ammessi (rispetta robots.txt e i tempi di attesa) in una cache fuori dal repository e non approva niente. Per ritirare un sito si mette lo stato `removed` e si lancia `mix dispensa.sources --prune`. Un nome generico («latte vegetale», «yogurt vegetale», frutta secca mista, legumi, verdura a foglia) conta per ogni prodotto di quel tipo, perché la scelta è di chi cucina; un nome preciso vale solo per sé e una bevanda aromatizzata non è quella semplice. Testi, foto e quantità non vengono copiati, e l’invio di queste ricette a servizi di AI non è confermato.

In **Quantità → Aggiungi un prodotto** puoi cercare per marca, nome nel menù, nome commerciale o codice completo (anche il riferimento OFF). Se il prodotto è **Già nel pasto**, toccalo per modificare direttamente la quantità. Fra i prodotti da aggiungere vedi prima quelli in casa. Dopo i primi otto, **Mostra altri** permette di scorrere gli altri risultati senza cambiare ricerca. Sotto ogni nome trovi la marca o il negozio e, per distinguere prodotti uguali, il formato e il codice quando disponibili.

**Mostra altri** è disponibile anche in **In casa** e **Spesa → Altro**. Qui e in **Prodotti** puoi usare gli stessi nomi. Per esempio, «bevanda di soia al cacao», «Alpro cacao» e «Alpro Plant Protein Chocolate» trovano la stessa bevanda da 1 litro. Il campo facoltativo `search_name` aggiunge la dicitura della confezione alla sola ricerca ([EasyCoop](https://www.easycoop.com/alpro-alpro-plant-protein-50-g-per-pack-chocolate-flavour-1-l-4933323.html), consultato il 24 dicembre 2026). In tutte queste schermate e nell’archivio, «cotoletta» trova anche «Cotolette».

**Scegli un altro piatto** apre l’elenco di quello che si può mangiare a quel pasto: prima i piatti per cui hai già tutto, poi quelli con qualcosa da comprare, con scritto che cosa. Si parte da un prodotto che hai in casa oppure si scrivono il nome di un piatto o qualche ingrediente. I piatti votati «Preferito» sono i primi.

In cima allo stesso foglio, per tutti e quattro i pasti, tre scelte mostrano una proposta alla volta, senza AI:

- **Vai sul sicuro**: un piatto che hai votato bene o mangiato, oppure uno preparato allo stesso modo con cibi che conosci;
- **Fammi scoprire**: un passo più in là, cioè un altro ingrediente principale o un altro modo di prepararlo, con qualcosa di familiare. Da uno yogurt al cacao si arriva alla crema di tofu vellutato al cacao;
- **Sorprendimi**: qualcosa di più lontano da quello che mangi.

La scheda dice perché te lo propone, con fatti presi solo dai voti e dai pasti della tua cucina. Se non ce ne sono lo ammette e invita a votare. Mostra dosi, valori, minuti di lavoro e di attesa (**in frigorifero** o **di cottura**), che cosa comprare e in quale negozio. Un piatto più lungo del tempo del pasto è segnalato. Quando una confezione resta aperta, la scheda dice quanto avanza e, se esiste davvero, un piatto dei due giorni dopo che può usarlo. Quel piatto è un suggerimento, non entra nel menù. Quanto dura una confezione aperta non lo sappiamo: vale l’etichetta.

**Un’altra idea** passa alla successiva. **Salva per dopo** mette il piatto fra i salvati senza toccare il menù. **Scegli per questo pasto** ricontrolla tutto e lo fissa, con **Annulla**. Se nel frattempo la cucina è cambiata, la ricerca riparte e lo dice. Chiudere il foglio non cambia niente.

**Attrezzatura.** Se un piatto chiede uno strumento di cui non hai mai parlato, la scheda domanda per esempio «Ti serve il frullatore. Ce l’hai?». La risposta resta in **Impostazioni → Attrezzatura**, dove frullatore, forno, microonde e friggitrice ad aria hanno tre stati: **Ce l’ho**, **Non ce l’ho**, **Non so**. La friggitrice ad aria vale anche come forno, perché le dosi sono piccole. Senza uno strumento, i piatti che lo richiedono non vengono più proposti e quelli ancora da mangiare cambiano, come dopo un voto «Mai». Restano i pasti fissati, segnati o passati. Con il frullatore, le creme di tofu vellutato e la pasta con la sua crema entrano anche nei menù della settimana.

**Dopo cena.** Una merenda da mangiare si può spostare con **Sposta dopo cena** e riportare con **Riporta a merenda**. È sempre la stessa porzione: conta una volta nei totali, nella spesa e nel diario, e **Oggi** e **Settimana** la mostrano dopo la cena. Il posto è del giorno: resta se cambi piatto, se scambi due merende o se salti il pasto e poi lo riprendi. Una merenda segnata o fissata con «Fissa» non si sposta.

**Non mi va così**, sotto il piatto e sotto ogni proposta, chiede che cosa non va (il piatto o un suo cibo, anche solo in quella forma, come il tofu a cubetti), se vale solo a quel pasto e per quanto: due settimane, un mese, **Meno spesso** o **Mai più**. Con una pausa o un «Mai» cambiano anche i piatti già previsti, tranne quelli fissati, segnati o passati, e le frecce non rifanno un piatto rifiutato. La risposta si ritrova in [I tuoi gusti](#i-tuoi-gusti). «Meno spesso» e «Mai più» su tutto il piatto, a ogni pasto, diventano invece il suo voto.

**Com’è venuto?** compare dopo **Mangiato**, anche per i piatti veloci. Non compare per un solo prodotto pronto in cinque minuti, come un frutto. Basta un tocco, oppure niente. **Aggiungi qualcosa** apre consistenza, minuti veri, quantità, «Lo rifaresti?» e una nota che resta nella tua cucina. Quando il piatto torna, la scheda riporta com’era andata e **Come l’altra volta** rimette le dosi di allora. Se ci hai messo di più, da lì in poi contano i tuoi minuti, anche nei menù. Un piatto non riuscito non viene escluso: l’app offre una volta il voto. Dopo tre domande di fila senza risposta smette di chiedere. Si riaccende o si spegne in **Impostazioni → Chiedimi com’è venuto**.

Con **Solo quello che ho in casa** l’elenco e le frecce usano soltanto le scorte, nelle quantità che ci sono, e cambiano insieme alle scorte. La pagina dice che cosa manca per il piatto già in programma, che resta finché non ne scegli un altro. L’interruttore resta come lo lasci. L’olio si considera in casa finché non lo conti tu.

Con **Solo questi negozi**, le alternative di **Oggi** e **Inventa un piatto** usano prodotti di altri negozi solo se le scorte bastano. Tengono da parte le quantità previste per gli altri pasti dei prossimi 14 giorni e contano anche il pranzo collegato a una cena doppia. In **Spesa**, per sostituire un prodotto in più piatti, le scorte devono bastare per tutte le porzioni della lista, tenendo conto delle scadenze confermate.

**Cucino doppio** mette la stessa cena nel pranzo del giorno dopo. Se poi cambi la cena, cambia anche quel pranzo. Se la togli perché mangi fuori o la salti, torna il pranzo di prima. **Mangiato** segna il pasto nel diario e scala le scorte.

**Ho 15 minuti** dice quanto tempo c’è davvero: 5, 15 o 30 minuti, nessun limite, **Fuori** o **Salto**. Con 5 minuti ci stanno anche i piatti che si cuociono quasi da soli, come pasta di lenticchie, ratatouille e tempeh: sono a tavola entro 15 minuti, ma non ci sono verdure da pulire. Con 15 minuti ci sta anche la pasta di grano. Vale solo per quel giorno, per ogni settimana in quel giorno o sempre. Se il piatto non ci sta, ne arriva un altro. Se niente rispetta quel tempo, il pasto resta vuoto e la schermata lo spiega.

La **Settimana** è un calendario con il tempo su ogni pasto. **Tempi** apre la griglia dei minuti per tutti i pasti, **Sposta** scambia due pasti. Ogni pasto non segnato, anche dei giorni passati, ha il suo segno di spunta.

Dopo un extra o un pasto lasciato a metà, l’app può proporre di alleggerire il resto della giornata. Il menù cambia solo se accetti.

## Il pulsante +

In **+ → Cosa è successo?** puoi scrivere o dettare anche più cose insieme. [Happened](lib/dispensa/happened.ex) riconosce cibi fuori menù, prodotti finiti o comprati, peso, pasti saltati o mangiati fuori e cose da comprare. Mentre scrivi mostra un’anteprima basata sul catalogo e su una [tabella di porzioni comuni](priv/common_foods.json). Il riconoscimento del testo è locale. Le porzioni comuni sono stime.

- **Giorni.** «Sabato mangio fuori» vale per il prossimo sabato, «sabato ho mangiato fuori» per l’ultimo. Vanno bene anche «dopodomani», «l’altro ieri», «lunedì scorso» e «lunedì prossimo». La frase intera vale per un solo giorno.
- **Quello che non hai mangiato.** «Non ho fatto colazione» e «stasera non mangio» segnano il pasto come saltato. «Ieri ho saltato la cena» e «ieri a pranzo ho mangiato fuori» correggono un giorno passato, se quel pasto non è già registrato. Le altre frasi con «non» restano da chiarire: l’app non registra cibo.
- **Parti.** «Ho mangiato metà del pranzo» registra e toglie da casa metà delle quantità. «Buttato metà del tempeh», «finito un pacco di riso» e «buttati 100 g di funghi» tolgono solo quella parte. «Finito il tempeh» porta la scorta a zero.

Se un cibo confezionato manca o viene scambiato per uno generico, tocca **Cerca con il codice a barre** sotto la voce, oppure scrivi il codice nella frase («2 x 80417927»). Il prodotto si cerca prima nel catalogo e poi su Open Food Facts, a cui arriva solo il codice. Dopo la tua conferma resta tra i tuoi prodotti e la volta dopo basta il nome: «focaccelle» indica quelle che hai salvato e non più un trancio di focaccia.

Se le quantità proposte ti sembrano poco adatte, puoi toccare **Chiedi una stima all’AI** sotto il testo anche quando Dispensa ha riconosciuto tutti i cibi. Con quel tocco invii a OpenAI l’intera frase, fino a 300 caratteri. Scrivi solo quello che hai mangiato e bevuto. Se la frase comprende anche operazioni come una pesata o un acquisto, inseriscile separatamente. Per un alimento sconosciuto puoi sempre scrivere tu le calorie oppure chiedere una stima delle sole parole mostrate accanto alla voce.

Passa da **Dispensa** a **Stima AI** per confrontare le porzioni senza altre richieste. L’AI può riunire più alimenti in una voce se sono più di sei. Controlla alimenti e quantità e usa **−** e **+** per correggerle. Se cambi la frase, torni al riconoscimento locale. Se la stima fallisce, l’anteprima locale resta disponibile.

Con «A cena fuori, un aperitivo con due olive e un crostino», in **Quando** trovi già selezionato **Al posto della cena** se la cena è ancora da registrare. Puoi scegliere **In più** o un altro pasto disponibile. **Aggiungi** registra solo le voci riconosciute dell’anteprima selezionata. Un pasto dichiarato fuori casa e le stime AI lasciano intatte le scorte. In **Oggi** puoi riaprire **Porzioni stimate dall’AI** per il pasto sostituito.

Dopo ogni modifica un avviso offre per qualche secondo **Annulla**, che riporta la cucina a com’era. Dopo il **+** l’avviso passa anche alla pagina che si apre. Puoi chiudere subito qualsiasi avviso trascinandolo via di lato o verso il basso (o con `Esc`, e usare `Cmd/Ctrl+Z` per **Annulla**), chiudere i pannelli scorrendoli verso il basso, tenere premuto **−** o **+** per regolare più in fretta le quantità e toccare la sezione attiva in basso per tornare in cima. In **Oggi** puoi toccare il piatto a colori per leggere la legenda, toccare una fascia ingrediente per aprire subito la scheda del prodotto e usare il timer rapido dentro **Come si fa**. Sui browser che lo supportano lo schermo resta acceso mentre leggi **Come si fa** o usi la lista della **Spesa**, il tema (**Automatico**, **Chiaro**, **Scuro**) si sceglie in **Impostazioni** e l’icona PWA offre scorciatoie rapide verso **Spesa**, **In casa**, **Registra** e **Settimana**.

## Spesa e In casa

La lista parte da oggi e arriva a quattro giorni, a sette o a domenica. Un prodotto venduto in più catene si compra in un solo negozio. Toccare il cerchio lo sposta in **Nel carrello** in fondo alla lista, lasciando in evidenza ciò che manca. **Spesa fatta** porta il carrello in casa. Se un prodotto non c’è, il menu accanto mostra anche la scorta attuale **In casa** (regolabile al volo) e lo sostituisce in tutti i piatti che lo usano. Una volta alla settimana l’app può proporre uno scambio motivato, per esempio verso un prodotto con più proteine. In un piatto scritto, se cambia il tipo di alimento, lo propone solo quando una ricetta approvata mette il nuovo con gli stessi ingredienti.

**Spesa** e **Settimana** contano separatamente le confezioni e i prodotti a peso. Quando manca il formato o la resa, la lista indica la quantità utile che manca. Per esempio, se il piatto richiede 155 g di ceci sgocciolati e ne hai 32 g, la lista chiede 123 g sgocciolati, anche nel testo condiviso. Per i prodotti senza formato aggiunti in **Altro**, inserisci le quantità prima di confermare l’intero carrello, anche con **Ho già comprato tutto**. Con **Annulla** ritrovi le spunte e le quantità precedenti.

**In casa** conta le confezioni, anche a metà. Se il formato manca, toccando il prodotto puoi scrivere la quantità precisa in grammi o millilitri. Nel **+** indica il peso nella frase, per esempio «comprato 235 g di ceci sgocciolati» o «comprato due avocado 155 g di polpa». In **Prodotti** puoi anche scegliere **Aggiungi 100 g**.

**Cosa posso cucinare adesso** apre l’elenco dei piatti fatti solo con le scorte, per il prossimo pranzo o la prossima cena. In alto compaiono i prodotti da finire presto, ognuno con **Cosa ci faccio?**, e filtri rapidi per categoria o **Da finire**. Ogni campo di ricerca mostra un pulsante **×** per azzerare il filtro in un tocco.

Nella scheda di un prodotto ci sono i valori, il voto e **Usa per intero**. Con la spunta, quando il prodotto entra in un piatto si finisce tutta la confezione. È spenta in partenza e non compare per prodotti personali, confezioni senza peso noto, troppo grandi o incompatibili con la dose del piatto. Per esempio, il menù usa 10 ml di salsa di soia anche se la bottiglia è da 150 ml. [Regole e limiti](docs/CUCINA_CON_LE_SCORTE.md#usa-per-intero).

### Ricette vere

Da **In casa** o dalle idee di un pasto in **Oggi** si apre l’elenco delle ricette dei siti ammessi: prima quelle che si fanno con quello che c’è, poi quelle a cui mancano una o due cose. La ricerca per titolo o ingrediente trova anche le altre. La scheda porta alla ricetta originale e, dove si può, propone un prodotto e i grammi per ogni ingrediente: li calcola Dispensa dalle calorie e dalle proteine del pasto, non vengono dal sito. Impasti, torte, contorni e ingredienti che non si sanno pesare restano senza dosi, con il solo link. **Mettila a cena** la mette nel pasto scelto e quello che manca compare in **Spesa**. Una ricetta salvata, o votata 4 o 5, può tornare nei menù al massimo una volta a settimana.

Aglio, cipolla, spezie e aceto non sono contati, e la riga dice quanti altri ingredienti sono da controllare sul sito. I minuti sono un minimo.

L’elenco è privato e non sta nel repository: contiene solo titoli, ingredienti e link. `mix dispensa.sources --cookbook FILE` lo scrive dalla cache dei siti; chi gestisce Dispensa lo carica in **Impostazioni → Elenco delle ricette vere**, dove sostituisce quello di prima. Resta nel database e lo vedono tutte le persone invitate. Senza elenco la pagina non è collegata da nessuna parte.

### Lo compro?

In **Spesa → Lo compro?** inquadri il codice a barre di un prodotto davanti allo scaffale, oppure scrivi le cifre. La lettura avviene sul telefono: nessuna immagine viene salvata o inviata. Dove il browser non ha un lettore proprio, per esempio su iPhone, i codici EAN e UPC si decodificano in [scan.js](priv/static/scan.js).

La risposta dice:

- **Se è vegano**, e da dove lo sappiamo: marchio, scritta sulla confezione o ingredienti. Se un prodotto manca nel catalogo, a Open Food Facts arriva solo il codice. Un’origine incerta resta «da controllare».
- **Quanto è adatto al tuo piano**: quanto pesa una porzione sulla giornata e dove si colloca fra i prodotti dello stesso tipo. Il confronto usa i pesi di proteine, fibre, sale e densità calorica della [classifica](#prodotti-e-voti) e solo i valori presenti in entrambe le schede. Servono almeno 8 punti su 100 per dire che uno è migliore. Un prodotto votato «Spesso» o «Preferito» resta un sì.
- **Se nello stesso negozio c’è di meglio**: fino a tre prodotti vegani dello stesso tipo, utilizzabili nei menù, non votati «Mai» o «Solo se serve» e senza ingredienti da evitare. Contano solo quelli che risultano in vendita nel negozio scelto, più quelli appena inquadrati. Per gran parte del catalogo il negozio è sconosciuto, e la pagina lo dice.

Guardare un prodotto non cambia nulla. **Lo prendo** lo mette nel carrello della lista, che entra in casa con «Spesa fatta». Il codice è in [shelf.ex](lib/dispensa/shelf.ex).

## Prodotti e voti

Per le schede senza un ruolo in ricetta, Dispensa prova a riconoscere il prodotto dal nome prima di usare i valori per 100 g. Aglio, cacao in polvere e crema Biscoff rientrano nei **Tocchi**, caffè solubile e biscotti Biscoff in **Colazione e spuntini**. Il raggruppamento non abilita le proposte automatiche.

**Quale marca scegliere.** Per proporre un piatto, Dispensa distingue la variante in cucina dalla confezione. Per esempio, confronta tra loro gli hummus classici, tenendo separati quelli alla barbabietola, piccanti o con avocado. Anche il tofu naturale e quello affumicato sono distinti. La classificazione usa ruolo, dicitura culinaria, unità e, per alcune varianti, il nome. Può non riconoscere una ricetta particolare riportata solo negli ingredienti.

Tra alternative compatibili contano prima scorte, scadenze, voti, negozi e vincoli del piano. Anche senza budget, quando ci sono scontrini collegati la scelta considera il prezzo medio pagato al kg o al litro, sconti inclusi. Il prezzo ignoto non vale zero. Con un budget resta importante la spesa per confezioni intere. La settimana precedente indica un'abitudine, senza assegnare un voto: a parità di priorità il prodotto abituale può cedere il posto a uno che costa almeno il 15% in meno o ha almeno il 15% di kcal in meno per 100 g/ml senza un rincaro noto. Il 15% è una soglia iniziale, non un obiettivo nutrizionale. Quando entrambi hanno una stima di Sol si richiedono anche appetibilità e praticità almeno pari. Un cambio esplicito, un piatto votato o le quantità disponibili possono richiedere un'altra confezione.

Il pianificatore dà più peso al consumo dei deperibili in casa. Per i piatti inventati il voto premia il ritorno del piatto, senza ripetere il premio a ogni porzione successiva. Nelle settimane senza cene doppie prova anche a scambiare pasti liberi tra giorni per bilanciare le giornate con gli stessi prodotti. I pasti già fissati o registrati restano al loro posto.

In **Prodotti** si cerca per nome, marca o codice a barre nel catalogo, tra i propri e nell’archivio di Open Food Facts. I voti sono cinque: **Mai**, **Solo se serve**, **Ogni tanto**, **Spesso**, **Preferito**. «Mai» toglie il prodotto dai pasti ancora da mangiare e dalle proposte future. Anche i piatti si votano, dalla loro scheda.

Per aggiungere un prodotto che manca incolla il link della sua pagina nella ricerca, oppure in **Aggiungi un prodotto → Oppure il link della sua pagina**. Con l’app installata su Android puoi anche usare **Condividi → Dispensa** dal browser. Dispensa legge nome, marca, confezione, codice a barre, ingredienti e valori per 100 g, li completa con Open Food Facts quando trova il codice e dice cosa manca. Dopo la conferma del proprietario il prodotto entra **nel catalogo, per tutti gli account**. Quello che aggiungono gli altri account resta tra i loro prodotti. I ruoli per far aggiungere anche altri sono tra le [funzioni da fare](docs/DA_FARE.md). Alcuni siti (oggi Tigros, Bennet, Carrefour, Esselunga) non lasciano leggere la pagina: restano il codice a barre o il nome scritti nell’indirizzo, il resto si completa a mano. Il server apre solo indirizzi pubblici HTTPS e invia solo l’indirizzo.

Nel catalogo entra solo ciò che è vegano: lista di ingredienti di Open Food Facts riconosciuta, nome che lo dice, oppure la conferma del proprietario che è scritto sulla confezione. Gli ingredienti letti dal testo di un negozio chiedono sempre quella conferma. Quello che non entra si salva tra i prodotti personali. Con valori incoerenti il prodotto si usa a mano ma non nei menù automatici. Il proprietario può correggere la scheda con **Correggi la scheda**. Il codice è in [links.ex](lib/dispensa/links.ex) e [added.ex](lib/dispensa/discovery/added.ex).

**Ti ispira?**, in cima a Prodotti, mostra un prodotto alla volta da votare in fretta: a destra **Mi ispira** (vale «Spesso»), a sinistra **Non mi ispira** (vale «Solo se serve»), in alto **Assolutamente sì** (vale «Preferito»). Ci sono anche i pulsanti, le frecce della tastiera e **Annulla**. **Foto e scheda** apre la pagina del prodotto sul sito del negozio o su Open Food Facts, quando è nota. **Salta** non lascia un voto e il prodotto torna dopo 30 giorni. Compaiono solo prodotti dei tuoi negozi o in casa, senza voto e che si mangiano così come sono: non olio, passata, pasta secca o farine. Si parte da un prodotto per ogni tipo. I tipi che ti ispirano tornano prima con altre marche, gli altri dopo. Il codice è in [deck.ex](lib/dispensa/deck.ex).

**Mai provati, adatti al tuo piano** ordina i prodotti vegani senza voto e senza scorte, rispettando le esclusioni del piano. I prodotti esclusi restano consultabili con la ricerca. Il calcolo è locale:

| Criterio | Peso | Come si calcola |
| --- | ---: | --- |
| Proteine | 45 | Grammi ogni 100 kcal. Punteggio pieno da 15 g. |
| Fibre | 20 | Grammi ogni 100 kcal. Punteggio pieno da 3 g. |
| Sale | 15 | Pieno fino a 0,3 g per 100 g o ml, nullo da 1,5 g ([soglie NHS](https://www.nhs.uk/live-well/eat-well/food-guidelines-and-food-labels/how-to-read-food-labels/)). |
| Densità calorica | 10 | Solo se il piano prevede di ridurre o aumentare il peso. |
| Gradimento | 10 | Voti dati a prodotti con un nome simile. Senza voti vale metà. |
| Facilità | 10 | Pieno con un piatto senza cottura, metà con uno veloce. |

Se fibre o sale mancano, quel criterio vale zero. Le schede stimate ricevono l’80% dei punti nutrizionali. I pesi sono una scelta di Dispensa e non una valutazione medica. Il codice è in [ranking.ex](lib/dispensa/discovery/ranking.ex).

In **Impostazioni → Dove fai la spesa** si scelgono i negozi preferiti. **Solo questi negozi** ammette soltanto i loro prodotti e gli alimenti di base, come frutta e verdura sfuse, e può lasciare qualche pasto vuoto. Un cambio di negozi o di abitudini non tocca i menù già pronti finché non scegli **Rifai i prossimi pasti**.

### I tuoi gusti

In **Impostazioni → I tuoi gusti** ci sono le preferenze che un voto non sa dire. Sono tutte facoltative: senza, i menù restano quelli di sempre.

- **Che cosa ti va.** Un cibo, la sua forma e il pasto: «Tofu a cubetti a pranzo, meno spesso». Le risposte sono **Mai**, **Meno spesso**, **Più spesso**, **Mi incuriosisce** o una pausa. «Mai» e le pause escludono, le altre spostano soltanto le scelte. Per togliere un gusto toccalo e scegli **Togli questo gusto**: smette di valere subito, e i pasti già pronti cambiano solo con **Rifai i prossimi pasti**. Una pausa finisce da sola.
- **Le domande.** Se voti, pasti e risposte dopo la cucina vanno nella stessa direzione, l’app chiede per esempio «Tofu a cubetti: ti piace meno?» e dice perché. Senza un sì non cambia niente. Un no resta, finché non scegli **Dimentica il no**.
- **Un dolce durante la settimana.** Quanti giorni, a merenda o dopo cena, anche confezionati o fatti in casa. Conta come dolce la merenda con un dessert, un gelato, biscotti, barrette, tortine, caramelle, cioccolato, cacao, una crema dolce o un prodotto solido al cacao, come una granola. Bevande al cacao, frutta, yogurt e pane con marmellata no. È un desiderio: il menù si avvicina, senza garantirlo.
- **Quante novità.** Ogni livello mette un limite ai piatti lontani da quelli che voti bene o segni. Chi vuole provare di più lascia **Come viene**. Serve almeno un voto alto o un pasto segnato.

Per le allergie non bastano: usa **Da evitare** nel piano. [Regole e limiti](docs/MENU.md#gusti-dolci-e-novità).

### Scoperte su Amazon

In **Prodotti → Amazon** puoi scegliere **Amazon.it** o **Amazon Fresh** e cercare fra le schede già raccolte per nome, marca, ingredienti o ASIN. Se incolli un link Amazon.it con `/dp/`, Dispensa usa l’ASIN per la ricerca locale. Puoi scegliere i due negozi separatamente anche in **Impostazioni → Dove fai la spesa → Altri**. Per Fresh serve un’indicazione esplicita del venditore nella scheda. La consegna dipende dall’indirizzo: controlla su [Amazon Fresh](https://www.amazon.it/fmc/storefront?almBrandId=QW1hem9uIEZyZXNo). Dispensa non invia il CAP.

**Da provare per il tuo piano** mostra fino a tre idee con ingredienti vegetali riconosciuti, una per tipo di alimento. Applica [i criteri di ordinamento locali](#prodotti-e-voti), le esclusioni del piano e l’eventuale vincolo sui negozi. A parità di tipo, dà precedenza al negozio preferito e poi alla scheda più recente. Le stime si basano su un alimento simile, con un collegamento alla fonte e la quota indicativa dell’obiettivo giornaliero di proteine. Se hai già votato o hai in casa il prodotto di confronto, l’inserzione resta consultabile fra le altre schede. Puoi nascondere una scoperta con **1 · Mai** e ripristinarla in **Esclusi**.

Le [cinque schede iniziali](priv/discovery/amazon.json) provengono da Amazon.it. Per le [bistecche di soia](https://www.amazon.it/dp/B0CH37DV16) la [guida di Tibiona](https://tibiona.it/blog/bistecche-di-soia) permette di stimare circa 15 g di proteine in 30 g di prodotto secco. Se indichi «soia» tra gli ingredienti da evitare, dai consigli spariscono le bistecche e il [granulare](https://www.amazon.it/dp/B0F4DYTV3S). Restano possibili i [semi di chia](https://www.amazon.it/dp/B01N36XUC7) e i [semi di canapa decorticati](https://www.amazon.it/dp/B0HFX8XCWD).

Per il [lievito Energy Feelings da 1 kg](https://www.amazon.it/dp/B09NMLP5J2) la descrizione Amazon indica 46,4 g di proteine per 100 g e il [produttore](https://energyfeelings.com/levadura-nutricional-copos/) ne indica 47. La variante resta da verificare.

**Completa scheda** apre una bozza privata. Inserisci i valori dell’etichetta; formato e codice a barre sono facoltativi. Le stime e l’ASIN non compilano i campi nutrizionali né il codice a barre. Il salvataggio aggiunge il prodotto ai tuoi, senza cambiare pasti, diario o scorte. Le scoperte Amazon restano fuori dai menù automatici e dal conteggio dei prodotti di catalogo.

## Andamento

Il peso di un giorno può spostarsi di uno o due chili per acqua e sale. [Balance](lib/dispensa/balance.ex) disegna una linea sulle ultime quattro settimane e, con i giorni segnati per intero, stima quanta energia usi davvero. Se il piano non porta dove volevi propone una correzione, una sola e piccola. Decidi tu se accettarla: cambia le calorie, non i tempi né i negozi, e prima della successiva passano due settimane. È una stima per persone adulte in salute.

Più in basso ci sono le medie degli ultimi sette giorni e i piatti che tornano più spesso, da votare.

## Proposte vegane e inserimenti manuali

Per tutti gli account, i menù, le sostituzioni automatiche, i prodotti consigliati e la consulenza seguono la stessa regola vegana. Voti, scorte e preferenze di negozio non possono disattivarla. Le importazioni condivise verificano anche le indicazioni discordanti sul nome del prodotto e sull’origine degli ingredienti. Questi controlli dipendono dai dati disponibili e non certificano la ricetta reale.

In **Prodotti → Aggiungi un prodotto** è possibile salvare qualsiasi alimento, anche senza una lista degli ingredienti o con un avviso di Open Food Facts. Servono i valori di base per calcolare i totali. Le aggiunte personali si possono usare per comporre o modificare un pasto e restano disponibili nel diario, nelle scorte e nella lista della spesa. Non diventano proposte automatiche, neanche con un voto alto.

I valori derivano dai prodotti e dalle quantità selezionate. I tempi sono indicativi e le dosi non sono state provate in cucina una per una. Controlla istruzioni, allergeni e scadenze sulle confezioni.

## Archivio Open Food Facts

### Selezione italiana del 25 dicembre 2026

La [selezione aggiuntiva](priv/products/off_valutati.json) usa il Parquet di Open Food Facts del 22 dicembre e il CSV italiano revisionato. Su 9.146 candidati compatibili, 14 codici erano già presenti. All’import iniziale (`27c1e04`) 1.414 avevano un ruolo nei menù, 3.425 erano per uso manuale e 4.293 restavano fuori. La [verifica del catalogo completo](docs/COPERTURA_MENU.md) misura la copertura successiva. Le 3.112 schede nuove senza catena riconosciuta restano disponibili con «Altro». Le segnalazioni di negozio e le 123 pagine associate dalla sitemap Carrefour del 24 dicembre non garantiscono la disponibilità in negozio.

Il controllo specifico di questo import ammette aromi generici ed emulsionanti come E471 di origine non indicata se il resto della ricetta è compatibile. Le tracce si leggono a parte. Restano esclusi ingredienti animali espliciti e conflitti irrisolti. La verifica degli ingredienti non costituisce una certificazione vegana. Le Focaccelle usano la scheda OFF 80417927 e il codice di vendita 8076809546478: si compra la confezione da 198 g, si consumano pezzi da 33 g.

Tutte le nuove schede hanno energia e tre macronutrienti; 3.836 hanno anche sale, fibre, saturi e zuccheri. Sette alimenti semplici senza tabella (mandorle, mele e cinque confezioni di pomodori) usano stime CREA per la parte edibile, con fonte nella scheda. Una porzione stimata rimane riconoscibile anche quando entra in una ricetta. La fonte OFF può contenere valori calcolati senza indicazione della stima. I micronutrienti importati da questo file sono separati dai totali. Le lacune restano visibili. **Porzione e confronto** mostra i dati per porzione, quando stimabile, e per 100 kcal nello stato indicato. Non si converte un peso secco in cotto senza resa. Prezzi per 100 g/ml, porzione e 20 g di proteine vengono dagli scontrini confrontabili della sola cucina. La Spesa conserva il confronto per 30 g.

Le [stime di praticità](lib/dispensa/food_profile.ex) partono da 10 e sottraggono dieci volte la media ponderata delle difficoltà normalizzate. L’anticipo pesa il doppio degli altri fattori. I tempi sono ipotesi per il confronto, da verificare sulla confezione. Praticità e saturi incidono leggermente sulla scelta degli acquisti e a parità di punteggio nella scoperta. Il piano continua a considerare i totali dei pasti e i vincoli personali. La prima ricetta preferita di turno ha più peso per conservare la rotazione nel catalogo ampliato. NOVA e presenza di additivi non determinano esclusioni o penalità.

Le ricette conteggiate sono modelli con un ruolo compatibile, prima dei filtri personali. Se hai confermato un piano, la scheda confronta la porzione con gli obiettivi della giornata e il limite di sale.

Per riprodurre la selezione con i file originali in una cartella di lavoro esterna, usare un percorso nuovo per `righe`. `--check` confronta il risultato con il catalogo incluso, `--audit` produce solo il resoconto e `--write` rigenera il file.

```sh
uv run scripts/off_valutati.py "$csv" "$parquet" "$righe"
MIX_ENV=test mix run --no-start scripts/promote_valutati.exs "$righe" "$report" --check
MIX_ENV=test mix run --no-start scripts/verify_off.exs "$prove" --valutati
```

Nel lotto del **26 dicembre 2026** ([dettaglio e casi esclusi](docs/RIESAME_SPESAVEG.md)) sono state aggiunte **+4.738 schede verificate** (totale `priv/`: `16.273 → 21.011`): `+61` schede SpesaVeg con tabella letta e verificata visivamente su foto OFF in [spesaveg_photos.json](priv/discovery/spesaveg_photos.json) (incluse 4 con limiti `<` espliciti), `+27` schede SpesaVeg con tabella Carrefour `qualita == "ok"`, `+13` falsi positivi di parola chiave/categoria e `+24` dal Parquet mondiale OFF in [spesaveg_confermati.json](priv/products/spesaveg_confermati.json) (`102 → 227`), **`+382`** schede SpesaVeg recuperate dall'API mondiale live di Open Food Facts (`365` con pasto reale) in [spesaveg_live.json](priv/products/spesaveg_live.json), **`+718`** schede Carrefour (`572` con pasto reale) in [carrefour_recuperati.json](priv/products/carrefour_recuperati.json), **`+65`** schede Carrefour con limiti `<` espliciti (`limits`, `estimated: true`, `46` con pasto reale) in [carrefour_limiti.json](priv/products/carrefour_limiti.json), **`+1.560`** schede Carrefour revisionate con note trasparenti (`reviewed_off: true`, `1.146` con pasto reale) in [carrefour_estesi.json](priv/products/carrefour_estesi.json), **`+137`** schede Carrefour su peso sgocciolato (`weight_basis: "drained"`, `103` con pasto reale) in [carrefour_sgocciolati.json](priv/products/carrefour_sgocciolati.json), **`+91`** schede OFF (`66` con pasto reale) in [off_recuperati.json](priv/products/off_recuperati.json), **`+1.615`** schede OFF revisionate con note trasparenti (inclusi `+175` aggiornati dal Parquet mondiale) in [off_estesi.json](priv/products/off_estesi.json) e **`+45`** schede OFF recuperate via OCR locale da foto nutrizionale (`32` con pasto reale) in [off_foto_recuperati.json](priv/products/off_foto_recuperati.json) che superano integralmente `Barcode.classify == "compatible"` (o dichiarazione vegana esplicita sulla scheda Carrefour), assenza di ingredienti/allergeni animali e `MenuForms.barriers == []`. La sostituzione della tabella con una lettura verificata su foto azzera i vecchi `data_quality_errors_tags` di OFF in [archive_photos.ex](lib/dispensa/discovery/archive_photos.ex), e i limiti originali `<` vengono mostrati nella scheda prodotto in [product_parts.ex](lib/dispensa_web/product_parts.ex).

### Archivio consultabile

In **Prodotti → Archivio** ci sono 12.563 schede di prodotti venduti in Italia, da cercare per nome, marca, ingrediente o codice. Sono riferimenti da verificare: possono avere dati incompleti o discordanti, anche sull’origine vegetale. Ogni risultato indica se il prodotto è **In catalogo**, **Tra i tuoi prodotti** o **Da completare**. Nei primi due casi si apre la scheda disponibile. Per completare una bozza e salvarla tra i propri prodotti occorrono l’unità (100 g o 100 ml) e i quattro valori di base, mentre il formato della confezione è facoltativo.

Con **Negozio** puoi limitare la ricerca a una catena senza cambiare i preferiti. Per esempio, scegliendo **MD** trovi 84 schede con il negozio, di cui 5 riconosciute dal marchio, e una con la dicitura **solo marchio, negozio da verificare**. In quest’ultimo caso la bozza lascia «Altro negozio» finché non scegli tu. Il numero in **Impostazioni → Dove fai la spesa** conta i prodotti già in catalogo, escludendo le schede disponibili soltanto nell’archivio.

Il catalogo comprende **10.489 codici dell’archivio**: 457 erano già presenti e [10.032 provengono dalla selezione offline](priv/products/off_auto.json). Per MD i prodotti in catalogo sono 135, compreso l’hummus NOA disponibile anche da Coop. Le 2.074 schede rimaste fuori sono consultabili e completabili come prodotti personali.

Il 24 dicembre 2026 una [seconda lettura](docs/MENU.md#seconda-lettura-delle-schede-escluse) ha recuperato **4.056 delle 7.072 schede** escluse fino a quel momento, senza cambiare quelle già presenti: 151 per i menù e 3.905 per uso manuale. La sera stessa la [scritta «vegano» sulla confezione](docs/MENU.md#la-scritta-vegano-vale-anche-per-i-menù) è diventata una prova sufficiente anche per i menù: 183 prodotti già in catalogo sono passati dall’uso manuale alle proposte. Dopo che il proprietario ha riletto l’elenco dei prodotti ancora fuori se ne sono aggiunti [altri 938, tutti per uso manuale](docs/MENU.md#scelte-del-proprietario): acqua, sale, caffè, tè, tisane, birra, vino, marmellate, frutta, frutta secca e spezie. Il 25 dicembre [altri 500 prodotti](docs/MENU.md#grammi-dedotti-e-piatti-pronti-nei-menù) sono passati ai menù: gnocchi, piadine, burger, gelati e dolci, e i prodotti la cui unità mancante si legge in grammi. Fra le 938 scelte del proprietario, per 494 i valori mancavano in tutto o in parte e sono una stima dalle tabelle CREA e USDA, dichiarata sulla scheda. Caffè, tè e tisane si registrano in millilitri di bevanda pronta. La [prova storica](docs/MENU.md#verifica-dellarchivio-open-food-facts) trovava 3.919 prodotti con almeno un piatto e 6.572 per uso manuale nel perimetro di allora.

### Come un prodotto entra nei menù

Il 25 dicembre 2026 la [verifica su tutte le schede](docs/COPERTURA_MENU.md) ha confrontato il catalogo precedente e la selezione aggiuntiva. Per ogni prodotto misura se si può ottenere un pasto con la spesa in almeno una delle quattro occasioni. Il [secondo controllo con SpesaVeg e categorie OFF](docs/REVISIONE_CATALOGO.md) comprende altre 200 schede e ripete la prova sui prodotti precedenti. Il [CSV aggiornato dei prodotti da rivedere](docs/catalogo-da-rivedere.csv) riporta motivo, prossimo controllo, ingredienti e categorie disponibili. La colonna U è libera per i commenti.

Il [controllo successivo](docs/RECUPERO_SPESAVEG.md) distingue sfoglie secche, sfoglie fresche, cannelloni da farcire e piatti pronti. La zucca può entrare in una vellutata o nella farcia delle lasagne. Il tortino alla banana e cacao usa dosi diverse a colazione e a merenda e scala gli ingredienti insieme. Per l’eritritolo puro sono ammessi i carboidrati dichiarati con energia esplicitamente pari a zero quando i dati concordano. Il pianificatore controlla anche gli abbinamenti delle ricette dinamiche di pranzo e cena, mantenendo le ricette dedicate nelle ricerche esplicite per ingrediente. Il [CSV da rivedere](docs/catalogo-da-rivedere.csv) contiene soltanto le schede rimaste senza pasto.

Il [riesame degli 850 codici SpesaVeg](docs/spesaveg-riesame.csv) aggiorna lo stato dei singoli EAN dopo il controllo delle foto e dei conflitti. L’[elenco delle decisioni aperte](docs/spesaveg-da-decidere.csv) ha una colonna libera per le indicazioni su destinazione e resa. I file precedenti conservano la situazione alla data dei rispettivi controlli.

**Dolci** raggruppa i prodotti dolciari in Prodotti e In casa. Una fetta di dolce da forno si può chiedere a colazione, a merenda o a fine pranzo e cena. Il dessert resta parte dello stesso pasto, compreso nei totali, nella spesa e nelle scorte. Un preparato da cuocere richiede una ricetta adatta. Per i sostituti vegetali, il controllo incrocia denominazione, ingredienti, dichiarazione vegana e categorie della stessa scheda. Un nome come «al prosciutto crudo» può descrivere un affettato vegetale. Un ingrediente animale esplicito continua a escluderlo.

- **Idoneità.** Al caricamento, [MenuForms](lib/dispensa/menu_forms.ex) rilegge le schede distribuite con l’app. Controlla ingredienti, riscontri vegani, unità, valori nutrizionali e cottura. Conserva gli identificativi e i file originali. I prodotti personali e le voci da confermare sullo scontrino restano separati. Una catena sconosciuta permette la ricerca libera. Se scegli «solo questi negozi», resta valido il filtro.
- **Impiego.** Una forma riconoscibile permette di proporre il prodotto nelle tecniche adatte. Le [preparazioni](lib/dispensa/dynamic_recipes/preparations.ex) includono, per esempio, il burger con ketchup e la piadina con olive. Le [colazioni e gli spuntini](lib/dispensa/breakfasts.ex) comprendono succo con frutta a guscio, banana con cioccolato e una piccola porzione di patatine con edamame. L’[affettato British Style](https://it.openfoodfacts.org/product/4056489496298) resta una farcitura anche con 0 g di proteine.
- **Scelta e frequenza.** Il piano confronta i totali della giornata e della settimana e considera tempo, negozi, voti, varietà e scorte. Un piccolo svantaggio nel punteggio per patatine, bibite e caramelle ne riduce la preferenza a parità di condizioni. La frequenza dipende dal confronto fra le alternative disponibili. Si possono chiedere esplicitamente le sostituzioni compatibili.
- **Quantità.** Si pesa la parte da usare, per esempio la miscela della zuppa a secco e le olive sgocciolate. Se manca la resa, la Spesa indica quanto serve in peso utilizzabile. Il formato di vendita resta separato quando comprende liquido o scarto. Nei multipack si usano pezzi interi se il formato lo permette. Condimenti e guarnizioni si dosano a parte. Le stime di tempo distinguono lavoro attivo e attesa, compreso l’ammollo. Segui sempre le istruzioni della confezione.

**Esempi di preparazione** dalle [etichette verificate](docs/FONTI_RICETTE.md#verifiche-del-24-dicembre-2026):

- [Falafel Vemondo](https://it.openfoodfacts.org/product/4056289451893): da cuocere, fino a 150 g nel piatto. Se Lidl è fra i negozi preferiti e restano almeno sei pranzi o cene da comporre, possono avere la precedenza anche senza voto. Contano prima le scorte di falafel e le tue preferenze. Il peso della vaschetta nella foto è tagliato.
- [Mini Cake Vemondo](https://it.openfoodfacts.org/product/4335619023314): a colazione con una bevanda vegetale. Una porzione da 75 g, 12 minuti inclusi 10 in padella. Per questi e per i falafel si vede il marchio vegan ma manca la lista completa.
- [Le zuppe Cottintavola](https://it.openfoodfacts.org/product/8015944006423): La Super con quinoa, lenticchie e piselli, 350 g da scaldare. Il [minestrone senza patate Tigros](https://it.openfoodfacts.org/product/8030582509570) deve invece bollire per almeno 3 minuti.
- [Gazpacho Euroverde](https://it.openfoodfacts.org/product/8055118488006): freddo, con legumi e, se serve, pane o friselle. Si usano 100 o 150 g perché i 300 g della confezione apportano 5,4 g di sale. Il sale è un limite morbido: un giorno può superare il riferimento, pesa di più la media della settimana. Conta solo i valori disponibili, quindi il totale reale può essere maggiore.
- [Patate, zucchine e cipolla rossa di Tropea Gias](https://it.openfoodfacts.org/product/8017104008537): contorno surgelato da 450 g, con dosi di 150, 225 o 300 g. La confezione indica 5 minuti in padella. L’intero piatto può richiedere più tempo.
- [Tramezzini con tofu, zucchine e pomodori](https://world.openfoodfacts.org/product/20968588/tramezzini-con-tofu-zucchine-e-pomodori-vemondo): una confezione intera da 150 g, da servire fredda e consumare in giornata dopo l’apertura. La scheda riporta gli ingredienti letti sul retro, inclusi frumento, avena, soia e senape. Le possibili tracce sono indicate a parte.

La selezione confronta la scheda con la fonte per codice OFF. Un ingrediente che OFF non sa interpretare può essere compatibile con una dichiarazione vegana e un’analisi concorde. Un ingrediente animale effettivo blocca l’ammissione. Per il minestrone Tigros la foto chiarisce che il latte è tra le possibili tracce. Per [Soya Classic Vemondo](https://it.openfoodfacts.org/product/4056489466581) la ricetta fotografata non elenca latte, ma resta visibile l’avviso sugli allergeni di OFF. Per escludere un prodotto dai tuoi menù scegli **1 · Mai**.

**Quando mancano dati sulla scheda:**

- **Ingredienti.** Delle 10.032 schede selezionate, 6.865 hanno la lista. Per 1.225 c’è un marchio specifico (VEGANOK, V-Label Vegan, The Vegan Society o ICEA Bio Vegan) senza lista completa. Per le altre 1.942 la prova è il nome di un singolo vegetale, la dicitura vegana nel nome o sulla foto della confezione, oppure una marca interamente vegana, sempre insieme alla dichiarazione vegana su quel codice: la scheda avvisa che la lista manca. Delle schede con il solo marchio o la sola scritta, 674 possono entrare nei menù solo se il piano non indica ingredienti da evitare. **Ingredienti e fonti** segnala le liste mancanti. Restano le liste in lingua originale; le esclusioni riconoscono anche alcuni termini stranieri e distinguono frumento e grano saraceno.
- **Unità.** In 2.446 schede l’app segnala **Unità dedotta**. Se una porzione usa un’unità diversa dalla confezione, il suo peso non viene convertito. Quando la base è ricavata dal tipo di prodotto e dalla confezione, la scheda lo indica come stima.
- **Identità e confezione.** 1.299 schede non hanno una marca, 4.450 non hanno un formato utilizzabile e 127 hanno soltanto un codice di pagina OFF, ricercabile ma non valido per la scansione. Tra queste ultime c’è il muesli BIO Jordans. Per le nocciole MD senza nome si usa l’unico ingrediente trascritto. Frutta e semi con guscio, buccia o nocciolo non hanno formato, perché il peso della confezione comprende la parte che si scarta. Lo stesso vale per olive, legumi e verdure in acqua, aceto o olio quando l’etichetta non dà il peso sgocciolato. Codici distinti conservano voti e scorte separati anche a parità di nome, marca e formato.

**Come si pesa e si prepara.** La pasta fresca si pesa come si presenta nella confezione. Per farro, orzo in chicchi e legumi secchi le dosi sono a secco. Per ceci e fagioli secchi interi il menù prevede l’ammollo dalla sera prima e la [cottura completa in acqua nuova](docs/FONTI_RICETTE.md#verifiche-del-24-dicembre-2026). Con un limite di tempo questi legumi restano fuori dalla pianificazione automatica. Le patate già cotte si scaldano; per le [patate grigliate al rosmarino MD](https://world.openfoodfacts.org/product/8019730014906/patate-grigliate-al-rosmarino-surgelate-pronti-al-vol) la fonte indica che sono surgelate. Segui le istruzioni della confezione per portarle a completa cottura.

Per i legumi in scatola si usano i **grammi sgocciolati**. Una lattina da 400 g di borlotti Gustato vale 240 g per scorte e pasti. Se manca la resa, la spesa indica quanti grammi servono e lascia vuoto il numero delle confezioni. Verifica i valori per 100 g sgocciolati sull’etichetta. Per l’avocado Hass, sul pane a colazione o nell’insalata di ceci, pesa solo la **polpa**. In **Oggi** trovi la base del peso sia in **Quantità** sia nella ricetta. Se modifichi un piatto a mano, **Come si fa** conserva gli avvisi di cottura dei prodotti anche quando mancano i passaggi.

Fonti del 22 dicembre 2026: [contributori Open Food Facts](https://world.openfoodfacts.org/data) e [SpesaVeg](https://spesaveg.com/), [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Le indicazioni dei negozi possono essere datate. L’estratto distribuito con Dispensa è una copia statica.

## Importazione privata

Dal **+**, in **Scontrino, foto o codice a barre**, si può aprire un file `dispensa.review.v1` fino a 512 KiB, leggere uno scontrino o fotografare un ripiano. Il testo si può sempre correggere a mano. I dati del file sono descrittivi. Nessun identificativo di origine viene risolto e nessun URL del documento viene aperto. Una bozza resta nella LiveView e si perde uscendo dalla pagina.

- **Collega al catalogo** cerca nel catalogo installato, nelle schede dinamiche e in quelle personali. Propone prima il codice, poi le abbreviazioni salvate per quel negozio e infine le corrispondenze per nome, marca e formato. L’utente verifica la variante. Una nuova scheda compilata a mano resta personale.
  In **Collega al catalogo** e **Rivedi i prodotti** puoi filtrare le righe per stato. **Casi dubbi** include anche i prodotti **Da identificare**. Tocca **Tutti** per tornare all’elenco completo. Cambiare filtro lascia invariati i collegamenti e le scorte.
- **Registra la spesa** salva nella cucina autenticata le righe con i relativi sconti in centesimi. Il totale deve coincidere. Negozio e data possono restare sconosciuti. Non cambia la giacenza.
- **Aggiorna le scorte** mostra prima, variazione e dopo. Per un archivio storico o un ripiano si inserisce il totale attuale. Per un nuovo acquisto con numero di confezioni noto è possibile aggiungere la quantità comprata. Il numero di contenitori visibili non si somma alla spesa. Per i pacchi aperti e i pesi non confrontabili inserire la quantità utile. L’annullamento sottrae la variazione, se ancora possibile.

Lo storico, le abbreviazioni e i movimenti sono nel documento privato già versionato. L’impronta del documento viene verificata nella singola cucina. Una rilettura identica non ricarica una spesa già registrata. Per documenti simili occorre controllare le sovrapposizioni. Un conflitto di versione riapre la verifica. Nessuna importazione cambia i menù.

**Dai tuoi scontrini** compare in **Ingredienti e fonti** quando uno scontrino registrato ha un negozio e una riga collegata alla scheda. Vale anche per gli acquisti passati. Il negozio si aggiunge solo nella tua cucina e conta nei filtri, nei prossimi menù e nella lista della spesa. Puoi collegare una scheda cercando tra tutti i negozi. «Ricorda l’abbreviazione» serve separatamente a riconoscere il testo della riga la prossima volta.

Dispensa [rilegge i collegamenti](lib/dispensa/imports/receipt_stores.ex) senza cambiare scorte o storico. Le correzioni valgono alla lettura successiva. Le anteprime, le righe per altri, quelle di sola spesa e le foto dei ripiani da sole non aggiungono negozi. Gli alimenti di base restano disponibili ovunque.

### Prodotti da identificare

In **Scontrino, foto o codice a barre**, «Ricerca online dei prodotti mancanti» è una preferenza privata, disattivata all’inizio. Dopo averla attivata una volta si applica agli scontrini successivi. La puoi disattivare nella stessa schermata. Scegli il supermercato se non viene riconosciuto.

- Dispensa cerca prima nel catalogo e nelle associazioni confermate per quel negozio. «Ricorda questa scelta» è disponibile anche quando scegli la variante tra le quantità. Il salvataggio in blocco conserva soltanto le scelte spuntate che confermi nelle scorte. Un conflitto interrompe il salvataggio. Restano separati i diversi negozi e gli account.
- Le **Schede da completare** del negozio sono ricercabili per nome, marca e codice già prima della verifica nutrizionale. «Registra la spesa e collega» salva la riga e il collegamento privato anche se mancano peso o valori. «Ricorda» riusa l’associazione nello stesso supermercato. Per una spesa già registrata basta «Collega allo scontrino».
- Alla riapertura della pagina, una scheda con lo stesso codice a barre o la stessa fonte univoca di un prodotto senza codice completa i collegamenti precedenti. Si può anche completarla con l’etichetta. Somiglianze di nome e formato richiedono conferma. Nessuna quantità viene caricata e i dati mancanti restano fuori dai calcoli. Anche in **Prodotti** le schede con l’etichetta da controllare stanno in un elenco a parte.
- **Rivedi** mostra le righe rimaste senza corrispondenza. Il confronto include le bozze SpesaVeg in attesa di verifica e i formati ancora da completare in `priv/discovery/drafts.json`. Le schede ricavate dai siti di catene e produttori, tra cui Lidl e Garden Gourmet, sono curate nei file di catalogo con le fonti e gli eventuali dati stimati.
- A ricerca attiva, nella pagina di anteprima Dispensa interroga anche Open Food Facts per nome. Servono un totale valido e un negozio riconosciuto. La ricerca automatica invia il supermercato e fino a quattro parole selezionate fra termini alimentari e nomi o marchi pubblici. Foto, prezzi, dati dell’account e righe complete restano esclusi. Le voci già collegate o escluse vengono saltate. Se una sigla è indecifrabile puoi scrivere il nome completo e inviare le parole mostrate con il pulsante di ricerca. Le richieste sono distanziate di almeno 6,5 secondi per istanza. Dopo una risposta HTTP 429 le ricerche per nome si fermano per cinque minuti.
- I risultati online devono riportare la catena. Un codice a barre valido permette il confronto per GTIN. Se Open Food Facts usa un identificativo numerico di pagina più lungo (15–24 cifre), la bozza privata conserva solo il link alla fonte. I normali controlli sui codici a barre rimangono invariati. Si confrontano nome, marca e formato quando indicato. Apri una bozza e correggi gli eventuali dati mancanti prima di salvare la scheda privata. La ricerca da sola lascia invariati catalogo comune, storico e scorte.
- **Solo scontrino** permette di riconoscere e ricordare un acquisto anche quando una fonte segnala ingredienti di origine animale. In questi casi i dati disponibili sono consultabili in **Formato, valori e fonti**. Il collegamento resta escluso da scorte e menu. L’inserimento manuale resta libero.
- La scheda del pane pita Lidl distingue gli ingredienti dalle possibili tracce di latte e uova indicate nella [foto dell’etichetta](https://images.openfoodfacts.org/images/products/475/064/000/0000001000000/front_it.14.full.jpg). Per gli scontrini il formato indicativo è 160 g per pezzo. I valori per 100 g provengono dalla [tabella fotografata](https://images.openfoodfacts.org/images/products/475/064/000/0000001000000/nutrition_it.12.full.jpg).
- In caso di dubbi, apri **Controlla il codice della confezione**. Puoi digitare il codice o leggerlo da una foto sui dispositivi che supportano BarcodeDetector. La foto è elaborata sul dispositivo. Quando premi **Cerca codice**, se manca nel catalogo, solo il codice viene cercato su Open Food Facts. In assenza di risposta si può completare la scheda a mano.

### Lettura delle foto

Per gli scontrini includi nel ritaglio anche la data di acquisto, che può trovarsi in alto o dopo il totale. Controllala nell’anteprima. Se manca o ci sono date discordanti, puoi inserirla nel riepilogo prima di registrare la spesa oppure aggiungerla in seguito su uno scontrino già registrato senza data. Dalla stessa pagina è anche possibile visualizzare e rimuovere le abbreviazioni salvate per supermercato. Le letture successive non correggono automaticamente lo storico.

Il browser ritaglia, ruota e ricodifica in JPEG. Prima di inviare, escludere indirizzi, dati di pagamento e tessere. Il server accetta ritagli fino a 2 MB e 1800 pixel per lato. Il Dockerfile include `libjpeg-turbo-progs`, `imagemagick-6.q16`, `tesseract-ocr`, `tesseract-ocr-ita`, `zbar-tools` e `util-linux`. L’OCR locale può confondere cifre o marchi. Per i ripiani fotografare anche i singoli codici. Le immagini temporanee vengono eliminate dopo la lettura.

Su richiesta esplicita, dopo il tentativo locale, si può rileggere lo stesso ritaglio con OpenAI. Il server verifica che il file coincida e rimuove i metadati. Ogni tentativo usa il budget comune con la chat, con una risposta limitata a 4096 token. Il consenso vale per quel tentativo. Se occorre verificare il costo preventivo, il ritaglio viene incluso anche nella richiesta di conteggio. Le risposte strutturate vengono ricontrollate dal parser dello scontrino o del ripiano.

### Preparazioni e costi

In **Impostazioni → Preparazioni e avanzi** si pesano ingredienti e resa. Confermare la preparazione scarica una volta gli ingredienti disponibili. Per registrare un pasto personale si usa il preparato nel diario. Il prelievo diretto, utile ad esempio per un ospite, riguarda solo le scorte.

Le stime di costo usano i prezzi netti di formati confermati negli scontrini e segnalano i dati mancanti. Il budget settimanale fa parte del piano, è facoltativo e orientativo. Se c’è, il motore considera il costo delle confezioni da acquistare rispetto a quello che resta.

Menù e spesa tengono conto di una scadenza quando il saldo e l’unità corrispondono a un solo movimento attivo con data confermata. La scorta copre i pasti fino a quella data inclusa. Per i pasti successivi la lista prevede un nuovo acquisto e l’elenco dei piatti fatti con le scorte esclude quella scorta. In caso di movimenti multipli o saldo cambiato la data resta incerta. Il calcolo lascia invariata la giacenza.

## Account e dati

Il proprietario accede con la password esistente e lascia vuoto il campo nome utente. Continua a usare il documento `home` e trova la gestione degli inviti in **Impostazioni → Inviti**. Gli inviti scadono dopo sette giorni, valgono per una sola registrazione e si possono revocare prima dell'uso. Il proprietario comunica il codice fuori dall'app. Chi lo riceve apre `/registrati`, sceglie nome utente e password e comincia dalla propria consulenza. Non c'è recupero automatico via email. Il server ricava la cucina dalla sessione e conserva voti, scorte, diario, misurazioni e conversazione separatamente dal catalogo pubblico e dalle altre cucine.

La stima è per adulti da 19 a 64 anni senza esigenze cliniche. Per gravidanza, allattamento, disturbi alimentari, allergie o situazioni che richiedono un parere professionale si inseriscono a mano i valori concordati con un professionista abilitato. Il servizio non valuta la sicurezza per le allergie. Prima di aprirlo a un pubblico più ampio occorre rivedere con professionisti qualificati metodo, ambito di utilizzo, informative, privacy e gestione dei dati.

[Wellness](lib/dispensa/wellness.ex) stima il dispendio a riposo con [Mifflin–St Jeor](https://pubmed.ncbi.nlm.nih.gov/2305711/) e applica un fattore di attività complessiva da 1,4 a 2,0. Non aggiunge una seconda volta le calorie degli allenamenti. Il primo piano resta entro il 10% da questa stima e sempre entro il 15% dal mantenimento. Le proteine partono da 1 a 1,6 g/kg, i grassi da circa il 30%, i carboidrati coprono l'energia restante. Dopo quattro settimane la correzione usa il consumo misurato con peso e diario. Sono limiti prudenziali dell'app, senza validazione clinica individuale. Riferimenti per l'attività e i nutrienti sono [EFSA](https://www.efsa.europa.eu/sites/default/files/2017_09_DRVs_summary_report.pdf), [NIH ODS](https://ods.od.nih.gov/factsheets/ExerciseAndAthleticPerformance-HealthProfessional/) e [OMS](https://www.who.int/news-room/fact-sheets/detail/sodium-reduction).

Un dato assente su un'etichetta resta sconosciuto. Il conteggio esclude il sale aggiunto a mano e gli altri ingredienti non registrati. Le rilevazioni di peso, fame ed energia sono facoltative.

## Intelligenza artificiale

L'AI serve per la consulenza, per **Inventa un piatto**, i vocali, la rilettura delle foto, le stime dei cibi richieste con un tocco e, di notte, per collocare i prodotti nuovi. Menù, spesa, scorte e le tre scelte di **Oggi** non la usano. Senza chiave l'app funziona per intero con il piano compilato a mano.

| Che cosa | Modello predefinito | Che cosa parte |
|---|---|---|
| Consulenza | `gpt-6.3-astra` | La conversazione, età, altezza, peso, attività, il piano in uso, l’andamento del peso, le medie dei pasti segnati e i voti ai prodotti. Serve il consenso, chiesto prima del primo messaggio. |
| Inventa un piatto | `gpt-6.2-sol` | I messaggi, gli obiettivi del piano, i pasti dei giorni vicini, le scorte, i gusti, quelli di **I tuoi gusti** che valgono a quel pasto e gli strumenti che hai detto di non avere. Le risposte a **Com’è venuto?** no. Serve un consenso a parte, chiesto prima del primo messaggio. |
| Vocali | `gpt-transcribe` | L’audio, poi scartato. Si può correggere il testo prima di inviarlo. |
| Foto di scontrini e ripiani | `gpt-5.4-mini` | Il ritaglio, solo su richiesta. |
| Stima fuori menù | `gpt-5.4-mini` | Solo su richiesta. Dal pulsante sotto il testo parte l’intera frase, da quello accanto a un cibo sconosciuto solo le parole di quella voce. |
| Prodotti e abbinamenti nuovi | `gpt-5.4-mini` | Solo etichette pubbliche. Parte con il consenso e il budget del proprietario, se c’è qualcosa di nuovo da giudicare. |

### Inventa un piatto

Da ogni pasto ancora da mangiare si apre una chat breve. A colazione e a merenda le idee sono dolci, salate o proteiche e usano solo prodotti adatti a quel pasto. La merenda può essere un dolce per dopo cena. Prima chiede **quanto tempo hai**: 5, 15 o 30 minuti, oppure senza limite. La risposta vale per quella conversazione, non cambia il tempo del pasto e si corregge dal pulsante con l’orologio. La prima risposta porta sempre tre piatti: a pranzo e a cena uno goloso, uno da assemblare, uno cucinato. Poi si corregge a parole. **Scelgo questo** mette il piatto nel pasto, fissato, e si può annullare. Il piatto diventa una ricetta personale con i suoi passaggi: si ritrova nella ricerca e si vota. Con «Spesso» o «Preferito», o se lo hai salvato per un altro pasto, entra anche nei menù della settimana, nei pasti per cui è nato, con dosi adattate alla giornata. Un pranzo vale anche per la cena. Per toglierlo basta un voto più basso. I menù già composti cambiano solo con **Rifai la settimana**. Non entrano da soli i piatti composti a mano, né quelli con prodotti personali.

- [Invention](lib/dispensa/invention.ex) decide i prodotti che il modello può usare, al massimo 240. Prima vengono quelli in casa, quelli nominati nei messaggi, i prodotti votati «Spesso» o «Preferito» e la linea Vemondo. I posti rimasti sono divisi fra proteine e legumi, verdure, basi, piatti pronti e tocchi: prima un prodotto per ogni famiglia presente nei negozi scelti, poi altri tipi, poi altre marche. Le marche cambiano da un pasto all’altro, così anche i prodotti meno comuni hanno il loro turno. Un ingrediente nominato si cerca in tutti i negozi, salvo con **Solo questi negozi**. Valgono sempre i voti e i cibi da evitare. Con **Solo quello che ho in casa** restano le scorte.
- Il tempo sceglie anche i prodotti. Fino a 15 minuti la verdura da comprare è solo già pronta: insalata in busta, grigliata, cotta, surgelata, in barattolo. Con più tempo viene prima quella fresca di stagione, e quella pronta resta possibile. La verdura fresca che è in casa c’è sempre, ma con poco tempo il modello la usa solo se la chiedi o se non c’è altro.
- **Salva per un altro pasto** tiene un piatto tra le ricette della cucina, anche dopo avere eliminato la conversazione, al massimo 60. I piatti salvati si aprono dalla pagina e sono il primo elenco di **Scegli un altro piatto**, nei pasti per cui sono nati. Tra i salvati ci sono anche i piatti composti dall’app che hai tenuto con **Salva per dopo**. Sceglierli non usa l’AI e non richiede il consenso. Un piatto con un prodotto escluso, che chiede uno strumento che non hai, o con qualcosa che manca quando vuoi solo le scorte, non compare in quell’elenco.
- Un prodotto inserito a mano può entrare solo se è in casa, ha gli ingredienti scritti e nessuno risulta animale.
- **Inventa un piatto** indica al modello quando il peso si riferisce alla polpa o al prodotto sgocciolato. Controlla le porzioni intere, le dosi di gazpacho e grattugiato e il limite dei falafel Vemondo, anche se la risposta ripete un ingrediente. Per i prodotti con cottura obbligatoria scarta le idee «da assemblare» e quelle con tempi incompatibili. La scheda mostra le istruzioni dell’etichetta anche se il modello le omette.
- Calorie, proteine e «da comprare» vengono da etichette e scorte, mai dal modello. Un piatto con un prodotto fuori elenco o una parola di origine animale viene scartato, quindi una risposta può averne meno di tre.
- L’obiettivo è quello che resta della giornata, diviso tra i pasti ancora da fare.
- La scheda indica gli avanzi da finire presto. Una confezione aperta e non finita negli ultimi due giorni è tra i primi suggerimenti della chat seguente. Per i Mini Cake vale il limite in etichetta di 24 ore dall’apertura. I menù già composti non cambiano per questo.
- La conversazione vale per un pasto: aprirla per un altro ne comincia una nuova.

### Dati e costi

Consulenza e **Inventa un piatto** restano nella tabella `consultations`, una riga ciascuna per cucina, finché non le elimini. Non finiscono nei log. Le richieste usano `store: false`. Si applicano i [controlli di conservazione di OpenAI](https://developers.openai.com/api/docs/guides/your-data). I dati sono nel database della VPS, accessibile a chi amministra il server.

Per abilitare l'AI utilizzare una chiave dedicata da [API Platform](https://platform.openai.com/api-keys). Il proprietario può inserirla in **Impostazioni → Intelligenza artificiale**, riconfermando la propria password. La chiave viene cifrata con Phoenix.Token usando il segreto del server e salvata in PostgreSQL. Non viene mostrata di nuovo. La rotazione di `SECRET_KEY_BASE` invalida sessioni e chiave cifrata. In alternativa impostare `OPENAI_API_KEY` su Dokku. Questa impostazione ha priorità e nasconde la configurazione da interfaccia. Rimuovere la chiave salvata prima di passare a una variabile d'ambiente per evitare che torni in uso alla successiva rimozione della variabile. Per revocare una chiave, intervenire anche sul progetto OpenAI.

Il progetto finanzia le richieste. Ogni account, proprietario incluso, dispone di **10 USD complessivi** condivisi tra testo, trascrizioni e lettura delle foto. Il sistema precedente conservava solo il numero dei tentativi giornalieri. Il budget non si rinnova e rimane associato all’account anche se si elimina la conversazione, si cambia dispositivo o si sostituisce la chiave. Il residuo appare nelle impostazioni. Quando è insufficiente, la compilazione manuale rimane disponibile. Restano i limiti giornalieri UTC di 24 richieste tra messaggi e foto e 6 vocali per persona, con un totale di 200 e 40. I tentativi falliti contano nei limiti giornalieri.

Il server prenota il costo massimo disponibile in PostgreSQL prima di inviare la richiesta. Il blocco sulla riga dell’account dura solo per la transazione. Per ogni messaggio ad Astra, [il conteggio preventivo](https://developers.openai.com/api/docs/guides/token-counting) invia a OpenAI gli stessi input, istruzioni, schema e livello di ragionamento della generazione. Dispensa ammette fino a 32.768 token in ingresso e riserva fino a 8.192 in uscita, ragionamento incluso. Alle [tariffe standard di Astra](https://developers.openai.com/api/docs/models/gpt-6.3-astra) (8 e 40 USD per milione di token rispettivamente) il massimo è 0,589824 USD per richiesta. La [cache](https://developers.openai.com/api/docs/guides/prompt-caching) è in modalità esplicita senza punti di scrittura. Per le foto il conteggio preventivo serve solo se il residuo non copre l’intera finestra.

Se il conteggio fallisce o la richiesta supera i limiti, la generazione non parte. Il conguaglio usa i token comunicati da OpenAI, inclusi quelli in cache, anche per risposte incomplete. Un rifiuto HTTP esplicito prima della generazione libera la prenotazione. Un’interruzione, un timeout o dati di utilizzo mancanti possono trattenere l’intero importo prenotato. Per i vocali si conta la durata verificata arrotondata al secondo superiore.

Il limite vale per Dispensa e per le [tariffe standard configurate](lib/dispensa/ai_pricing.ex). Verificarle prima di cambiare modello o in caso di variazioni di listino. Modelli privi di tariffa vengono bloccati. Gli importi sono registrati in miliardesimi di dollaro e non includono imposte, sconti di contratto o chiamate esterne all’app. Controllare anche il saldo del progetto OpenAI.

- `OPENAI_INTERVIEW_MODEL` predefinito `gpt-6.3-astra`, con `reasoning.effort: high`. Il server chiama [Responses](https://developers.openai.com/api/docs/guides/structured-outputs) con schema rigoroso e al massimo gli ultimi 40 messaggi. [Consultation](lib/dispensa/consultation.ex) ricontrolla ogni risposta: numeri, ambito e regola vegana non dipendono dal modello.
- `OPENAI_DISH_MODEL` predefinito `gpt-6.2-sol`, con `reasoning.effort: medium`, scelto dopo un confronto alla cieca. Stessi limiti di token della consulenza, alle [tariffe di Sol](https://developers.openai.com/api/docs/models/gpt-6.2-sol) (2 e 10 USD per milione): al massimo 0,147456 USD a risposta. Nelle prove una risposta con tre piatti è costata circa 0,05 USD.
- `OPENAI_MODEL` predefinito `gpt-5.4-mini`, per foto, stime e prodotti nuovi. Le tariffe ammesse sono separate per funzione.
- `OPENAI_TRANSCRIBE_MODEL` predefinito `gpt-transcribe`. La voce richiede HTTPS, permesso microfono, MediaRecorder e OfflineAudioContext. Il browser converte la registrazione in WAV PCM mono a 16 kHz e 16 bit. Il server verifica intestazione e numero di campioni (massimo 60 secondi, 1.920.044 byte inclusa l’intestazione) prima della trascrizione tramite [Audio](https://developers.openai.com/api/docs/guides/speech-to-text).

I test simulano entrambe le API senza effettuare chiamate a pagamento. Per la verifica reale dopo il collegamento, inviare un messaggio di prova privo di dati personali, trascrivere un breve vocale ed eliminare la conversazione.

## Avvio locale

Il [Dockerfile](Dockerfile) usa Elixir 1.18.4 e Erlang/OTP 27.3.4.1. Servono PostgreSQL, Hex e Rebar. Gli asset provengono dalle dipendenze Phoenix, senza Node.js.

Imposta `DATABASE_URL` e `TEST_DATABASE_URL` su due database locali distinti, rispettivamente `dispensa_dev` e `dispensa_test`. Il ruolo deve poterli creare se mancano ed eseguire le migrazioni. Scegli una `DISPENSA_PASSWORD` locale.

```sh
mix setup
mix test
mix phx.server
```

Apri [localhost:4000](http://localhost:4000). Gli obiettivi giornalieri sono modificabili. Il pianificatore cerca di avvicinarsi alla media settimanale senza garantirne la corrispondenza esatta.

## Pubblicare un aggiornamento

Produzione: [Dispensa](https://dispensa.html5.it). Dal ramo `master` basta eseguire:

```sh
git push origin master
```

Il [workflow di GitHub Actions](https://github.com/silvadanilo/dispensa/actions/workflows/dokku-deploy.yml) controlla la formattazione e avvia l’intera suite di `mix test` in quattro partizioni parallele. Ogni runner avvia PostgreSQL 18 mentre prepara Elixir. Una nuova revisione della stessa pull request annulla l’esecuzione precedente.

Le partizioni sono bilanciate con [i tempi misurati dei file di test](scripts/test_partition_times.json), bilanciando prima i moduli sincroni e ciascun gruppo ExUnit, poi distribuendo i moduli asincroni indipendenti per uniformare il carico totale. Lo [script](scripts/test_partitions.py) assegna sempre tutti i file `*_test.exs` una sola volta, inclusi quelli nuovi, ai quali attribuisce inizialmente una stima di un secondo. Per aggiornare queste stime dopo una modifica importante alla suite, esegui questi comandi con il database locale di test.

```sh
mix test --seed 0 --trace --formatter ExUnit.CLIFormatter --formatter Dispensa.PartitionTimings > /tmp/dispensa-test-timings.log
python3 scripts/test_partitions.py record /tmp/dispensa-test-timings.log
```

Il formatter di test registra il tempo di ciascun modulo, comprese le operazioni di `setup_all` e di pulizia. La CI pubblica gli stessi tempi nei log di ogni runner. Ogni runner esegue al massimo quattro moduli concorrenti per limitare la contesa durante la generazione dei menù. Il controllo della distribuzione del gazpacho conserva dodici settimane a budget di produzione e ha un timeout specifico di 120 secondi. La misurazione seriale costituisce una stima del carico dei singoli file, mentre la durata in CI dipende anche dal parallelismo e dal runner. Il 26 dicembre 2026 la suite locale (`--seed 0 --slowest 30`, Elixir 1.19.4, OTP 27.3.4, PostgreSQL 17.7) è passata da 428,6 secondi su `c53c590` (1.226 test) a 336,5 secondi (1.227 test), senza errori in entrambe le esecuzioni. Le misure di ogni file dopo l'ottimizzazione costituiscono la base delle stime delle quattro partizioni. Dopo l’integrazione di `c9f04aa` sono state aggiornate anche le stime dei test delle sostituzioni, delle scorte, delle proposte e dei menù.

I test delle regole usano fixture limitate quando l'insieme dei prodotti non è rilevante. I controlli di copertura, qualità dei menù, archivi e integrazione continuano a usare il catalogo reale.

I test LiveView di **Oggi**, **Scopri**, **Spesa** e del caricamento in blocco degli scontrini usano una [fixture autenticata isolata](test/support/kitchens.ex) con account sintetico e indirizzo di accesso distinti per ogni test. Con `Sandbox.start_owner!(Repo, shared: false)`, LiveViewTest e i suoi task accedono alla transazione del test tramite il tracciamento dei processi chiamanti. La cache delle scoperte dinamiche resta disabilitata nei test.

Il 26 dicembre 2026, partendo da `d4a1a6c`, i 102 test di questi quattro moduli sono passati da 99,4 a 58,5 secondi in locale (quattro scheduler, seed 0, `--max-cases 4`, Elixir 1.19.4, PostgreSQL 17.7), senza errori in entrambe le esecuzioni.

La stessa fixture viene usata anche per Navigazione, Dispensa, Gusti, Piano, Preparazione, Ispirami, Scaffale, Andamento e prove dei piatti. Le impostazioni del motore e i trasporti simulati dell’AI sono isolati per test e propagati ai suoi processi chiamanti tramite [TestOptions](test/support/test_options.ex). In assenza di un trasporto simulato, una richiesta AI fallisce localmente. I moduli che condividono la cucina proprietaria o il registro dei consumi AI appartengono al gruppo `owner_ai`, seriale al proprio interno e concorrente con gli altri moduli ([ExUnit 1.18.4](https://hexdocs.pm/ex_unit/1.18.4/ExUnit.Case.html#module-options)). I moduli che modificano il catalogo comune, le cache globali, le credenziali d’ambiente o altre configurazioni globali restano sincroni. Il pool PostgreSQL di test segue il parallelismo predefinito di ExUnit, fino a 32 connessioni, per evitare attese per il checkout delle transazioni.

Il 26 dicembre 2026, sul catalogo ampliato di `b15a6b5`, gli stessi 89 test dei nove moduli LiveView appena convertiti e di `SchemesTest` sono passati da 58,8 a 24,7 secondi (quattro scheduler, seed 0, `--max-cases 4`, Elixir 1.18.4, OTP 27.3.4, PostgreSQL 17.7). Entrambe le esecuzioni sono riuscite. Sul branch aggiornato a `5fe1a27`, i moduli completamente sincroni sono scesi da 36 a 15. Altri 11 appartengono al gruppo `owner_ai`. L’intera suite locale ha completato 1.274 test in 300,4 secondi, senza errori (`--seed 1741`, otto moduli concorrenti). Le durate effettive su GitHub dipendono anche dalle risorse del runner e dalla composizione delle partizioni.

I test del foglio delle proposte **Scopri** che verificano navigazione, assenza di risultati, mancanza di voti e risposte tardive usano [Mimic](https://hexdocs.pm/mimic/2.3.1/Mimic.html), dipendenza esclusiva dei test. I mock di `Discover.find/8` e `Offers.find/7` sono privati, autorizzati per il processo della LiveView e propagati ai suoi task. I dieci test di integrazione del flusso e i test di dominio continuano a usare le ricerche reali, verificando regole, scelta del pasto, scorte, isolamento della cucina e conflitti. La prova della risposta tardiva trattiene il risultato fino alla chiusura del foglio.

Il 26 dicembre 2026, partendo da `725883a`, i 14 test del foglio delle proposte sono passati da 43,6 a 34,7 secondi in esecuzione seriale (`--seed 0 --trace`, quattro scheduler, Elixir 1.18.4, OTP 27.3.4 e PostgreSQL 17.7), senza errori in entrambe le esecuzioni. Le stime dei due file nelle partizioni CI provengono da questa misurazione. I 73 test mirati di Scopri, Discover e Offers eseguiti insieme sono riusciti. La suite completa (`--seed 1741`, otto moduli concorrenti) ha completato 1.274 test in 381,8 secondi, senza errori, rispetto ai 300,4 secondi della precedente esecuzione. Al termine erano attivi altri due processi Erlang sulla macchina. Un controllo separato sui 50 test sincroni di `WeekLiveTest`, `AmazonTest` e `ProductsLiveTest` ha misurato 29,45 secondi con i mock inattivi e 28,26 secondi dopo la loro attivazione, senza errori. La variazione della durata complessiva resta da verificare in CI.

I test di caricamento in blocco degli scontrini usano una fotografia isolata con le cinque schede sintetiche della prova. L’abbinamento, la lettura delle quantità, la persistenza e i controlli di versione usano il codice reale. Le prove del foglio dei piatti di **Oggi** sono in un modulo dedicato e, insieme ai 20 test di stato della pagina contrassegnati con `:curated_catalog`, usano una fotografia dei prodotti senza il flag `archive` (678 schede su 21.005 al 26 dicembre 2026). I test specifici dei prodotti importati, della ricerca manuale estesa, delle sostituzioni e della copertura del catalogo conservano l’archivio. I mock di `Discovery.current/0` e `Discovery.snapshot/0` sono privati e propagati alla LiveView. In **Spesa**, due test simulano `Swaps.suggestion/5` per controllare la risposta negativa e la ricerca dopo una modifica da un altro dispositivo, mentre il salvataggio della sostituzione è reale.

Il 26 dicembre 2026, partendo da `6aa0faa` sul master `93ad73b`, gli stessi 89 test di Oggi, Spesa e caricamento in blocco sono passati da 122,9 a 39,0 secondi (−68%, `--seed 0 --trace`, quattro scheduler, Elixir 1.18.4, OTP 27.3.4, PostgreSQL 17.7). Entrambe le esecuzioni hanno avuto zero errori. Le stime dei quattro file interessati sono state aggiornate dalla misurazione seriale. Dopo l’allineamento a `659e934`, i 155 test mirati concorrenti sono riusciti in 29,2 secondi (`--seed 0 --max-cases 4`) e la suite completa ha terminato 1.293 test in 292,8 secondi senza errori (`--seed 1741`, otto moduli concorrenti).

Il workflow di produzione [n. 259](https://github.com/silvadanilo/dispensa/actions/runs/51948807030) ha eseguito 1.293 test senza errori. Il tempo sommato delle quattro partizioni è sceso da 599,6 a 441,6 secondi rispetto al [workflow n. 254](https://github.com/silvadanilo/dispensa/actions/runs/51946312955). La partizione più lenta ha richiesto 160,1 secondi, contro 162,1.

La traccia seriale completa del 26 dicembre 2026 su `8e5001b` (1.293 test, 452,5 secondi, Elixir 1.18.4, OTP 27.3.4, PostgreSQL 17.7) ha mostrato che l’assegnazione precedente concentrava 138,2 secondi di lavoro misurato nella prima partizione e solo 91,1–124,3 nelle altre. I casi di Invenzione, Scopri e delle ricerche estese dei menù sono distribuiti in più moduli. I test puri di Invenzione possono essere eseguiti indipendentemente dal gruppo `owner_ai`. I test dei piatti salvati usano i prodotti curati e gli eventuali prodotti d’archivio della dispensa quando non devono verificare la copertura del catalogo. Le due verifiche esistenziali dei nomi alternativi si fermano al primo seme utile, mentre tutti i 30 casi di rifiuto restano verificati.

Le nuove stime partono dalla traccia completa seriale. I moduli modificati sono stati misurati di nuovo con il formatter. Nel secondo passaggio i due moduli di controllo invariati, `MenuTest` e `SweetsTest`, hanno impiegato circa il 35% in più, quindi le durate di quel passaggio sono state riportate alla scala della traccia iniziale. Scopri è stato misurato separatamente in condizioni comparabili. I 115 file sono assegnati una sola volta e i quattro carichi seriali stimati sono compresi tra 109,61 e 109,76 secondi. La suite completa concorrente (`--seed 1741`, otto moduli) ha eseguito 1.293 test in 304,2 secondi, senza errori, con 115 misure e tutti i test contabilizzati dal formatter. Il precedente tempo locale concorrente era 292,8 secondi. Il beneficio sul percorso critico della CI va misurato dopo la pubblicazione.

Sul master `e7b3dda` il [workflow successivo](https://github.com/silvadanilo/dispensa/actions/runs/51959829434) ha eseguito 1.308 test senza errori in 412,4 secondi sommati. La prima partizione ha richiesto 148,4 secondi, le altre 85,2–92,8. Anche nel [workflow precedente](https://github.com/silvadanilo/dispensa/actions/runs/51959546350) la prima partizione era più lenta (146,8 secondi), mentre le altre richiedevano 78,4–83,4. La prima prova di CI ha usato `--first-capacity 0.65` per attribuire alla prima partizione meno lavoro, considerando anche la preparazione aggiuntiva del runner. Il [workflow della PR n. 47](https://github.com/silvadanilo/dispensa/actions/runs/51969648631) ha completato 1.308 test senza errori, in 67,7 / 101,7 / 92,6 / 94,9 secondi. La prova con capacità relativa `0.8` ha richiesto 87,9 / 83,3 / 90,5 / 157,1 secondi nel [primo tentativo](https://github.com/silvadanilo/dispensa/actions/runs/51970120184/attempts/1) e 114,8 / 78,3 / 132,9 / 111,3 nel [secondo tentativo dello stesso commit](https://github.com/silvadanilo/dispensa/actions/runs/51970120184/attempts/2), sempre senza errori. La configurazione di CI torna a `0.65`, che ha prodotto il percorso critico migliore nelle misure finora disponibili. Il valore predefinito dello script resta uguale per tutti i runner.

I test delle regole condividono una cucina sintetica immutabile e sono distribuiti fra stato, menù e ricerche. Le verifiche di neutralità delle regole inattive, di isolamento e della precedenza del falafel usano il catalogo curato. Le verifiche che dipendono dalle alternative reali, come l’ordine dei piatti con tofu, conservano il catalogo completo. I test delle preferenze sui dolci usano il catalogo curato quando controllano lo spostamento e il riempimento di un pasto. Frequenza, classificazione e novità dei menù mantengono il catalogo completo. Le idee sono divise fra casi di dominio, integrazione nei menù e alternative delle verdure. Le due verifiche esistenziali condividono i semi già esaminati e tutte le 30 verifiche di rifiuto restano attive. Il test LiveView della scelta tardiva di una proposta di colazione usa un mock privato di `Offers.find/7` e controlla la persistenza reale del pasto segnato da un altro dispositivo. Anche le prove UI dei voti usano il catalogo curato. La misurazione seriale di riferimento su `bb53b13` ha completato 118 casi in 93,8 secondi. Sommando le misure dei moduli riusciti dopo le modifiche, comprese le prove Rules ripetute separatamente, gli stessi casi pesano 75,3 secondi (−19,6%): Rules 25,05 → 16,22, dolci 18,33 → 13,04, Ideas 16,70 → 16,09 e Oggi 14,68 → 11,96. La suite completa seriale del 26 dicembre 2026 (Elixir 1.18.4, OTP 27.3.4, PostgreSQL 17.7) ha terminato 1.308 test senza errori in 556,9 secondi. I nuovi pesi provengono direttamente dai 122 file della traccia completa, inclusi `setup_all` e pulizia. I carichi seriali previsti sono 99,27 / 152,47 / 152,52 / 152,55 secondi con la capacità relativa di 0,65 per il primo runner.

Un ulteriore passaggio sui test della PR n. 47 divide `MenuTest` fra qualità della settimana, voti ai prodotti e voti alle ricette, mantenendo tutte le 20 prove. La ricerca delle alternative del pranzo viene riusata. Il catalogo curato è usato nei controlli circoscritti sui voti ai prodotti, sugli orari e sugli strumenti dei piatti inventati, nella seconda serie di colazioni di Scopri e nei test della pagina Gusti. La prova della distribuzione delle spiegazioni conserva il catalogo precedente, mentre quelle sui menù e sulla varietà continuano a usare il catalogo completo. Il test di una proposta rifiutata in Gusti simula con Mimic l’elenco iniziale delle offerte, mantenendo la ricerca reale della proposta e la persistenza della regola. Gli undici esempi di quantità acquistate in Happened usano cinque schede effettivamente selezionate sul catalogo completo. Gli altri test del riconoscimento restano sull’intero catalogo.

Il 26 dicembre 2026 la prova seriale dei 60 casi coinvolti, compreso `MenuFormsTest` come controllo immutato, ha impiegato 106,1 secondi prima delle modifiche e 103,5 dopo il primo passaggio, sempre senza errori. Il controllo è passato da 11,23 a 14,15 secondi. Gusti è passato da 15,30 a 3,21 secondi, e Invenzione AI nei menù da 16,81 a 12,38. Dopo il ripristino del catalogo della prova di spiegazioni, i cinque casi di Scopri hanno impiegato 19,42 secondi (20,07 prima, con controllo da 11,23 a 12,97). Happened è sceso da 14,11 a 7,81 secondi in due esecuzioni dei 44 test con controllo (12,97 e 10,04 secondi), e il caso delle quantità da 4,67 secondi a 3,4 millisecondi. I pesi aggiornati dei soli moduli modificati derivano dai rapporti delle misure seriali prima e dopo, normalizzati con `MenuFormsTest` per mantenere la scala della traccia completa. Per 124 file, i quattro carichi stimati sono 93,34 / 143,41 / 143,40 / 143,40 secondi.

I test di Scopri usano `reuse: false` quando verificano l’ordinamento, le ragioni, le esclusioni e la scelta della proposta, come fa il foglio della LiveView. La ricerca del secondo piatto è mantenuta nelle prove che la riguardano, incluso il comportamento predefinito di `Discover.find/8`. Le ricerche identiche nella stessa cucina sintetica sono condivise come risultati immutabili. Nei test LiveView di Scopri che verificano una proposta, l’elenco iniziale delle offerte è simulato con Mimic; la ricerca reale, i controlli di scelta e la persistenza restano effettivi. Le prove sul vero elenco delle offerte non sono state modificate. I casi UI di diario dei piatti, dispensa, invenzione e registrazione usano il catalogo curato quando non verificano il riconoscimento su prodotti importati. Happened riusa fixture mirate per quantità, giorni e sostituzioni di prodotti già scelti, conservando i controlli di riconoscimento sull’intero catalogo.

Il 26 dicembre 2026 la stessa selezione di 139 test è passata da 85,97 a 44,76 secondi nella misurazione seriale con PostgreSQL (−47,9%). `MenuFormsTest`, il controllo immutato, è passato da 8,60 a 8,90 secondi. Insieme alle 15 prove aggiuntive di abitudini e regole, tutti i 154 casi sono riusciti. Settimana e Impostazioni isolano i rispettivi test di modifica del catalogo comune e di consenso proprietario. Otto casi di Settimana e quattro di Impostazioni usano cucine sintetiche isolate e sono eseguibili in parallelo. Il controllo di consenso rimane nel gruppo `owner_ai`, mentre il caso di catalogo comune rimane sincrono. I 30 test mirati includono il controllo immutato e hanno terminato senza errori prima e dopo. Il tempo dei test sincroni di questa selezione è passato da 10,4 a 2,8 secondi. I pesi aggiornati normalizzati sulla stessa scala portano i 126 file a un carico complessivo stimato di 461,93 secondi (523,55 prima), con 82,29 / 126,54 / 126,55 / 126,55 sui quattro runner. La stima del modulo RulesSearch, anch’esso aggiornato per evitare la ricerca degli avanzi, resta invariata in assenza di una nuova misura seriale accoppiata.

La CI conserva separatamente le dipendenze compilate e la compilazione di Dispensa. La chiave comprende piattaforma, versioni di Erlang ed Elixir, `mix.exs`, `mix.lock` e configurazione. Se cambiano solo il progetto o la configurazione, la CI può recuperare le dipendenze della stessa piattaforma con le stesse versioni e lo stesso lockfile. Mix verifica il lockfile e ricompila i moduli interessati dalle modifiche. A cache vuota ricostruisce tutto.

Su push o merge verso `master`, dopo il successo delle quattro partizioni, GitHub invia il commit verificato a Dokku e controlla che `/health` risponda `ok` via HTTPS. I push che modificano solo `README.md`, `AGENTS.md` o file Markdown in `docs/` saltano il workflow. Le pull request verso `master` eseguono sempre i controlli. Per correggere una versione già pubblicata, crea un commit di revert e fai push normalmente.

La sessione che fa il push deve avere solo accesso in scrittura a GitHub. La chiave privata è nel secret Actions `DOKKU_SSH_PRIVATE_KEY`. Sulla VPS la riga `github-actions-dispensa` in `/home/dokku/.ssh/authorized_keys` limita la chiave al comando `git-receive-pack 'dispensa'`. La chiave pubblica del server è in [`.github/dokku_known_hosts`](.github/dokku_known_hosts).

## Primo deploy su una nuova VPS

Predisponi un dominio con DNS verso la VPS, accesso Git via SSH e i plugin [Postgres](https://github.com/dokku/dokku-postgres) e [Let's Encrypt](https://github.com/dokku/dokku-letsencrypt). Usa nomi liberi per la nuova app `dispensa` e il nuovo servizio isolato `dispensa-db`. Il collegamento imposta `DATABASE_URL` e il database contiene anche le tabelle Oban.

Nella shell della VPS imposta `PHX_HOST` al solo dominio, `DISPENSA_PASSWORD` a una password casuale di almeno 16 byte e `OFF_CONTACT` a un contatto pubblico per Open Food Facts. Carica i segreti da un gestore di credenziali. Il comando genera `SECRET_KEY_BASE` una sola volta, con almeno 64 byte.

```sh
dokku apps:create dispensa
dokku builder:set dispensa selected dockerfile
dokku git:set dispensa deploy-branch master
dokku domains:set dispensa "${PHX_HOST:?}"
dokku postgres:create dispensa-db
dokku postgres:link dispensa-db dispensa
dokku config:set --no-restart dispensa \
  PHX_HOST="$PHX_HOST" OFF_CONTACT="${OFF_CONTACT:?}" \
  DISPENSA_PASSWORD="${DISPENSA_PASSWORD:?}" \
  SECRET_KEY_BASE="$(openssl rand -hex 64)" >/dev/null
dokku ports:set dispensa http:80:5000
```

Dal clone locale, con `DOKKU_HOST` impostato all'host SSH della VPS, invia la revisione da distribuire.

```sh
git remote add dokku "dokku@${DOKKU_HOST:?}:dispensa"
git push dokku HEAD:master
```

Il [Dockerfile](Dockerfile) richiede BuildKit. La cache locale del builder riusa la compilazione di Dispensa quando le versioni di Elixir ed Erlang, le dipendenze e la configurazione coincidono. Mix controlla i sorgenti e le risorse esterne anche durante un revert.

Dokku esegue `/app/bin/migrate` in predeploy tramite [app.json](app.json). Il processo web avvia `/app/bin/server`. Dokku verifica `/health` (incluso controllo connessione PostgreSQL) prima di inviare traffico al nuovo container. I valori predefiniti sono `PORT=5000` e `POOL_SIZE=10`.

Dopo il primo push abilita HTTPS sulla VPS. Imposta `ACME_EMAIL` per il certificato e verifica che sia previsto il rinnovo automatico.

```sh
dokku letsencrypt:set dispensa email "${ACME_EMAIL:?}"
dokku letsencrypt:enable dispensa
dokku ports:report dispensa
```

Il proxy deve inoltrare HTTPS sulla porta interna 5000, con `X-Forwarded-Proto` e WebSocket su `/live`. In produzione la sessione richiede HTTPS. Se usi il proxy di Cloudflare, attivalo solo dopo aver verificato il certificato sulla VPS e imposta SSL/TLS su `Full (strict)`.

## Verifica dopo il deploy

```sh
curl -fsS "https://${PHX_HOST:?}/health"
curl -sS -D - -o /dev/null "https://$PHX_HOST/"
```

1. Verifica che `/health` restituisca `ok` e che `/` senza sessione reindirizzi a `/login`.
2. Accedi, modifica una quantità in dispensa e ricarica la pagina. La modifica deve persistere. Ripristina la quantità precedente.
3. Nei browser compatibili aggiungi la PWA alla schermata Home (sono incluse icone PNG 192/512/maskable e `apple-touch-icon` 180×180). L’interfaccia segue automaticamente il tema chiaro o scuro di sistema (`prefers-color-scheme`) e mantiene giorno e pasto nell’URL (`?giorno=` e `?pasto=`). LiveView richiede una connessione al server anche dopo l'installazione. Le modifiche offline non vengono sincronizzate.

## Catalogo e codici a barre

**Valutazioni offline di Sol (25 dicembre 2026).** Le [stime per prodotto](priv/sol/) sono separate dal catalogo e dai voti personali. Partono dalle schede condivise con ingredienti non vuoti e valori numerici di kcal, proteine, carboidrati e grassi, incluse le schede stimate e quelle a uso manuale. I giudizi su gusto, nutrizione, salute, tempi e porzioni sono ipotesi. Le [istruzioni v1](scripts/sol_v1.txt) definiscono campi e scale. Nessuna chiamata al modello quando si prepara il menù. La stima aiuta a scegliere tra confezioni equivalenti, senza rendere idoneo un prodotto escluso. Le stime a bassa confidenza o con dati cambiati non vengono usate.

Per i componenti del piatto, le colazioni, gli spuntini e i cambi singoli, il [confronto](lib/dispensa/equivalents.ex) pesa appetibilità 40%, praticità 25%, salute 20% e nutrizione 15%. Nelle ricette dinamiche pesa potenziale 35%, salute 20%, nutrizione 20%, versatilità 15% e praticità 10%. Il totale originale dell'esportazione resta disponibile per confronti.

Per esaminare le varianti, `MIX_ENV=test mix run --no-start scripts/verify_equivalents.exs tmp/varianti.json` esporta i ruoli culinari idonei del catalogo condiviso con i due punteggi. Lo stesso prodotto può avere più ruoli. I gruppi sono definiti da ruolo, variante, unità e base di peso. Il file non contiene scorte, voti o prezzi personali. Per una ricetta specifica si applicano anche i vincoli del piatto e del piano.

Da questa cartella, `python3 scripts/sol.py check` controlla copertura, identificativi, impronte, schema e intervalli. `python3 scripts/sol.py export > valutazioni.json` produce, a copertura completa, un indice `products` per ID con i singoli voti, il totale (50% invitante, 30% adatto, 20% praticità) e i valori per 100 g/ml, per 100 kcal e per porzione sulla stessa base di peso, senza stimare la resa in cottura. I dati assenti rimangono `null`, come il rapporto per 100 kcal a energia nulla.

Per riprendere, `python3 scripts/sol.py prepare` stampa i soli numeri di lotto da valutare e prepara in `tmp/sol/` gruppi fino a 50 schede. Per ciascun numero N, fornire al sottoagente `openai/gpt-6.2-sol` le istruzioni v1 e il file `tmp/sol/NNNN.txt` corrispondente; `python3 scripts/sol.py save N` legge le righe dalla tastiera o da un file via stdin e salva il lotto intero senza sovrascrivere risultati diversi. Conservare in Git i JSON in `priv/sol/`, non i file temporanei. Una modifica agli input rilevanti invalida solo la scheda interessata; cambiare istruzioni o modello invalida l'intera serie per l'esportazione. Gli script non chiamano servizi esterni.

[Prodotti originari](priv/catalog.json), [schede per negozio](priv/products/) e [ricette](priv/recipes.json) sono inclusi nella release. Al 26 dicembre 2026 il catalogo incluso ha 21.005 schede, di cui 17.589 idonee con almeno un ruolo culinario secondo [Bands](lib/dispensa/bands.ex). Trentatré sono voci generiche di frutta e verdura fresca, con valori [CREA](https://www.alimentinutrizione.it/). È parziale, contiene anche stime e non rileva la disponibilità nei punti vendita. Confronta ingredienti e valori per 100 g o 100 ml con la confezione. Il controllo automatico degli ingredienti non certifica l'idoneità vegana né esclude allergeni.

I JSON restano la fonte versionata. Durante `mix release`, dopo l’assemblaggio, [Catalog](lib/dispensa/catalog.ex) applica le regole di [MenuForms](lib/dispensa/menu_forms.ex), comprime le schede in formato ETF e verifica che la decodifica restituisca gli stessi dati. Nella cartella privata della release scrive `catalog.etf` e cinque indici pubblici separati per classificazione, ingredienti, idoneità, equivalenze e ricerca. Ogni indice viene caricato al primo uso con decodifica sicura. Con il deploy attuale questo passaggio avviene nella build Docker su Dokku. In sviluppo e nei test, in assenza dei file generati, gli indici vengono costruiti dai JSON con le stesse regole.

Gli indici delle ricette e delle idee conservano gli identificativi e recuperano le schede dal catalogo condiviso. I piatti per funzione conservano i dati per scegliere il prodotto e la dose. Le cache delle scoperte registrano solo le schede aggiunte o modificate rispetto ai prodotti inclusi. A ogni aggiornamento si riparte dai prodotti della release, così un’associazione a un negozio ritirata dalla fonte non resta nella cache. Gli arricchimenti personali si applicano solo nella cucina dell’utente.

In **Oggi** la prima risposta mostra il pasto e le porzioni. Le alternative per lo scorrimento arrivano alla connessione della LiveView. [Pieces](lib/dispensa/pieces.ex) raggruppa una volta i prodotti per fascia e ruolo e calcola le porzioni solo per le proposte selezionate. Tornando a un pasto nella stessa giornata, la pagina riusa le liste iniziali finché restano invariati la versione della cucina, il catalogo, gli abbinamenti e il filtro delle scorte. Le liste restano nella singola LiveView. Dopo una sostituzione si ricontrollano le compatibilità con gli altri ingredienti.

In **Prodotti** la [ricerca](lib/dispensa/finder_index.ex) restringe i candidati usando coppie di byte del testo normalizzato e controlla poi parole, plurali e codici. Include le schede modificate nella singola cucina. Mantiene il totale esatto e mostra 30 risultati alla volta. Le notifiche di aggiornamento a catalogo invariato evitano di ricalcolare le pagine che dipendono solo dai prodotti.

Per misurare la memoria degli indici esegui `MIX_ENV=test mix run --no-start scripts/measure_catalog.exs` in un processo nuovo. Lo [script](scripts/measure_catalog.exs) usa una cucina sintetica e i dati inclusi nella release. Dopo ogni fase stampa il totale cumulativo di `:persistent_term` nella macchina virtuale, che rappresenta solo una parte della memoria del container. Non richiede connessioni al database o a servizi esterni.

Per confrontare la navigazione esegui `MIX_ENV=test mix run scripts/measure_performance.exs` a suite ferma, con il database locale `dispensa_test` migrato e senza documenti. Lo [script](scripts/measure_performance.exs) usa una transazione annullata a fine prova, una cucina sintetica e la cache delle scoperte attiva. Misura l’apertura HTTP più connessione LiveView senza rete né browser, la memoria del processo prima e dopo una raccolta forzata fuori dal tempo misurato e tre composizioni di 28 pasti con le impostazioni di test. Per confrontare i rami mantieni uguali i dati, il numero di scheduler e le versioni.

Dalla console del nodo, `Dispensa.Performance.snapshot()` restituisce il minuto in corso e gli ultimi 60 intervalli in memoria. Le [metriche](lib/dispensa/performance.ex) includono conteggio, media e massimo in millisecondi per pagina e operazione, memoria BEAM, memoria di `:persistent_term`, LiveView connesse osservate dal collettore (più schede possono appartenere allo stesso utente) e CPU del container su cgroup v2 (100% per core, `nil` se assente). Si azzerano al riavvio. Non conservano testi delle ricerche, parametri SQL o identificativi degli utenti. Solo su richiesta, `Dispensa.Performance.caches()` stima le dimensioni delle principali cache senza deduplicare i termini condivisi e `Dispensa.Performance.documents()` legge da PostgreSQL numero, byte complessivi e dimensione massima dei documenti cucina, esclusi indici e altri dati.

Per ripetere la selezione dell’[archivio](#archivio-open-food-facts), esegui localmente `mix run --no-start scripts/promote_off.exs /percorso/examples.jsonl`. Serve l’estratto originale del 22 dicembre con `barcode` e `raw` per ogni codice. Senza opzioni stampa i conteggi. `--audit tmp/esiti.jsonl` salva un esito per codice con i campi mancanti nella fonte e le eventuali letture della confezione. `--check` confronta il risultato con il catalogo generato e `--write` lo sostituisce, fermandosi se scomparirebbero identificativi già presenti. La procedura usa solo file locali, senza accesso alle cucine. Sul server basta il catalogo incluso nella release.

La ricerca di un codice sconosciuto in **Prodotti** invia il codice a [Open Food Facts](https://world.openfoodfacts.org/) e presenta una bozza personale da confermare. Per i candidati pubblici la ricerca salva automaticamente le schede idonee. `OFF_CONTACT` compare nello `User-Agent` delle richieste. Se il servizio è irraggiungibile, resta disponibile l'inserimento manuale.

Dati delle ricerche per codice a barre © contributori di Open Food Facts, distribuiti con licenza [Open Database License (ODbL) 1.0](https://opendatacommons.org/licenses/odbl/1-0/).

## Ricerca periodica

In produzione Oban esegue la ricerca nella coda dedicata `discovery` con concorrenza 1. Basta il processo web su Dokku. In sviluppo e nei test le scansioni sono disattivate. Il calendario è in [config/config.exs](config/config.exs) e usa UTC.

Solo in produzione, Oban controlla ogni 10 secondi i lavori programmati e quelli da ritentare nelle code `catalog` e `discovery` di Dispensa. Le richieste immediate usano le notifiche PostgreSQL. Se una notifica va persa, il lavoro può attendere il controllo successivo. Il calendario delle scansioni resta invariato.

| Quando | Operazione |
| --- | --- |
| All’avvio | Accoda i controlli mancanti o non recenti. |
| Ogni giorno alle 03:13 | Confronta il [CSV SpesaVeg](https://spesaveg.com/api/data/products.csv) e la [sitemap](https://spesaveg.com/sitemap.xml). Controlla fino a otto pagine supplementari e raggruppa le segnalazioni per codice a barre. |
| Ogni minuto | Verifica fino a otto codici su Open Food Facts. Le richieste sono sequenziali e distanziate di almeno sei secondi. Quando mancano sale o fibre su una scheda con codice già noto, riserva una richiesta al recupero dei valori e usa anche gli eventuali posti liberi. La scheda deve coincidere per codice, unità, calorie e macro. Le letture fotografiche dell’archivio restano escluse dall’integrazione automatica. Una limitazione del servizio interrompe il gruppo e sospende le richieste automatiche per cinque minuti. Una scheda incompleta torna idonea dopo 30 giorni. |
| Alle 03:43, 11:43 e 19:43 | Legge la mappa del sito KoRo Italia e fino a otto pagine alla volta a rotazione. |
| Ogni giorno alle 04:23 | Dà un ruolo ai prodotti nuovi con un nome insolito e giudica gli abbinamenti dei tipi mai visti. Senza consenso o budget del proprietario non parte. |
| Lunedì alle 04:53, solo se abilitata | [Ricerca Amazon](lib/dispensa/discovery/amazon.ex): una ricerca pubblica a rotazione e fino a quattro schede tramite [Anakin Zero Touch](https://anakin.io/docs/integrations/ai-agents/zero-touch). |

La scansione Amazon è disattivata per impostazione predefinita. Con `DISPENSA_AMAZON_SCAN=1` il limite è di cinque richieste per installazione a settimana, anche dopo un riavvio. Si alternano sette ricerche Amazon.it e due Fresh. Il servizio senza chiave può essere indisponibile o non restituire offerte. I controlli conclusi prima di un’interruzione vengono conservati. Le ricerche usano termini prestabiliti; obiettivi, voti e scorte restano in Dispensa.

Le schede incomplete compaiono nella ricerca in **Prodotti**, sotto **Etichetta da controllare**. Aprirne una anticipa il controllo tramite Open Food Facts. Se manca un dato si può completare una copia personale. Le bozze non partecipano ai calcoli.

Per le candidature pubbliche con EAN esatto, il verdetto positivo univoco di SpesaVeg (`label` o `ingredients`) è sufficiente per l’idoneità vegana anche senza una lista completa. Restano i controlli su ingredienti animali espliciti, allergeni in conflitto, esiti negativi e scarti già verificati. Le tracce, gli aromi generici e l’E471 da soli non escludono una scheda. Una lista assente resta assente, con una nota per chi deve verificare gli allergeni. Le schede personali rimangono separate.

Servono ancora quattro valori nutrizionali coerenti. Se manca l’unità sia sulla confezione sia sulla porzione, l’importazione pubblica assume 100 g, segnala la stima e lascia il formato vuoto. Unità discordanti restano da chiarire. I millilitri dichiarati si conservano. La verifica automatica non certifica l’etichetta, gli allergeni o la ricetta attuale. Se una fonte fallisce, l’ultima versione valida resta disponibile.

Per cercare la tabella di un singolo EAN pubblico eseguire `python3 scripts/nutrition_lookup.py 8012666009886`. Il [confronto delle fonti](docs/RIESAME_SPESAVEG.md) descrive i CSV facoltativi dei negozi, la ricerca di foto su OFF e l’uso di FoodFactor come indizio. Il comando è separato dagli aggiornamenti notturni e non scrive nel catalogo. Per lavorare su molti EAN, `scripts/nutrition_photos.py` ricava in una sola lettura del Parquet i riferimenti alle foto nutrizionali, scarica le sole immagini necessarie e usa OCR locale macOS con cache per immagine e revisione. Il [flusso di recupero](docs/RIESAME_SPESAVEG.md#ricerca-offline-e-ocr) include il comando per generare l’indice e quello per leggere le foto.

I prodotti nuovi entrano nei menù quando il nome basta a capire che posto hanno nel piatto. Per gli altri, alle 04:23 l’app chiede al modello piccolo un ruolo da un elenco chiuso e un nome di tutti i giorni, poi i giudizi sugli abbinamenti che mancano. Una risposta conta solo se l’etichetta la conferma. Lo stato è in **Impostazioni → Come funziona e che dati usa**, da dove si può avviare anche subito.

I documenti condivisi `catalog.v1.*` in PostgreSQL conservano indice, avanzamento, esiti, ruoli e schede acquisite separatamente dai dati personali. I giudizi aggiunti dopo il rilascio sono nella tabella `pairing_scores`. Nessun dato su preferenze, pasti o scorte viene inviato alle fonti del catalogo. La copertura è parziale. Le schede iniziali riportano il link di origine e una sintesi degli ingredienti. Le precedenti stime restano segnalate dove non sono passati i nuovi controlli. Le schede [Open Food Facts già incluse](priv/products/openfoodfacts.json) usano gli stessi identificativi pubblici dell’importazione periodica.

Il [controllo notturno](lib/dispensa/discovery/spesa_veg.ex) legge prima le pagine mai controllate fra quelle assenti dal CSV, poi le meno recenti. Ogni richiesta di pagina è preceduta da una pausa di un secondo. Il primo errore di rete interrompe il giro. Un URL da solo non certifica un prodotto. Servono un EAN valido e identico, una catena riconosciuta e un esito ammesso nel contenuto della pagina. Il CSV prevale anche in caso di esito dubbio o discordante. Una pagina riletta con esito negativo esce dall’indice. Un errore di lettura conserva l’ultimo dato valido. Se la sitemap è indisponibile o troppo piccola, restano le integrazioni precedenti compatibili con il CSV. Se manca il CSV si può proseguire dalla sitemap solo dopo aver salvato l’elenco dei codici dell’ultimo CSV valido, scarti inclusi. Il controllo aggiorna le candidature. L’ammissione delle schede ai menù richiede ancora la verifica della composizione e delle quantità.

Il [primo confronto offline](docs/REVISIONE_CATALOGO.md) del 25 dicembre ha prodotto il [registro dei codici senza corrispondenza iniziale](docs/spesaveg-mancanti.csv). Il [seguito sugli 850 esiti positivi](docs/spesaveg-recupero.csv) riporta i riscontri dei cataloghi e i pasti verificati, con il prossimo controllo per gli scarti.

**Dove trovi un prodotto.** Per le schede condivise già in catalogo, Dispensa incrocia il codice a barre esatto con l’ultimo indice valido di SpesaVeg. Mantiene i negozi e i link della scheda e aggiunge le altre catene segnalate. Se c’era solo «Altro negozio», lo sostituisce con la prima catena trovata. Le aggiunte ricavate dall’indice seguono gli aggiornamenti della fonte. Una [segnalazione su SpesaVeg](https://spesaveg.com/termini) può essere datata e non garantisce la disponibilità in un punto vendita. Per i prodotti nuovi restano i controlli su Open Food Facts.

**Negozio verificato dal marchio** indica una marca propria riconosciuta nel catalogo o nell’archivio. In **Ingredienti e fonti** la scheda del prodotto rimanda alla pagina della catena. Il [dizionario con le fonti](lib/dispensa/discovery/store_brands.ex) confronta nomi di marca interi e scarta le indicazioni discordanti. Per esempio Vemondo identifica Lidl, mentre «Netto MD» non identifica MD. La verifica riguarda la catena. La disponibilità locale e l’idoneità vegana richiedono controlli distinti.

Il 24 dicembre 2026 i marchi hanno aggiunto un primo negozio a 225 prodotti rispetto al catalogo con SpesaVeg.

**Negozio verificato dal catalogo** indica che il codice, la marca, il nome e il formato della scheda sono compatibili con l’URL della [sitemap Carrefour](https://www.carrefour.it/sitemap_0-product.xml). Il 24 dicembre 2026 il confronto ha verificato 213 schede. Per 126 Carrefour è il primo negozio, per 34 un negozio in più e per 53 una conferma. La scheda in **Ingredienti e fonti** mostra il link e la data del riscontro. Il filtro Carrefour comprende queste schede anche in **Archivio**. L’aggiornamento è [manuale e ripetibile](docs/NEGOZI.md#importare-la-sitemap-carrefour).

**Verificato dai tuoi scontrini** vale solo nella tua cucina. Le indicazioni di SpesaVeg e Open Food Facts sono segnalazioni e continuano a valere per i filtri. Le [21 rilevazioni storiche di Open Prices](docs/NEGOZI.md#open-prices-in-italia) appaiono con la data solo come informazioni aggiuntive, senza effetti sulla lista o sui menù. Per una catena già verificata la scheda omette le segnalazioni più deboli.

L’[indice di partenza](priv/discovery/index.json) contiene 3.352 codici distinti dell’esportazione pubblica di [SpesaVeg](https://spesaveg.com/) del 24 dicembre 2026. L’[importazione](lib/dispensa/discovery/index.ex) accetta solo gli esiti `label` e `ingredients` e scarta le righe discordanti per lo stesso codice. Sul catalogo incluso nella release aggiunge 305 associazioni per 298 prodotti, di cui 280 prima senza negozio. In **Impostazioni → Dove fai la spesa** si possono scegliere anche Decò, Dpiù, Il Gigante, Todis e Tosano. Le nuove insegne richiedono un nome riconosciuto nell’[elenco dei negozi](lib/dispensa/stores.ex). Per riprodurlo usare `Dispensa.Discovery.Index.parse/1` sul CSV e `compact/1` sul risultato. Dati SpesaVeg e dati © contributori di [Open Food Facts](https://world.openfoodfacts.org/data) disponibili ai termini della [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/).
