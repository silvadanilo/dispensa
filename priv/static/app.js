const csrf = document.querySelector("meta[name=csrf-token]").content
const Kitchen = {
  mounted() {
    this.updatePanel()
    this.onKey = event => {
      if (!this.panel || event.key !== 'Tab') return
      const focus = [...this.panel.querySelectorAll("button:not(:disabled),a,input:not(:disabled),select,textarea")]
      const first = focus[0], last = focus.at(-1)
      if (event.shiftKey && document.activeElement === first) {
        event.preventDefault()
        last.focus()
      } else if (!event.shiftKey && document.activeElement === last) {
        event.preventDefault()
        first.focus()
      }
    }
    this.onClick = event => {
      if (event.target.closest('button[phx-click="nav"]')) window.scrollTo(0,0)
    }
    document.addEventListener('keydown', this.onKey)
    this.el.addEventListener('click', this.onClick)
  },
  updated() { this.updatePanel() },
  destroyed() {
    document.removeEventListener('keydown', this.onKey)
    this.el.removeEventListener('click', this.onClick)
    clearTimeout(this.timer)
  },
  updatePanel() {
    const next = this.el.querySelector('[role=dialog]')
    if (next !== this.panel) {
      if (next) {
        if (!this.panel) this.before = document.activeElement
        next.querySelector('.close').focus({preventScroll:true})
      } else if (this.before) this.before.focus({preventScroll:true})
      this.panel = next
    }
    clearTimeout(this.timer)
    const notice = this.el.querySelector('.notice.info')
    if (notice) this.timer = setTimeout(() => this.pushEvent("dismiss", {}), 4000)
  }
}
const Profile = {
  mounted() { this.stage = this.el.dataset.stage },
  updated() {
    if (this.stage !== this.el.dataset.stage || this.el.querySelector('.status-banner')) {
      this.stage = this.el.dataset.stage
      window.scrollTo(0, 0)
    }
    const log = this.el.querySelector('#conversation')
    if (log && log.lastElementChild !== this.lastMessage) {
      this.lastMessage = log.lastElementChild
      log.scrollTop = log.scrollHeight
    }
  }
}

const Voice = {
  mounted() {
    this.button = this.el.querySelector('[data-record]')
    this.status = this.el.querySelector('#recording-status')
    this.button.addEventListener('click', () => this.record())
    this.onHide = () => { if (document.hidden) this.stop(true) }
    document.addEventListener('visibilitychange', this.onHide)
    if (!window.MediaRecorder || !navigator.mediaDevices?.getUserMedia) {
      this.button.disabled = true
      this.status.textContent = 'Microfono non disponibile. Puoi usare la dettatura della tastiera.'
    }
  },
  updated() {
    if (this.recorder?.state === 'recording') {
      if (this.el.dataset.busy === 'yes') this.stop(true)
      else this.state(true)
    }
  },
  destroyed() {
    this.unmounted = true
    document.removeEventListener('visibilitychange', this.onHide)
    this.stop(true)
  },
  disconnected() { this.stop(true) },
  state(active) {
    this.button.textContent = active ? 'Termina e trascrivi' : 'Registra vocale'
    this.button.classList.toggle('recording', active)
    this.el.querySelector('#message-form .primary').disabled = active || this.el.dataset.busy === 'yes'
  },
  stop(discard) {
    this.discard = discard
    clearTimeout(this.timer)
    if (this.recorder?.state === 'recording') this.recorder.stop()
    this.stream?.getTracks().forEach(t => t.stop())
    if (!this.unmounted) this.state(false)
  },
  async record() {
    if (this.recorder?.state === 'recording') { this.stop(false); return }
    if (this.waiting || this.el.dataset.busy === 'yes') return
    this.waiting = true
    try {
      const mime = ['audio/webm;codecs=opus','audio/mp4','audio/ogg;codecs=opus'].find(t => MediaRecorder.isTypeSupported(t))
      if (!mime) throw new Error('unsupported')
      this.stream = await navigator.mediaDevices.getUserMedia({audio:true})
      if (this.unmounted || this.el.dataset.busy === 'yes' || document.hidden) { this.stop(true); return }
      this.discard = false
      this.recorder = new MediaRecorder(this.stream, {mimeType: mime, audioBitsPerSecond:64000})
      const chunks = []
      this.recorder.ondataavailable = e => { if (e.data.size) chunks.push(e.data) }
      this.recorder.onerror = () => this.stop(true)
      this.recorder.onstop = () => {
        if (this.unmounted) return
        this.state(false)
        if (this.discard || chunks.length === 0) { this.status.textContent = 'Registrazione interrotta. Riprova.'; return }
        const type = mime.split(';')[0]
        const ext = type === 'audio/mp4' ? 'm4a' : type.split('/')[1]
        const file = new File(chunks, 'vocale.' + ext, {type})
        if (file.size > 4000000) { this.status.textContent = 'Audio oltre i 4 MB. Registra un messaggio più breve.'; return }
        this.status.textContent = 'Controlla la trascrizione prima di inviarla.'
        this.upload('voice', [file])
      }
      this.recorder.start()
      this.status.textContent = 'Registrazione in corso. Si fermerà dopo 60 secondi.'
      this.state(true)
      this.timer = setTimeout(() => this.stop(false), 60000)
    } catch {
      this.stop(true)
      this.status.textContent = 'Microfono non disponibile. Verifica i permessi o scrivi il messaggio.'
    } finally { this.waiting = false }
  }
}

const liveSocket = new LiveView.LiveSocket("/live", Phoenix.Socket, {params:{_csrf_token:csrf},hooks:{Kitchen, Profile, Voice}})
liveSocket.connect()
if ("serviceWorker" in navigator) navigator.serviceWorker.register("/sw.js").catch(()=>{})
