# Generazione dei piatti dal catalogo

> **Documento storico.** Le decisioni sui menù della settimana sono state riviste il 23 dicembre 2026: vedi [Come nasce un menù](MENU.md). In particolare gli abbinamenti ora usano giudizi scritti da un modello linguistico.

## Decisione del 22 dicembre 2026

Il ramo locale `feature/ricette-dinamiche` è ripartito da `d70e45d`. Il confronto Git ha mostrato che questa revisione comprende sia le colazioni di `a3f7b5b` sia il primo generatore di `910662a`. Le 62 ricette curate restano una fonte di piatti e di copertura quando il catalogo è incompleto. Il primo collaudo include la correzione dei filtri di importazione in `7eefb9a`. La successiva integrazione sul ramo di sviluppo comprende le modifiche indipendenti fino a `c886430`, inclusi i vincoli sui giorni passati, la classifica di Scopri, Fuori menù e la navigazione da telefono.

| Alternativa | Vantaggio | Limite | Decisione |
|---|---|---|---|
| Una ricetta per ogni combinazione di prodotti | Controllo editoriale puntuale | Ogni arrivo richiede manutenzione e moltiplica i duplicati | Conservare i piatti curati |
| Ottimizzazione libera delle quantità e degli ingredienti | Molte soluzioni possibili per i macro | Il punteggio da solo non distingue forme, sapori e tecniche. Il costo cresce con il prodotto delle alternative | Ottimizzare solo porzioni di abbinamenti compatibili |
| Modelli culinari locali più pianificatore esistente | Vincoli verificabili, tempi prevedibili, riuso di diario, voti e spesa | Richiede regole per ciascuna tecnica e riconoscimento prudente degli alimenti | Estendere questa soluzione |
| Ricette recuperate da un servizio o generate da un modello remoto | Ampiezza di idee e supporto linguistico | Diritti, dipendenza di rete, riservatezza, costi e risultati variabili | Ricerca editoriale separata. In futuro valutare strumenti per suggerire sinonimi da revisionare su dati pubblici |

## Scelta per il pasto con le sole scorte

