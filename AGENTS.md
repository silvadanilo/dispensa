# Dispensa — istruzioni per gli agenti

## Fonti e continuità
- Prima di intervenire leggi il [README](README.md), la fonte per il comportamento del prodotto, i dati, l’avvio e il rilascio.
- Parti da `git status --short --branch`, verifica ref/commit, modifiche locali e branch remoti. Non sovrascrivere lavoro preesistente. Se il compito riprende una feature, confronta il branch con master prima di reimplementare.
- La richiesta esplicita più recente dell'utente prevale. Distingui decisioni approvate, comportamento verificato e ipotesi; non considerare una proposta in chat come approvata. Non dipendere dalla cronologia ChatGPT per i requisiti.
- Quando cambia il comportamento, aggiorna la sezione pertinente del README. Evita duplicazioni e non archiviare conversazioni integrali. Documenta con fonti, date e incertezze. Mantieni i dati personali e i piani privati in Notion solo se autorizzato; se Notion non è disponibile, segnala il limite.

## Prodotto e invarianti
- App privata multiutente su invito, UI italiana, mobile-first/PWA. Conserva flussi e stile esistenti, privilegia interazioni rapide.
- Mantieni la regola vegana nelle proposte automatiche e nel catalogo condiviso; inserimenti manuali personali liberi e mai promossi automaticamente. Non aggirare i filtri per riempire un pasto; distingui dato sconosciuto, stima, fonte ed etichetta.
- La cucina autenticata, scorte, voti, diario, scontrini e profilo sono privati, separati dal catalogo comune. Non esporre dati personali o credenziali in git, test, prompt, screenshot o log; usa fixture sintetiche.
- Proteggi pasti fissati/registrati, porzioni, scorte e date passate. Rispetta settimana tipo + eccezioni per data/pasto, filtri per negozio e voti. Testa l'idempotenza e i conflitti di versione. Non alterare storico o scorte per sola ricerca/importazione in anteprima.
- L'assistente OpenAI dell'app è opzionale, con consenso esplicito, modalità manuale e limite cumulativo di 10 USD per account; non usare chiamate reali a pagamento nei test né cambiare limiti, tariffe o modelli senza approvazione. Non rimuovere le cautele del profilo nutrizionale.

## Implementazione e verifiche
- Stack: Elixir/Phoenix LiveView, PostgreSQL/Ecto, Oban, HEEx, JS/CSS esistenti; segui il codice e le versioni fissate in Dockerfile, mix.lock e CI. Non introdurre altri framework o dipendenze senza motivazione.
- L'ambiente di sviluppo/test deve essere isolato e usare database locali distinti; mai URL del DB produzione, chiavi OpenAI o SSH di produzione.
- Usa i comandi documentati nel README. Per modifiche Elixir controlla `mix format --check-formatted`, esegui test mirati e poi `mix test` con Postgres. Verifica `mix deps.get --check-locked` in setup e `git diff --check`. Per UI controlla anche stati vuoti/errore, mobile e flusso reale con dati sintetici. Per documentazione pura verifica link e diff; se non esegui test, dichiaralo.
- Riporta in italiano: cosa cambia per l'utente, file/commit, test realmente eseguiti e loro esito (non attribuirti test storici), problemi aperti, stato di pubblicazione.

## Pubblicazione
- `master` è il ramo di produzione: ogni push o merge scatena test + deploy su Dokku (vedi workflow). Lavora su un branch feature/docs, non fare push/merge su master, deploy diretto, modifiche a dati reali o configurazione VPS senza esplicita autorizzazione alla pubblicazione.
- Una richiesta di implementazione o di preparazione non equivale a pubblicare. Presenta il diff e le verifiche prima della promozione. In caso di pubblicazione autorizzata, verifica il workflow e HTTPS; non sostenere che l'intero flusso autenticato è testato se hai verificato solo /health.
