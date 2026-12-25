// Reads the barcode of a pack from the live camera, on the device. No picture
// is kept or sent: only the digits leave this file. Chrome on Android has its own
// reader; Safari and Firefox do not, so EAN and UPC codes are also decoded here.
(() => {
  // Widths of the four bars of each digit, first space then bar. The set G is
  // the set R (the same widths as L, colours swapped) read backwards.
  const L = ['3211', '2221', '2122', '1411', '1132', '1231', '1114', '1312', '1213', '3112'].map(s => [...s].map(Number))
  const G = L.map(widths => [...widths].reverse())
  // Which of the first six digits are written in G gives the thirteenth digit.
  const PARITY = ['LLLLLL', 'LLGLGG', 'LLGGLG', 'LLGGGL', 'LGLLGG', 'LGGLLG', 'LGGGLL', 'LGLGLG', 'LGLGGL', 'LGGLGL']

  const valid = code => {
    let sum = 0
    for (let i = 0; i < code.length; i++) sum += Number(code[code.length - 1 - i]) * (i % 2 ? 3 : 1)
    return Number(code) > 0 && sum % 10 === 0
  }

  // The positions where a line of pixels crosses from white to black or back,
  // between one pixel and the next. The threshold follows the light.
  const edges = line => {
    const reach = Math.max(12, line.length >> 5), blocks = Math.ceil(line.length / reach)
    const low = new Float32Array(blocks), high = new Float32Array(blocks)
    for (let b = 0; b < blocks; b++) {
      let min = 255, max = 0
      for (let i = Math.max(0, (b - 1) * reach); i < Math.min(line.length, (b + 2) * reach); i++) {
        if (line[i] < min) min = line[i]
        if (line[i] > max) max = line[i]
      }
      low[b] = min
      high[b] = max
    }
    const found = []
    let dark = false, before = 0
    for (let i = 0; i < line.length; i++) {
      const b = Math.floor(i / reach)
      // Without contrast it is paper, not a bar.
      const gap = high[b] - low[b] < 24 ? -1 : line[i] - (low[b] + high[b]) / 2
      const now = gap === -1 ? false : gap < 0
      if (now !== dark) {
        const other = Math.abs(before), here = Math.abs(gap)
        found.push(i - (other + here > 0 ? here / (other + here) : .5))
        dark = now
      }
      before = gap
    }
    return found
  }

  // The digit whose bars look most like these four, with its distance.
  const digit = (runs, at, sets) => {
    const total = runs[at] + runs[at + 1] + runs[at + 2] + runs[at + 3]
    let best = null
    for (const [name, set] of sets) {
      for (let n = 0; n < 10; n++) {
        let off = 0
        for (let k = 0; k < 4; k++) off += Math.abs(runs[at + k] / total * 7 - set[n][k])
        if (!best || off < best.off) best = {n, name, off}
      }
    }
    return best
  }

  const LEFT = [['L', L], ['G', G]], ONLY = [['L', L]]
  const even = (runs, at, count, unit) => {
    for (let k = 0; k < count; k++) if (runs[at + k] < unit * .4 || runs[at + k] > unit * 1.8) return false
    return true
  }

  // half is the number of digits on each side: 6 for EAN-13 and UPC-A, 4 for EAN-8.
  const read = (runs, at, half) => {
    const count = 11 + half * 8
    if (at + count > runs.length) return null
    let width = 0
    for (let k = 0; k < count; k++) width += runs[at + k]
    const unit = width / (11 + half * 14)
    const middle = at + 3 + half * 4, right = middle + 5
    if (!even(runs, at, 3, unit) || !even(runs, middle, 5, unit) || !even(runs, right + half * 4, 3, unit)) return null
    // Paper on both sides: otherwise it is a piece of something longer.
    if (runs[at - 1] < unit * 4 || (runs[at + count] ?? Infinity) < unit * 4) return null
    let code = '', parity = '', off = 0
    for (let k = 0; k < half * 2; k++) {
      const from = k < half ? at + 3 + k * 4 : right + (k - half) * 4
      const found = digit(runs, from, k < half && half === 6 ? LEFT : ONLY)
      if (found.off > 1.8) return null
      code += found.n
      off += found.off
      if (k < half) parity += found.name
    }
    if (off / (half * 2) > 1) return null
    if (half === 6) {
      const first = PARITY.indexOf(parity)
      if (first < 0) return null
      code = first + code
    }
    return valid(code) ? code : null
  }

  // runs[0] is the white before the first bar, so the bars have odd indexes.
  const search = runs => {
    for (let at = 1; at + 43 <= runs.length; at += 2) {
      const code = read(runs, at, 6) || read(runs, at, 4)
      if (code) return code
    }
    return null
  }

  const readLine = line => {
    const at = edges(line)
    if (at.length < 44) return null
    const runs = [at[0]]
    for (let i = 1; i < at.length; i++) runs.push(at[i] - at[i - 1])
    if (at.length % 2 === 0) runs.push(line.length - at[at.length - 1])
    return search(runs) || search(runs.reverse())
  }

  // Several lines across the middle, then the same turned by a quarter.
  const decode = ({data, width, height}) => {
    const votes = new Map()
    const gray = i => (data[i] * 3 + data[i + 1] * 6 + data[i + 2]) / 10
    for (const across of [true, false]) {
      const length = across ? width : height, depth = across ? height : width
      const line = new Float32Array(length)
      for (let n = 0; n < 15; n++) {
        const middle = Math.round(depth * (.5 + (n % 2 ? 1 : -1) * Math.ceil(n / 2) * .055))
        for (let i = 0; i < length; i++) {
          let sum = 0
          // Three neighbours smooth the noise of a dark shop.
          for (let d = -1; d <= 1; d++) {
            const j = Math.min(depth - 1, Math.max(0, middle + d))
            sum += gray((across ? j * width + i : i * width + j) * 4)
          }
          line[i] = sum / 3
        }
        const code = readLine(line)
        if (!code) continue
        votes.set(code, (votes.get(code) || 0) + 1)
        if (votes.get(code) === 2) return code
      }
    }
    return null
  }

  window.DispensaBarcode = {decode}

  window.DispensaScan = {
    mounted() {
      const find = name => this.el.querySelector(`[data-scan-${name}]`)
      this.view = find('view')
      this.video = this.el.querySelector('video')
      this.start = find('start')
      this.status = find('status')
      this.start.onclick = () => this.open()
      find('stop').onclick = () => { this.stop(); this.start.focus() }
      this.onHide = () => { if (document.hidden) this.stop() }
      document.addEventListener('visibilitychange', this.onHide)
      if (!navigator.mediaDevices?.getUserMedia) {
        this.start.hidden = true
        this.say('Questo browser non apre la fotocamera. Scrivi il codice qui sotto.')
      }
    },
    destroyed() {
      this.stop()
      document.removeEventListener('visibilitychange', this.onHide)
    },
    say(text) { this.status.textContent = text },

    async open() {
      const turn = this.turn = (this.turn || 0) + 1
      this.start.disabled = true
      this.say('')
      let stream
      try {
        stream = await navigator.mediaDevices.getUserMedia({
          audio: false,
          video: {facingMode: {ideal: 'environment'}, width: {ideal: 1920}, height: {ideal: 1080}}
        })
      } catch (error) {
        if (turn !== this.turn) return
        this.start.disabled = false
        this.say(error.name === 'NotAllowedError'
          ? 'La fotocamera non è autorizzata. Permettila nelle impostazioni del browser o scrivi il codice qui sotto.'
          : 'La fotocamera non si apre. Scrivi il codice qui sotto.')
        return
      }
      // Closed, or left, while the permission was being asked.
      if (turn !== this.turn || !this.el.isConnected || document.hidden) {
        stream.getTracks().forEach(track => track.stop())
        this.start.disabled = false
        return
      }
      this.stream = stream
      this.video.srcObject = stream
      this.view.hidden = false
      this.start.hidden = true
      this.view.scrollIntoView({block: 'nearest'})
      this.say('Tieni il codice nel riquadro, a una spanna di distanza.')
      this.hint = setTimeout(() => this.say('Non riesco a leggerlo. Prova con più luce, oppure scrivi le cifre qui sotto.'), 12000)
      try { await this.video.play() } catch { /* closed at once, or already playing */ }
      const detector = await this.detector()
      if (turn === this.turn) this.look(turn, detector)
    },

    async detector() {
      try {
        if (!window.BarcodeDetector) return null
        const formats = (await BarcodeDetector.getSupportedFormats()).filter(f => ['ean_13', 'ean_8', 'upc_a'].includes(f))
        return formats.includes('ean_13') ? new BarcodeDetector({formats}) : null
      } catch { return null }
    },

    // The same digits twice in a row: one wrong reading in ten passes the check digit.
    async look(turn, detector, last = null) {
      if (turn !== this.turn) return
      let code = null
      if (this.video.readyState >= 2) {
        const image = this.frame()
        if (detector) {
          try {
            const hits = [...new Set((await detector.detect(this.canvas)).map(hit => hit.rawValue))]
            if (hits.length === 1 && /^\d{8,13}$/.test(hits[0]) && valid(hits[0])) code = hits[0]
          } catch { detector = null }
        } else code = decode(image())
      }
      if (turn !== this.turn) return
      if (code && code === last) return this.found(code)
      setTimeout(() => this.look(turn, detector, code || last), code ? 30 : 90)
    },

    // The part of the picture inside the frame shown on the screen.
    frame() {
      const {videoWidth: w, videoHeight: h} = this.video
      const {clientWidth: cw, clientHeight: ch} = this.video
      const scale = Math.max(cw / w, ch / h) || 1
      const width = Math.min(w, cw / scale), height = Math.min(h, ch / scale)
      const canvas = this.canvas ||= document.createElement('canvas')
      const size = Math.min(1, 1280 / width)
      canvas.width = Math.round(width * size)
      canvas.height = Math.round(height * size)
      const pen = canvas.getContext('2d', {willReadFrequently: true})
      pen.drawImage(this.video, (w - width) / 2, (h - height) / 2, width, height, 0, 0, canvas.width, canvas.height)
      return () => pen.getImageData(0, 0, canvas.width, canvas.height)
    },

    found(code) {
      if (navigator.vibrate) navigator.vibrate(30)
      this.stop()
      this.pushEvent('code', {code})
    },

    stop() {
      this.turn = (this.turn || 0) + 1
      clearTimeout(this.hint)
      this.stream?.getTracks().forEach(track => track.stop())
      this.stream = null
      this.video.srcObject = null
      this.view.hidden = true
      this.start.hidden = this.start.disabled = false
      this.say('')
    }
  }
})()