La priorità è trovare una porzione cucinabile anche quando manca un ingrediente. Applicare un filtro alle sole ricette complete lasciava scoperti 297 casi su 298 nella [prova di rimozione](CUCINA_CON_LE_SCORTE.md#riproduzione-delle-prove) della revisione `7ad0907`. Scartare liberamente gli ingredienti mancanti può eliminare il legante di un impasto o lasciare un piatto di soli condimenti. Enumerare tutte le combinazioni aggrava il problema con le dispense grandi.

La ricerca parte dalle scorte utilizzabili alla data del pasto. Ogni tecnica indica le parti indispensabili, le sostituzioni ammesse con le loro dosi e gli abbinamenti compatibili. Il generatore adatta anche titolo e procedimento. Applica limiti al numero di alternative per conservare tempi prevedibili. Le ricette curate partecipano alla ricerca solo dopo un controllo sull’uso di ingredienti impliciti. L’acqua è l’unico ingrediente dato per presente. Il planner controlla le quantità effettive e sceglie in funzione della giornata. Le stesse regole servono a **In casa** e a **Cambia pasto**.

La conferma salva una sola porzione. Non prenota merce per tutta la settimana. L’avviso sulle quantità richieste anche da altri pasti permette di decidere se cambiare menù. La registrazione sul diario resta il momento del prelievo. Questa separazione consente di esplorare alternative senza alterare saldi o storico.

## Evoluzione del generatore, revisione del piano

Prima di sviluppare, il piano precedente è stato confrontato con misure sul codice di `01dc3f6`. Quattro ipotesi sono cambiate.

| Ipotesi iniziale | Che cosa mostrano le misure | Decisione |
|---|---|---|
| Servono altre tecniche per coprire le dispense piccole | Il motore riconosceva 274 prodotti su 631 e ogni tecnica nuova copriva pochi casi | Prima il riconoscimento, poi un modello compositivo a ruoli. Le tecniche curate restano la prima scelta |
| Una proposta è un successo | Alcune proposte erano troppo povere per un pranzo | Contare a parte i [pasti completi](CUCINA_CON_LE_SCORTE.md#pasti-completi-leggeri-e-spuntini) e dirlo all’utente |
| Per coprire più negozi serve molto catalogo | Alle catene mancavano poche basi, soprattutto legumi pronti e hummus | Quattro tecniche con soli prodotti Base e [12 prodotti a marchio verificati](FONTI_RICETTE.md#prodotti-a-marchio) |
| Lo scarto dei carboidrati in Zero cucina è un errore di scelta | È quasi tutto fibra: le etichette le attribuiscono 2 kcal/g e non la contano nei carboidrati | [Nessuna modifica ai pesi](RICETTE_DINAMICHE.md#fibre-e-carboidrati), una metrica in più |

**Uso dell’AI.** Nessuno, neppure in fase editoriale nell’app. Riconoscimento, abbinamenti e preferenze sono regole locali, ripetibili e senza costo. Un modello sarebbe utile per proporre sinonimi di prodotti nuovi, ma oggi restano fuori 57 prodotti su 643 e una lista riletta a mano basta. Un vantaggio misurato manca, quindi non è stato introdotto.

## Piano incrementale e stato

| Fase | Criterio di verifica | Risultato locale |
|---|---|---|
| 1. Recuperare le colazioni | Riapertura, filtri, voti, conflitti, eccezioni e passaggio di data | Verificato il ramo originale. Corretti anche i casi in cui i limiti di ricerca nascondevano l’unica alternativa compatibile. |
| 2. Separare prodotto, tecnica e scelta | Ammettere un nuovo prodotto senza inserire una ricetta e senza scrivere nella cucina in anteprima | Verificato con yogurt e bevanda di avena sintetici. In questa fase nessuna modifica al catalogo, alle dipendenze o allo schema dei dati. |
| 3. Estendere i tipi di pasto | Copertura di colazioni, pranzi, cene e spuntini, con e senza cottura. Mantenere ID e porzioni salvate | Primo traguardo in `7ad0907` con 15 tecniche e 130 varianti sul catalogo incluso. Con Esselunga, Lidl e Tigros insieme, le quattro modalità coprono i 28 pasti anche nella prova che esclude le ricette curate. |
| 4. Integrare vincoli e interfaccia | Coerenza tra scorte, date, confezioni e budget. Controllare varietà, obiettivi e prestazioni. Provare la UI su schermi piccoli | [Misure su 48 menù](RICETTE_DINAMICHE.md#risultati-riproducibili) e collaudo su due ambienti locali. |
| 5. Verificare le fonti | Confrontare preparazioni realmente pubblicate, unità, licenze e qualità | [Ricognizione](FONTI_RICETTE.md) di archivi, siti, dataset e API. Si usano istruzioni originali e valori dei prodotti. |
| 6. Adattare i piatti alle sole scorte | Trovare alternative a una ricetta incompleta. Nessun acquisto per la porzione e nessuno scarico prima della registrazione | [69 tecniche](CUCINA_CON_LE_SCORTE.md), di cui 44 specifiche per le scorte. Con un ingrediente mancante, 218 successi su 298 mantenendo la modalità e 236 a tempo libero. Con otto prodotti, almeno un’idea in 39 e 34 casi su 100 nei due gruppi di prova. |
| 7. Distinguere le prove in cucina dalle stime | Raccogliere tempi, resa e consistenza senza alterare la ricetta condivisa. Confrontare la stessa dose | Scheda privata sul diario, tolta con le nuove schermate, verificata anche dopo riapertura e storno. Le misure reali restano da raccogliere. |
| 8. Migliorare Zero cucina e varietà | Ripetere le misure iniziali e aggiungere un campione di controllo con altri profili, negozi e settimane | [25 tecniche e 220 varianti settimanali](RICETTE_DINAMICHE.md#risultati-riproducibili). Su 48 menù lo scarto settimanale medio per i carboidrati in Zero cucina passa dal 9,71% al 7,87% e quello energetico dallo 0,67% all’1,15%. Il campione di 64 menù conferma la direzione di entrambi gli scarti. |
| 9. Verificare i formati e i negozi | Aggiungere solo corrispondenze riscontrabili. Controllare spesa, peso sgocciolato e istruzioni di cottura | [Cinque catene su 22](RICETTE_DINAMICHE.md#un-supermercato-alla-volta) coprono tutti i pasti in tutte le modalità con i prodotti Base. Bennet si aggiunge a Esselunga, KoRo, Lidl e Tigros. |
| 10. Usare le scorte anche dopo un fuori menù | Riservare una sola volta le dosi per tutti i pasti ancora previsti quel giorno. Conservare dose, titolo e istruzioni. Evitare conferme superate | [Riequilibrio](CUCINA_CON_LE_SCORTE.md#dopo-un-fuori-menù) con pasti vuoti, indisponibili o protetti. Verificata anche la conferma nel browser con schermo mobile simulato con filtro esclusivo per negozio e una porzione ridotta. |
| 11. Comporre con poche scorte | Campione di 200 cucine mai guardato durante lo sviluppo, pasti contati per tipo, nessuna tecnica persa aggiungendo prodotti | [Con 8 prodotti](CUCINA_CON_LE_SCORTE.md#campioni-di-verifica) le cucine con almeno una proposta passano da 67 a 174 su 200, quelle con un pasto completo da 23 a 90. |
| 12. Personalizzare in modo reversibile | Effetto limitato, spiegabile, nullo senza voti, che scompare togliendo il voto | [Taste](RICETTE_DINAMICHE.md#voti-e-diario) senza stato salvato. |
| 13. Coprire più catene | Settimana completa per ogni catena con Base | 22 catene su 22 in Qualsiasi e Veloce, 8 in Zero cucina, 5 in Con calma. Le catene complete in ogni modalità restano 5. [Limiti di varietà](RICETTE_DINAMICHE.md#un-supermercato-alla-volta). |

## Sviluppi successivi, in ordine di priorità

1. **Verificare il risultato in cucina.** Provare una dose base e gli estremi adattivi di porridge, biscotti, pasta e tofu. Annotare tempo attivo, cottura, resa, consistenza e gradimento. Correggere le proporzioni sulla base di misure. Versionare i procedimenti che cambiano.
2. **Completare i pasti con poche scorte.** Con 8 prodotti casuali 26 cucine su 200 restano senza proposta e 110 senza un pasto completo. Valutare un suggerimento del singolo acquisto che sblocca più pasti, invece di nuove coppie. Non abbassare il minimo di una dose per migliorare il conteggio.
3. **Dare varietà alle catene scoperte.** Aldi, Crai, In’s, Iper, Iperal, MD, NaturaSì, Penny, Prix e Unes riempiono la settimana con soli prodotti Base e 7 piatti distinti al massimo. Servono prodotti verificati di quelle catene, a partire da cereali già cotti, tofu e merende. Verificare nuovi prodotti e le corrispondenze con i punti vendita. Per ogni sinonimo aggiungere un esempio ammesso e un controesempio, per esempio farro cotto e farro precotto secco. Se i tempi crescono come nella prova sintetica, valutare un indice dei soli prodotti comuni invalidato a ogni aggiornamento. Conservare scorte e graduatorie nello spazio della singola cucina.
4. **Mostrare meglio le fibre.** Lo scarto visibile sui carboidrati è in gran parte contabile. Valutare con chi usa l’app se spiegarlo nel riepilogo o se calcolare l’obiettivo tenendo conto delle fibre. È una scelta sul significato dell’obiettivo e non un’ottimizzazione. Conservare separatamente il valore dichiarato, quello stimato e quello mancante.
5. **Distinguere i lotti.** Prima di destinare scorte con scadenze diverse a più pasti, definire il criterio di scarico e ripristino per lotto, le correzioni manuali e la migrazione dei saldi preesistenti. Il modello attuale evita di inventare una provenienza.
6. **Valutare dati aperti e assistenza editoriale.** Eventuale prova isolata su un piccolo insieme di revisioni Wikibooks con attribuzione e diritti tracciabili. Per l’AI confrontare la proposta di sinonimi su nomi pubblici con una lista revisionata a mano, misurando falsi positivi, tempo risparmiato e costo. Le approvazioni dei ruoli restano esplicite e verificate da test. Nessun servizio AI aggiunto alla generazione o ai test.

La revisione `d50bfba` è stata integrata in `master` il 22 dicembre 2026. Il README descrive la [procedura di rilascio](../README.md#pubblicare-un-aggiornamento).
