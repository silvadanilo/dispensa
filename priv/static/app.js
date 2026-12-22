const csrf = document.querySelector("meta[name=csrf-token]").content

const focusables = root => [...root.querySelectorAll(
  'button:not(:disabled),a[href],input:not(:disabled):not([type=hidden]),select:not(:disabled),textarea:not(:disabled),summary,[tabindex]:not([tabindex="-1"])'
)].filter(el => !el.closest('[hidden]') && !(el.closest('details:not([open])') && !el.closest('summary')))

const Kitchen = {
  mounted() {
    this.tab = this.el.dataset.tab
    // Back closes an open sheet instead of leaving the page. The extra entry has
    // the same URL, so LiveView ignores it.
    this.onPop = () => {
      // history.back() runs asynchronously. A new sheet may have opened
      // while the previous entry was still being removed, e.g. after reload.
      const released = this.releasingBack === location.href
      this.releasingBack = null
      if (!this.panel) return
      if (released) return this.holdBack()
      if (this.panel.querySelector('.back-modal')) {
        this.holdBack()
        this.pushEvent('back-modal', {})
      } else {
        this.pushEvent('close', {})
      }
    }
    window.addEventListener('popstate', this.onPop)
    this.updatePanel()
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
    this.onClick = event => {
      if (event.target.closest('button[phx-click="nav"]')) window.scrollTo(0, 0)
    }
    document.addEventListener('keydown', this.onKey)
    this.el.addEventListener('click', this.onClick)
  },
  updated() {
    if (this.el.dataset.tab && this.el.dataset.tab !== this.tab) {
      this.tab = this.el.dataset.tab
      window.scrollTo(0, 0)
    }
    this.updatePanel()
  },
  destroyed() {
    window.removeEventListener('popstate', this.onPop)
    clearTimeout(this.releaseTimer)
    document.removeEventListener('keydown', this.onKey)
    this.el.removeEventListener('click', this.onClick)
    this.setInert(false)
    clearTimeout(this.timer)
  },
  setInert(active) {
    this.el.querySelectorAll(':scope > header, :scope > main').forEach(el => {
      el.inert = active
    })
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
    const next = this.el.querySelector('[role=dialog]')
    if (next !== this.panel) {
      if (next && !this.panel) this.holdBack()
      if (!next) this.releaseBack()
      this.setInert(!!next)
      if (next) {
        if (!this.panel) this.before = document.activeElement
        const target = next.querySelector('.close') || focusables(next)[0]
        target?.focus({preventScroll: true})
      } else {
        if (this.before?.isConnected) this.before.focus({preventScroll: true})
        this.before = null
      }
      this.panel = next
    }
    clearTimeout(this.timer)
    const notice = this.el.querySelector('.notice.info')
    if (notice) this.timer = setTimeout(() => this.pushEvent("dismiss", {}), notice.querySelector('.flash-undo') ? 12000 : 4000)
  }
}

