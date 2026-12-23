defmodule DispensaWeb.AccountHTML do
  use Phoenix.Component

  def login(assigns) do
    ~H"""
    <main class="gate account-page">
      <.top title="Dispensa">
        Cosa mangiare, cosa comprare, cosa c’è in casa. Tutto parte da un piano fatto con te.
      </.top>
      <form method="post" action="/login">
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
          <small id="owner-note">Se gestisci tu questa Dispensa, lascialo vuoto.</small>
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
        <a href="/registrati" class="text-btn">Ho un invito</a>
      </form>
    </main>
    """
  end

  def signup(assigns) do
    ~H"""
    <main class="gate account-page">
      <.top title="La tua dispensa">
        Menù, voti, scorte e diario sono solo tuoi, separati da quelli degli altri.
      </.top>
      <form method="post" action="/registrati">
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
            Da 3 a 32 caratteri: lettere senza accenti, numeri, punti e trattini. Il primo è una lettera o un numero.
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
        <a href="/login" class="text-btn">Ho già un account</a>
      </form>
    </main>
    """
  end

  attr :title, :string, required: true
  slot :inner_block, required: true

  defp top(assigns) do
    ~H"""
    <header class="gate-top">
      <div>
        <h1>{@title}</h1>
        <p>{render_slot(@inner_block)}</p>
        <img class="plate" src="/art/logo.svg" width="230" height="230" alt="" />
      </div>
    </header>
    """
  end

  def invites(assigns) do
    ~H"""
    <main class="gate plain invitation-page">
      <header class="head">
        <a href="/impostazioni" class="back">
          <DispensaWeb.Parts.icon name="back" size={20} />Impostazioni
        </a>
      </header>
      <div class="invites">
        <div class="block">
          <h1>Invita una persona</h1>
          <p>
            Avrà una cucina sua, con piano, menù e scorte separati dai tuoi. Il codice vale per una sola registrazione e scade dopo sette giorni.
          </p>
          <form method="post" action="/inviti">
            <.csrf />
            <button class="primary" type="submit">Genera un codice</button>
          </form>
        </div>
        <section :if={@created} class="block invitation-code" role="status">
          <h2>Invito n. {@created.id}</h2>
          <code>{@created.code}</code>
          <p>
            Copialo ora e mandalo in privato: quando lasci la pagina non lo rivedi più. Chi lo riceve apre Dispensa, tocca «Ho un invito» e lo incolla.
          </p>
        </section>
        <h2 class="pad">Inviti in attesa</h2>
        <p :if={@invites == []} class="block muted">Nessuno.</p>
        <form
          :for={invite <- @invites}
          method="post"
          action={"/inviti/#{invite.id}/revoca"}
          data-confirm="Revocare questo invito? Il codice non funzionerà più."
          class="row"
        >
          <.csrf />
          <span class="text">
            <b>Invito n. {invite.id}</b>
            <small>Scade il {expires(invite.expires_at)}</small>
          </span>
          <button
            type="submit"
            class="secondary small"
            aria-label={"Revoca invito n. #{invite.id}"}
          >
            Revoca
          </button>
        </form>
      </div>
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
