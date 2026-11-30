// Mapa de prompts: guarda os arquivos do painel para ele abrir rápido e funcionar como aplicativo.
// Os dados das sessões nunca passam por aqui: vêm direto do banco, a cada atualização.
const CACHE = 'mapa-de-prompts-v1';
const ARQUIVOS = ['./', './index.html', './manifest.webmanifest', './icones/icone.svg', './icones/icone-192.png', './icones/icone-512.png'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(ARQUIVOS)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', e => {
  e.waitUntil(caches.keys()
    .then(nomes => Promise.all(nomes.filter(n => n !== CACHE).map(n => caches.delete(n))))
    .then(() => self.clients.claim()));
});

// Rede primeiro, para sempre pegar a versão nova do painel; o cache só cobre a falta de rede.
self.addEventListener('fetch', e => {
  const req = e.request;
  if (req.method !== 'GET' || new URL(req.url).origin !== self.location.origin) return;
  e.respondWith(fetch(req).then(resp => {
    if (resp.ok) { const copia = resp.clone(); caches.open(CACHE).then(c => c.put(req, copia)); }
    return resp;
  }).catch(() => caches.match(req).then(r => r || caches.match('./index.html'))));
});
