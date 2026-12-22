# Generazione dei piatti dal catalogo

## Decisione del 22 dicembre 2026

Il ramo locale `feature/ricette-dinamiche` è ripartito da `d70e45d`. Il confronto Git ha mostrato che questa revisione comprende sia le colazioni di `a3f7b5b` sia il primo generatore di `910662a`. Le 62 ricette curate restano una fonte di piatti e di copertura quando il catalogo è incompleto. La verifica finale include la correzione indipendente dei filtri di importazione in `7eefb9a`.

| Alternativa | Vantaggio | Limite | Decisione |
|---|---|---|---|
| Una ricetta per ogni combinazione di prodotti | Controllo editoriale puntuale | Ogni arrivo richiede manutenzione e moltiplica i duplicati | Conservare i piatti curati |
| Ottimizzazione libera delle quantità e degli ingredienti | Molte soluzioni possibili per i macro | Il punteggio da solo non distingue forme, sapori e tecniche. Il costo cresce con il prodotto delle alternative | Ottimizzare solo porzioni di abbinamenti compatibili |
| Modelli culinari locali più pianificatore esistente | Vincoli verificabili, tempi prevedibili, riuso di diario, voti e spesa | Richiede regole per ciascuna tecnica e riconoscimento prudente degli alimenti | Estendere questa soluzione |
| Ricette recuperate da un servizio o generate da un modello remoto | Ampiezza di idee e supporto linguistico | Diritti, dipendenza di rete, riservatezza, costi e risultati variabili | Ricerca editoriale separata. In futuro valutare strumenti per suggerire sinonimi da revisionare su dati pubblici |

## Piano incrementale e stato

| Fase | Criterio di verifica | Risultato locale |
|---|---|---|
| 1. Recuperare le colazioni | Riapertura, filtri, voti, conflitti, eccezioni e passaggio di data | Verificato il ramo originale. Corretti anche i casi in cui i limiti di ricerca nascondevano l’unica alternativa compatibile. |
| 2. Separare prodotto, tecnica e scelta | Ammettere un nuovo prodotto senza inserire una ricetta e senza scrivere nella cucina in anteprima | Verificato con yogurt e bevanda di avena sintetici. Nessuna modifica al catalogo, alle dipendenze o allo schema dei dati. |
| 3. Estendere i tipi di pasto | Copertura di colazioni, pranzi, cene e spuntini, con e senza cottura. Mantenere ID e porzioni salvate | 15 tecniche e 130 varianti sul catalogo incluso. Con Esselunga, Lidl e Tigros insieme, le quattro modalità coprono i 28 pasti anche nella prova che esclude le ricette curate. |
| 4. Integrare vincoli e interfaccia | Coerenza tra scorte, date, confezioni e budget. Controllare varietà, obiettivi e prestazioni. Provare la UI su schermi piccoli | [Misure su 48 menù](RICETTE_DINAMICHE.md) e [collaudo](CODEX_HANDOFF.md) su due ambienti locali. |
| 5. Verificare le fonti | Confrontare preparazioni realmente pubblicate, unità, licenze e qualità | [Ricognizione](FONTI_RICETTE.md) di archivi, siti, dataset e API. Si usano istruzioni originali e valori dei prodotti. |

## Sviluppi successivi, in ordine di priorità

1. **Verificare il risultato in cucina.** Provare una dose base e gli estremi adattivi di porridge, biscotti, pasta e tofu. Annotare tempo attivo, cottura, resa, consistenza e gradimento. Correggere le proporzioni sulla base di misure. Versionare i procedimenti che cambiano.
2. **Migliorare Zero cucina.** L’errore medio settimanale sui carboidrati è ancora del 9,71% nel campione. Valutare altre basi pronte con stato e unità verificabili, ad esempio patate già cotte adatte a un’insalata. Ripetere la prova a parità di filtri. Misurare anche la ripetizione degli ingredienti principali fra tecniche diverse. Conservare l’idoneità vegana e i vincoli di negozio, voto e tempo.
3. **Estendere la copertura del catalogo.** Con 18 dei 22 negozi presi singolarmente il catalogo incluso copre solo le colazioni. Verificare nuovi prodotti e le corrispondenze con i punti vendita. Per ogni sinonimo aggiungere un esempio ammesso e un controesempio, per esempio farro cotto e farro precotto secco. Se i tempi crescono come nella prova sintetica, valutare un indice dei soli prodotti comuni invalidato a ogni aggiornamento. Conservare scorte e graduatorie nello spazio della singola cucina.
4. **Distinguere i lotti.** Prima di destinare scorte con scadenze diverse a più pasti, definire il criterio di scarico e ripristino per lotto, le correzioni manuali e la migrazione dei saldi preesistenti. Il modello attuale evita di inventare una provenienza.
5. **Valutare dati aperti e assistenza editoriale.** Eventuale prova isolata su un piccolo insieme di revisioni Wikibooks con attribuzione e diritti tracciabili. Per l’AI confrontare la proposta di sinonimi su nomi pubblici con una lista revisionata a mano, misurando falsi positivi, tempo risparmiato e costo. Le approvazioni dei ruoli restano esplicite e verificate da test. Nessun servizio AI aggiunto alla generazione o ai test.

Le prove e il codice restano sul ramo di sviluppo. Un’eventuale pubblicazione richiede autorizzazione esplicita.
