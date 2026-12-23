const csrf = document.querySelector("meta[name=csrf-token]").content

const focusables = root => [...root.querySelectorAll(
  'button:not(:disabled),a[href],input:not(:disabled):not([type=hidden]),select:not(:disabled),textarea:not(:disabled),summary,[tabindex]:not([tabindex="-1"])'
)].filter(el => !el.closest('[hidden]') && !(el.closest('details:not([open])') && !el.closest('summary')))

// One hook for the shell of every screen: sheets, the Back button, notices.
const Shell = {
  mounted() {
    // Back closes an open sheet instead of leaving the page. The extra entry has
    // the same URL, so LiveView ignores it.
    this.onPop = () => {
      // history.back() runs asynchronously. A new sheet may have opened
      // while the previous entry was still being removed, e.g. after reload.
      const released = this.releasingBack === location.href
      this.releasingBack = null
      if (!this.panel) return
      if (released) return this.holdBack()
      this.pushEvent('close', {})
    }
    window.addEventListener('popstate', this.onPop)
    this.onKey = event => {
      if (!this.panel || event.key !== 'Tab') return
      const focus = focusables(this.panel)
      if (!focus.length) return
      const first = focus[0], last = focus.at(-1)
      if (!this.panel.contains(document.activeElement)) {
        event.preventDefault()
        first.focus()
      } else if (event.shiftKey && document.activeElement === first) {
        event.preventDefault()
        last.focus()
      } else if (!event.shiftKey && document.activeElement === last) {
        event.preventDefault()
        first.focus()
      }
    }
    document.addEventListener('keydown', this.onKey)
    this.updatePanel()
  },
  updated() { this.updatePanel() },
  destroyed() {
    window.removeEventListener('popstate', this.onPop)
    document.removeEventListener('keydown', this.onKey)
    clearTimeout(this.releaseTimer)
    clearTimeout(this.timer)
    document.body.style.overflow = ''
  },
  setInert(active) {
    this.el.querySelectorAll(':scope > main, :scope > nav').forEach(el => { el.inert = active })
    document.body.style.overflow = active ? 'hidden' : ''
  },
  holdBack() {
    if (!history.state?.sheet) history.pushState({...history.state, sheet: true}, '', location.href)
  },
  // LiveView applies live_patch after the DOM update in the same reply.
  // Yield just that turn so a delayed back cannot cancel a subsequent reload.
  releaseBack() {
    clearTimeout(this.releaseTimer)
    this.releaseTimer = setTimeout(() => {
      if (!this.panel && history.state?.sheet && !this.releasingBack) {
        this.releasingBack = location.href
        history.back()
      }
    }, 0)
  },
  updatePanel() {
    const next = this.el.querySelector('.sheet > [role=dialog]')
    if (next !== this.panel) {
      if (next && !this.panel) this.holdBack()
      if (!next) this.releaseBack()
      this.setInert(!!next)
      if (next) {
        if (!this.panel) this.before = document.activeElement
        next.querySelector('.close')?.focus({preventScroll: true})
      } else {
        if (this.before?.isConnected) this.before.focus({preventScroll: true})
        this.before = null
      }
      this.panel = next
    }
    const notice = this.el.querySelector('[data-toast=info]')
    const text = notice?.textContent
    if (text !== this.notice) {
      this.notice = text
      clearTimeout(this.timer)
      const undo = !!notice?.querySelector('[phx-click=undo]')
      if (notice) this.timer = setTimeout(() => this.pushEvent('dismiss', {}), undo ? 9000 : 5000)
    }
  }
}

const still = () => matchMedia('(prefers-reduced-motion: reduce)').matches

