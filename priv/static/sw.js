// No cached private pages, nutrition records, credentials or unsubmitted edits.
self.addEventListener('fetch', event => {
  if (event.request.mode === 'navigate' && event.request.method === 'GET') {
    event.respondWith(fetch(event.request).catch(() => new Response(
      '<!doctype html><html lang="it"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Dispensa</title><body style="color:#164b3c;background:#f8f7f1;padding:2rem;font:18px system-ui"><h1>Dispensa</h1><p>Serve una connessione per aprire il tuo menù.</p><a href="/">Riprova</a></body></html>',
      {headers: {'Content-Type':'text/html; charset=UTF-8','Cache-Control':'no-store'}})))
  }
})
