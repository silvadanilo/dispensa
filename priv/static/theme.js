(() => {
  const KEY = 'dispensa_theme'
  const apply = value => {
    const mode = value === 'light' || value === 'dark' ? value : 'auto'
    if (mode === 'auto') delete document.documentElement.dataset.theme
    else document.documentElement.dataset.theme = mode
    document.querySelectorAll('meta[name=theme-color]').forEach(m => {
      if (mode === 'dark') m.content = '#131417'
      else if (mode === 'light') m.content = '#ffffff'
      else m.content = (m.media || '').includes('dark') ? '#131417' : '#ffffff'
    })
    return mode
  }
  let saved = 'auto'
  try { saved = localStorage.getItem(KEY) || 'auto' } catch {}
  apply(saved)
  window.DispensaTheme = {
    get: () => {
      try {
        const v = localStorage.getItem(KEY)
        return v === 'light' || v === 'dark' ? v : 'auto'
      } catch { return 'auto' }
    },
    set: value => {
      const mode = apply(value)
      try {
        if (mode === 'auto') localStorage.removeItem(KEY)
        else localStorage.setItem(KEY, mode)
      } catch {}
      return mode
    }
  }
})()
