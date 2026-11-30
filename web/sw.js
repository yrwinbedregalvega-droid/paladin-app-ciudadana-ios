self.addEventListener('install', (event) => {
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(self.clients.claim());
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