// A line chart: the nearest reading follows the finger, the mouse or the arrows.
const Chart = {
  mounted() {
    this.tip = this.el.querySelector('.tip')
    this.svg = this.el.querySelector('svg')
    this.at = null
    const near = event => {
      const box = this.svg.getBoundingClientRect()
      const x = (event.clientX - box.left) / box.width * 350
      const points = this.points()
      this.show(points.reduce((best, p, i) => Math.abs(p[0] - x) < Math.abs(points[best][0] - x) ? i : best, 0))
    }
    this.el.addEventListener('pointermove', near)
    this.el.addEventListener('pointerdown', near)
    this.el.addEventListener('pointerleave', () => this.hide())
    this.el.addEventListener('blur', () => this.hide())
    this.el.addEventListener('keydown', event => {
      const step = {ArrowLeft: -1, ArrowRight: 1}[event.key]
      if (!step) return
      event.preventDefault()
      const last = this.points().length - 1
      this.show(Math.max(0, Math.min(last, (this.at === null ? last + 1 : this.at) + step)))
    })
  },
  updated() { this.hide() },
  points() { return JSON.parse(this.el.dataset.points) },
  show(i) {
    const [x, y, day, kg, level] = this.points()[i]
    this.at = i
    this.el.querySelector('.cross').setAttribute('d', `M${x} 14V162M${x - 4} ${y}h8`)
    const value = document.createElement('b')
    value.textContent = kg
    this.tip.replaceChildren(value, document.createTextNode(`${day}, di fondo ${level}`))
    this.tip.hidden = false
    const box = this.svg.getBoundingClientRect(), frame = this.el.getBoundingClientRect()
    const half = this.tip.offsetWidth / 2 + 4
    const left = box.left - frame.left + x / 350 * box.width
    this.tip.style.left = Math.max(half, Math.min(frame.width - half, left)) + 'px'
  },
  hide() {
    this.at = null
    this.tip.hidden = true
    this.el.querySelector('.cross').setAttribute('d', '')
  }
}

// One band of the plate. Sliding it, or its arrows, brings in another product.
const Track = {
  mounted() {
    this.from = this.el.dataset.from
    this.place(false)
    this.el.addEventListener('scroll', () => {
      clearTimeout(this.timer)
      this.timer = setTimeout(() => this.settle(), 110)
    }, {passive: true})
    this.resize = new ResizeObserver(() => this.place(false))
    this.resize.observe(this.el)
  },
  updated() {
    // Same product, other neighbours: the band must not look as if it moved.
    const same = this.from === this.el.dataset.from
    this.from = this.el.dataset.from
    this.place(!same && !still())
  },
  destroyed() {
    clearTimeout(this.timer)
    this.resize.disconnect()
  },
  index() { return Number(this.el.dataset.index) },
  place(smooth) {
    const left = this.index() * this.el.clientWidth
    if (Math.abs(this.el.scrollLeft - left) > 2) this.el.scrollTo({left, behavior: smooth ? 'smooth' : 'instant'})
  },
  settle() {
    const at = Math.round(this.el.scrollLeft / this.el.clientWidth)
    const stop = this.el.children[at]
    if (at !== this.index() && stop) {
      this.pushEvent('piece', {from: this.el.dataset.from, to: stop.dataset.id})
    }
  }
}

