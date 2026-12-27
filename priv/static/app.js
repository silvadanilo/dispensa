const csrf = document.querySelector("meta[name=csrf-token]").content

const focusables = root => [...root.querySelectorAll(
  'button:not(:disabled),a[href],input:not(:disabled):not([type=hidden]),select:not(:disabled),textarea:not(:disabled),summary,[tabindex]:not([tabindex="-1"])'
)].filter(el => !el.closest('[hidden]') && !(el.closest('details:not([open])') && !el.closest('summary')))

const still = () => matchMedia('(prefers-reduced-motion: reduce)').matches
const haptic = () => { if (!still() && navigator.vibrate) navigator.vibrate(10) }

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
      if (this.panel && event.key === 'Tab') {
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
        return
      }
      if (!this.panel && event.key === 'Escape') {
        const toast = this.el.querySelector('[data-toast=error], [data-toast=info]')
        if (toast) {
          const kind = toast.dataset.toast
          this.pushEvent('dismiss', kind ? {kind} : {})
          return
        }
        const moving = this.el.querySelector('button[phx-click=move][aria-pressed=true]')
        if (moving) moving.click()
        return
      }
      if ((event.metaKey || event.ctrlKey) && !event.shiftKey && !event.altKey && event.key.toLowerCase() === 'z') {
        const active = document.activeElement
        if (active && (active.matches('input, textarea, select') || active.isContentEditable)) return
        const undo = this.el.querySelector('[data-toast=info] button[phx-click=undo]')
        if (undo) {
          event.preventDefault()
          undo.click()
        }
      }
    }
    document.addEventListener('keydown', this.onKey)
    this.onVisible = () => this.syncWakeLock()
    document.addEventListener('visibilitychange', this.onVisible)
    this.initToastSwipe()
    this.initSheetSwipe()
    this.initRepeat()
    this.initUX()
    this.updatePanel()
  },
  updated() { this.updatePanel() },
  destroyed() {
    window.removeEventListener('popstate', this.onPop)
    document.removeEventListener('keydown', this.onKey)
    document.removeEventListener('visibilitychange', this.onVisible)
    this.el.removeEventListener('pointerdown', this.onToastDown)
    this.el.removeEventListener('click', this.onToastClick, true)
    window.removeEventListener('pointermove', this.onToastMove)
    window.removeEventListener('pointerup', this.onToastUp)
    window.removeEventListener('pointercancel', this.onToastCancel)
    this.el.removeEventListener('touchstart', this.onSheetTouchStart)
    this.el.removeEventListener('pointerdown', this.onSheetMouseDown)
    this.el.removeEventListener('click', this.onSheetClick, true)
    window.removeEventListener('touchmove', this.onSheetTouchMove)
    window.removeEventListener('touchend', this.onSheetTouchEnd)
    window.removeEventListener('touchcancel', this.onSheetTouchCancel)
    window.removeEventListener('pointermove', this.onSheetMouseMove)
    window.removeEventListener('pointerup', this.onSheetMouseUp)
    window.removeEventListener('pointercancel', this.onSheetMouseCancel)
    this.stopRepeat()
    this.el.removeEventListener('pointerdown', this.onRepeatDown)
    this.el.removeEventListener('click', this.onRepeatClick, true)
    this.el.removeEventListener('contextmenu', this.onRepeatMenu)
    this.el.removeEventListener('click', this.onUXClick)
    this.el.removeEventListener('submit', this.onSearchSubmit)
    this.el.removeEventListener('keydown', this.onSearchKey)
    this.releaseWakeLock()
    clearTimeout(this.releaseTimer)
    clearTimeout(this.timer)
    clearTimeout(this.swipeTimer)
    clearTimeout(this.sheetTimer)
    clearTimeout(this.sheetClickTimer)
    document.body.style.overflow = ''
  },
  initToastSwipe() {
    this.swipe = null
    this.suppressToastClick = false
    const slop = 8
    const reset = (toast, animate) => {
      if (!toast?.isConnected) return
      toast.classList.remove('dragging')
      if (!animate || still()) {
        toast.style.transition = ''
        toast.style.transform = ''
        toast.style.opacity = ''
        return
      }
      toast.style.transition = 'transform .2s cubic-bezier(.2,.8,.2,1), opacity .2s ease'
      toast.style.transform = ''
      toast.style.opacity = ''
      clearTimeout(this.swipeTimer)
      this.swipeTimer = setTimeout(() => {
        if (toast.isConnected && !toast.dataset.dismissing) toast.style.transition = ''
      }, 210)
    }
    const finish = (cancelled) => {
      const s = this.swipe
      if (!s) return
      this.swipe = null
      window.removeEventListener('pointermove', this.onToastMove)
      window.removeEventListener('pointerup', this.onToastUp)
      window.removeEventListener('pointercancel', this.onToastCancel)
      const {toast, axis, dx, dy, dragged, startedAt, width} = s
      if (!toast.isConnected) return
      if (!dragged) {
        if (toast.dataset.toast === 'info') this.scheduleToastDismiss(toast)
        return
      }
      this.suppressToastClick = true
      setTimeout(() => { this.suppressToastClick = false }, 0)
      const elapsed = Math.max(Date.now() - startedAt, 1)
      const dismissX = axis === 'x' && (Math.abs(dx) > Math.min(width * 0.32, 120) || (Math.abs(dx) > 28 && Math.abs(dx) / elapsed > 0.45))
      const dismissY = axis === 'y' && (dy > 38 || (dy > 18 && dy / elapsed > 0.35))
      if (!cancelled && (dismissX || dismissY)) {
        const kind = toast.dataset.toast
        toast.dataset.dismissing = 'yes'
        toast.classList.remove('dragging')
        toast.style.pointerEvents = 'none'
        haptic()
        clearTimeout(this.timer)
        const send = () => {
          if (toast.dataset.dismissed) return
          toast.dataset.dismissed = 'yes'
          this.pushEvent('dismiss', kind ? {kind} : {})
        }
        if (still()) {
          send()
          return
        }
        toast.style.transition = 'transform .18s ease-out, opacity .18s ease-out'
        toast.style.transform = axis === 'x'
          ? `translateX(${dx < 0 ? '-115%' : '115%'})`
          : 'translateY(140%)'
        toast.style.opacity = '0'
        toast.addEventListener('transitionend', send, {once: true})
        clearTimeout(this.swipeTimer)
        this.swipeTimer = setTimeout(send, 210)
      } else {
        reset(toast, true)
        if (toast.dataset.toast === 'info') this.scheduleToastDismiss(toast)
      }
    }
    this.onToastClick = event => {
      if (!this.suppressToastClick || !event.target.closest('.toast')) return
      event.preventDefault()
      event.stopImmediatePropagation()
      this.suppressToastClick = false
    }
    this.onToastMove = event => {
      const s = this.swipe
      if (!s || event.pointerId !== s.pointerId) return
      const dx = event.clientX - s.startX
      const dy = event.clientY - s.startY
      if (!s.dragged) {
        if (Math.hypot(dx, dy) < slop) return
        if (Math.abs(dx) >= Math.abs(dy)) {
          s.axis = 'x'
        } else if (dy > 0) {
          s.axis = 'y'
        } else {
          return
        }
        s.dragged = true
        s.startedAt = Date.now()
        s.toast.classList.add('dragging')
        s.toast.style.transition = 'none'
        try { s.toast.setPointerCapture(event.pointerId) } catch {}
      }
      s.dx = dx
      s.dy = dy
      if (s.axis === 'x') {
        s.toast.style.transform = `translateX(${dx}px)`
        s.toast.style.opacity = String(Math.max(0.2, 1 - Math.abs(dx) / Math.max(s.width * 0.65, 160)))
      } else {
        const y = Math.max(0, dy)
        s.dy = y
        s.toast.style.transform = `translateY(${y}px)`
        s.toast.style.opacity = String(Math.max(0.2, 1 - y / 110))
      }
    }
    this.onToastUp = event => {
      if (this.swipe && event.pointerId === this.swipe.pointerId) finish(false)
    }
    this.onToastCancel = event => {
      if (this.swipe && event.pointerId === this.swipe.pointerId) finish(true)
    }
    this.onToastDown = event => {
      if (event.button && event.button !== 0) return
      const toast = event.target.closest('.toast')
      if (!toast || toast.dataset.dismissing) return
      if (toast.dataset.toast === 'info') clearTimeout(this.timer)
      this.swipe = {
        toast,
        pointerId: event.pointerId,
        startX: event.clientX,
        startY: event.clientY,
        dx: 0,
        dy: 0,
        axis: null,
        dragged: false,
        startedAt: Date.now(),
        width: toast.getBoundingClientRect().width || 320
      }
      window.addEventListener('pointermove', this.onToastMove)
      window.addEventListener('pointerup', this.onToastUp)
      window.addEventListener('pointercancel', this.onToastCancel)
    }
    this.el.addEventListener('pointerdown', this.onToastDown)
    this.el.addEventListener('click', this.onToastClick, true)
  },
  initSheetSwipe() {
    this.sheetDrag = null
    this.suppressSheetClick = false
    const blocked = target => !!target.closest('input, textarea, select, [contenteditable], button[data-repeat]')
    const isScrolled = (node, root) => {
      if (root.scrollTop > 1) return true
      for (let el = node; el && el !== root; el = el.parentElement) {
        if (el.scrollTop > 1) {
          const oy = getComputedStyle(el).overflowY
          if (oy === 'auto' || oy === 'scroll') return true
        }
      }
      return false
    }
    const unbind = () => {
      window.removeEventListener('touchmove', this.onSheetTouchMove)
      window.removeEventListener('touchend', this.onSheetTouchEnd)
      window.removeEventListener('touchcancel', this.onSheetTouchCancel)
      window.removeEventListener('pointermove', this.onSheetMouseMove)
      window.removeEventListener('pointerup', this.onSheetMouseUp)
      window.removeEventListener('pointercancel', this.onSheetMouseCancel)
    }
    const stopTrack = () => {
      this.sheetDrag = null
      unbind()
    }
    const reset = (dialog, veil, animate) => {
      if (!dialog?.isConnected) return
      dialog.classList.remove('dragging')
      if (!animate || still()) {
        dialog.style.transition = ''
        dialog.style.transform = ''
        if (veil) { veil.style.transition = ''; veil.style.opacity = '' }
        return
      }
      dialog.style.transition = 'transform .22s cubic-bezier(.2,.8,.2,1)'
      dialog.style.transform = ''
      if (veil) { veil.style.transition = 'opacity .22s ease'; veil.style.opacity = '' }
      clearTimeout(this.sheetTimer)
      this.sheetTimer = setTimeout(() => {
        if (dialog.isConnected && !dialog.dataset.closing) {
          dialog.style.transition = ''
          if (veil) veil.style.transition = ''
        }
      }, 230)
    }
    const finish = (cancelled) => {
      const s = this.sheetDrag
      if (!s) return
      stopTrack()
      const {dialog, veil, dy, dragged, vy, lastT, height} = s
      if (!dialog.isConnected || !dragged) return
      this.suppressSheetClick = true
      clearTimeout(this.sheetClickTimer)
      this.sheetClickTimer = setTimeout(() => { this.suppressSheetClick = false }, 80)
      const recentVy = performance.now() - lastT < 120 ? vy : 0
      const shouldClose = !cancelled && recentVy >= -0.15 && (
        dy > Math.min(height * 0.22, 100) || (dy > 28 && recentVy > 0.35)
      )
      if (shouldClose) {
        const closeEvent = dialog.getAttribute('phx-window-keydown') || 'close'
        dialog.dataset.closing = 'yes'
        dialog.classList.remove('dragging')
        haptic()
        const send = () => {
          if (dialog.dataset.closed) return
          dialog.dataset.closed = 'yes'
          this.pushEvent(closeEvent, {})
        }
        if (still()) { send(); return }
        dialog.style.transition = 'transform .2s ease-out'
        dialog.style.transform = 'translateY(100%)'
        if (veil) { veil.style.transition = 'opacity .2s ease-out'; veil.style.opacity = '0' }
        dialog.addEventListener('transitionend', send, {once: true})
        clearTimeout(this.sheetTimer)
        this.sheetTimer = setTimeout(send, 230)
      } else {
        reset(dialog, veil, true)
      }
    }
    const begin = (mode, id, target, x, y) => {
      const dialog = target.closest('.sheet > [role=dialog]')
      if (!dialog || dialog.dataset.closing || blocked(target)) return null
      const rect = dialog.getBoundingClientRect()
      const inHandle = !!target.closest('.sheet > [role=dialog] > header') || (y - rect.top <= 56)
      if (mode === 'mouse' && window.innerWidth >= 900 && !inHandle) return null
      if (!inHandle && isScrolled(target, dialog)) return null
      const veil = dialog.closest('.sheet')?.querySelector('.veil')
      this.sheetDrag = {
        mode,
        id,
        dialog,
        veil,
        inHandle,
        startX: x,
        startY: y,
        originY: y,
        lastY: y,
        lastT: performance.now(),
        vy: 0,
        dy: 0,
        dragged: false,
        height: rect.height || 400
      }
      return this.sheetDrag
    }
    const step = (s, x, y, event) => {
      const dx = x - s.startX
      const dy = y - s.startY
      if (!s.dragged) {
        if (dy <= -4 || Math.abs(dx) > Math.max(12, dy * 1.35)) {
          stopTrack()
          return
        }
        if (event.cancelable && dy >= 2 && dy >= Math.abs(dx) * 0.9 && (s.inHandle || s.dialog.scrollTop <= 1)) {
          event.preventDefault()
        }
        if (dy < 5 || dy < Math.abs(dx) * 0.9) return
        if (!s.inHandle && s.dialog.scrollTop > 1) {
          stopTrack()
          return
        }
        s.dragged = true
        s.originY = y
        s.lastY = y
        s.lastT = performance.now()
        s.vy = 0
        s.dialog.classList.add('dragging')
        s.dialog.style.transition = 'none'
        if (s.veil) s.veil.style.transition = 'none'
      }
      if (event.cancelable) event.preventDefault()
      const now = performance.now()
      const dt = now - s.lastT
      if (dt > 0) {
        const v = (y - s.lastY) / dt
        s.vy = s.vy * 0.4 + v * 0.6
        s.lastY = y
        s.lastT = now
      }
      const offset = Math.max(0, y - s.originY)
      s.dy = offset
      s.dialog.style.transform = `translateY(${offset}px)`
      if (s.veil) s.veil.style.opacity = String(Math.max(0.15, 1 - offset / Math.min(s.height * 0.85, 320)))
    }
    this.onSheetClick = event => {
      if (!this.suppressSheetClick || !event.target.closest('.sheet > [role=dialog]')) return
      event.preventDefault()
      event.stopImmediatePropagation()
      this.suppressSheetClick = false
    }
    this.onSheetTouchStart = event => {
      this.suppressSheetClick = false
      if (!event.touches || event.touches.length !== 1) {
        if (this.sheetDrag?.mode === 'touch') finish(true)
        return
      }
      const t = event.touches[0]
      if (!begin('touch', t.identifier, event.target, t.clientX, t.clientY)) return
      window.addEventListener('touchmove', this.onSheetTouchMove, {passive: false})
      window.addEventListener('touchend', this.onSheetTouchEnd)
      window.addEventListener('touchcancel', this.onSheetTouchCancel)
    }
    this.onSheetTouchMove = event => {
      const s = this.sheetDrag
      if (!s || s.mode !== 'touch' || !event.touches) return
      const t = [...event.touches].find(p => p.identifier === s.id)
      if (!t) return
      step(s, t.clientX, t.clientY, event)
    }
    this.onSheetTouchEnd = event => {
      const s = this.sheetDrag
      if (!s || s.mode !== 'touch' || !event.changedTouches) return
      if ([...event.changedTouches].some(p => p.identifier === s.id)) finish(false)
    }
    this.onSheetTouchCancel = event => {
      const s = this.sheetDrag
      if (!s || s.mode !== 'touch' || !event.changedTouches) return
      if ([...event.changedTouches].some(p => p.identifier === s.id)) finish(true)
    }
    this.onSheetMouseDown = event => {
      this.suppressSheetClick = false
      if (event.pointerType !== 'mouse' || (event.button && event.button !== 0)) return
      if (event.target.closest('button, a')) return
      if (!begin('mouse', event.pointerId, event.target, event.clientX, event.clientY)) return
      window.addEventListener('pointermove', this.onSheetMouseMove)
      window.addEventListener('pointerup', this.onSheetMouseUp)
      window.addEventListener('pointercancel', this.onSheetMouseCancel)
    }
    this.onSheetMouseMove = event => {
      const s = this.sheetDrag
      if (!s || s.mode !== 'mouse' || event.pointerId !== s.id) return
      step(s, event.clientX, event.clientY, event)
    }
    this.onSheetMouseUp = event => {
      const s = this.sheetDrag
      if (s && s.mode === 'mouse' && event.pointerId === s.id) finish(false)
    }
    this.onSheetMouseCancel = event => {
      const s = this.sheetDrag
      if (s && s.mode === 'mouse' && event.pointerId === s.id) finish(true)
    }
    this.el.addEventListener('touchstart', this.onSheetTouchStart, {passive: true})
    this.el.addEventListener('pointerdown', this.onSheetMouseDown)
    this.el.addEventListener('click', this.onSheetClick, true)
  },
  initRepeat() {
    this.repeat = null
    this.suppressRepeatClick = false
    this.stopRepeat = () => {
      if (!this.repeat) return
      const {didRepeat} = this.repeat
      clearTimeout(this.repeat.delay)
      clearInterval(this.repeat.interval)
      window.removeEventListener('pointerup', this.onRepeatEnd)
      window.removeEventListener('pointercancel', this.onRepeatEnd)
      this.repeat = null
      if (didRepeat) {
        this.suppressRepeatClick = true
        setTimeout(() => { this.suppressRepeatClick = false }, 0)
      }
    }
    this.onRepeatEnd = () => this.stopRepeat()
    this.onRepeatDown = event => {
      if (event.button && event.button !== 0) return
      const btn = event.target.closest('button[data-repeat]:not(:disabled)')
      if (!btn) return
      this.stopRepeat()
      const state = {btn, didRepeat: false, delay: null, interval: null}
      const step = () => {
        if (!btn.isConnected || btn.disabled) return this.stopRepeat()
        state.didRepeat = true
        btn.click()
      }
      state.delay = setTimeout(() => {
        step()
        if (this.repeat === state) state.interval = setInterval(step, 130)
      }, 420)
      this.repeat = state
      window.addEventListener('pointerup', this.onRepeatEnd)
      window.addEventListener('pointercancel', this.onRepeatEnd)
      btn.addEventListener('pointerleave', this.onRepeatEnd, {once: true})
    }
    this.onRepeatClick = event => {
      if (!this.suppressRepeatClick || !event.target.closest('button[data-repeat]')) return
      event.preventDefault()
      event.stopImmediatePropagation()
      this.suppressRepeatClick = false
    }
    this.onRepeatMenu = event => {
      if (event.target.closest('button[data-repeat]')) event.preventDefault()
    }
    this.el.addEventListener('pointerdown', this.onRepeatDown)
    this.el.addEventListener('click', this.onRepeatClick, true)
    this.el.addEventListener('contextmenu', this.onRepeatMenu)
  },
  initUX() {
    // Active tab returns to top; key actions give subtle Android haptics.
    this.onUXClick = event => {
      const tab = event.target.closest('.tabs a[aria-current=page]')
      if (tab && tab.pathname === location.pathname && tab.search === location.search && window.scrollY > 8) {
        event.preventDefault()
        event.stopPropagation()
        window.scrollTo({top: 0, behavior: still() ? 'instant' : 'smooth'})
        return
      }
      if (event.target.closest('.shop-tick, button[phx-click=done]')) haptic()
    }
    // Dismiss mobile keyboard after pressing Search so results underneath stay readable.
    this.onSearchSubmit = event => {
      if (!event.target.matches('form[role=search]')) return
      event.target.querySelector('input[type=search]')?.blur()
    }
    this.onSearchKey = event => {
      if (event.key !== 'Enter') return
      const input = event.target
      if (!input?.matches?.('input[type=search]') || input.closest('form[role=search]')) return
      event.preventDefault()
      input.blur()
    }
    this.el.addEventListener('click', this.onUXClick)
    this.el.addEventListener('submit', this.onSearchSubmit)
    this.el.addEventListener('keydown', this.onSearchKey)
  },
  syncWakeLock() {
    const want = !document.hidden && !!this.el.querySelector('#ricetta, [data-keep-awake]')
    if (want && !this.wakeLock && !this.wakePending && navigator.wakeLock) {
      this.wakePending = true
      navigator.wakeLock.request('screen').then(sentinel => {
        this.wakePending = false
        if (document.hidden || !this.el.isConnected || !this.el.querySelector('#ricetta, [data-keep-awake]')) {
          sentinel.release().catch(() => {})
          return
        }
        this.wakeLock = sentinel
        sentinel.addEventListener('release', () => { if (this.wakeLock === sentinel) this.wakeLock = null })
      }).catch(() => { this.wakePending = false })
    } else if (!want) {
      this.releaseWakeLock()
    }
  },
  releaseWakeLock() {
    if (!this.wakeLock) return
    const lock = this.wakeLock
    this.wakeLock = null
    lock.release().catch(() => {})
  },
  clearToastState(toast) {
    if (!toast) return
    delete toast.dataset.dismissing
    delete toast.dataset.dismissed
    toast.classList.remove('dragging')
    toast.style.transition = ''
    toast.style.transform = ''
    toast.style.opacity = ''
    toast.style.pointerEvents = ''
  },
  scheduleToastDismiss(notice) {
    clearTimeout(this.timer)
    if (!notice || notice.dataset.dismissing) return
    const undo = !!notice.querySelector('[phx-click=undo]')
    this.timer = setTimeout(() => this.pushEvent('dismiss', {kind: 'info'}), undo ? 9000 : 5000)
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
        delete next.dataset.closing
        delete next.dataset.closed
        next.classList.remove('dragging')
        next.style.transition = ''
        next.style.transform = ''
        const veil = next.closest('.sheet')?.querySelector('.veil')
        if (veil) { veil.style.transition = ''; veil.style.opacity = '' }
        if (!this.panel) this.before = document.activeElement
        next.querySelector('.close')?.focus({preventScroll: true})
      } else {
        if (this.before?.isConnected) this.before.focus({preventScroll: true})
        this.before = null
      }
      this.panel = next
    }
    this.syncWakeLock()
    const notice = this.el.querySelector('[data-toast=info]')
    const text = notice?.textContent
    if (text !== this.notice) {
      this.notice = text
      this.clearToastState(notice)
      this.scheduleToastDismiss(notice)
    }
    const err = this.el.querySelector('[data-toast=error]')
    const errText = err?.textContent
    if (errText !== this.errorNotice) {
      this.errorNotice = errText
      this.clearToastState(err)
    }
  }
}

