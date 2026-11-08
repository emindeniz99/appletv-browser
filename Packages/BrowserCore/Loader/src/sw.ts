// The public loader's service worker (docs/remote.md): after the first visit the loader opens
// without the internet, which a phone at home may not have. Stale while revalidate: the page
// comes from the cache at once and the copy on the host replaces it for the next visit. Only the
// page itself is cached; the pairings stay in the origin's storage, never in the cache.

const sw = self as unknown as ServiceWorkerGlobalScope;

const CACHE = 'tvremote-loader-v1';
const page = new URL('./', sw.registration.scope).href;

sw.addEventListener('install', (event) => {
  event.waitUntil(caches.open(CACHE).then((cache) => cache.add(new Request(page, { cache: 'reload' }))));
  sw.skipWaiting();
});

sw.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((key) => key !== CACHE).map((key) => caches.delete(key))))
      .then(() => sw.clients.claim()),
  );
});

sw.addEventListener('fetch', (event) => {
  if (event.request.mode !== 'navigate') return;
  event.respondWith(caches.open(CACHE).then(async (cache) => {
    const cached = await cache.match(page);
    const fresh = fetch(new Request(page, { cache: 'no-cache' })).then((response) => {
      if (response.ok) cache.put(page, response.clone());
      return response;
    });
    if (!cached) return fresh;
    event.waitUntil(fresh.catch(() => undefined));
    return cached;
  }));
});
