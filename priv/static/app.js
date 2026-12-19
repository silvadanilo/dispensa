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
const liveSocket = new LiveView.LiveSocket("/live", Phoenix.Socket, {params:{_csrf_token:csrf},hooks:{Kitchen}})
liveSocket.connect()
if ("serviceWorker" in navigator) navigator.serviceWorker.register("/sw.js").catch(()=>{})