// The conversation always shows its last message, just above the field.
const Chat = {
  mounted() { this.last() },
  updated() { this.last() },
  last() {
    const item = this.el.lastElementChild
    if (item === this.item) return
    const first = !this.item
    this.item = item
    item?.scrollIntoView({block: first ? 'end' : 'start', behavior: still() || first ? 'instant' : 'smooth'})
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

// The field of the conversation: written, or recorded and then transcribed.
const Voice = {
  mounted() {
    this.el.addEventListener('keydown', event => {
      if (event.key !== 'Enter' || event.shiftKey || event.isComposing) return
      if (event.target.matches('textarea') && matchMedia('(pointer: fine)').matches) {
        event.preventDefault()
        event.target.form.requestSubmit()
      }
    })
    this.button = this.el.querySelector('[data-record]')
    this.status = this.el.querySelector('#recording-status')
    this.uploading = false
    this.sawUploadEntry = false
    this.wasBusy = this.el.dataset.busy === 'yes'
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
    const busy = this.el.dataset.busy === 'yes'
    const hasEntry = !!this.el.querySelector('#audio-upload [data-upload-entry]')
    if (hasEntry) this.sawUploadEntry = true
    if (busy) {
      this.uploading = false
      this.sawUploadEntry = false
    } else if (this.uploading) {
      const hasError = this.failed()
      if ((this.sawUploadEntry && !hasEntry) || hasError) {
        this.uploading = false
        this.sawUploadEntry = false
      }
    }
    if (this.recorded && this.wasBusy && !busy) {
      this.recorded = false
      this.status.textContent = this.failed() ? '' : 'Rileggi la trascrizione prima di inviarla.'
    }
    this.wasBusy = busy
    if (this.recorder) {
      if (busy) this.stop(true)
      else this.state(this.recorder.state === 'recording')
    } else if (this.uploading) {
      this.state(false)
    }
  },
  failed() { return !!document.querySelector('[data-toast=error]') },
  destroyed() {
    this.unmounted = true
    document.removeEventListener('visibilitychange', this.onHide)
    this.stop(true)
    this.releaseStream()
  },
  disconnected() {
    this.uploading = false
    this.stop(true)
    this.releaseStream()
  },
  releaseStream() {
    this.stream?.getTracks().forEach(t => t.stop())
    this.stream = null
  },
  state(active) {
    const busy = this.el.dataset.busy === 'yes' || this.uploading
    const disabled = busy || (!!this.recorder && !active)
    this.button.setAttribute('aria-label', active ? 'Termina e trascrivi' : 'Registra un vocale')
    this.button.classList.toggle('recording', active)
    this.button.disabled = this.unsupported || disabled
    const submit = this.el.querySelector('#message-form .send')
    if (submit) submit.disabled = active || disabled
  },
  stop(discard) {
    this.discard = discard
    clearTimeout(this.timer)
    if (this.recorder?.state === 'recording') {
      this.recorder.stop()
      if (discard || this.unmounted) this.releaseStream()
    } else {
      this.releaseStream()
    }
    if (!this.unmounted) this.state(false)
  },
  async record() {
    if (this.recorder?.state === 'recording') { this.stop(false); return }
    if (this.waiting || this.uploading || this.recorder || this.el.dataset.busy === 'yes') return
    this.waiting = true
    this.discard = false
    try {
      const mime = ['audio/webm;codecs=opus','audio/mp4','audio/ogg;codecs=opus'].find(t => MediaRecorder.isTypeSupported(t))
      if (!mime) throw new Error('unsupported')
      this.stream = await navigator.mediaDevices.getUserMedia({audio:true})
      if (this.discard || this.unmounted || this.el.dataset.busy === 'yes' || document.hidden) {
        this.releaseStream()
        return
      }
      this.recorder = new MediaRecorder(this.stream, {mimeType: mime, audioBitsPerSecond:64000})
      const chunks = []
      this.recorder.ondataavailable = e => { if (e.data.size) chunks.push(e.data) }
      this.recorder.onerror = () => {
        this.discard = true
        clearTimeout(this.timer)
        this.releaseStream()
        this.recorder = null
        if (!this.unmounted) {
          this.status.textContent = 'Registrazione interrotta. Riprova o scrivi il messaggio.'
          this.state(false)
        }
      }
      this.recorder.onstop = async () => {
        clearTimeout(this.timer)
        this.releaseStream()
        try {
          if (this.unmounted || this.discard || !chunks.length) return
          this.status.textContent = 'Preparazione del vocale…'
          const file = await voiceWav(chunks)
          if (this.unmounted || this.discard || document.hidden || this.el.dataset.busy === 'yes') return
          this.uploading = true
          this.recorded = true
          this.sawUploadEntry = false
          this.status.textContent = 'Caricamento e trascrizione…'
          this.upload('voice', [file])
        } catch {
          this.uploading = false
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
      this.status.textContent = 'Ti ascolto. Tocca di nuovo per finire, al massimo un minuto.'
      this.state(true)
      this.timer = setTimeout(() => this.stop(false), 60000)
    } catch {
      this.recorder = null
      this.releaseStream()
      if (!this.unmounted) {
        this.state(false)
        this.status.textContent = 'Microfono non disponibile. Verifica i permessi o scrivi il messaggio.'
      }
    } finally { this.waiting = false }
  }
}

const liveSocket = new LiveView.LiveSocket("/live", Phoenix.Socket, {
  params:{_csrf_token:csrf},
  hooks:{Shell, Track, Chart, Chat, Voice, Capture:window.DispensaCapture, PackScan:window.DispensaPackScan}
})
liveSocket.connect()
document.addEventListener('click', event => {
  const el = event.target.closest('[data-confirm]:not(form)')
  if (el && el.dataset.confirm && !window.confirm(el.dataset.confirm)) {
    event.preventDefault()
    event.stopImmediatePropagation()
  }
}, true)
document.addEventListener('submit', event => {
  const form = event.target.closest('form[data-confirm]')
  if (form && form.dataset.confirm && !window.confirm(form.dataset.confirm)) {
    event.preventDefault()
    event.stopImmediatePropagation()
  }
}, true)
// The list goes to whoever shops today: the share menu, or the clipboard.
document.addEventListener('click', async event => {
  const button = event.target.closest('[data-share]')
  if (!button) return
  const text = button.dataset.share, label = button.textContent
  try {
    if (navigator.share && matchMedia('(pointer: coarse)').matches) return await navigator.share({text})
    await navigator.clipboard.writeText(text)
    button.textContent = 'Copiata'
    setTimeout(() => { button.textContent = label }, 2000)
  } catch { /* closed without sharing */ }
})
if ("serviceWorker" in navigator) navigator.serviceWorker.register("/sw.js").catch(()=>{})