// A line chart: the nearest reading follows the finger, the mouse or the arrows.
const Chart = {
  mounted() {
    this.tip = this.el.querySelector('.tip')
    this.svg = this.el.querySelector('svg')
    this.at = null
    this.pinned = false
    this.touch = null
    const pick = clientX => {
      const box = this.svg.getBoundingClientRect()
      if (!box.width) return
      const x = (clientX - box.left) / box.width * 350
      const points = this.points()
      if (!points.length) return
      this.show(points.reduce((best, p, i) => Math.abs(p[0] - x) < Math.abs(points[best][0] - x) ? i : best, 0))
    }
    this.onMouseMove = event => { if (event.pointerType === 'mouse') pick(event.clientX) }
    this.onMouseDown = event => { if (event.pointerType === 'mouse') { this.pinned = true; pick(event.clientX) } }
    this.onMouseLeave = () => { if (!this.pinned) this.hide() }
    this.onOutside = event => {
      if (this.pinned && !this.el.contains(event.target)) {
        this.pinned = false
        this.hide()
      }
    }
    this.onTouchStart = event => {
      if (!event.touches || event.touches.length !== 1) return
      const t = event.touches[0]
      this.touch = {id: t.identifier, x: t.clientX, y: t.clientY, axis: null}
      this.pinned = true
      pick(t.clientX)
    }
    this.onTouchMove = event => {
      const s = this.touch
      if (!s || !event.touches) return
      const t = [...event.touches].find(p => p.identifier === s.id)
      if (!t) return
      const dx = t.clientX - s.x, dy = t.clientY - s.y
      if (!s.axis) {
        if (Math.hypot(dx, dy) < 6) return
        s.axis = Math.abs(dx) >= Math.abs(dy) ? 'x' : 'y'
      }
      if (s.axis === 'x') {
        if (event.cancelable) event.preventDefault()
        pick(t.clientX)
      }
    }
    this.onTouchEnd = () => { this.touch = null }
    this.el.addEventListener('pointermove', this.onMouseMove)
    this.el.addEventListener('pointerdown', this.onMouseDown)
    this.el.addEventListener('pointerleave', this.onMouseLeave)
    this.el.addEventListener('touchstart', this.onTouchStart, {passive: true})
    this.el.addEventListener('touchmove', this.onTouchMove, {passive: false})
    this.el.addEventListener('touchend', this.onTouchEnd)
    this.el.addEventListener('touchcancel', this.onTouchEnd)
    document.addEventListener('pointerdown', this.onOutside)
    this.el.addEventListener('blur', () => { this.pinned = false; this.hide() })
    this.el.addEventListener('keydown', event => {
      const step = {ArrowLeft: -1, ArrowRight: 1}[event.key]
      if (!step) return
      event.preventDefault()
      const last = this.points().length - 1
      this.pinned = true
      this.show(Math.max(0, Math.min(last, (this.at === null ? last + 1 : this.at) + step)))
    })
  },
  updated() { this.pinned = false; this.hide() },
  destroyed() {
    document.removeEventListener('pointerdown', this.onOutside)
  },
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
    this.scrolling = false
    this.place(false)
    this.el.addEventListener('scroll', () => {
      this.scrolling = true
      clearTimeout(this.timer)
      clearTimeout(this.scrollClear)
      this.timer = setTimeout(() => this.settle(), 110)
      this.scrollClear = setTimeout(() => { this.scrolling = false }, 220)
    }, {passive: true})
    this.el.addEventListener('click', event => {
      if (this.scrolling && event.target.closest('.stop-open')) {
        event.preventDefault()
        event.stopImmediatePropagation()
      }
    }, true)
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
    clearTimeout(this.scrollClear)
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

// Client-side kitchen countdown inside the recipe sheet.
const RecipeTimer = {
  mounted() {
    this.read = this.el.querySelector('.timer-read')
    this.controls = this.el.querySelector('.timer-controls')
    this.toggleBtn = this.el.querySelector('[data-timer-toggle]')
    this.doneNote = this.el.querySelector('.timer-done')
    this.remaining = 0
    this.endAt = null
    this.running = false
    this.interval = null
    this.audio = null
    const fmt = sec => {
      const s = Math.max(0, Math.ceil(sec))
      const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), r = s % 60
      const pad = n => String(n).padStart(2, '0')
      return h > 0 ? `${h}:${pad(m)}:${pad(r)}` : `${pad(m)}:${pad(r)}`
    }
    const chime = () => {
      if (!still() && navigator.vibrate) navigator.vibrate([200, 100, 200, 100, 200])
      try {
        const Ctx = window.AudioContext || window.webkitAudioContext
        if (!Ctx) return
        if (!this.audio) this.audio = new Ctx()
        const ctx = this.audio
        if (ctx.state === 'suspended') ctx.resume().catch(() => {})
        ;[0, 0.25, 0.5].forEach(offset => {
          const osc = ctx.createOscillator(), gain = ctx.createGain()
          osc.type = 'sine'
          osc.frequency.value = 880
          gain.gain.setValueAtTime(0.001, ctx.currentTime + offset)
          gain.gain.exponentialRampToValueAtTime(0.16, ctx.currentTime + offset + 0.02)
          gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + offset + 0.18)
          osc.connect(gain).connect(ctx.destination)
          osc.start(ctx.currentTime + offset)
          osc.stop(ctx.currentTime + offset + 0.19)
        })
      } catch {}
    }
    const render = () => {
      this.read.textContent = fmt(this.remaining)
      this.toggleBtn.textContent = this.running ? 'Pausa' : 'Riprendi'
    }
    const stopLoop = () => {
      clearInterval(this.interval)
      this.interval = null
      this.running = false
      this.endAt = null
    }
    const tick = () => {
      if (!this.running || !this.endAt) return
      const left = Math.max(0, (this.endAt - Date.now()) / 1000)
      this.remaining = left
      render()
      if (left <= 0) {
        stopLoop()
        this.read.classList.add('ringing')
        this.doneNote.hidden = false
        chime()
      }
    }
    const start = sec => {
      try {
        const Ctx = window.AudioContext || window.webkitAudioContext
        if (Ctx && !this.audio) this.audio = new Ctx()
        if (this.audio?.state === 'suspended') this.audio.resume().catch(() => {})
      } catch {}
      stopLoop()
      this.remaining = sec
      this.endAt = Date.now() + sec * 1000
      this.running = true
      this.read.hidden = false
      this.read.classList.remove('ringing')
      this.controls.hidden = false
      this.doneNote.hidden = true
      render()
      this.interval = setInterval(tick, 250)
      haptic()
    }
    this.el.addEventListener('click', event => {
      const preset = event.target.closest('[data-timer-start]')
      if (preset) { start(Number(preset.dataset.timerStart) || 300); return }
      if (event.target.closest('[data-timer-toggle]')) {
        if (this.running) {
          this.remaining = Math.max(0, (this.endAt - Date.now()) / 1000)
          stopLoop()
          render()
        } else if (this.remaining > 0) {
          start(this.remaining)
        }
        return
      }
      const add = event.target.closest('[data-timer-add]')
      if (add) {
        const extra = Number(add.dataset.timerAdd) || 60
        const base = this.running && this.endAt ? Math.max(0, (this.endAt - Date.now()) / 1000) : this.remaining
        start(base + extra)
        return
      }
      if (event.target.closest('[data-timer-reset]')) {
        stopLoop()
        this.remaining = 0
        this.read.hidden = true
        this.read.classList.remove('ringing')
        this.controls.hidden = true
        this.doneNote.hidden = true
      }
    })
  },
  destroyed() {
    clearInterval(this.interval)
    if (this.audio) { this.audio.close().catch(() => {}); this.audio = null }
  }
}

