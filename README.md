# Dispensa

Applicazione privata per un singolo nucleo domestico. Organizza il menù vegano settimanale in base a obiettivi nutrizionali, voti e tempo di preparazione. Registrare un pasto aggiorna il diario, le scorte e la lista della spesa. Tutti i dispositivi con accesso condividono gli stessi dati.

## Supermercati e prodotti

In **Preferenze → Supermercati preferiti** si possono selezionare più catene. La scelta vale per i prossimi menù. La settimana aperta cambia solo se si seleziona la rigenerazione, che preserva pasti fissati e registrati. Senza preferenze sono disponibili tutti i negozi.

- **Scopri** si apre sui negozi preferiti e sugli alimenti Base. È possibile passare a tutti i prodotti o a un solo negozio. Le idee veloci usano prodotti del catalogo senza voto o scorte e collegati a una ricetta rapida. Non c’è un aggiornamento automatico dai supermercati. I numeri indicano le schede disponibili, non la giacenza in negozio.
- **Menù** favorisce gli acquisti nei negozi scelti. Il filtro esclusivo ammette questi negozi e gli alimenti Base. Può lasciare pasti vuoti. Una sostituzione richiesta esplicitamente con le sole scorte usa invece ciò che è già disponibile.
- **Spesa** sceglie un solo negozio per prodotto. Per la stessa confezione venduta in più catene, il campo facoltativo `also_at` nel catalogo associa ogni ulteriore catena alla sua fonte. Quantità, scorta e voto rimangono unici.

L’accesso attuale identifica sempre la cucina esistente `home`. Le preferenze risiedono nel suo documento PostgreSQL insieme a pasti, scorte e voti. La persistenza distingue anche documenti individuali senza ereditare i negozi del proprietario. Non sono ancora disponibili registrazione o accessi individuali.

## Avvio locale

Il [Dockerfile](Dockerfile) usa Elixir 1.18.4 e Erlang/OTP 27.3.4.1. Servono PostgreSQL, Hex e Rebar. Gli asset provengono dalle dipendenze Phoenix, senza Node.js.

Imposta `DATABASE_URL` e `TEST_DATABASE_URL` su due database locali distinti, rispettivamente `dispensa_dev` e `dispensa_test`. Il ruolo deve poterli creare se mancano ed eseguire le migrazioni. Scegli una `DISPENSA_PASSWORD` locale.

```sh
mix setup
mix test
mix phx.server
```

Apri [localhost:4000](http://localhost:4000). Gli obiettivi giornalieri sono modificabili. Il pianificatore cerca di avvicinarsi alla media settimanale senza garantirne la corrispondenza esatta.

## Pubblicare un aggiornamento

Produzione: [Dispensa](https://dispensa.html5.it). Dal ramo `master` basta eseguire:

```sh
git push origin master
```

Il [workflow di GitHub Actions](https://github.com/silvadanilo/dispensa/actions/workflows/dokku-deploy.yml) esegue `mix test` con PostgreSQL. Se i test passano, invia lo stesso commit a Dokku e verifica che `/health` risponda `ok` via HTTPS. Anche un merge su `master` avvia il deploy. Per correggere una versione già pubblicata, crea un commit di revert e fai push normalmente.

La sessione che fa il push deve avere solo accesso in scrittura a GitHub. La chiave privata è nel secret Actions `DOKKU_SSH_PRIVATE_KEY`. Sulla VPS la riga `github-actions-dispensa` in `/home/dokku/.ssh/authorized_keys` limita la chiave al comando `git-receive-pack 'dispensa'`. La chiave pubblica del server è in [`.github/dokku_known_hosts`](.github/dokku_known_hosts).

## Primo deploy su una nuova VPS

Predisponi un dominio con DNS verso la VPS, accesso Git via SSH e i plugin [Postgres](https://github.com/dokku/dokku-postgres) e [Let's Encrypt](https://github.com/dokku/dokku-letsencrypt). Usa nomi liberi per la nuova app `dispensa` e il nuovo servizio isolato `dispensa-db`. Il collegamento imposta `DATABASE_URL` e il database contiene anche le tabelle Oban.

Nella shell della VPS imposta `PHX_HOST` al solo dominio, `DISPENSA_PASSWORD` a una password casuale di almeno 16 byte e `OFF_CONTACT` a un contatto pubblico per Open Food Facts. Carica i segreti da un gestore di credenziali. Il comando genera `SECRET_KEY_BASE` una sola volta, con almeno 64 byte.

```sh
dokku apps:create dispensa
dokku builder:set dispensa selected dockerfile
dokku git:set dispensa deploy-branch master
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
git push dokku HEAD:master
```

Dokku esegue `/app/bin/migrate` in predeploy tramite [app.json](app.json). Il processo web avvia `/app/bin/server`. Dokku verifica `/health` prima di inviare traffico al nuovo container. I valori predefiniti sono `PORT=5000` e `POOL_SIZE=5`.

Dopo il primo push abilita HTTPS sulla VPS. Imposta `ACME_EMAIL` per il certificato e verifica che sia previsto il rinnovo automatico.

```sh
dokku letsencrypt:set dispensa email "${ACME_EMAIL:?}"
dokku letsencrypt:enable dispensa
dokku ports:report dispensa
```

Il proxy deve inoltrare HTTPS sulla porta interna 5000, con `X-Forwarded-Proto` e WebSocket su `/live`. In produzione la sessione richiede HTTPS. Se usi il proxy di Cloudflare, attivalo solo dopo aver verificato il certificato sulla VPS e imposta SSL/TLS su `Full (strict)`.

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
