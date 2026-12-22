# Dispensa

Applicazione privata multiutente su invito. Organizza il menù vegano settimanale in base a obiettivi nutrizionali, voti e tempo di preparazione. Registrare un pasto aggiorna il diario, le scorte e la lista della spesa.

## Proposte vegane e inserimenti manuali

Per tutti gli account, le proposte del pianificatore, le sostituzioni automatiche, i prodotti consigliati e il colloquio seguono la stessa regola vegana. Voti, scorte e preferenze di negozio non possono disattivarla. Le importazioni condivise verificano anche le indicazioni discordanti sul nome del prodotto e sull’origine degli ingredienti. Questi controlli dipendono dai dati disponibili e non certificano la ricetta reale.

In **Scopri → Aggiungi** è possibile salvare qualsiasi alimento nel proprio catalogo, anche senza una lista degli ingredienti o con un avviso di Open Food Facts. Servono ancora i valori di base per calcolare i totali. Le aggiunte personali si possono usare per comporre o modificare un pasto. Rimangono disponibili nel diario, nelle scorte e nella lista della spesa. Non diventano proposte automatiche, neanche con un voto alto. La rigenerazione conserva i pasti fissati e quelli registrati.

## Archivio OFF

In **Scopri → Cerca nell’archivio OFF** puoi cercare per nome, marca, ingrediente o codice. Il filtro del negozio resta attivo. Scegli **Tutti i negozi** per includere anche le schede senza un supermercato noto. L’archivio restituisce 24 risultati per pagina.

Le 12.563 schede sono riferimenti da verificare. Possono avere dati incompleti o discordanti, anche sull’origine vegetale. Controlla ingredienti, allergeni, tracce, preparazione e valori sulla confezione. Se l’EAN esiste già si apre la scheda disponibile. Altrimenti puoi completare la bozza e salvarla per uso personale: occorrono l’unità (100 g o 100 ml) e i quattro valori di base, mentre il formato della confezione è facoltativo. Un identificativo OFF non valido come EAN resta solo un riferimento alla fonte.

La ricerca non modifica la cucina. L’archivio è separato dalle proposte automatiche e dalla ricerca negli scontrini. Per collegare un prodotto nuovo a uno scontrino salva prima la sua scheda personale.

