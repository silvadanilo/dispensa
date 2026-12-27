// The original never leaves the device. Only upload the selected rectangle,
// rasterised without metadata. Consent applies to one exact crop only.
window.addEventListener('phx:import-start', () => window.scrollTo(0, 0))
window.addEventListener('phx:import-link', ({detail}) => {
  const row = document.getElementById('row-' + detail.key)
  row?.querySelector('.imp-summary')?.focus({preventScroll: true})
  row?.scrollIntoView({block: 'start'})
})

const supportedImage = file =>
  file.size <= 24000000 && (!file.type || /^image\/(jpeg|jpg|png|webp|heic|heif|avif)$/i.test(file.type))

// Keep the unnamed photo input local. Only the editable code is submitted,
// and only when the shopper explicitly asks for a lookup.
window.DispensaPackScan = {
  async mounted() {
    if (!window.BarcodeDetector || !window.createImageBitmap) return
    const label = this.el.querySelector('[data-scan-label]')
    const photo = label.querySelector('input[type=file]')
    const code = this.el.querySelector('input[name=ean]')
    const status = this.el.querySelector('[data-scan-status]')
    let detector, generation = 0
    try {
      const available = await BarcodeDetector.getSupportedFormats()
      const formats = ['ean_8', 'ean_13', 'upc_a', 'itf'].filter(f => available.includes(f))
      if (!formats.length || !this.el.isConnected) return
      detector = new BarcodeDetector({formats})
    } catch { return }

    label.hidden = photo.hidden = false
    code.oninput = () => { generation++; status.textContent = '' }
    photo.onchange = async () => {
      const file = photo.files[0]
      if (!file) return
      photo.value = code.value = ''
      const current = ++generation
      const active = () => current === generation && this.el.isConnected
      if (!supportedImage(file)) {
        status.textContent = 'Scegli una foto fino a 24 MB o digita il codice.'
        return
      }
      status.textContent = 'Lettura sul dispositivo…'
      let bitmap
      try {
        bitmap = await createImageBitmap(file)
        if (!active()) return
        const found = await detector.detect(bitmap)
        if (!active()) return
        const values = [...new Set(found.map(hit => hit.rawValue))]
        if (values.length > 1) {
          status.textContent = 'Ho trovato più codici. Inquadra solo quello della confezione.'
        } else if (values.length === 1 && /^(?:\d{8}|\d{12,14})$/.test(values[0])) {
          code.value = values[0]
          status.textContent = 'Controlla le cifre prima di cercare il prodotto.'
        } else {
          status.textContent = 'Nessun codice leggibile. Avvicina la fotocamera o digita le cifre.'
        }
      } catch {
        if (active()) status.textContent = 'Foto non leggibile. Riprova o digita il codice.'
      } finally {
        bitmap?.close()
      }
    }
  }
}

