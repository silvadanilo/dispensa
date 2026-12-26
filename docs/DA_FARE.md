# Funzioni da fare

Funzioni decise dal proprietario e non ancora costruite. Le voci le sceglie il proprietario. Quando una funzione arriva, togli la voce e descrivi il comportamento nel [README](../README.md).

## Sapere come si conserva un prodotto (prossimo lavoro)

Chiesto dal proprietario il 26 dicembre 2026. La ratatouille Lidl (`ld-ratatouille`, codice `4056489516163`) da noi non risulta surgelata, mentre Open Food Facts la mette in `en:frozen-foods`. Oggi l’app riconosce un surgelato solo dalle parole nel nome o negli ingredienti, oppure dal ruolo.

Serve un dato esplicito sulla scheda: surgelato, da frigo, a temperatura ambiente oppure sconosciuto.

Punti da rispettare:

- quando la fonte non lo dice, il valore resta sconosciuto: non si deduce dalla marca;
- le categorie di Open Food Facts si recuperano per codice a barre: 14.898 schede su 21.005 hanno un codice ma non le categorie. Conviene partire da verdure, legumi e zuppe pronte;
- un prodotto surgelato non va trattato come deperibile;
- il dato serve alla proposta di alternative ai prodotti abituali: un surgelato non sostituisce un prodotto già pronto.

Da dove partire: `@frozen` in [bands.ex](../lib/dispensa/bands.ex), [season.ex](../lib/dispensa/season.ex), [lidl.json](../priv/products/lidl.json).

## Un ruolo per ogni utente

Oggi esistono solo il proprietario, che entra con la password principale, e gli account creati con un invito. Solo il proprietario aggiunge al catalogo comune un prodotto letto da un link e ne corregge la scheda. Quello che aggiungono gli altri resta tra i loro prodotti.

Serve un ruolo salvato sull’account:

- **Utente**, il valore di partenza: come oggi.
- **Admin**: aggiunge prodotti al catalogo comune e corregge quelli arrivati da un link, compresa la conferma «Sulla confezione c’è scritto che è vegano».

Punti da rispettare:

- il ruolo lo assegna e lo toglie solo il proprietario, da una pagina accanto agli inviti;
- il server lo controlla a ogni salvataggio, così un ruolo tolto smette di valere subito;
- inviti, ruoli e impostazioni dell’AI restano al proprietario;
- la regola vegana e i controlli sui valori valgono anche per gli admin.

Da dove partire: [accounts.ex](../lib/dispensa/accounts.ex), [added.ex](../lib/dispensa/discovery/added.ex), [products_live.ex](../lib/dispensa_web/products_live.ex).

valuta anche se esistono già librerie elixir affidabili per la gestione di utenti ruoli e permessi

## Ricette incollate e import automatico (fase 6, possibile miglioria)

Il 26 dicembre 2026 il proprietario ha deciso di fermarsi alla fase 5 e di tenere la fase 6 come possibile miglioria:

- **Incolla ricetta**: l’utente incolla una ricetta che gli piace, e resta privata, solo nella sua app;
- **Import automatico**: le ricette delle fonti in [sources.json](../priv/sources.json) si aggiornano da sole, senza lanciare `mix dispensa.sources` a mano.

Punti da rispettare:

- per ogni ricetta esterna si tiene il link originale, da mostrare quando la ricetta è riportata per intero;
- delle fonti si conservano solo fatti, niente testi, foto o quantità;
- la regola vegana vale per le proposte automatiche.

Nel confronto alla cieca le ricette esterne non hanno migliorato in modo visibile le proposte: conviene partire da «Incolla ricetta».
