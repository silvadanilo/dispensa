// No cached private pages, nutrition records, credentials or unsubmitted edits.
self.addEventListener('install', () => self.skipWaiting())
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()))

const offlineHtml =
  '<!doctype html><html lang="it"><meta charset="utf-8">' +
  '<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">' +
  '<meta name="color-scheme" content="light dark">' +
  '<title>Offline · Dispensa</title>' +
  '<style>' +
  ':root{color-scheme:light dark;--bg:#fff;--ink:#16171a;--fill:#16171a;--on:#fff}' +
  '@media(prefers-color-scheme:dark){:root{--bg:#131417;--ink:#f6f5f2;--fill:#f6f5f2;--on:#16171a}}' +
  '@font-face{font-family:Archivo;src:url(/fonts/archivo.woff2) format("woff2");font-weight:400 800;font-stretch:62% 125%}' +
  'body{margin:0;color:var(--ink);background:var(--bg);padding:max(2rem,env(safe-area-inset-top)) 1.25rem;font:18px/1.45 Archivo,"Helvetica Neue",Arial,sans-serif;max-width:34rem}' +
  'h1{font-size:44px;line-height:1;font-weight:800;font-stretch:78%;margin:0 0 1rem}p{margin:0 0 1.25rem}' +
  '.actions{display:flex;gap:.75rem;flex-wrap:wrap}' +
  'a{display:inline-flex;align-items:center;min-height:54px;padding:0 1.25rem;border:1.5px solid var(--ink);border-radius:14px;font-weight:700;text-decoration:none;color:inherit}' +
  '.retry{background:var(--fill);color:var(--on)}' +
  '</style><body><h1>Sei senza rete</h1>' +
  '<p>Dispensa ha bisogno di una connessione. Quello che hai già salvato è al sicuro.</p>' +
  '<div class="actions"><a class="retry" href="">Riprova</a><a href="/">Vai a Oggi</a></div>' +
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