// Manual light/dark/auto theme selector stored locally on the device.
const ThemePicker = {
  mounted() {
    const sync = mode => {
      this.el.querySelectorAll('[data-theme-choice]').forEach(btn => {
        btn.setAttribute('aria-pressed', String(btn.dataset.themeChoice === mode))
      })
    }
    sync(window.DispensaTheme ? window.DispensaTheme.get() : 'auto')
    this.el.addEventListener('click', event => {
      const btn = event.target.closest('[data-theme-choice]')
      if (!btn || !window.DispensaTheme) return
      const mode = window.DispensaTheme.set(btn.dataset.themeChoice)
      sync(mode)
      haptic()
    })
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

// Another proposal is read from its name, wherever the last one was scrolled to.
const Proposal = {
  mounted() { this.el.closest('[role=dialog]')?.scrollTo({top: 0}) }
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
      if (this.button && !this.recognition && event.target.matches('textarea') && matchMedia('(pointer: fine)').matches) {
        event.preventDefault()
        event.target.form.requestSubmit()
      }
    })
    this.Dictation = window.SpeechRecognition || window.webkitSpeechRecognition
    this.controls()
    this.uploading = false
    this.sawUploadEntry = false
    this.wasBusy = this.el.dataset.busy === 'yes'
    this.el.addEventListener('click', event => {
      if (event.target.closest('[data-record]')) this.record()
      if (event.target.closest('[data-dictate]')) this.dictate()
    })
    this.el.addEventListener('submit', () => this.stopDictation(true))
    this.onHide = () => {
      if (document.hidden) { this.stop(true); this.stopDictation(true) }
    }
    document.addEventListener('visibilitychange', this.onHide)
    this.unsupported = !window.MediaRecorder || !window.OfflineAudioContext || !navigator.mediaDevices?.getUserMedia
    if (this.unsupported && this.status) this.status.textContent = 'Microfono non disponibile. Puoi usare la dettatura della tastiera.'
    if (!this.Dictation && this.dictationStatus) this.dictationStatus.textContent = 'Dettatura non supportata da questo browser. Usa la tastiera.'
    this.state(false)
  },
  controls() {
    this.button = this.el.querySelector('[data-record]')
    this.status = this.el.querySelector('#recording-status')
    this.dictationButton = this.el.querySelector('[data-dictate]')
    this.dictationStatus = this.el.querySelector('#dictation-status')
  },
  updated() {
    this.controls()
    const busy = this.el.dataset.busy === 'yes'
    const hasEntry = !!this.el.querySelector('#audio-upload [data-upload-entry]')
    if (hasEntry) this.sawUploadEntry = true
    if (busy) {
      this.stopDictation(true)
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
      if (this.status) this.status.textContent = this.failed() ? '' : 'Rileggi la trascrizione prima di inviarla.'
    }
    this.wasBusy = busy
    if (this.recorder) {
      if (busy) this.stop(true)
      else this.state(this.recorder.state === 'recording')
    } else {
      this.state(false)
    }
  },
  failed() { return !!document.querySelector('[data-toast=error]') },
  destroyed() {
    this.unmounted = true
    document.removeEventListener('visibilitychange', this.onHide)
    this.stop(true)
    this.stopDictation(true)
    this.releaseStream()
  },
  disconnected() {
    this.uploading = false
    this.stop(true)
    this.stopDictation(true)
    this.releaseStream()
  },
  releaseStream() {
    this.stream?.getTracks().forEach(t => t.stop())
    this.stream = null
  },
  state(active) {
    const busy = this.el.dataset.busy === 'yes' || this.uploading
    const disabled = busy || (!!this.recorder && !active)
    if (this.button) {
      const label = active ? 'Termina e trascrivi' : (this.button.dataset.recordLabel || 'Registra un vocale')
      this.button.setAttribute('aria-label', label)
      this.button.classList.toggle('recording', active)
      this.button.disabled = this.unsupported || disabled || !!this.recognition
      const text = this.button.querySelector('[data-record-text]')
      if (text) text.textContent = label
    }
    if (this.dictationButton) {
      this.dictationButton.setAttribute('aria-label', this.recognition ? 'Termina dettatura' : 'Detta in italiano')
      this.dictationButton.classList.toggle('recording', !!this.recognition)
      this.dictationButton.disabled = !this.Dictation || busy || !!this.recorder || !!this.waiting
    }
    const submit = this.el.querySelector('#message-form .send')
    if (submit) submit.disabled = active || disabled
  },
  dictate() {
    if (this.recognition) { this.stopDictation(false); return }
    if (!this.Dictation || this.recorder || this.waiting || this.uploading || this.el.dataset.busy === 'yes') return
    const textarea = this.el.querySelector('#frase textarea')
    if (!textarea) return
    const recognition = new this.Dictation()
    recognition.lang = 'it-IT'
    recognition.interimResults = false
    recognition.continuous = true
    this.recognition = recognition
    this.dictationStopping = false
    let nextResult = 0
    recognition.onresult = event => {
      if (this.recognition !== recognition) return
      const field = this.el.querySelector('#frase textarea')
      if (!field || field.id !== textarea.id) { this.stopDictation(true); return }
      for (let i = nextResult; i < event.results.length; i++) {
        if (!event.results[i].isFinal) break
        nextResult = i + 1
        const words = event.results[i][0].transcript.trim()
        if (!words) continue
        const separator = field.value && !/\s$/.test(field.value) ? ' ' : ''
        field.value = (field.value + separator + words).slice(0, field.maxLength)
      }
      field.dispatchEvent(new Event('input', {bubbles: true}))
      if (field.value.length >= field.maxLength) this.stopDictation(false)
    }
    recognition.onerror = () => {
      if (this.recognition !== recognition) return
      this.dictationStatus.textContent = 'Dettatura interrotta. Verifica i permessi o usa la tastiera.'
      this.stopDictation(true)
    }
    recognition.onend = () => {
      if (this.recognition !== recognition) return
      this.recognition = null
      this.dictationStatus.textContent = 'Rileggi il testo prima di aggiungerlo.'
      this.state(false)
    }
    try {
      recognition.start()
      this.dictationStatus.textContent = 'Ti ascolto. Tocca di nuovo per terminare.'
      this.state(false)
    } catch {
      this.dictationStatus.textContent = 'Dettatura non disponibile. Usa la tastiera.'
      this.stopDictation(true)
    }
  },
  stopDictation(discard) {
    if (!this.recognition) return
    const recognition = this.recognition
    if (discard) {
      this.recognition = null
      try { recognition.abort() } catch {}
      if (!this.unmounted) {
        this.state(false)
        if (this.dictationStatus.textContent === 'Ti ascolto. Tocca di nuovo per terminare.') {
          this.dictationStatus.textContent = 'Dettatura terminata. Rileggi il testo.'
        }
      }
    } else if (!this.dictationStopping) {
      this.dictationStopping = true
      try { recognition.stop() } catch { this.stopDictation(true) }
    }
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
    if (!this.button || this.unsupported || this.recognition || this.waiting || this.uploading || this.recorder || this.el.dataset.busy === 'yes') return
    this.waiting = true
    this.state(false)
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
    } finally {
      this.waiting = false
      if (!this.unmounted) this.state(this.recorder?.state === 'recording')
    }
  }
}

