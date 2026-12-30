/* Хамтдаа service worker: the app shell works offline; the page itself is network-first so updates show up right away. */
const VERSION = "hamtdaa-v42";
const SHELL = ["./assets/games.png","./assets/social.png","./assets/mark.svg","./assets/night.css?v=42","./assets/night-sprite.png","./assets/montserrat-cyrillic.woff2","./assets/montserrat-cyrillic-ext.woff2","./assets/montserrat-latin.woff2","./", "./index.html", "./manifest.json", "./icon-192.png", "./icon-512.png", "./apple-touch-icon.png", "./qr.png", "./vendor/supabase.js", "./vendor/qrcode.js"];

const shellPage = url => { const base = new URL("./", self.location).pathname; return url.pathname === base || url.pathname === base + "index.html"; };

self.addEventListener("install", e => {
  e.waitUntil(caches.open(VERSION).then(c => c.addAll(SHELL)).then(() => self.skipWaiting()));
});
self.addEventListener("activate", e => {
  e.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => k !== VERSION).map(k => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener("fetch", e => {
  const req = e.request;
  if (req.method !== "GET") return;
  const url = new URL(req.url);
  // Pages: try the network first, fall back to the cached copy when offline.
  if (req.mode === "navigate") {
    e.respondWith(fetch(req).then(res => {
        // only the app page itself may replace the offline copy (not /neeye/, 404.html or an error page)
        if (res.ok && shellPage(url)) { const copy = res.clone(); caches.open(VERSION).then(c => c.put("./index.html", copy)); }
        return res; })
      .catch(() => caches.match("./index.html").then(r => r || caches.match("./"))));
    return;
  }
  // Same-origin files and Google Fonts: serve from cache, refresh in the background.
  if (url.origin === location.origin || url.hostname === "fonts.googleapis.com" || url.hostname === "fonts.gstatic.com") {
    e.respondWith(caches.open(VERSION).then(async c => {
      const hit = await c.match(req);
      const net = fetch(req).then(res => { if (res && (res.ok || res.type === "opaque")) c.put(req, res.clone()); return res; }).catch(() => hit);
      return hit || net;
    }));
  }
});
