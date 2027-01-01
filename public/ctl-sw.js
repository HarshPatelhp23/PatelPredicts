// Service worker for Cricket Tycoon League notifications
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));

self.addEventListener('push', event => {
  let data = {};
  try { data = event.data.json(); } catch (e) { data = { body: event.data && event.data.text() }; }
  event.waitUntil(self.registration.showNotification(data.title || 'Patel-Predicts', {
    body: data.body || '', icon: '/pp-icon-192.png', badge: '/pp-badge.png',
    data: { path: data.path || '/ctl' }, vibrate: [80, 40, 80]
  }));
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  const url = new URL(event.notification.data.path, self.location.origin).href;
  event.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(list => {
    const open = list.find(client => client.url === url);
    return open ? open.focus() : self.clients.openWindow(url);
  }));
});