const Profile = {
  mounted() { this.stage = this.el.dataset.stage },
  updated() {
    if (this.stage !== this.el.dataset.stage) {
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
      const hasError = !!document.querySelector('.status-banner.error')
      if ((this.sawUploadEntry && !hasEntry) || hasError) {
        this.uploading = false
        this.sawUploadEntry = false
      }
    }
    if (this.wasBusy && !busy && !document.querySelector('.status-banner.error')) {
      this.status.textContent = 'Controlla la trascrizione prima di procedere.'
    }
    this.wasBusy = busy
    if (this.recorder) {
      if (busy) this.stop(true)
      else this.state(this.recorder.state === 'recording')
    } else if (this.uploading) {
      this.state(false)
    }
  },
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
    this.button.textContent = active ? 'Termina e trascrivi' : 'Registra vocale'
    this.button.classList.toggle('recording', active)
    this.button.disabled = this.unsupported || disabled
    const submit = this.el.querySelector('#message-form .primary')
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
      this.status.textContent = 'Registrazione in corso. Si fermerà dopo 60 secondi.'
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

// Both views share one draft. Dated cells inherit the live routine until
// the user makes an exception. Only the final submit runs the planner.
const MealTimes = {
  mounted() {
    const form = this.el
    const find = selector => form.querySelector(selector)
    const buttons = [...form.querySelectorAll('[data-choice]')]
    const labels = Object.fromEntries(buttons.map(b => [b.dataset.choice, b.dataset]))
    const tabs = [...form.querySelectorAll('[data-scope]')]
    const grids = [...form.querySelectorAll('[data-grid]')]
    const submit = find('button[type=submit]')
    const undo = find('[data-undo]')
    const restore = find('[data-choice=inherit]')
    const cells = grids.flatMap(grid => {
      const group = grid.dataset.grid
      return [...grid.querySelectorAll('[data-key]')].map(button => {
        const key = button.dataset.key
        const input = form.elements.namedItem(group + '[' + key + ']')
        return {button, key, group, input, original: input.value}
      })
    })
    const routine = key => form.elements.namedItem('routine[' + key + ']').value
    const history = []
    let scope = 'routine'
    let choice = find('[data-choice][aria-pressed=true]').dataset.choice

    const render = () => {
      let exceptions = 0
      const changes = {routine: 0, times: 0}
      for (const {button, key, group, input, original} of cells) {
        const exception = group === 'times' && input.value !== 'inherit'
        if (exception) exceptions++
        const mode = input.value === 'inherit' ? routine(key) : input.value
        const changed = input.value !== original
        if (changed) changes[group]++
        button.dataset.mode = mode
        button.classList.toggle('changed', changed)
        button.classList.toggle('exception', exception)
        button.textContent = labels[mode].short
        button.setAttribute('aria-label', button.dataset.title + ' · ' + labels[mode].label +
          (exception ? ' · eccezione' : '') + (changed ? ' · modificato' : ''))
      }

      grids.forEach(grid => grid.hidden = grid.dataset.grid !== scope)
      form.querySelectorAll('[data-for]').forEach(el => el.hidden = el.dataset.for !== scope)
      tabs.forEach(b => b.setAttribute('aria-pressed', b.dataset.scope === scope))
      find('[data-count]').textContent = exceptions ? String(exceptions) : ''
      restore.hidden = scope !== 'times' || !exceptions
      if (restore.hidden && choice === 'inherit') choice = 'express'
      find('[data-restore-hint]').hidden = choice !== 'inherit'
      buttons.forEach(b => b.setAttribute('aria-pressed', b.dataset.choice === choice))
      undo.disabled = !history.length
      const n = changes.routine + changes.times
      submit.disabled = n === 0
      const action = changes.routine && changes.times ? 'Salva regole ed eccezioni'
        : changes.routine ? 'Salva settimana tipo' : 'Salva solo queste date'
      submit.textContent = n ? action + ' · ' + n + (n === 1 ? ' modifica' : ' modifiche') : 'Nessuna modifica'
    }

    form.onclick = event => {
      const button = event.target.closest('button[type=button]')
      if (!button || button.disabled) return
      if (button.dataset.scope) {
        scope = button.dataset.scope
      } else if (button.dataset.choice) {
        choice = button.dataset.choice
      } else if (button === undo) {
        const step = history.pop()
        scope = step.scope
        step.edits.forEach(([input, old]) => input.value = old)
      } else {
        const edits = []
        const copy = button.hasAttribute('data-copy')
        for (const cell of cells) {
          if (cell.group !== scope) continue
          const [day, slot] = cell.key.split('-')
          if (!copy && cell.button !== button && !['all', day, slot].includes(button.dataset.fill)) continue
          let mode = copy ? cell.button.dataset.previous : choice
          if (scope === 'times' && mode === routine(cell.key)) mode = 'inherit'
          if (mode && mode !== cell.input.value) {
            edits.push([cell.input, cell.input.value])
            cell.input.value = mode
          }
        }
        if (edits.length) history.push({scope, edits})
      }
      render()
    }
    render()
  }
}

const liveSocket = new LiveView.LiveSocket("/live", Phoenix.Socket, {
  params:{_csrf_token:csrf},
  hooks:{Kitchen, MealTimes, Profile, Voice, Capture:window.DispensaCapture, PackScan:window.DispensaPackScan}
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
if ("serviceWorker" in navigator) navigator.serviceWorker.register("/sw.js").catch(()=>{})
