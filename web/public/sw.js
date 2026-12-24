/*
 * Ouverture sans connexion du site installe sur l'ecran d'accueil. Ne met en cache que les
 * fichiers du site (jamais de donnees) : la page vient du reseau quand il repond, sinon de la
 * copie ; les fichiers de assets/ ont un nom unique par version, leur copie est toujours bonne.
 */
const CACHE = 'financeapp-site';
const INDEX = new URL('./', self.registration.scope).href;
// Certains hebergeurs repondent « Vary: Origin » : sans cela, la copie ne serait jamais retrouvee.
const ANY = { ignoreVary: true };

/** Garde la page et les fichiers qu'elle utilise, oublie ceux des versions precedentes. */
async function store(response) {
  const cache = await caches.open(CACHE);
  const html = await response.clone().text();
  const files = [...html.matchAll(/(?:src|href)="(?!https?:)([^"#]+)"/g)].map((m) => new URL(m[1], INDEX).href);
  for (const url of files) {
    if (!(await cache.match(url, ANY))) {
      await cache.add(url);
    }
  }
  await cache.put(INDEX, response);
  for (const request of await cache.keys()) {
    if (request.url !== INDEX && !files.includes(request.url)) {
      await cache.delete(request, ANY);
    }
  }
}

self.addEventListener('install', (event) => {
  self.skipWaiting();
  event.waitUntil(fetch(INDEX, { cache: 'no-cache' }).then((r) => {
    if (!r.ok) {
      throw new Error(`Site indisponible (${r.status})`);
    }
    return store(r);
  }));
});

self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));

self.addEventListener('fetch', (event) => {
  const { request } = event;
  if (request.method !== 'GET' || !request.url.startsWith(INDEX)) {
    return;
  }
  if (request.mode === 'navigate') {
    event.respondWith(fetch(request).then((r) => {
      if (r.ok) {
        event.waitUntil(store(r.clone()).catch(() => {})); // l'ancienne copie reste utilisable
      }
      return r;
    }).catch(async () => (await caches.match(INDEX, ANY)) ?? Response.error()));
    return;
  }
  event.respondWith(caches.match(request, ANY).then((hit) => hit ?? fetch(request)));
});