Fonti del 22 dicembre 2026: [contributori Open Food Facts](https://world.openfoodfacts.org/data) e [SpesaVeg](https://spesaveg.com/), [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Le indicazioni dei negozi possono essere datate. L’estratto distribuito con Dispensa è una copia statica.

## Piatti composti dal catalogo

Il pianificatore affianca alle ricette curate piatti che compone dai prodotti del catalogo comune. La generazione avviene sul server di Dispensa, senza chiamate a servizi di ricette o a OpenAI.

| Tempo | Esempi di piatti composti |
|---|---|
| Zero cucina | Yogurt di soia con cereali e frutta, insalata di cereali già cotti o patate e legumi, riso da scaldare con legumi e mais, panino con edamame o hummus, gallette con crema di arachidi e confettura |
| Veloce | Anche pasta con pesto vegano o hummus e pomodorini, panino con burger di soia |
| Con calma | Porridge, tofu strapazzato sul pane, biscotti di avena e banana, mele calde, pasta, riso o patate con legumi, basmati con tofu e salsa di arachidi |

In **Menù → Cambia pasto** puoi chiedere un suggerimento con il tempo che hai a disposizione e, se vuoi, con le sole scorte attuali. Per scegliere direttamente, cerca il nome del piatto o di un ingrediente in **Scegli dalla lista**, che mostra per primi i piatti con più ingredienti già in casa. La dicitura **Dal catalogo** distingue le varianti generate. Apri il dettaglio per vedere prodotti, quantità, tempi e preparazione. La scelta manuale fissa il pasto. Trovi abbinamenti anche tra le idee di **Scopri**.

Un prodotto nuovo può entrare nelle proposte quando nome, ingredienti, unità, stato di preparazione, fonte e valori sono compatibili con una tecnica conosciuta. Per esempio, una bevanda di avena in ml può completare un porridge. La selezione è limitata e la disponibilità in negozio va verificata. Per un cereale già cotto, quando la confezione è poco più piccola della dose iniziale (almeno il 90%), il calcolo parte dalla busta intera. Le porzioni possono poi adattarsi al profilo. L’aggiornamento del catalogo lascia intatti i pasti salvati. Per nuove combinazioni usa **Cambia pasto** o **Rigenera la settimana**.

Per scegliere tra piatti altrettanto adatti, Dispensa tiene conto anche dei voti che hai già dato a preparazioni simili e di ciò che hai registrato negli ultimi 14 giorni. L’effetto è limitato e viene ricalcolato ogni volta: se cambi o togli un voto, sparisce. Il dettaglio è in **Impostazioni → Piatti votati**.

Il voto su un piatto riguarda quella variante. Una stella su un ingrediente lo esclude dalle proposte automatiche. Dispensa toglie i suggerimenti interessati da oggi in avanti e prova a riempire i vuoti della settimana aperta. Conserva gli altri pasti, quelli fissati o registrati e i giorni passati.

Se un prodotto aperto rischia di andare a male, apri la sua scheda e spunta **Usa per intero**. È una scelta della tua cucina, spenta in partenza. Da quel momento il menù settimanale, le sostituzioni, il riequilibrio e i piatti che scegli a mano usano tutta la confezione. Con le sole scorte usano prima quello che resta di quella aperta. I pasti già nel menù non cambiano. La spunta non compare per confezioni troppo grandi per una persona, senza peso noto o per i prodotti personali. [Regole e limiti](docs/CUCINA_CON_LE_SCORTE.md#usa-per-intero).

I valori derivano dai prodotti e dalle quantità selezionate. I tempi sono indicativi. Controlla le stime, le istruzioni e le scadenze delle confezioni, in particolare per gli alimenti da consumare senza cottura. Vedi i [criteri e le prove](docs/RICETTE_DINAMICHE.md), il [piano di sviluppo](docs/PIANO_RICETTE.md) e le [fonti culinarie](docs/FONTI_RICETTE.md).

## Cucina con le scorte

Nella scheda di un prodotto puoi indicare quanto ne hai in confezioni, in pezzi per le confezioni multiple, oppure in grammi o millilitri. Cambiando unità la quantità viene convertita. Dispensa salva sempre il peso e mostra anche le confezioni quando il conto è semplice. Se il peso della confezione non è noto, serve la quantità in grammi o millilitri. Le regole sono in [Packs](lib/dispensa/packs.ex).

Apri **In casa → Cucina con le scorte**. Oppure, per sostituire un piatto, scegli **Menù → Cambia pasto → Solo con quello che ho in casa**. L’anteprima propone una porzione vegana con le scorte registrate. Può usare prodotti di qualsiasi negozio già in casa. L’unico ingrediente dato per disponibile è l’acqua.

1. Scegli giorno e pasto. **Dal menù** usa la settimana tipo e le eccezioni. Puoi cambiare preparazione per quel pasto o indicare **Pronto entro** per limitare anche cottura, riposo e riscaldamento stimati.
2. Se vuoi consumare un ingrediente preciso, selezionalo in **Prodotto da usare**. Controlla quantità, disponibilità e passaggi. **Un’altra idea** cerca una combinazione diversa. Se manca una proposta, Dispensa verifica se basta cambiare il tempo. Da **In casa** può anche suggerire un altro pasto dello stesso giorno per il prodotto scelto. Tocca il suggerimento per vederlo in anteprima.
3. **Fissa nel menù** salva la porzione mostrata e l’eventuale cambio di tempo per quel pasto. Puoi chiudere l’anteprima senza salvare. I pasti passati, fissati o già registrati restano al loro posto.

Con pasta secca e ceci in scatola, ad esempio, Dispensa può preparare una crema con parte dei ceci e acqua di cottura anche se mancano soffritto, olio e passata. Può sommare due confezioni compatibili e ridurre la porzione entro limiti verificati dal programma. Se manca una base essenziale o la dose è insufficiente, lascia il pasto invariato. Se basta aumentare la quantità di un solo prodotto già presente, può indicarti la dose minima verificata per una preparazione. Per esempio, con 85 g di pasta e 27,99 g di pesto, la pasta al pesto richiede almeno 28 g di pesto. Se un prodotto è ancora privo di preparazioni compatibili, la finestra lo indica. Le aggiunte personali rimangono disponibili nella composizione manuale.

Con pochi prodotti Dispensa può anche comporre un abbinamento semplice, come riso e tofu o zuppa e pane. Lo fa solo per coppie previste, dopo le preparazioni più curate. Se la proposta non basta per un pranzo o una cena completi, l’anteprima scrive **È un pasto leggero**.

Le scorte si scalano quando registri il pasto. Se altri pasti della settimana richiedono gli stessi prodotti e la quantità complessiva è insufficiente, l’anteprima ti avverte. Controlla sempre disponibilità e scadenza effettive prima di cucinare. Vedi [come vengono adattate le ricette e quali limiti rimangono](docs/CUCINA_CON_LE_SCORTE.md).

### Prova in cucina

Apri un piatto **Dal catalogo** già registrato e tocca **Com’è andata in cucina?**. Puoi annotare minuti di lavoro attivo, cottura, tempo totale, peso finale e consistenza. Per il gusto usa il voto sul piatto. Le misure sono private e restano nel diario finché il pasto è registrato. Puoi modificarle o eliminarle. Non cambiano i valori nutrizionali, le scorte o le ricette degli altri utenti.

Per la stessa variante e le stesse quantità Dispensa mostra l’ultima prova di un giorno precedente accanto alla stima, anche in anteprima. Se quella volta ci è voluto più tempo del limite scelto, lo segnala.

## Fuori menù e giornata da riequilibrare

Se hai mangiato qualcosa di diverso dal piatto proposto, apri **Cambia pasto → Ho mangiato altro** oppure **Registra un fuori menù** in fondo al menù. Scegli gli alimenti e le quantità, poi tocca **Registra il pasto**. Il nome è facoltativo. **Parti dal piatto previsto** riprende gli ingredienti del menù, utile se hai cambiato solo le quantità. Vale qualsiasi alimento, anche non vegano. Se manca nel catalogo, **Non lo trovi?** lo salva tra i tuoi e lo aggiunge al pasto.

Dopo la registrazione, se la giornata si allontana dagli obiettivi, Dispensa propone come cambiare i pasti successivi e mostra il prima e il dopo. Può anche suggerire un piatto per un pasto rimasto vuoto. Il menù cambia solo con **Conferma i nuovi pasti**. Riaprendo la pagina la proposta viene ricalcolata.

Con **Solo con quello che ho in casa** puoi cercare anche se i supermercati selezionati non offrono un piatto. Ogni nuova porzione deve rientrare nelle scorte utilizzabili in quella data, tenendo conto delle quantità per gli altri pasti della stessa giornata. Le scorte si scalano quando registri i pasti. La proposta riguarda solo i pasti indicati nel confronto. Per gli altri potrebbe comunque servire la spesa.

La proposta usa le regole del pianificatore, senza chiamate OpenAI: piatti vegani, voti, supermercati e tempo di ogni pasto. Lascia invariati i pasti fissati, quelli registrati, quelli che precedono l’ultimo registrato e i giorni passati. Un pasto precedente non registrato resta nel conteggio come previsto. Se nessun piatto avvicina la giornata agli obiettivi, il menù non cambia.

## Tempo per cucinare

In **Menù → Tempo per cucinare** imposta la disponibilità per ogni pasto. **Zero cucina** propone piatti da assemblare o scaldare. **Veloce** consente fino a 5 minuti di lavoro attivo per pasto, oltre alla cottura. **Con calma** propone ricette più elaborate. **Qualsiasi** lascia la scelta al pianificatore.

- **Settimana tipo** ripete le tue scelte da oggi in avanti, anche nelle settimane già pianificate. Scegli il tempo e tocca un pasto, il giorno, il titolo di una colonna o **Tutti**. Ad esempio, seleziona **Veloce** e tocca la casella del venerdì a pranzo.
- **Eccezioni** vale solo per la settimana aperta. Per un venerdì festivo seleziona **Con calma** e tocca il pranzo della data esatta. Il bordo arancione segnala l’eccezione. Puoi cambiare anche l’intera giornata. Le scelte già salvate per date specifiche restano eccezioni anche dopo un cambio della settimana tipo.
- Per togliere un’eccezione, scegli **Come da settimana tipo** e tocca il pasto interessato. Se vuoi ripristinare tutta la settimana aperta, tocca **Tutti**. **Copia settimana scorsa** riprende i tempi della settimana precedente come eccezioni per le sole differenze.

Puoi passare da una griglia all’altra prima di salvare. I puntini indicano le modifiche in sospeso. **Annulla modifica** torna indietro di un passaggio. Chiudi il pannello per scartare tutto. Alla conferma cambiano solo i pasti interessati. I pasti fissati o registrati restano al loro posto. Se un pasto esistente resterebbe vuoto, il menù rimane invariato e appare la data da controllare. **Rigenera la settimana** conserva i giorni passati della settimana corrente (oltre a pasti fissati e registrati) e mantiene i tempi salvo scelta esplicita di una modalità unica da oggi in avanti.

## Supermercati e prodotti

In **Preferenze → Supermercati preferiti** si possono selezionare più catene. Senza preferenze sono disponibili tutti i negozi. Se selezioni la rigenerazione, Dispensa ricalcola la settimana aperta da oggi in poi conservando i pasti fissati e registrati.

Quando apri una settimana già salvata, salvi i supermercati o togli un voto di una stella, Dispensa riprova a completare i pasti vuoti da oggi in poi. Mantiene i piatti presenti, le porzioni, le scorte e i tempi di ogni pasto. Se manca ancora una proposta, la scheda indica se dipende dal catalogo, dai voti, dai supermercati o dal tempo disponibile. Un voto di una stella, un cambio di obiettivi o di supermercati e la rigenerazione non modificano, tolgono o aggiungono pasti nei giorni passati, neanche se non registrati.

- **Scopri** si apre sui negozi preferiti e sugli alimenti Base. È possibile passare a tutti i prodotti o a un solo negozio. **Prodotti adatti a te** ordina i prodotti vegani senza voto e senza scorte, come descritto [più avanti](#prodotti-adatti-a-te). Il pannello **Ricerca automatica** mostra lo stato delle fonti. I numeri contano le schede e non indicano le giacenze in negozio.
- **Menù** favorisce gli acquisti nei negozi scelti. Il filtro esclusivo ammette questi negozi e gli alimenti Base. Può lasciare pasti vuoti. Una sostituzione richiesta esplicitamente con le sole scorte usa invece ciò che è già disponibile.
- **Spesa** sceglie un solo negozio per prodotto. Per la stessa confezione venduta in più catene, il campo facoltativo `also_at` nel catalogo associa ogni ulteriore catena alla sua fonte. Quantità, scorta e voto rimangono unici.

### Prodotti adatti a te

In **Scopri** l'elenco propone fino a dieci prodotti e spiega in breve il motivo di ogni scelta. Il calcolo è locale, senza chiamate OpenAI, e segue i filtri della pagina. Un prodotto può comparire anche se nessuna ricetta lo usa ancora. Restano fuori le schede personali, quelle in verifica, gli alimenti segnati come da cuocere prima del consumo e chi non ha almeno un buon contenuto di proteine o di fibre.

| Criterio | Peso | Come si calcola |
| --- | ---: | --- |
| Proteine | 45 | Grammi ogni 100 kcal. Punteggio pieno da 15 g. |
| Fibre | 20 | Grammi ogni 100 kcal. Punteggio pieno da 3 g. |
| Sale | 15 | Pieno fino a 0,3 g per 100 g o ml, nullo da 1,5 g ([soglie NHS](https://www.nhs.uk/live-well/eat-well/food-guidelines-and-food-labels/how-to-read-food-labels/)). |
| Densità calorica | 10 | Solo se il profilo indica di ridurre o aumentare il peso. |
| Gradimento | 10 | Voti dati a prodotti con un nome simile. Senza voti vale metà. |
| Facilità | 10 | Pieno con un piatto Zero cucina, metà con uno Veloce. |

I tuoi obiettivi giornalieri cambiano i pesi di proteine, fibre e sale, da metà a una volta e mezza. Chi ha un obiettivo di proteine più alto rispetto alle calorie vede quindi salire i prodotti proteici. Il punto di partenza è 130 g di proteine, 25 g di fibre e 5 g di sale su 2400 kcal.

Se fibre o sale mancano, quel criterio vale zero e la scheda riporta «Dato mancante». Un valore ignoto non può quindi superare un valore dichiarato. Le schede stimate ricevono l'80% dei punti nutrizionali e la dicitura «Valori stimati». L'elenco mostra al massimo due prodotti dello stesso tipo. I pesi sono una scelta di Dispensa e non una valutazione medica. Il codice è in [ranking.ex](lib/dispensa/discovery/ranking.ex).

## Importazione privata

Da **In casa → Importa** si può aprire un file `dispensa.review.v1` fino a 512 KiB, leggere uno scontrino o fotografare un ripiano. Il testo si può sempre correggere a mano. I dati del file sono descrittivi. Nessun identificativo di origine viene risolto e nessun URL del documento viene aperto. Una bozza resta nella LiveView e si perde uscendo dalla pagina.

- **Collega al catalogo** cerca nel catalogo installato, nelle schede dinamiche e in quelle personali. Propone prima il codice, poi le abbreviazioni salvate per quel negozio e infine le corrispondenze per nome, marca e formato. L’utente verifica la variante. Una nuova scheda compilata a mano resta personale.
  In **Collega al catalogo** e **Rivedi i prodotti** puoi filtrare le righe per stato. **Casi dubbi** include anche i prodotti **Da identificare**. Tocca **Tutti** per tornare all’elenco completo. Cambiare filtro lascia invariati i collegamenti e le scorte.
- **Registra la spesa** salva nella cucina autenticata le righe con i relativi sconti in centesimi. Il totale deve coincidere. Negozio e data possono restare sconosciuti. Non cambia la giacenza.
- **Aggiorna le scorte** mostra prima, variazione e dopo. Per un archivio storico o un ripiano si inserisce il totale attuale. Per un nuovo acquisto con numero di confezioni noto è possibile aggiungere la quantità comprata. Il numero di contenitori visibili non si somma alla spesa. Per i pacchi aperti e i pesi non confrontabili inserire la quantità utile. L’annullamento sottrae la variazione, se ancora possibile.

Lo storico, le abbreviazioni e i movimenti sono nel documento privato già versionato. L’impronta del documento viene verificata nella singola cucina. Una rilettura identica non ricarica una spesa già registrata. Per documenti simili occorre controllare le sovrapposizioni. Un conflitto di versione riapre la verifica. Nessuna importazione rigenera il menù.

### Prodotti da identificare

In **In casa → Importa**, «Ricerca online dei prodotti mancanti» è una preferenza privata, disattivata all’inizio. Dopo averla attivata una volta si applica agli scontrini successivi. La puoi disattivare nella stessa schermata. Scegli il supermercato se non viene riconosciuto.

- Dispensa cerca prima nel catalogo e nelle associazioni confermate per quel negozio. «Ricorda questa scelta» è disponibile anche quando scegli la variante tra le quantità. Il salvataggio in blocco conserva soltanto le scelte spuntate che confermi nelle scorte. Un conflitto interrompe il salvataggio. Restano separati i diversi negozi e gli account.
- Le **Schede da completare** del negozio sono ricercabili per nome, marca e codice già prima della verifica nutrizionale. «Registra la spesa e collega» salva la riga e il collegamento privato anche se mancano peso o valori. «Ricorda» riusa l’associazione nello stesso supermercato. Per una spesa già registrata basta «Collega allo scontrino».
- Alla riapertura di **Importa**, una scheda con lo stesso codice a barre o la stessa fonte univoca di un prodotto senza codice completa i collegamenti precedenti. Si può anche completarla con l’etichetta. Somiglianze di nome e formato richiedono conferma. Nessuna quantità viene caricata e i dati mancanti restano fuori dai calcoli. **Scopri** separa le schede con valori, comprese le stime, dalle schede in verifica.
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

### Preparazioni, correzioni e costi

Da **In casa → Avanzi** si pesano ingredienti e resa. Confermare la preparazione scarica una volta gli ingredienti disponibili. Per registrare un pasto personale si usa il preparato nel diario. Il prelievo diretto, utile ad esempio per un ospite, riguarda solo le scorte.

Dal menù della settimana corrente si possono scambiare o correggere pasti ancora da registrare. I comandi scritti o dettati richiedono un’anteprima. Una quantità abituale è privata e revocabile, distinta dal formato di vendita.

**Spesa** mostra subito la lista di controllo per negozio e, subito sotto, confronta i costi delle porzioni registrate e delle confezioni mancanti. Spuntare un acquisto aggiunge le confezioni alle scorte con opzione immediata di annullamento dall’avviso. Le stime usano prezzi netti di formati confermati e segnalano i dati mancanti. Il budget settimanale è facoltativo e orientativo. Se lo imposti, il pianificatore considera il costo delle confezioni da acquistare rispetto al budget residuo.

Menù e spesa tengono conto di una scadenza quando il saldo e l’unità corrispondono a un solo movimento attivo con data confermata. La scorta copre i pasti fino a quella data inclusa. Per i pasti successivi la lista prevede un nuovo acquisto e **Solo con quello che ho in casa** esclude quella scorta. In caso di movimenti multipli o saldo cambiato la data resta incerta. Il calcolo lascia invariata la giacenza.

Se lasci la lista aperta oltre mezzanotte, Dispensa la aggiorna alla prima interazione. Se nel frattempo è cambiata la quantità, il primo tocco su **Acquistato** mostra la variazione e lascia intatte le scorte. Controlla la riga aggiornata prima di confermare l’acquisto.

## Account e profilo

Il proprietario accede con la password esistente e lascia vuoto il campo nome utente. Continua a usare il documento `home` e trova la gestione degli inviti in Preferenze o su `/inviti`. La migrazione aggiunge solo le tabelle degli account, degli inviti, dei limiti e delle revoche. Non reimposta le cucine. Gli inviti scadono dopo sette giorni, valgono per una sola registrazione e si possono revocare prima dell'uso. Il proprietario comunica il codice fuori dall'app. Chi lo riceve apre `/registrati`, sceglie nome utente e password e conferma i propri obiettivi prima del primo menù. Non c'è recupero automatico via email. Il server ricava la cucina dalla sessione e conserva voti, ricette personali, scorte, diario e misurazioni separatamente dal catalogo pubblico.

Su `/profilo` si possono inserire gli obiettivi direttamente oppure compilare il profilo con o senza assistente. La stima facoltativa è per adulti da 19 a 64 anni senza esigenze cliniche. Per gravidanza, allattamento, disturbi alimentari, allergie o situazioni che richiedono un parere professionale, usare la funzione manuale con valori concordati con un professionista abilitato. Il servizio non valuta la sicurezza per le allergie. Prima di aprire il servizio a un pubblico più ampio occorre rivedere con professionisti qualificati metodo, ambito di utilizzo, informative, privacy e gestione dei dati.

[Wellness](lib/dispensa/wellness.ex) stima il dispendio a riposo con [Mifflin–St Jeor](https://pubmed.ncbi.nlm.nih.gov/2305711/) e applica un fattore di attività complessiva da 1,4 a 2,0. Non aggiunge una seconda volta le calorie degli allenamenti. Le scelte di prodotto includono un aggiustamento iniziale per l'obiettivo (mantenimento, riduzione fino al 10% e a 300 kcal, aumento fino al 5% e a 200 kcal), una stima delle proteine tra 1 e 1,6 g/kg, grassi intorno al 30% e carboidrati per l'energia restante. Le fasce di accesso e di modifica sono limiti prudenziali dell'app. Queste combinazioni sono stime orientative, senza validazione clinica individuale. Riferimenti per l'attività e i nutrienti sono [EFSA](https://www.efsa.europa.eu/sites/default/files/2017_09_DRVs_summary_report.pdf), [NIH ODS](https://ods.od.nih.gov/factsheets/ExerciseAndAthleticPerformance-HealthProfessional/) e [OMS](https://www.who.int/news-room/fact-sheets/detail/sodium-reduction).

Il profilo e i valori entrano nella cucina solo dopo conferma. La rigenerazione della settimana corrente è facoltativa dopo il primo accesso. Il pianificatore prova porzioni arrotondate, conservando i pasti registrati e fissati. La disponibilità delle ricette e le modalità di cottura possono limitare la corrispondenza con gli obiettivi. Il dettaglio delle etichette riporta quanti alimenti contribuiscono a ogni subtotale di sale, fibre e altri nutrienti. Un dato assente resta sconosciuto. Il conteggio esclude il sale aggiunto a mano e gli altri ingredienti non registrati.

Le rilevazioni giornaliere di peso, fame ed energia sono facoltative. Il confronto richiede almeno due pesi in ciascun intervallo di sette giorni. Il promemoria appare nel menù dopo 14 giorni senza aggiornamenti. L'utente può preparare un riepilogo modificabile per il colloquio successivo. Dalle impostazioni del profilo si possono eliminare profilo e rilevazioni mantenendo obiettivi, preferenze, pasti e dispensa.

## Colloquio facoltativo con OpenAI

In **Profilo → Parla con l’assistente**, Astra fa una domanda alla volta. Puoi descrivere una giornata tipica, distinguere lavoro, spostamenti e sport, parlare degli orari dei pasti, della fame e dell’energia o saltare una domanda. Controlla la bozza, soprattutto il livello di attività, prima di calcolare la proposta.

**Calcola la proposta** usa le formule di Dispensa. Dopo il consenso, **Rivedi la stima con Astra** invia una richiesta separata per spiegare le ipotesi, segnalare incertezze e indicare cosa osservare al prossimo confronto. Si riferisce alla stima originale, anche se hai modificato i valori giornalieri nel modulo. La revisione resta nella sessione e non cambia i valori. Per salvare serve la tua conferma.

Per un colloquio successivo, **Prepara il riepilogo** crea una bozza modificabile degli ultimi 14 giorni. Indica quante rilevazioni sono disponibili per ogni dato e se le pesate bastano a confrontare le medie. Solo il testo che scegli di inviare entra nella conversazione. Le singole rilevazioni e il diario restano nella cucina.

Senza chiave il percorso manuale è completo. Per abilitare l'assistente utilizzare una chiave dedicata da [API Platform](https://platform.openai.com/api-keys). Il proprietario può inserirla su `/profilo` nella sezione OpenAI, riconfermando la propria password. La chiave viene cifrata con Phoenix.Token usando il segreto del server e salvata in PostgreSQL. Non viene mostrata di nuovo. La rotazione di `SECRET_KEY_BASE` invalida sessioni e chiave cifrata. In alternativa impostare `OPENAI_API_KEY` su Dokku. Questa impostazione ha priorità e nasconde la configurazione da interfaccia. Rimuovere la chiave salvata prima di passare a una variabile d'ambiente per evitare che torni in uso alla successiva rimozione della variabile. Per revocare una chiave, intervenire anche sul progetto OpenAI.

Il progetto finanzia le richieste. Ogni account, proprietario incluso, dispone di **10 USD complessivi** condivisi tra testo, trascrizioni e lettura delle foto. Il sistema precedente conservava solo il numero dei tentativi giornalieri. Il budget non si rinnova e rimane associato all’account anche se si cancellano le bozze o il profilo, si cambia dispositivo o si sostituisce la chiave. Il residuo appare nel colloquio. Quando è insufficiente, la compilazione manuale rimane disponibile. Restano i limiti giornalieri UTC di 24 richieste tra messaggi e foto e 6 vocali per persona, con un totale di 200 e 40. I tentativi falliti contano nei limiti giornalieri.

Il server prenota il costo massimo disponibile in PostgreSQL prima di inviare la richiesta. Il blocco sulla riga dell’account dura solo per la transazione. Per ogni messaggio o revisione con Astra, [il conteggio preventivo](https://developers.openai.com/api/docs/guides/token-counting) invia a OpenAI gli stessi input, istruzioni, schema e livello di ragionamento della generazione. Dispensa ammette fino a 32.768 token in ingresso e riserva fino a 8.192 in uscita, ragionamento incluso. Alle [tariffe standard di Astra](https://developers.openai.com/api/docs/models/gpt-6.3-astra) (8 e 40 USD per milione di token rispettivamente) il massimo è 0,589824 USD per richiesta. La [cache](https://developers.openai.com/api/docs/guides/prompt-caching) è in modalità esplicita senza punti di scrittura. Per le foto il conteggio preventivo serve solo se il residuo non copre l’intera finestra.

Se il conteggio fallisce o la richiesta supera i limiti, la generazione non parte. Il conguaglio usa i token comunicati da OpenAI, inclusi quelli in cache, anche per risposte incomplete. Un rifiuto HTTP esplicito prima della generazione libera la prenotazione. Un’interruzione, un timeout o dati di utilizzo mancanti possono trattenere l’intero importo prenotato. Per i vocali si conta la durata verificata arrotondata al secondo superiore.

Il limite vale per Dispensa e per le [tariffe standard configurate](lib/dispensa/ai_pricing.ex). Verificarle prima di cambiare modello o in caso di variazioni di listino. Modelli privi di tariffa vengono bloccati. Gli importi sono registrati in miliardesimi di dollaro e non includono imposte, sconti di contratto o chiamate esterne all’app. Controllare anche il saldo del progetto OpenAI.

- `OPENAI_INTERVIEW_MODEL` predefinito `gpt-6.3-astra`, con `reasoning.effort: high`. Il server chiama [Responses](https://developers.openai.com/api/docs/guides/structured-outputs) con schema rigoroso, `store: false`, al massimo gli ultimi 48 messaggi, i campi del profilo e l’eventuale stima. [Interview](lib/dispensa/interview.ex) ammette solo modifiche ai campi previsti nella bozza. La revisione usa uno schema separato senza campi modificabili. Ogni revisione conta come un messaggio ai fini dei limiti.
- `OPENAI_MODEL` predefinito `gpt-5.4-mini`, riservato alla rilettura delle foto. Le tariffe ammesse sono separate per funzione. Se Astra è indisponibile si può proseguire a mano.
- `OPENAI_TRANSCRIBE_MODEL` predefinito `gpt-transcribe`. La voce richiede HTTPS, permesso microfono, MediaRecorder e OfflineAudioContext. Il browser converte la registrazione in WAV PCM mono a 16 kHz e 16 bit. Il server verifica intestazione e numero di campioni (massimo 60 secondi, 1.920.044 byte inclusa l’intestazione) prima della trascrizione tramite [Audio](https://developers.openai.com/api/docs/guides/speech-to-text). L'utente può correggere il testo prima di inviarlo al colloquio.
- Serve il consenso prima dell'invio. I messaggi restano nella sessione LiveView e si perdono uscendo o alla riconnessione. Il file temporaneo viene consumato per la trascrizione. I contenuti del colloquio non finiscono nella cucina o nei job. Si applicano i [controlli di conservazione di OpenAI](https://developers.openai.com/api/docs/guides/your-data). Il profilo confermato e le rilevazioni sono nel database della VPS, accessibile a chi amministra il server.

I test simulano entrambe le API senza effettuare chiamate a pagamento. Per la verifica reale dopo il collegamento, inviare un messaggio di prova privo di dati personali, trascrivere un breve vocale e cancellare la bozza prima del salvataggio.

## Navigazione da telefono

Le sezioni Menù, Scopri, In casa e Spesa restano raggiungibili anche da Importa, Preparazioni, Correzioni e Profilo. Se la pagina contiene una bozza, Dispensa chiede conferma prima di uscire. Il tasto o il gesto **Indietro** chiude il pannello aperto senza lasciare la pagina.

Nel **Menù** di oggi il primo pasto da registrare è in evidenza, con **L’ho mangiato**, **Cambia** e **Altro** per un fuori menù. Per gli altri pasti, anche dei giorni passati, usa il segno di spunta. I pasti registrati si riducono a una riga. **Tempo per cucinare** è sotto i pasti. In **In casa** il pulsante **Finito** azzera la scorta di un prodotto, con **Annulla** per 12 secondi.

In **Spesa** la lista della settimana corrente parte da oggi. I pasti dei giorni passati rimasti da registrare non richiedono acquisti e non impegnano le scorte. Puoi limitarla a un solo giorno o farla partire da un giorno successivo. I pulsanti in alto portano al gruppo di ciascun negozio. Il cerchio vuoto segna l’acquisto e aggiunge le confezioni alle scorte. **Annulla** resta visibile per 12 secondi.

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

Il [workflow di GitHub Actions](https://github.com/silvadanilo/dispensa/actions/workflows/dokku-deploy.yml) esegue `mix format --check-formatted` e `mix test` con PostgreSQL su pull request e push verso `master`. Su push a `master`, se i test passano, invia lo stesso commit a Dokku e verifica che `/health` risponda `ok` via HTTPS. Anche un merge su `master` avvia il deploy. Per correggere una versione già pubblicata, crea un commit di revert e fai push normalmente.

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
3. Nei browser compatibili aggiungi la PWA alla schermata Home (sono incluse icone PNG 192/512/maskable e `apple-touch-icon` 180×180). L’interfaccia segue automaticamente il tema chiaro o scuro di sistema (`prefers-color-scheme`) e mantiene sezione e data nell’URL (`?tab=` e `?date=`). LiveView richiede una connessione al server anche dopo l'installazione. Le modifiche offline non vengono sincronizzate.

## Catalogo e codici a barre

[Prodotti originari](priv/catalog.json), [schede per negozio](priv/products/) e [ricette](priv/recipes.json) sono inclusi nella release. Il catalogo è parziale, contiene anche stime e non rileva la disponibilità nei punti vendita. Confronta ingredienti e valori per 100 g o 100 ml con la confezione. Il controllo automatico degli ingredienti non certifica l'idoneità vegana né esclude allergeni.

La ricerca da **Aggiungi** invia il codice a [Open Food Facts](https://world.openfoodfacts.org/) e presenta una bozza personale da confermare. Per i candidati pubblici la ricerca salva automaticamente le schede idonee. `OFF_CONTACT` compare nello `User-Agent` delle richieste. Se il servizio è irraggiungibile, resta disponibile l'inserimento manuale.

Dati delle ricerche per codice a barre © contributori di Open Food Facts, distribuiti con licenza [Open Database License (ODbL) 1.0](https://opendatacommons.org/licenses/odbl/1-0/).

## Ricerca periodica

In produzione Oban esegue la ricerca nella coda dedicata `discovery` con concorrenza 1. Basta il processo web su Dokku. In sviluppo e nei test le scansioni sono disattivate. Il calendario è in [config/config.exs](config/config.exs) e usa UTC.

| Quando | Operazione |
| --- | --- |
| All’avvio | Accoda i controlli mancanti o non recenti. |
| Ogni giorno alle 03:13 | Scarica l’[indice SpesaVeg](https://spesaveg.com/api/data/products.csv) e raggruppa i codici validi associati a Esselunga, Lidl e Tigros. |
| Ogni minuto | Verifica fino a otto codici su Open Food Facts. Le richieste sono sequenziali e distanziate di almeno sei secondi. Quando mancano sale o fibre su una scheda con codice già noto, riserva una richiesta al recupero dei valori e usa anche gli eventuali posti liberi. La scheda deve coincidere per codice, unità, calorie e macro. Una limitazione del servizio interrompe il gruppo e sospende le richieste automatiche per cinque minuti. Una scheda incompleta torna idonea dopo 30 giorni. |
| Alle 03:43, 11:43 e 19:43 | Legge la mappa del sito KoRo Italia e fino a otto pagine alla volta a rotazione. |

**In verifica** mostra i codici in coda e le schede da completare. Aprire un prodotto in coda anticipa il controllo tramite Open Food Facts. Se manca un dato, la scheda conserva i valori recuperati e mostra il motivo del blocco. Si può riprovare con il pulsante oppure completare una copia personale. Le bozze non partecipano ai calcoli. Al primo avvio dopo l’aggiornamento le vecchie bozze senza dati vengono ricontrollate senza attendere la scadenza precedente.

**Verificati OFF** mostra i prodotti entrati nel catalogo dopo i controlli automatici. Si controllano il codice esatto, l’unità (senza assumere grammi per i liquidi), i quattro valori per 100 g/ml, la coerenza energetica e le segnalazioni di errore pertinenti di Open Food Facts. Un prodotto privo di bollino vegan può essere ammesso in base agli ingredienti. Se manca la lista, è necessario un marchio vegan specifico registrato da Open Food Facts, con indicazioni concordi nell’indice e senza segnali contrari. In tal caso la scheda esplicita che la lista è assente. La verifica automatica non certifica l’etichetta, gli allergeni o la ricetta attuale.

Il pannello **Ricerca automatica** indica l’esito e l’ora dell’ultimo controllo riuscito per fonte. Se una fonte fallisce, l’ultima versione valida resta disponibile.

**Nuovi arrivi** mostra le schede aggiunte dalla prima espansione, ordinate dalle più recenti. L’importazione automatica richiede codice valido, riscontro vegetale, unità e valori coerenti per energia e tre macronutrienti. Le schede automatiche e le stime vanno confrontate con l’etichetta. Si possono cercare, votare, aggiungere alle scorte e selezionare quando si compone o modifica un pasto. Gli arrivi compatibili possono partecipare ai [piatti composti dal catalogo](#piatti-composti-dal-catalogo). La ricerca conserva il menù salvato.

I documenti condivisi `catalog.v1.*` in PostgreSQL conservano indice, avanzamento, esiti e schede acquisite separatamente dai dati personali. Nessun dato su preferenze, pasti o scorte viene inviato alle fonti del catalogo. La copertura è parziale. Le schede iniziali riportano il link di origine e una sintesi degli ingredienti. Le precedenti stime restano segnalate dove non sono passati i nuovi controlli. Le schede [Open Food Facts già incluse](priv/products/openfoodfacts.json) usano gli stessi identificativi pubblici dell’importazione periodica.

L’[indice di partenza](priv/discovery/index.json) è una selezione dell’esportazione pubblica di [SpesaVeg](https://spesaveg.com/) del 19 dicembre 2026. Per riprodurlo usare `Dispensa.Discovery.Index.parse/1` sul CSV e `compact/1` sul risultato. Dati SpesaVeg e dati © contributori di [Open Food Facts](https://world.openfoodfacts.org/data) disponibili ai termini della [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/).