window.DispensaCapture = {
  mounted() {
    const find = sel => this.el.querySelector(sel)
    const input = find('[data-camera]')
    const editor = find('[data-editor]')
    const status = find('[data-local]')
    const canvas = find('canvas')
    const sendBtn = find('[data-send]')
    const rotateBtn = find('[data-rotate]')
    const clearBtn = find('[data-clear]')
    const edges = Array.from(this.el.querySelectorAll('input[data-edge]'))
    let turn = 0, image = null, crop = null, generation = 0, inFlight = false, photoNotified = false

    const setBusy = busy => {
      inFlight = busy
      for (const el of [sendBtn, rotateBtn, clearBtn, input, ...edges]) {
        if (el) el.disabled = busy
      }
      const visionBtn = document.getElementById('send-vision')
      if (visionBtn) visionBtn.disabled = busy
    }

    const reset = (force = false) => {
      crop = null
      generation++
      const consent = document.getElementById('consent-photo')
      if (consent) consent.checked = false
      if (force || !photoNotified) {
        photoNotified = true
        this.pushEvent('new-photo', {})
      }
    }

    const clear = () => {
      if (image) image.close()
      image = crop = null
      input.value = ''
      canvas.width = canvas.height = 1
      editor.hidden = true
      status.textContent = ''
      setBusy(false)
    }
    this.clear = clear

    const draw = () => {
      if (!image) return
      reset()
      const rotated = turn % 2
      const w = rotated ? image.height : image.width
      const h = rotated ? image.width : image.height
      const {top, left, bottom, right} = Object.fromEntries(edges.map(e => [e.dataset.edge, Number(e.value) / 100]))
      if (left + right > .96 || top + bottom > .96) {
        canvas.width = canvas.height = 1
        status.textContent = 'Lascia visibile una parte più grande della foto.'
        return
      }
      const width = w * (1 - left - right), height = h * (1 - top - bottom)
      const scale = Math.min(1, 1800 / Math.max(width, height))
      canvas.width = Math.round(width * scale)
      canvas.height = Math.round(height * scale)
      const ctx = canvas.getContext('2d')
      ctx.fillStyle = 'white'
      ctx.fillRect(0, 0, canvas.width, canvas.height)
      ctx.scale(scale, scale)
      ctx.translate(w * (.5 - left), h * (.5 - top))
      ctx.rotate(turn * Math.PI / 2)
      ctx.drawImage(image, -image.width / 2, -image.height / 2)
      status.textContent = 'Controlla il ritaglio prima di inviarlo.'
    }

    input.onchange = async () => {
      const file = input.files[0]
      if (!file) return
      clear()
      reset(true)
      if (!supportedImage(file)) {
        status.textContent = 'Scegli una foto JPEG, PNG o WebP fino a 24 MB.'
        return
      }
      const current = generation
      try {
        const bitmap = await createImageBitmap(file)
        if (generation !== current || !this.el.isConnected) { bitmap.close(); return }
        image = bitmap
        editor.hidden = false
        turn = 0
        edges.forEach(e => { e.value = 0 })
        photoNotified = false
        draw()
      } catch {
        status.textContent = 'Foto non leggibile. Prova con un JPEG o trascrivi le righe.'
      }
    }

    edges.forEach(e => { e.oninput = draw })
    rotateBtn.onclick = () => { if (!inFlight) { turn = (turn + 1) % 4; draw() } }
    clearBtn.onclick = () => { if (!inFlight) { clear(); reset(true) } }
    const jpeg = q => new Promise(resolve => canvas.toBlob(resolve, 'image/jpeg', q))

    const send = async vision => {
      if (inFlight) return
      const consent = document.getElementById('consent-photo')
      if (!image || canvas.width < 24 || canvas.height < 24) {
        status.textContent = 'Lascia visibile una parte più grande della foto.'
        return
      }
      if (vision && (!consent?.checked || !crop)) {
        status.textContent = 'Prima leggi il ritaglio e autorizza l’invio.'
        consent?.focus()
        return
      }
      const current = generation
      setBusy(true)
      try {
        if (!vision) {
          status.textContent = 'Preparazione dell’immagine…'
          const first = await jpeg(.90)
          const result = first?.size > 2000000 ? await jpeg(.82) : first
          if (current !== generation || !this.el.isConnected) { setBusy(false); return }
          if (!result || result.size > 2000000) {
            status.textContent = 'Ritaglia una zona più piccola e riprova.'
            setBusy(false)
            return
          }
          crop = result
        }
        if (consent) consent.checked = false
        photoNotified = false
        this.pushEvent('prepare', {method: vision ? 'vision' : 'local', consent: vision}, reply => {
          if (current !== generation || !crop || !this.el.isConnected || !reply?.ok) {
            setBusy(false)
            return
          }
          status.textContent = 'Invio in corso…'
          this.upload('photo', [new File([crop], 'ritaglio.jpg', {type: 'image/jpeg'})])
        })
      } catch {
        setBusy(false)
        status.textContent = 'Impossibile preparare il ritaglio. Riprova.'
      }
    }

    sendBtn.onclick = () => send(false)
    this.handleEvent('scan-ready', () => {
      setBusy(false)
      status.textContent = ''
      document.getElementById('receipt-check')?.scrollIntoView({block: 'nearest'})
    })
    this.handleEvent('scan-done', () => {
      setBusy(false)
      status.textContent = ''
    })
    this.onVision = event => {
      if (event.target.closest('#send-vision')) send(true)
    }
    document.addEventListener('click', this.onVision)
  },
  destroyed() {
    this.clear()
    document.removeEventListener('click', this.onVision)
  }
}

// The preview is the only file attached to the form. LiveView uploads it
// on explicit submit. Starting over destroys both the form and its preview.
window.DispensaMealPhoto = {
  mounted() {
    const local = this.el.querySelector('#local-plate')
    const canvas = local.querySelector('canvas')
    const status = local.querySelector('small')
    const choices = local.querySelector('.chips')
    for (const input of local.querySelectorAll('input')) {
      input.onchange = async event => {
        event.stopPropagation()
        const file = input.files[0]
        input.value = ''
        if (!file || choices.hidden) return
        if (!supportedImage(file)) {
          status.textContent = 'Scegli una foto JPEG, PNG o WebP fino a 24 MB.'
          return
        }
        choices.hidden = true
        status.textContent = 'Preparo la foto…'
        let bitmap
        try {
          bitmap = await createImageBitmap(file)
          if (!this.el.isConnected) return
          const scale = Math.min(1, 1440 / Math.max(bitmap.width, bitmap.height))
          canvas.width = Math.round(bitmap.width * scale)
          canvas.height = Math.round(bitmap.height * scale)
          const ctx = canvas.getContext('2d')
          ctx.fillStyle = 'white'
          ctx.fillRect(0, 0, canvas.width, canvas.height)
          ctx.drawImage(bitmap, 0, 0, canvas.width, canvas.height)
          const blob = await new Promise(resolve => canvas.toBlob(resolve, 'image/jpeg', .85))
          if (!this.el.isConnected) return
          if (!blob || blob.size > 2000000) throw new Error()
          canvas.hidden = false
          status.textContent = 'Controlla la foto prima di inviarla.'
          this.upload('photo', [new File([blob], 'piatto.jpg', {type: 'image/jpeg'})])
        } catch {
          choices.hidden = false
          canvas.hidden = true
          status.textContent = 'Foto non leggibile. Prova un’altra immagine o scrivi il pasto.'
        } finally {
          bitmap?.close()
        }
      }
    }
  }
}
