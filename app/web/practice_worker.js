const prefix = 'hhm-public-shell-'
const buildToken = '__HHM_BUILD_ID__'
const cacheName = prefix + buildToken
const sentinelUrl = new URL('__hhm_shell_complete__', self.registration.scope).href
const root = self.registration.scope
const paths = [
  'index.html', 'gioi-thieu.html', 'icons/open-on-phone.png', 'icons/Icon-512.png',
  'flutter_bootstrap.js', 'main.dart.js', 'manifest.json', 'version.json',
  'splash/img/dark-4x.png', 'icons/Icon-192.png', 'favicon.png',
  'assets/AssetManifest.bin', 'assets/AssetManifest.bin.json', 'assets/FontManifest.json',
  'assets/assets/images/app_logo.png', 'assets/fonts/MaterialIcons-Regular.otf',
  'assets/packages/record_web/assets/js/record.worklet.js',
  'canvaskit/canvaskit.js', 'canvaskit/canvaskit.wasm',
  'canvaskit/chromium/canvaskit.js', 'canvaskit/chromium/canvaskit.wasm',
  ...['BeVietnamPro-Regular', 'BeVietnamPro-Medium', 'BeVietnamPro-SemiBold',
       'BeVietnamPro-Bold', 'JetBrainsMono-Regular', 'PlayfairDisplay',
       'PlayfairDisplay-Bold', 'PlayfairDisplay-SemiBold']
       .map(name => 'assets/assets/fonts/' + name + '.ttf')
]
const assets = new Set(paths.map(path => new URL(path, root).href))
async function installShell() {
  const target = await caches.open(cacheName)
  if (await target.match(sentinelUrl)) return
  try {
    const urls = [...assets]
    for (let i = 0; i < urls.length; i += 4) {
      await Promise.all(urls.slice(i, i + 4).map(async url => {
        const response = await fetch(new Request(url, {cache: 'no-cache', credentials: 'omit', redirect: 'error'}))
        if (response.status !== 200) throw new Error('shell asset status ' + response.status)
        await target.put(url, response)
      }))
    }
    await target.put(sentinelUrl, new Response(cacheName))
    await self.skipWaiting()
  } catch (error) {
    await caches.delete(cacheName)
    throw error
  }
}

self.addEventListener('install', event => {
  event.waitUntil(installShell())
})

self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    const keys = await caches.keys()
    await Promise.all(keys.filter(key => key.startsWith(prefix) && key !== cacheName).map(key => caches.delete(key)))
    await self.clients.claim()
  })())
})

self.addEventListener('fetch', event => {
  const request = event.request
  const url = request.url === root ? new URL('index.html', root).href : request.url
  if (request.method !== 'GET' || request.headers.has('authorization') ||
      request.headers.has('range') || !assets.has(url)) return
  event.respondWith((async () => {
    try {
      const response = await fetch(request)
      if (response.status < 500) return response
    } catch (_) {}
    const cache = await caches.open(cacheName)
    return await cache.match(url) || Response.error()
  })())
})
