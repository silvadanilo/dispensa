defmodule DispensaWeb.AccountHTML do
  use Phoenix.Component

  def login(assigns) do
    ~H"""
    <main class="login account-page">
      <form method="post" action="/login">
        <img src="/art/logo.svg" width="56" height="56" alt="" />
        <h1>Dispensa</h1>
        <.csrf />
        <label>
          Nome utente
          <input
            type="text"
            name="username"
            autocomplete="username"
            autocapitalize="none"
            spellcheck="false"
            maxlength="32"
            aria-describedby="owner-note"
          />
          <small id="owner-note">Se sei il proprietario, lascia vuoto questo campo.</small>
        </label>
        <label>
          Password
          <input
            type="password"
            id="password"
            name="password"
            autocomplete="current-password"
            required
          />
        </label>
        <p :if={@error} role="alert">{message(@error)}</p>
        <button class="primary" type="submit">Accedi</button>
        <a href="/registrati">Hai un invito? Registrati</a>
      </form>
    </main>
    """
  end

  def signup(assigns) do
    ~H"""
    <main class="login account-page">
      <form method="post" action="/registrati">
        <img src="/art/logo.svg" width="50" height="50" alt="" />
        <h1>Crea la tua dispensa</h1>
        <p class="muted">
          Il tuo menù, le tue preferenze e le tue scorte resteranno separati da quelli degli altri utenti.
        </p>
        <.csrf />
        <label>
          Codice d’invito
          <input
            name="invite_token"
            type="text"
            maxlength="64"
            required
            spellcheck="false"
            autocomplete="off"
          />
        </label>
        <label>
          Nome utente
          <input
            type="text"
            name="username"
            minlength="3"
            maxlength="32"
            required
            autocomplete="username"
            autocapitalize="none"
            spellcheck="false"
            aria-describedby="username-format"
          />
          <small id="username-format">
            Da 3 a 32 caratteri. Usa lettere senza accenti, numeri, punti, trattini o trattini bassi. Inizia con una lettera o un numero.
          </small>
        </label>
        <label>
          Password
          <input
            type="password"
            name="password"
            minlength="12"
            maxlength="128"
            required
            autocomplete="new-password"
            aria-describedby="password-format"
          />
          <small id="password-format">Almeno 12 caratteri. Conservala in un posto sicuro.</small>
        </label>
        <p :if={@error} role="alert">{message(@error)}</p>
        <button class="primary" type="submit">Crea account</button>
        <a href="/login">Hai già un account? Accedi</a>
      </form>
    </main>
    """
  end

  def invites(assigns) do
    ~H"""
    <main class="narrow invitation-page">
      <a href="/?tab=settings" class="text-btn">← Preferenze</a>
      <section>
        <p class="eyebrow">Accesso su invito</p>
        <h1>Invita una persona</h1>
      </section>
      <form method="post" action="/inviti" class="card">
        <.csrf />
        <p>
          Crea un codice da condividere in privato. Vale per una sola registrazione e scade dopo sette giorni.
        </p>
        <button class="primary" type="submit">Genera un invito</button>
      </form>
      <section :if={@created} class="card invitation-code" role="status">
        <h2>Invito n. {@created.id}</h2>
        <p>
          Chiedi alla persona invitata di aprire Dispensa, scegliere “Registrati” e inserire questo codice.
        </p>
        <code>{@created.code}</code>
        <small>Copia il codice ora. Una volta lasciata la pagina non potrai più visualizzarlo.</small>
      </section>
      <section>
        <h2>Inviti attivi</h2>
        <p :if={@invites == []} class="muted">Nessun invito in attesa.</p>
        <form
          :for={invite <- @invites}
          method="post"
          action={"/inviti/#{invite.id}/revoca"}
          data-confirm="Revocare questo invito? Il codice non sarà più utilizzabile."
          class="row"
        >
          <.csrf />
          <span>
            <strong>Invito n. {invite.id}</strong>
            <small>Scade il {expires(invite.expires_at)}</small>
          </span>
          <button type="submit" class="secondary" aria-label={"Revoca invito n. #{invite.id}"}>
            Revoca
          </button>
        </form>
      </section>
    </main>
    """
  end

  defp csrf(assigns) do
    ~H"""
    <input type="hidden" name="_csrf_token" value={Plug.CSRFProtection.get_csrf_token()} />
    """
  end

  defp message(:credentials), do: "Nome utente o password errati. Riprova."
  defp message(:owner), do: "Password errata. Riprova."
  defp message(:limit), do: "Troppi tentativi. Riprova tra un minuto."

  defp message(:invite),
    do: "Controlla il codice. L’invito potrebbe essere scaduto, revocato o già usato."

  defp message(:username), do: "Controlla il formato del nome utente."
  defp message(:password), do: "Scegli una password di almeno 12 caratteri e non più di 256 byte."
  defp message(:taken), do: "Nome utente già in uso. Scegline un altro con lo stesso invito."

  defp expires(seconds), do: DispensaWeb.Display.format_rome(seconds)
end