// Cards to vote: right, left or up. The buttons and the arrow keys do the same.
const Swipe = {
  mounted() {
    this.drag = null
    this.id = this.el.dataset.id
    this.root = this.el.closest('.inspire')
    this.onDown = event => {
      if (event.button || this.busy || this.drag) return
      const card = this.card()
      if (!card?.contains(event.target)) return
      this.drag = {card, id: event.pointerId, x: event.clientX, y: event.clientY, dx: 0, dy: 0, at: performance.now()}
    }
    this.onMove = event => {
      const d = this.drag
      if (!d || event.pointerId !== d.id) return
      d.dx = event.clientX - d.x
      d.dy = event.clientY - d.y
      if (!d.moved) {
        // Below this it is still a tap, on a link too.
        if (Math.hypot(d.dx, d.dy) < 8) return
        d.moved = true
        d.card.classList.add('dragging')
        try { d.card.setPointerCapture(event.pointerId) } catch {}
      }
      // Down means nothing: the card resists.
      const y = d.dy > 0 ? d.dy * .25 : d.dy
      d.card.style.transform = `translate(${d.dx}px,${y}px) rotate(${d.dx / 22}deg)`
      this.stamp(d.card, this.way(d), Math.min(1, Math.max(Math.abs(d.dx), -d.dy) / 90))
    }
    this.onUp = event => {
      const d = this.drag
      if (!d || event.pointerId !== d.id) return
      this.drag = null
      if (!d.moved) return
      this.dragged = performance.now()
      d.card.classList.remove('dragging')
      if (d.card !== this.card()) return this.reset(d.card)
      const way = this.way(d)
      const length = way === 'up' ? -d.dy : Math.abs(d.dx)
      const fast = length / Math.max(performance.now() - d.at, 1) > .35
      if (event.type === 'pointerup' && way && (length > 90 || (length > 35 && fast))) this.send(way)
      else this.reset(d.card)
    }
    // A swipe that starts on a link does not open it.
    this.onClick = event => {
      if (performance.now() - (this.dragged || -1000) > 300) return
      event.preventDefault()
      event.stopPropagation()
    }
    this.onButton = event => {
      const button = event.target.closest('[data-swipe]')
      if (button) this.send(button.dataset.swipe)
    }
    this.onKey = event => {
      const way = {ArrowLeft: 'left', ArrowRight: 'right', ArrowUp: 'up'}[event.key]
      if (!way || event.repeat || event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return
      if (document.querySelector('.sheet') || event.target.closest?.('input, textarea, select')) return
      event.preventDefault()
      this.send(way)
    }
    this.el.addEventListener('pointerdown', this.onDown)
    this.el.addEventListener('pointermove', this.onMove)
    this.el.addEventListener('pointerup', this.onUp)
    this.el.addEventListener('pointercancel', this.onUp)
    this.el.addEventListener('click', this.onClick, true)
    this.root.addEventListener('click', this.onButton)
    document.addEventListener('keydown', this.onKey)
  },
  updated() {
    if (this.id === this.el.dataset.id) return
    this.id = this.el.dataset.id
    this.free()
  },
  reconnected() { this.free() },
  destroyed() {
    clearTimeout(this.timer)
    this.root.removeEventListener('click', this.onButton)
    document.removeEventListener('keydown', this.onKey)
  },
  card() { return this.el.querySelector('.card[data-place="0"]') },
  way({dx, dy}) {
    if (Math.max(Math.abs(dx), -dy) < 12) return null
    return -dy > Math.abs(dx) ? 'up' : dx > 0 ? 'right' : 'left'
  },
  stamp(card, way, strength) {
    for (const [name, to] of [['yes', 'right'], ['no', 'left'], ['best', 'up']])
      card.querySelector(`.stamp.${name}`).style.opacity = way === to ? strength : 0
  },
  reset(card) {
    if (!card) return
    card.style.transform = ''
    this.stamp(card, null, 0)
  },
  free() {
    clearTimeout(this.timer)
    this.busy = false
    this.reset(this.card())
  },
  // The card leaves at once. If the vote is not saved it comes back.
  send(dir) {
    const card = this.card()
    if (this.busy || this.drag || !card) return
    this.busy = true
    // The vote is for this card, even if an undo puts another on top meanwhile.
    const {id} = this.el.dataset
    haptic()
    this.stamp(card, dir, 1)
    const out = {left: 'translate(-130%,0) rotate(-14deg)', right: 'translate(130%,0) rotate(14deg)', up: 'translate(0,-140%)', skip: 'translate(0,60%) scale(.8)'}
    card.style.transform = out[dir]
    setTimeout(() => this.pushEvent('swipe', {id, dir}), still() ? 0 : 150)
    this.timer = setTimeout(() => this.free(), 4000)
  }
}

const liveSocket = new LiveView.LiveSocket("/live", Phoenix.Socket, {
  params:{_csrf_token:csrf},
  hooks:{Shell, Proposal, Swipe, Track, Chart, Chat, Voice, RecipeTimer, ThemePicker, MealPhoto:window.DispensaMealPhoto, Capture:window.DispensaCapture, PackScan:window.DispensaPackScan, Scan:window.DispensaScan}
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
