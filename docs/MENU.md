# Come nasce un menù

Descrive il motore dei menù introdotto il 23 dicembre 2026. [Uso](../README.md#come-nasce-la-settimana). Il generatore precedente resta per **Cucina con quello che c’è** e per alcune ricette di colazioni e spuntini: vedi [Cucina con le scorte](CUCINA_CON_LE_SCORTE.md) e [Generazione dinamica](RICETTE_DINAMICHE.md).

## I moduli

| Modulo | Che cosa decide |
|---|---|
| [Plan](../lib/dispensa/plan.ex) | Il piano: energia, macro, divisione dei pasti, tempi, gusti, negozi. Traduce tutto in richieste per il motore. |
| [Bands](../lib/dispensa/bands.ex) | Che pezzo è un prodotto: proteina, verdura, base, tocco, piatto già completo. Ruolo, nome di tutti i giorni, famiglia per gli abbinamenti, idoneità. |
| [Plates](../lib/dispensa/plates.ex) | Le dosi di ogni pezzo, i minuti, il nome del piatto, il procedimento. |
| [Pairings](../lib/dispensa/pairings.ex) | Che cosa sta bene con che cosa, da −3 a 3, e 83 piatti che funzionano come insieme. |
| [Breakfasts](../lib/dispensa/breakfasts.ex) | 27 combinazioni di colazione e spuntino, riempite con pochi prodotti per settimana. |
| [Season](../lib/dispensa/season.ex) | I mesi della frutta e della verdura fresca. |
| [Menu](../lib/dispensa/menu.ex) | La ricerca della settimana intera, di un pasto, di altri piatti. |
| [Kitchen](../lib/dispensa/kitchen.ex) | Che cosa si può cambiare e che cosa resta fermo. Salva il risultato. |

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
| Gusto | Abbinamenti, voti ai prodotti e ai piatti, gusti detti nella consulenza. Ogni gusto trovato nei negozi arriva in tavola almeno una volta. |
| Varietà | Stessa proteina, verdura o base in due pasti vicini, stesso piatto due volte, quante volte torna una famiglia. Il piano sceglie tra bassa, media e alta. |
| Stagione | I prodotti freschi fuori stagione restano possibili, ma vengono dopo. |

La ricerca è una ricottura simulata con un numero fisso di passi e un seme, seguita da una rifinitura sistematica. La stessa richiesta dà sempre lo stesso menù. È un buon menù e non un ottimo dimostrato. **Altro piatto** usa una ricerca diversa: per una dozzina di proteine costruisce il piatto migliore intorno al resto della settimana, poi sceglie cinque proposte che non si somiglino.

## Misure

```sh
MIX_ENV=test mix run --no-start scripts/verify_menu.exs --seeds 16
```

[Lo script](../scripts/verify_menu.exs) compone settimane intere per persone inventate, con il catalogo distribuito e la casa vuota, senza database e senza rete. Medie su 16 settimane per riga:

| Persona di prova | Prodotti | Confezioni | Piatti diversi su 14 | Settimana | Giorno più lontano | Proteine del giorno più basso |
|---|---:|---:|---:|---:|---:|---:|
| 2.450 kcal, Esselunga e Tigros | 24,3 | 46,9 | 13,1 | 0,6% | 2,4% | 89% |
| 2.100 kcal, Esselunga e Tigros | 24,3 | 46,7 | 13,2 | 0,5% | 2,3% | 89% |
| 2.450 kcal, solo Lidl | 24,1 | 44,4 | 12,6 | 0,6% | 2,9% | 85% |

Le confezioni sono tante perché molti prodotti si vendono in buste o vasetti da una porzione. Dalla seconda settimana la lista si accorcia con quello che è rimasto in casa. Sul container di sviluppo una settimana richiede da 1,5 a 2,5 secondi e «Altro piatto» circa mezzo secondo. I test usano una ricerca più breve (`config :dispensa, Dispensa.Menu, steps: 600`) e controllano le regole, non la qualità.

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
