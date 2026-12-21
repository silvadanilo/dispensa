# Dispensa — passaggio a Codex Cloud

Ultima verifica: 21 dicembre 2026. Questa pagina integra il [README](../README.md), non lo sostituisce. Aggiornare le informazioni temporali alla fine dei compiti; non usare gli SHA storici come ref correnti senza verificare.

## 1. Fotografia verificata su GitHub
- Repository privato: [silvadanilo/dispensa](https://github.com/silvadanilo/dispensa). Ramo di produzione `master`, commit [81dda20e](https://github.com/silvadanilo/dispensa/commit/81dda20eedca83154f0afc5858ea437708980da9), 21/12, settimana tipo ed eccezioni per giorno/data e pasto.
- [GitHub Actions run 50828124727](https://github.com/silvadanilo/dispensa/actions/runs/50828124727): job test riuscito, log 356 test / 0 errori; job deploy riuscito (invio a Dokku e controllo HTTPS /health). Terminato alle 16:00 circa ora italiana. Produzione [dispensa.html5.it](https://dispensa.html5.it). Non verificata in questa ricognizione una sessione autenticata.
- [feature/colazioni-automatiche](https://github.com/silvadanilo/dispensa/tree/feature/colazioni-automatiche) a [a3f7b5b8](https://github.com/silvadanilo/dispensa/commit/a3f7b5b8d7b7fa39b0934f326d9fab4874564634): 1 commit avanti, 0 indietro rispetto al master verificato; 12 file cambiati, nessuna run push associata e nessuna PR aperta al momento dell'audit. NON in produzione. Vedi §2.
- `feature/tempi-per-pasto` identico a master; `feature/identita-prodotti` 2 commit indietro; `feature/receipt-product-recovery-e7d0d51` 6 indietro; nessun commit esclusivo di quei tre branch. Non eliminarli automaticamente.
- Verificato l'albero remoto completo: prima della migrazione l'unico documento di progetto Markdown era il README (circa 29 KB); nessun AGENTS.md esistente. La documentazione è stata salvata su `docs/codex-handoff`, senza modifiche applicative, migrazioni DB, merge su master o deploy.

## 2. Prima attività: revisionare la correzione delle colazioni
Richiesta utente del 21/12: non vengono più generate automaticamente le colazioni. Il lavoro precedente ha individuato due cause (resoconto della chat e diff coerente): tutte le ricette breakfast precedenti richiedevano KoRo; una settimana salvata non tentava di completare i vuoti dopo il cambio del filtro.
Il commit a3f7b5b8 aggiunge:
- cinque ricette senza KoRo, incluso Sojasun limone + Cruesli, in priv/recipes.json;
- `Kitchen.fill_missing/5`: tenta soltanto slot assenti da oggi in avanti, lasciando intatti piatti/porzioni, scorte, routine ed eccezioni, non salva se nessuna differenza;
- richiamo su apertura settimana, salvataggio supermercati e rimozione voto di una stella; spiegazioni dei vuoti per catalogo, voti, negozi e tempo; update README/UI;
- test Kitchen, Stores, HomeLive. La chat precedente riporta 363 test superati; NON riverificati nell'audit, non attestati dalla CI GitHub per questo SHA.

Criteri di accettazione da verificare prima di pubblicare:
1. Con Lidl, Esselunga e Tigros e filtro esclusivo, senza KoRo, settimana completa (28 slot) nelle quattro modalità di cucina, salvo ulteriori esclusioni reali; non ignorare i filtri per forzare un risultato.
2. Una settimana già parziale si completa solo per vuoti da oggi (fuso Europe/Rome) in poi; niente cambi ai pasti scelti, fissati o registrati, niente consumo anticipato di scorta. Rispettare routine ed eccezioni e non creare scritture ripetute se nulla cambia.
3. Stato vuoto comprensibile e azione coerente se nessuna ricetta compatibile; rimozione esclusione consente un nuovo tentativo.
4. Eseguire i test di regressione e intera suite su DB isolato; verificare diff README e mobile UI con dati sintetici. Evidenziare rischi, conflitti, e differenza tra test locali e CI. Nessun merge/deploy in questa fase.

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

## 4. Setup Codex Cloud (proposta da collaudare)
1. In Codex Cloud selezionare il repository privato e creare un ambiente di sviluppo dedicato; non cambiare hosting, DNS o DB di produzione. Non concedere accesso al server o alle credenziali del deploy. Il workflow già esistente possiede il proprio secret.
2. Allineare runtime al Dockerfile/CI: Elixir 1.18.4, Erlang/OTP 27.3.4.1, PostgreSQL 18 (CI); Hex/Rebar, build-essential, git, ca-certificates. Non serve Node. Per verifiche OCR locali installare anche i pacchetti del runtime Dockerfile (tesseract italiano/inglese, zbar, JPEG, ImageMagick, util-linux).
3. Avviare PostgreSQL locale nella VM e creare/configurare un ruolo locale con permesso di creare DB e fare migrazioni. Usare esclusivamente DB locali `dispensa_dev` e `dispensa_test`. I default in config/runtime.exs sono `ecto://postgres:postgres@localhost/dispensa_dev` e analogo test; usare tali credenziali solo in VM isolata oppure sostituirle con quelle locali. Non importare una copia della produzione.
4. Script di setup indicativo (dopo che runtime e Postgres sono disponibili; non eseguito in questo audit, da adattare al provisioning effettivo):
```sh
set -eu
elixir --version
pg_isready
export DATABASE_URL=ecto://postgres:postgres@localhost/dispensa_dev
export TEST_DATABASE_URL=ecto://postgres:postgres@localhost/dispensa_test
mix local.hex --force
mix local.rebar --force
mix deps.get --check-locked
mix setup
MIX_ENV=test mix test
```
Configurare queste variabili locali anche per le sessioni successive, non solo nel processo di setup. Dovessero mancare strumenti o rete per scaricare dipendenze, risolvere nel setup e non sostituire i test con dichiarazioni. Per eseguire il server locale: `mix phx.server` (porta 4000, loopback). Usare credenziali di test/locali, API simulate; nessun secret reale. Ripetere verifica baseline su master e sul branch colazioni.
5. Il primo task deve integrare solo la documentazione di migrazione nel branch colazioni (merge del branch docs-only `docs/codex-handoff` nel branch feature, oppure cherry-pick dei soli commit di documentazione, dopo verifica; non toccare `master`) e collaudare §2–4. Nessuna pubblicazione. Far approvare la review prima di un eventuale push/merge master; la CI attuale parte solo su master, dunque non è un gate PR pre-merge. Valutare in un task separato una CI di sola verifica per PR, senza modificare il deploy ora.

## 5. Contesto recuperato e limiti
- Fonte utente, conversazione "Creare un app vegan" del 19–21/12/2026, estratti recuperati: VPS esistente con Ananda/PostgreSQL; Elixir e repo privato approvati; catalogo vegano, importazioni/proposte vegane e aggiunta personale manuale libera; budget OpenAI cumulativo 10 USD/account; tempo per singolo pasto, settimana ricorrente e eccezioni puntuali. Implementazione riscontrabile nel README e codice.
- Chat precedente riportava funzioni di import foto/scontrini, catalogo, avanzi, correzioni, budget e scadenze. Il README attuale è più preciso delle cifre storiche sui prodotti; non assumere quantità in produzione da conteggi precedenti.
- Notion: controllata guida, ricerca Dispensa, vegan, specifiche e destinazioni private Documenti/Memories; non trovato documento Dispensa esistente. Gli estratti ricordano una specifica e un archivio prodotti ma non sono stati reperiti nel workspace: non considerarli verificati né copiare dati alimentari personali. Se recuperata la chat completa, confrontare con il README e integrare solo requisiti ancora validi e non duplicati.
- Non disponibili: working tree non committati della chat precedente, eventuali decisioni non emerse dagli estratti, test locali della correzione, stato effettivo di accesso autenticato e configurazione Codex Cloud. Non assumere che tutto sia stato recuperato. Richiedere soltanto chiarimenti che cambiano il task; non inventare roadmap.

## 6. Roadmap prioritaria — generazione dinamica delle ricette (decisione del 21/12/2026)

**Requisito approvato da Danilo:** i piatti devono essere generati dinamicamente in base ai prodotti disponibili; non limitarsi alle ricette statiche. È una funzionalità fondamentale, priorità alta subito dopo la verifica della correzione delle colazioni. L'ampliamento del catalogo deve tradursi in nuove proposte utilizzabili senza aggiungere manualmente una ricetta per ogni prodotto. Esplorare anche gli archivi di cucina vegana per ispirarsi a combinazioni e preparazioni realmente pubblicate, adattandole agli obiettivi individuali. L'implementazione e i dettagli sottostanti sono una proposta, non funzionalità già disponibili.

### Direzione tecnica proposta
- Conservare ricette curate esistenti come baseline/fallback, affiancarle a un generatore di ricette compatibili con ingredienti reali, non un elenco di combinazioni codificate prodotto per prodotto.
- Classificare gli alimenti per ruolo culinario, compatibilità, modalità di preparazione, unità e stato (pronto, crudo, secco, cotto, ecc.). Modellare template riutilizzabili (colazione yogurt/cereali, porridge, bowl, pasta, wrap, zuppa, insalata, piatto pronto con accompagnamento), rapporti e intervalli di quantità, ingredienti essenziali/facoltativi, sostituzioni consentite e regole di gusto/tecnica; distinguere il tempo attivo da quello totale. Gestire metadati insufficienti senza inventare classificazioni o valori nutrizionali.
- Generare candidati dal catalogo vegano verificato e idoneo (inclusi nuovi arrivi), rispettando scorte, negozi, disponibilità per pasto, preferenze/voti, unità, formati, scadenze e vincoli esistenti. Non affermare giacenza in negozio in assenza di evidenza. In modalità sole scorte utilizzare soltanto quantità effettive disponibili secondo la semantica già documentata; nessun consumo anticipato. Mantenere separati i prodotti manuali non idonei alle proposte automatiche.
- Integrare in modo incrementale il planner e le porzioni deterministiche già esistenti: calcolo di energia/macronutrienti dai valori del prodotto selezionato, ottimizzazione del totale settimanale, varietà e utilizzo confezioni, con quantità culinarie realistiche. Non cambiare arbitrariamente i target o promettere corrispondenza esatta. La qualità culinaria è un criterio esplicito, non solo il punteggio nutrizionale.
- Controllare esplosione combinatoria con filtri preliminari, generazione limitata e ranking riproducibile; preservare identità stabile e snapshot/versione di ingredienti/porzioni/istruzioni per pasti salvati. Nessun cambiamento retroattivo ai pasti esistenti, scorte o diario. Prototipare dapprima colazioni e bowl/ricette semplici, poi estendere alle altre famiglie; eventuali chiamate AI solo opzionali, con i consensi e budget esistenti, mai indispensabili per generare il menù.
- Introdurre feedback su piatti/varianti e test su qualità e ripetitività. Usare ingredienti e sostituzioni coerenti: non creare combinazioni casuali solo per raggiungere calorie/proteine.

### Fonti di ispirazione, da valutare
Prima ricognizione web del 21/12/2026; non è stata effettuata alcuna importazione né verificata una licenza generale di riutilizzo.
- [Vegolosi — ricette vegane](https://www.vegolosi.it/ricette-vegane/): archivio italiano con oltre 2.500 ricette dichiarate testate e fotografate, categorie per ingrediente e tipo di piatto.
- [Cucina Botanica](https://www.cucinabotanica.com/): preparazioni vegetali semplici, tempi, ingredienti e suggerimenti di sostituzione; utile per il mercato italiano.
- [Pick Up Limes — ricette pubbliche ricche di proteine](https://www.pickuplimes.com/recipe/?public=on&sb=protein): spunti per piatti proteici, colazioni e cucina internazionale; separare contenuti pubblici e premium.
- [The Vegan Society](https://www.vegansociety.com/lifestyle/recipes): idee per categorie e preparazioni; il sito specifica che le ricette appartengono agli autori, richiedere autorizzazione per ripubblicarle.
- [Wikibooks Cookbook](https://en.wikibooks.org/wiki/Cookbook:Table_of_Contents): possibile fonte aperta, da verificare a livello di singola pagina e licenza/attribuzione. Valutare altre fonti con API, licenze aperte o accordi espliciti prima di importazioni sistematiche.

Nel task di ricerca confrontare copertura, veganismo effettivo, tempi, unità/ingredienti, nutrienti disponibili e qualità/tracciabilità; registrare fonte URL, autore, data, licenza e modifiche. Usare idee/tecniche generali, scrivere istruzioni originali e collegare le fonti; non copiare sistematicamente foto, testo, database o contenuti premium senza autorizzazione; rispettare termini, licenze e limiti di accesso. I valori nutrizionali vanno ricalcolati dopo ogni adattamento sulla base dei prodotti effettivi, non trasferiti dalla ricetta fonte. Le ricette pubblicate sono fonte d'ispirazione, non garanzia di gusto o idoneità individuale.

### Criteri di accettazione iniziali
1. Aggiungere al catalogo di test un nuovo prodotto vegano compatibile con un template, senza modificare priv/recipes.json: il prodotto diventa candidabile e può apparire in una nuova proposta valida.
2. Cambiare supermercati o scorte (incluse incompatibilità/esclusioni): rigenerare candidati coerenti senza violare i filtri. Se non esistono alternative, spiegare il motivo; non introdurre prodotti non vegani o manual-only.
3. Produrre più varianti sensate per ogni famiglia supportata; calcolare i totali dai singoli prodotti e quantità, mantenere varietà e tempi reali, conservare snapshot dei pasti fissati/registrati e rispettare eccezioni.
4. Test deterministici, regressione rispetto alle ricette statiche, convalida su casi sintetici realistici e verifica mobile; nessuna chiamata a pagamento necessaria. Prima misurare qualità dei candidati e costo computazionale, poi estendere progressivamente.
