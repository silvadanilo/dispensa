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

// Fixed-rate PCM lets the server verify the duration before paying for transcription.
async function voiceWav(chunks) {
  const rate = 16000
  const context = new OfflineAudioContext(1, 1, rate)
  const audio = await context.decodeAudioData(await new Blob(chunks).arrayBuffer())
  const frames = Math.min(audio.length, rate * 60)
  if (!frames || audio.sampleRate !== rate) throw new Error('invalid recording')
  const channels = Array.from({length: audio.numberOfChannels}, (_, i) => audio.getChannelData(i))
  const bytes = new ArrayBuffer(44 + frames * 2)
  const wav = new DataView(bytes)
  const tag = (offset, text) => new Uint8Array(bytes, offset, 4).set(new TextEncoder().encode(text))
  tag(0, 'RIFF')
  wav.setUint32(4, bytes.byteLength - 8, true)
  tag(8, 'WAVE')
  tag(12, 'fmt ')
  wav.setUint32(16, 16, true)
  wav.setUint16(20, 1, true) // PCM
  wav.setUint16(22, 1, true) // mono
  wav.setUint32(24, rate, true)
  wav.setUint32(28, rate * 2, true)
  wav.setUint16(32, 2, true)
  wav.setUint16(34, 16, true)
  tag(36, 'data')
  wav.setUint32(40, frames * 2, true)
  for (let i = 0; i < frames; i++) {
    let sample = 0
    for (const channel of channels) sample += channel[i]
    const pcm = Math.round(sample * 32768 / channels.length)
    wav.setInt16(44 + i * 2, Math.max(-32768, Math.min(32767, pcm)), true)
  }
  return new File([bytes], 'vocale.wav', {type:'audio/wav'})
}

const Voice = {
  mounted() {
    this.button = this.el.querySelector('[data-record]')
    this.status = this.el.querySelector('#recording-status')
    this.button.addEventListener('click', () => this.record())
    this.onHide = () => { if (document.hidden) this.stop(true) }
    document.addEventListener('visibilitychange', this.onHide)
    this.unsupported = !window.MediaRecorder || !window.OfflineAudioContext || !navigator.mediaDevices?.getUserMedia
    if (this.unsupported) {
      this.button.disabled = true
      this.status.textContent = 'Microfono non disponibile. Puoi usare la dettatura della tastiera.'
    }
  },
  updated() {
    if (this.unsupported) this.button.disabled = true
    if (this.recorder) {
      if (this.el.dataset.busy === 'yes') this.stop(true)
      else this.state(this.recorder.state === 'recording')
    }
  },
  destroyed() {
    this.unmounted = true
    document.removeEventListener('visibilitychange', this.onHide)
    this.stop(true)
  },
  disconnected() { this.stop(true) },
  state(active) {
    const disabled = this.el.dataset.busy === 'yes' || (!!this.recorder && !active)
    this.button.textContent = active ? 'Termina e trascrivi' : 'Registra vocale'
    this.button.classList.toggle('recording', active)
    this.button.disabled = this.unsupported || disabled
    this.el.querySelector('#message-form .primary').disabled = active || disabled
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
    if (this.waiting || this.recorder || this.el.dataset.busy === 'yes') return
    this.waiting = true
    this.discard = false
    try {
      const mime = ['audio/webm;codecs=opus','audio/mp4','audio/ogg;codecs=opus'].find(t => MediaRecorder.isTypeSupported(t))
      if (!mime) throw new Error('unsupported')
      this.stream = await navigator.mediaDevices.getUserMedia({audio:true})
      if (this.discard || this.unmounted || this.el.dataset.busy === 'yes' || document.hidden) { this.stop(true); return }
      this.recorder = new MediaRecorder(this.stream, {mimeType: mime, audioBitsPerSecond:64000})
      const chunks = []
      this.recorder.ondataavailable = e => { if (e.data.size) chunks.push(e.data) }
      this.recorder.onerror = () => this.stop(true)
      this.recorder.onstop = async () => {
        this.stop(this.discard)
        try {
          if (this.unmounted || this.discard || !chunks.length) return
          this.status.textContent = 'Preparazione del vocale…'
          const file = await voiceWav(chunks)
          if (this.unmounted || this.discard || document.hidden || this.el.dataset.busy === 'yes') return
          this.status.textContent = 'Controlla la trascrizione prima di inviarla.'
          this.upload('voice', [file])
        } catch {
          this.status.textContent = 'Audio non leggibile. Riprova o scrivi il messaggio.'
        } finally {
          this.recorder = null
          if (!this.unmounted) {
            if (this.discard || !chunks.length) this.status.textContent = 'Registrazione interrotta. Riprova.'
            this.state(false)
          }
        }
      }
      this.recorder.start()
      this.status.textContent = 'Registrazione in corso. Si fermerà dopo 60 secondi.'
      this.state(true)
      this.timer = setTimeout(() => this.stop(false), 60000)
    } catch {
      this.recorder = null
      this.stop(true)
      this.status.textContent = 'Microfono non disponibile. Verifica i permessi o scrivi il messaggio.'
    } finally { this.waiting = false }
  }
}

// Edit the whole schedule locally. Only the final submit runs the planner.
const MealTimes = {
  mounted() {
    const form = this.el
    const choices = [...form.querySelectorAll('[data-choice]')]
    const cells = [...form.querySelectorAll('[data-key]')]
    const submit = form.querySelector('button[type=submit]')
    const undo = form.querySelector('[data-undo]')
    const original = cells.map(cell => cell.dataset.mode)
    const history = []
    let choice = form.querySelector('[data-choice][aria-pressed=true]')

    const current = () => cells.map(cell => cell.dataset.mode)
    const render = modes => {
      let count = 0
      cells.forEach((cell, i) => {
        const mode = modes[i]
        const {short, label} = choices.find(b => b.dataset.choice === mode).dataset
        const changed = mode !== original[i]
        if (changed) count++
        cell.dataset.mode = mode
        cell.classList.toggle('changed', changed)
        cell.textContent = short
        cell.setAttribute('aria-label', cell.dataset.title + ' · ' + label + (changed ? ' · modificato' : ''))
        form.elements.namedItem('times[' + cell.dataset.key + ']').value = mode
      })
      undo.disabled = !history.length
      submit.disabled = count === 0
      submit.textContent = count === 0 ? 'Nessuna modifica' : count === 1 ? 'Aggiorna 1 pasto' : 'Aggiorna ' + count + ' pasti'
    }

    form.onclick = event => {
      const button = event.target.closest('button[type=button]')
      if (!button || button.disabled) return
      if (button.hasAttribute('data-choice')) {
        choice = button
        choices.forEach(b => b.setAttribute('aria-pressed', b === choice))
        return
      }
      if (button === undo) return render(history.pop())
      const before = current()
      const next = cells.map((cell, i) => {
        if (button.hasAttribute('data-copy')) return cell.dataset.previous
        const [day, slot] = cell.dataset.key.split('-')
        const apply = button === cell || ['all', day, slot].includes(button.dataset.fill)
        return apply ? choice.dataset.choice : before[i]
      })
      if (next.some((value, i) => value !== before[i])) {
        history.push(before)
        render(next)
      }
    }
  }
}

const liveSocket = new LiveView.LiveSocket("/live", Phoenix.Socket, {
  params:{_csrf_token:csrf},
  hooks:{Kitchen, MealTimes, Profile, Voice, Capture:window.DispensaCapture, PackScan:window.DispensaPackScan}
})
liveSocket.connect()
if ("serviceWorker" in navigator) navigator.serviceWorker.register("/sw.js").catch(()=>{})
