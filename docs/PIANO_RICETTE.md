# Generazione dei piatti dal catalogo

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

## Piano incrementale e stato

| Fase | Criterio di verifica | Risultato locale |
|---|---|---|
| 1. Recuperare le colazioni | Riapertura, filtri, voti, conflitti, eccezioni e passaggio di data | Verificato il ramo originale. Corretti anche i casi in cui i limiti di ricerca nascondevano l’unica alternativa compatibile. |
| 2. Separare prodotto, tecnica e scelta | Ammettere un nuovo prodotto senza inserire una ricetta e senza scrivere nella cucina in anteprima | Verificato con yogurt e bevanda di avena sintetici. In questa fase nessuna modifica al catalogo, alle dipendenze o allo schema dei dati. |
| 3. Estendere i tipi di pasto | Copertura di colazioni, pranzi, cene e spuntini, con e senza cottura. Mantenere ID e porzioni salvate | Primo traguardo in `7ad0907` con 15 tecniche e 130 varianti sul catalogo incluso. Con Esselunga, Lidl e Tigros insieme, le quattro modalità coprono i 28 pasti anche nella prova che esclude le ricette curate. |
| 4. Integrare vincoli e interfaccia | Coerenza tra scorte, date, confezioni e budget. Controllare varietà, obiettivi e prestazioni. Provare la UI su schermi piccoli | [Misure su 48 menù](RICETTE_DINAMICHE.md) e [collaudo](CODEX_HANDOFF.md) su due ambienti locali. |
| 5. Verificare le fonti | Confrontare preparazioni realmente pubblicate, unità, licenze e qualità | [Ricognizione](FONTI_RICETTE.md) di archivi, siti, dataset e API. Si usano istruzioni originali e valori dei prodotti. |
| 6. Adattare i piatti alle sole scorte | Trovare alternative a una ricetta incompleta. Nessun acquisto per la porzione e nessuno scarico prima della registrazione | [69 tecniche](CUCINA_CON_LE_SCORTE.md), di cui 44 specifiche per le scorte. Con un ingrediente mancante, 218 successi su 298 mantenendo la modalità e 236 a tempo libero. Con otto prodotti, almeno un’idea in 39 e 34 casi su 100 nei due gruppi di prova. |
| 7. Distinguere le prove in cucina dalle stime | Raccogliere tempi, resa e consistenza senza alterare la ricetta condivisa. Confrontare la stessa dose | [Scheda privata sul diario](../README.md#prova-in-cucina) verificata anche dopo riapertura e storno. Le misure reali restano da raccogliere. |
| 8. Migliorare Zero cucina e varietà | Ripetere le misure iniziali e aggiungere un campione di controllo con altri profili, negozi e settimane | [25 tecniche e 220 varianti settimanali](RICETTE_DINAMICHE.md#risultati-riproducibili). Su 48 menù lo scarto settimanale medio per i carboidrati in Zero cucina passa dal 9,71% al 7,87% e quello energetico dallo 0,67% all’1,15%. Il campione di 64 menù conferma la direzione di entrambi gli scarti. |
| 9. Verificare i formati e i negozi | Aggiungere solo corrispondenze riscontrabili. Controllare spesa, peso sgocciolato e istruzioni di cottura | [Cinque catene su 22](RICETTE_DINAMICHE.md#un-supermercato-alla-volta) coprono tutti i pasti in tutte le modalità con i prodotti Base. Bennet si aggiunge a Esselunga, KoRo, Lidl e Tigros. |
| 10. Usare le scorte anche dopo un fuori menù | Riservare una sola volta le dosi per tutti i pasti ancora previsti quel giorno. Conservare dose, titolo e istruzioni. Evitare conferme superate | [Riequilibrio](CUCINA_CON_LE_SCORTE.md#dopo-un-fuori-menù) con pasti vuoti, indisponibili o protetti. Verificata anche la conferma nel browser con schermo mobile simulato con filtro esclusivo per negozio e una porzione ridotta. |

## Sviluppi successivi, in ordine di priorità

1. **Verificare il risultato in cucina.** Provare una dose base e gli estremi adattivi di porridge, biscotti, pasta e tofu. Annotare tempo attivo, cottura, resa, consistenza e gradimento. Correggere le proporzioni sulla base di misure. Versionare i procedimenti che cambiano.
2. **Ampliare la copertura con poche scorte.** La [diagnosi delle prove](CUCINA_CON_LE_SCORTE.md#dispense-indipendenti-dal-ricettario) mostra che, in dispensa, aumentare le quantità da solo risolve pochi casi. Valutare altre tecniche per pochi ingredienti e forme compatibili con le preparazioni esistenti. Verificare le nuove tecniche su dispense sintetiche diverse da quelle usate per progettarle, compresi casi negativi. Prima di promuoverle al menù settimanale controllare porzione, tempo totale e resa. Non abbassare il minimo di una dose per migliorare il conteggio.
3. **Estendere la copertura del catalogo.** Con 17 dei 22 negozi presi singolarmente il catalogo incluso copre solo le colazioni. Verificare nuovi prodotti e le corrispondenze con i punti vendita. Per ogni sinonimo aggiungere un esempio ammesso e un controesempio, per esempio farro cotto e farro precotto secco. Se i tempi crescono come nella prova sintetica, valutare un indice dei soli prodotti comuni invalidato a ogni aggiornamento. Conservare scorte e graduatorie nello spazio della singola cucina.
4. **Rivedere il compromesso tra energia e macro.** Verificare prima le etichette con maggiore differenza fra energia e calcolo sui tre macro. Provare ulteriori basi pronte e ripetere entrambi i campioni, includendo ripetizioni e varietà. Conservare separatamente il valore dichiarato, quello stimato e quello mancante.
5. **Distinguere i lotti.** Prima di destinare scorte con scadenze diverse a più pasti, definire il criterio di scarico e ripristino per lotto, le correzioni manuali e la migrazione dei saldi preesistenti. Il modello attuale evita di inventare una provenienza.
6. **Valutare dati aperti e assistenza editoriale.** Eventuale prova isolata su un piccolo insieme di revisioni Wikibooks con attribuzione e diritti tracciabili. Per l’AI confrontare la proposta di sinonimi su nomi pubblici con una lista revisionata a mano, misurando falsi positivi, tempo risparmiato e costo. Le approvazioni dei ruoli restano esplicite e verificate da test. Nessun servizio AI aggiunto alla generazione o ai test.

La revisione `d50bfba` è stata integrata in `master` il 22 dicembre 2026. Per verifiche e rilascio vedi il [passaggio di consegne](CODEX_HANDOFF.md).
