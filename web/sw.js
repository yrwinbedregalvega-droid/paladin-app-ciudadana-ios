const CACHE_VERSION = 'v5';
const SHELL_CACHE = `paladin-ciudadana-shell-${CACHE_VERSION}`;
const RUNTIME_CACHE = `paladin-ciudadana-assets-${CACHE_VERSION}`;

self.addEventListener('install', (event) => {
  event.waitUntil(self.skipWaiting());
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) => Promise.all(
      keys
        .filter((k) => k.startsWith('paladin-ciudadana-') && k !== SHELL_CACHE && k !== RUNTIME_CACHE)
        .map((k) => caches.delete(k))
    )).then(() => self.clients.claim())
  );
});

function isBypassPath(pathname) {
  return (
    pathname.startsWith('/api/') ||
    pathname.startsWith('/socket.io/') ||
    pathname.startsWith('/mapa-offline/') ||
    pathname.startsWith('/route/') ||
    pathname.startsWith('/whep/') ||
    pathname.startsWith('/whip/') ||
    pathname === '/ciudadana/sw.js' ||
    pathname === '/ciudadana/manifest.json' ||
    pathname === '/ciudadana/version.json' ||
    pathname === '/ciudadana/splash-ios.png' ||
    pathname === '/ciudadana/icons/apple-touch-icon.png' ||
    pathname.startsWith('/ciudadana/icons/Icon-maskable-')
  );
}

function isImmutableEngineOrAssetPath(pathname) {
  return (
    pathname.startsWith('/ciudadana/canvaskit/') ||
    pathname.startsWith('/ciudadana/assets/assets/') ||
    pathname.startsWith('/ciudadana/assets/fonts/') ||
    pathname.startsWith('/ciudadana/assets/shaders/') ||
    pathname.startsWith('/ciudadana/icons/') ||
    pathname.startsWith('/libs/maplibre-gl.')
  );
}

function isNetworkFirstShellPath(pathname) {
  return (
    pathname === '/ciudadana' ||
    pathname === '/ciudadana/' ||
    pathname === '/ciudadana/index.html' ||
    pathname === '/ciudadana/flutter_bootstrap.js' ||
    pathname === '/ciudadana/push_interop.js'
  );
}

function isAppCodePath(pathname) {
  return (
    pathname.startsWith('/ciudadana/main.dart.') ||
    pathname.startsWith('/ciudadana/assets/AssetManifest.') ||
    pathname === '/ciudadana/assets/FontManifest.json' ||
    pathname === '/ciudadana/favicon.png'
  );
}

async function cacheFirst(request, cacheName) {
  const cache = await caches.open(cacheName);
  const cached = await cache.match(request);
  if (cached) return cached;
  const response = await fetch(request);
  if (response && response.ok) {
    cache.put(request, response.clone()).catch(() => { });
  }
  return response;
}

async function networkFirst(request, cacheName) {
  const cache = await caches.open(cacheName);
  try {
    const response = await fetch(request);
    if (response && response.ok) {
      cache.put(request, response.clone()).catch(() => { });
    }
    return response;
  } catch (err) {
    const cached = await cache.match(request);
    if (cached) return cached;
    throw err;
  }
}

async function staleWhileRevalidate(request, cacheName) {
  const cache = await caches.open(cacheName);
  const cached = await cache.match(request);
  const networkPromise = fetch(request)
    .then((response) => {
      if (response && response.ok) {
        cache.put(request, response.clone()).catch(() => { });
      }
      return response;
    })
    .catch(() => null);

  if (cached) {
    return cached;
  }
  const networkRes = await networkPromise;
  if (networkRes) return networkRes;
  return fetch(request);
}

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (!request || request.method !== 'GET') return;

  let url;
  try {
    url = new URL(request.url);
  } catch (_) {
    return;
  }
  if (url.origin !== self.location.origin) return;

  const pathname = url.pathname;
  if (isBypassPath(pathname)) return;
  if (!pathname.startsWith('/ciudadana') && !pathname.startsWith('/libs/maplibre-gl.')) return;

  if (isImmutableEngineOrAssetPath(pathname)) {
    event.respondWith(cacheFirst(request, RUNTIME_CACHE));
    return;
  }

  if (isAppCodePath(pathname)) {
    event.respondWith(staleWhileRevalidate(request, SHELL_CACHE));
    return;
  }

  if (isNetworkFirstShellPath(pathname) || request.mode === 'navigate') {
    event.respondWith(networkFirst(request, SHELL_CACHE));
  }
});

self.addEventListener('push', (event) => {
  if (!event.data) return;

  let data;
  try {
    data = event.data.json();
  } catch (e) {
    data = { title: 'Alerta de Seguridad', body: event.data.text() };
  }

  const title = data.title || 'Alerta de Seguridad';
  const iconUrl = (data.icon && !data.icon.includes('/android/')) ? data.icon : '/ciudadana/icons/Icon-192.png';
  const options = {
    body: data.body || 'Por favor revise la aplicación para más detalles.',
    icon: iconUrl,
    badge: '/ciudadana/icons/Icon-192.png',
    tag: (data.data && data.data.alertId) ? `paladin_alert_${data.data.alertId}` : 'paladin_official_alert',
    vibrate: [500, 200, 500, 200, 500],
    requireInteraction: true,
    data: data.data || { url: '/ciudadana/?tab=alerts' }
  };

  event.waitUntil(
    self.registration.showNotification(title, options)
  );
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();

  const rawUrl = (event.notification.data && event.notification.data.url) ? event.notification.data.url : '/ciudadana/?tab=alerts';
  const targetUrl = (event.notification.data && event.notification.data.kind === 'welfare_expired')
    ? rawUrl
    : (rawUrl.includes('tab=alerts') ? rawUrl : `${rawUrl}${rawUrl.includes('?') ? '&' : '?'}tab=alerts`);

  event.waitUntil(
    clients.matchAll({ type: 'window', includeUncontrolled: true }).then((windowClients) => {
      for (let i = 0; i < windowClients.length; i++) {
        const client = windowClients[i];
        if (client.url && client.url.includes('/ciudadana') && 'focus' in client) {
          client.postMessage({ type: 'PUSH_CLICKED', tab: 'alerts', url: targetUrl });
          return client.focus();
        }
      }
      if (clients.openWindow) {
        return clients.openWindow(targetUrl);
      }
    })
  );
});
