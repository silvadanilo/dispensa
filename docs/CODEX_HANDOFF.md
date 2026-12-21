# Dispensa — passaggio a Codex Cloud

Ultima verifica: 21 dicembre 2026. Questa pagina integra il [README](../README.md), non lo sostituisce. Aggiornare le informazioni temporali alla fine dei compiti; non usare gli SHA storici come ref correnti senza verificare.

## 1. Stato del lavoro al 21 dicembre 2026

Nel clone locale su `feature/colazioni-automatiche`, il merge `dae9891` integra i tre commit di `docs/codex-handoff` fino a `b33a94d` sopra `a3f7b5b`. Il confronto con la feature di partenza contiene solo [AGENTS.md](../AGENTS.md) e questa pagina. Nessun push, merge su master o deploy. **Resta aperto il criterio 2 per sessioni a cavallo della mezzanotte** (vedi §2).

### Riferimenti remoti e audit precedente
- Repository privato: [silvadanilo/dispensa](https://github.com/silvadanilo/dispensa). Ramo di produzione `master`, commit [81dda20e](https://github.com/silvadanilo/dispensa/commit/81dda20eedca83154f0afc5858ea437708980da9), 21/12, settimana tipo ed eccezioni per giorno/data e pasto.
- [GitHub Actions run 50828124727](https://github.com/silvadanilo/dispensa/actions/runs/50828124727): job test riuscito, log 356 test / 0 errori; job deploy riuscito (invio a Dokku e controllo HTTPS /health). Terminato alle 16:00 circa ora italiana. Produzione [dispensa.html5.it](https://dispensa.html5.it). Non verificata in questa ricognizione una sessione autenticata.
- [feature/colazioni-automatiche](https://github.com/silvadanilo/dispensa/tree/feature/colazioni-automatiche) a [a3f7b5b8](https://github.com/silvadanilo/dispensa/commit/a3f7b5b8d7b7fa39b0934f326d9fab4874564634): 1 commit avanti, 0 indietro rispetto al master verificato; 12 file cambiati, nessuna run push associata e nessuna PR aperta al momento dell'audit. NON in produzione. Vedi §2.
- `feature/tempi-per-pasto` identico a master; `feature/identita-prodotti` 2 commit indietro; `feature/receipt-product-recovery-e7d0d51` 6 indietro; nessun commit esclusivo di quei tre branch. Non eliminarli automaticamente.
- Verificato l'albero remoto completo: prima della migrazione l'unico documento di progetto Markdown era il README (circa 29 KB); nessun AGENTS.md esistente. La documentazione è stata salvata su `docs/codex-handoff`, senza modifiche applicative, migrazioni DB, merge su master o deploy.

## 2. Verifica delle colazioni automatiche
Richiesta utente del 21/12: non vengono più generate automaticamente le colazioni. Il lavoro precedente ha individuato due cause (resoconto della chat e diff coerente): tutte le ricette breakfast precedenti richiedevano KoRo; una settimana salvata non tentava di completare i vuoti dopo il cambio del filtro.
Il commit a3f7b5b8 aggiunge:
- cinque ricette senza KoRo, incluso Sojasun limone + Cruesli, in priv/recipes.json;
- `Kitchen.fill_missing/5`: tenta soltanto slot assenti da oggi in avanti, lasciando intatti piatti/porzioni, scorte, routine ed eccezioni, non salva se nessuna differenza;
- richiamo su apertura settimana, salvataggio supermercati e rimozione voto di una stella; spiegazioni dei vuoti per catalogo, voti, negozi e tempo; update README/UI;
- test Kitchen, Stores e HomeLive.

### Risultati locali

| Revisione | Esecuzione ExUnit | Test | Fallimenti | Seed |
|---|---|---:|---:|---:|
| `81dda20` (master in worktree separato, HEAD scollegato) | Suite completa | 356 | 0 | 911884 |
| `dae9891` (stesso codice della feature `a3f7b5b`) | Kitchen, Stores, HomeLive | 46 | 0 | 303367 |
| `dae9891` | Suite completa, inclusi i 46 mirati | 363 | 0 | 37047 |

1. **Superato.** Il confronto diretto con il catalogo incluso, filtro esclusivo Lidl, Esselunga e Tigros e settimana del 21/12/2026 dà lo stesso risultato in Qualsiasi, Zero cucina, Veloce e Con calma. Su master si ottengono 21 pasti e 0 colazioni, sulla feature 28 pasti e 7 colazioni. Tutte le proposte superano `Planner.suggestible?/2` e `Stores.outside_items/3` restituisce una lista vuota. Gli alimenti Base restano ammessi.
2. **Parziale.** Con la data corretta, `Kitchen.fill_missing/5` conserva piatti scelti, fissati e registrati, porzioni, scorte, routine, eccezioni e giorni passati. Riaprire la settimana o salvare di nuovo le stesse preferenze senza modifiche non ha incrementato la versione. Due schede concorrenti hanno prodotto l'avviso di conflitto senza sovrascrivere il primo salvataggio. Vedi sotto per il cambio di data.
3. **Superato.** Con dati sintetici e filtro Crai, la scheda spiega le esclusioni per negozi, voti o tempo. Verificati l'apertura del pannello di scelta manuale, il ritorno alle preferenze, il cambio di tempo e il recupero della colazione Cruesli togliendo il voto di una stella. Il caso senza catalogo è stato verificato a livello di `Planner.missing_reason/5` (risultato `:catalog`).
4. **Superato in locale.** Controllati il diff del README, la formattazione e gli spazi nel diff. Playwright con Chromium headless, sessione autenticata su localhost e larghezze di 320, 360 e 390 px ha verificato menù vuoto e completo, pannello di sostituzione, tempi, preferenze ed errore del filtro esclusivo senza negozi. Nessuno scorrimento orizzontale della pagina. Nessun dispositivo fisico o ambiente di produzione coinvolto. La [CI](../.github/workflows/dokku-deploy.yml) parte solo su push a master. La run storica del §1 riguarda master.

### Caso aperto prima della pubblicazione

`HomeLive` ricava la data italiana al montaggio. In una sessione simulata rimasta aperta da domenica 20 a lunedì 21 dicembre, salvare i negozi senza rigenerare ha completato quattro slot della domenica ormai passata. Anche l'apertura di una settimana salvata e la rimozione di un'esclusione usano la data della sessione. Ricaricare la pagina dopo il cambio di giorno aggiorna la data.

Prova ripetibile in LiveView con la settimana precedente parziale e il filtro esclusivo Crai. Simulare nel socket la data dell'ultima domenica, quindi salvare Lidl, Esselunga e Tigros senza rigenerare. Le preferenze devono cambiare e i pasti passati restare identici. Il test aggiuntivo fallisce su `dae9891`. In un worktree separato, ricalcolare `today_in_rome()` in `handle_event/3` prima di passare gli assign all'azione fa superare il test. La suite completa con questa modifica ha superato **364 test su 364** (seed 315853). Il controllo di formattazione e `git apply --check` sono riusciti. La patch locale `/workspace/dispensa-mezzanotte.patch` contiene la modifica e il test per la revisione. È esterna al branch e disponibile solo in questa VM. Prima di pubblicare, integrare la correzione approvata e ripetere i controlli.

## 3. Mappa tecnica (orientamento, non nuova architettura)
| Area | Punto d'ingresso |
|---|---|
| Planner deterministico, porzioni, filtri, ricette | lib/dispensa/planner.ex, portions.ex, stores.ex, priv/recipes.json |
| Stato cucina versionato, routine, pasti, scorte | lib/dispensa/kitchen.ex, preparations.ex, meal_changes.ex |
| Catalogo statico/dinamico, fonti e barcode | priv/catalog.json, priv/products/, lib/dispensa/discovery/, barcode.ex |
| Importazioni e corrispondenze scontrini | lib/dispensa/imports.ex, lib/dispensa/imports/, lib/dispensa_web/import_live.ex |
| UI mobile e interazioni | lib/dispensa_web/home_live.ex, screens.ex, screens/*.html.heex, priv/static/app.js, app.css |
| Account/AI/benessere | accounts.ex, ai_access.ex, ai_client.ex, ai_pricing.ex, wellness.ex, profile.ex |
| Configurazione e rilascio | mix.exs, mix.lock, config/, Dockerfile, app.json, .github/workflows/dokku-deploy.yml |
| Regressioni | test/dispensa/, test/dispensa_web/ |

## 4. Ambiente di sviluppo verificato

- Elixir 1.18.4 ed Erlang/OTP 27.3.4.1 estratti dall'immagine di build del [Dockerfile](../Dockerfile). Hex 2.8.0, Rebar3 3.22.0, compilatori C/C++, Git e certificati CA. Disponibili anche Tesseract italiano e inglese, ZBar, djpeg, ImageMagick e util-linux. Gli asset Phoenix non richiedono Node.
- PostgreSQL 18.7 in Docker locale con porta 5432 vincolata a 127.0.0.1. Database separati `dispensa_dev` e `dispensa_test`, entrambi con le migrazioni `create_kitchen` e `add_accounts` applicate. Dati sintetici, nessuna chiave OpenAI, credenziale VPS o copia di dati reali.
- In questa VM le variabili sono in `.env` locale ignorato da Git. Da una nuova shell nello stesso clone eseguire i comandi seguenti. Se il container è fermo, riavviarlo prima con `docker start dispensa-db`.

```sh
cd /workspace/Dispensa
. ./.env
elixir --version
docker exec dispensa-db pg_isready -U postgres
mix deps.get --check-locked
mix setup
mix format --check-formatted
mix test test/dispensa/kitchen_test.exs test/dispensa/stores_test.exs test/dispensa_web/home_live_test.exs
MIX_ENV=test mix test
git diff --check
```

Per l'avvio usare `mix phx.server` e [localhost:4000](http://localhost:4000) come nel [README](../README.md#avvio-locale). Usare il nome localhost anche nel browser per il controllo di origine del WebSocket.

Su una VM nuova predisporre il runtime e un ruolo PostgreSQL locale abilitato alla creazione dei due database e alle migrazioni. Impostare `DATABASE_URL`, `TEST_DATABASE_URL` e `DISPENSA_PASSWORD` solo per lo sviluppo. Installare Hex e Rebar con `mix local.hex --force` e `mix local.rebar --force` prima di recuperare le dipendenze.

Qui il client HTTP di Mix ha ricevuto 503. Sono stati usati gli archivi ufficiali via HTTPS con verifica SHA-512, un intermediario temporaneo su loopback per inoltrare i metadati firmati di Hex e i pacchetti, e il binario di LazyHTML 0.1.17 con SHA-256 verificato. Il file `mix.lock` è invariato. L'intermediario è stato arrestato. La shell configurata usa la cache offline associata al mirror locale. Per scaricare nuove dipendenze con accesso diretto funzionante, rimuovere dalla shell `HEX_OFFLINE` e `HEX_MIRROR`.

Il primo passaggio di integrazione è limitato alla documentazione e al collaudo. Far approvare la revisione prima di un eventuale push o merge su master. Valutare a parte una CI di sola verifica per le PR, senza modificare il deploy.

## 5. Contesto recuperato e limiti
- Fonte utente, conversazione "Creare un app vegan" del 19–21/12/2026, estratti recuperati: VPS esistente con Ananda/PostgreSQL; Elixir e repo privato approvati; catalogo vegano, importazioni/proposte vegane e aggiunta personale manuale libera; budget OpenAI cumulativo 10 USD/account; tempo per singolo pasto, settimana ricorrente e eccezioni puntuali. Implementazione riscontrabile nel README e codice.
- Chat precedente riportava funzioni di import foto/scontrini, catalogo, avanzi, correzioni, budget e scadenze. Il README attuale è più preciso delle cifre storiche sui prodotti; non assumere quantità in produzione da conteggi precedenti.
- Notion: controllata guida, ricerca Dispensa, vegan, specifiche e destinazioni private Documenti/Memories; non trovato documento Dispensa esistente. Gli estratti ricordano una specifica e un archivio prodotti ma non sono stati reperiti nel workspace: non considerarli verificati né copiare dati alimentari personali. Se recuperata la chat completa, confrontare con il README e integrare solo requisiti ancora validi e non duplicati.
- Non disponibili: working tree non committati della chat precedente, eventuali decisioni non emerse dagli estratti, stato effettivo di accesso autenticato in produzione. Non assumere che tutto sia stato recuperato. Richiedere soltanto chiarimenti che cambiano il task; non inventare roadmap.
