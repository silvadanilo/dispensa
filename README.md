# Dispensa

Applicazione privata per un singolo nucleo domestico. Organizza il menù vegano settimanale in base a obiettivi nutrizionali, voti e tempo di preparazione. Registrare un pasto aggiorna il diario, le scorte e la lista della spesa. Tutti i dispositivi con accesso condividono gli stessi dati.

## Avvio locale

Il [Dockerfile](Dockerfile) usa Elixir 1.18.4 e Erlang/OTP 27.3.4.1. Servono PostgreSQL, Hex e Rebar. Gli asset provengono dalle dipendenze Phoenix, senza Node.js.

Imposta `DATABASE_URL` e `TEST_DATABASE_URL` su due database locali distinti, rispettivamente `dispensa_dev` e `dispensa_test`. Il ruolo deve poterli creare se mancano ed eseguire le migrazioni. Scegli una `DISPENSA_PASSWORD` locale.

```sh
mix setup
mix test
mix phx.server
```

Apri [localhost:4000](http://localhost:4000). Gli obiettivi giornalieri sono modificabili. Il pianificatore cerca di avvicinarsi alla media settimanale senza garantirne la corrispondenza esatta.

## Primo deploy su Dokku

Predisponi un dominio con DNS verso la VPS, accesso Git via SSH e i plugin [Postgres](https://github.com/dokku/dokku-postgres) e [Let's Encrypt](https://github.com/dokku/dokku-letsencrypt). Usa nomi liberi per la nuova app `dispensa` e il nuovo servizio isolato `dispensa-db`. Il collegamento imposta `DATABASE_URL` e il database contiene anche le tabelle Oban.

Nella shell della VPS imposta `PHX_HOST` al solo dominio, `DISPENSA_PASSWORD` a una password casuale di almeno 16 byte e `OFF_CONTACT` a un contatto pubblico per Open Food Facts. Carica i segreti da un gestore di credenziali. Il comando genera `SECRET_KEY_BASE` una sola volta, con almeno 64 byte.

```sh
dokku apps:create dispensa
dokku builder:set dispensa selected dockerfile
dokku git:set dispensa deploy-branch main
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
git push dokku HEAD:main
```

Dokku esegue `/app/bin/migrate` in predeploy tramite [app.json](app.json). Il processo web avvia `/app/bin/server`. I valori predefiniti sono `PORT=5000` e `POOL_SIZE=5`. Per gli aggiornamenti ripeti solo il push dopo aver verificato il backup del database.

Dopo il primo push abilita HTTPS sulla VPS. Imposta `ACME_EMAIL` per il certificato e verifica che sia previsto il rinnovo automatico.

```sh
dokku letsencrypt:set dispensa email "${ACME_EMAIL:?}"
dokku letsencrypt:enable dispensa
dokku ports:report dispensa
```

Il proxy deve inoltrare HTTPS sulla porta interna 5000, con `X-Forwarded-Proto` e WebSocket su `/live`. In produzione la sessione richiede HTTPS.

## Verifica dopo il deploy

```sh
curl -fsS "https://${PHX_HOST:?}/health"
curl -sS -D - -o /dev/null "https://$PHX_HOST/"
```

1. Verifica che `/health` restituisca `ok` e che `/` senza sessione reindirizzi a `/login`.
2. Accedi, modifica una quantità in dispensa e ricarica la pagina. La modifica deve persistere. Ripristina la quantità precedente.
3. Nei browser compatibili aggiungi la PWA alla schermata Home. LiveView richiede una connessione al server anche dopo l'installazione. Le modifiche offline non vengono sincronizzate.

## Catalogo e codici a barre

[Prodotti](priv/catalog.json) e [ricette](priv/recipes.json) sono inclusi nella release. Il catalogo è parziale, contiene anche stime e non rileva la disponibilità nei punti vendita. Confronta ingredienti e valori per 100 g o 100 ml con la confezione. Il controllo automatico degli ingredienti non certifica l'idoneità vegana né esclude allergeni.

La ricerca per codice a barre invia il codice a [Open Food Facts](https://world.openfoodfacts.org/) e presenta una bozza da confermare. `OFF_CONTACT` compare nello `User-Agent` delle richieste. Se il servizio è irraggiungibile, resta disponibile l'inserimento manuale.

Dati delle ricerche per codice a barre © contributori di Open Food Facts, distribuiti con licenza [Open Database License (ODbL) 1.0](https://opendatacommons.org/licenses/odbl/1-0/).
