// No cached private pages, nutrition records, credentials or unsubmitted edits.
self.addEventListener('install', () => self.skipWaiting())
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()))

const offlineHtml =
  '<!doctype html><html lang="it"><meta charset="utf-8">' +
  '<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">' +
  '<meta name="color-scheme" content="light dark">' +
  '<title>Offline · Dispensa</title>' +
  '<style>' +
  ':root{color-scheme:light dark;--bg:#f8f7f1;--ink:#193f35;--btn:#164b3c;--btn-ink:#fff;--link:#21654e}' +
  '@media(prefers-color-scheme:dark){:root{--bg:#0f1a16;--ink:#edf4ef;--btn:#2a7d62;--btn-ink:#fff;--link:#69c9a0}}' +
  'body{margin:0;color:var(--ink);background:var(--bg);padding:max(2rem,env(safe-area-inset-top)) max(1.5rem,env(safe-area-inset-right)) max(2rem,env(safe-area-inset-bottom)) max(1.5rem,env(safe-area-inset-left));font:18px/1.5 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Arial,sans-serif;max-width:34rem}' +
  'h1{font-family:Georgia,serif;margin:0 0 .75rem}p{margin:0 0 1.25rem}' +
  '.actions{display:flex;gap:.75rem;flex-wrap:wrap;align-items:center}' +
  'a{display:inline-flex;align-items:center;min-height:44px;padding:0 1.1rem;border-radius:12px;font-weight:600;text-decoration:none}' +
  '.retry{background:var(--btn);color:var(--btn-ink)}.home{color:var(--link)}' +
  '</style><body><h1>Dispensa</h1>' +
  '<p>Serve una connessione per aprire questa pagina.</p>' +
  '<div class="actions"><a class="retry" href="">Riprova</a><a class="home" href="/">Torna al menù</a></div>' +
  '</body></html>'

self.addEventListener('fetch', event => {
  if (event.request.mode === 'navigate' && event.request.method === 'GET') {
    event.respondWith(
      fetch(event.request).catch(() =>
        new Response(offlineHtml, {
          headers: { 'Content-Type': 'text/html; charset=UTF-8', 'Cache-Control': 'no-store' }
        })
      )
    )
  }
})
