# Funzioni da fare

Funzioni decise dal proprietario e non ancora costruite. Le voci le sceglie il proprietario. Quando una funzione arriva, togli la voce e descrivi il comportamento nel [README](../README.md).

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
