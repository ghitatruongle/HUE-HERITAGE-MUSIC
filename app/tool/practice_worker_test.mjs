import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import { runInNewContext } from 'node:vm'

const root = 'https://offline.invalid/'
const source = readFileSync(new URL('../web/practice_worker.js', import.meta.url), 'utf8')

test('Offline shell consumes responses, retains a working build on failure and upgrades atomically', async () => {
  const stores = new Map()
  const caches = {
    keys: async () => [...stores.keys()],
    delete: async key => stores.delete(key),
    open: async key => {
      if (!stores.has(key)) stores.set(key, new Map())
      const data = stores.get(key)
      return {
        put: async (url, response) => data.set(url, await response.text()),
        match: async url => data.has(url) ? new Response(data.get(url)) : undefined,
      }
    },
  }
  let online = true
  function worker(build, fail = false) {
    const handlers = {}
    let unread = 0
    const self = {
      registration: {scope: root},
      addEventListener: (name, fn) => { handlers[name] = fn },
      skipWaiting: async () => {},
      clients: {claim: async () => {}},
    }
    const fetch = async request => {
      if (!online) throw new Error('offline')
      if (fail && request.url.endsWith('main.dart.js')) return new Response('', {status: 503})
      assert.equal(request.credentials, 'omit')
      assert.ok(++unread <= 6, 'too many unconsumed responses')
      return {status: 200, text: async () => { unread--; return build }}
    }
    runInNewContext(source.replace('__HHM_BUILD_ID__', build), {self, caches, URL, Request, Response, fetch})
    return (name, request) => {
      let result
      const save = promise => { result = promise }
      handlers[name]({request, waitUntil: save, respondWith: save})
      return result
    }
  }
  const a = worker('A')
  await a('install')
  await a('activate')
  await assert.rejects(worker('bad', true)('install'))
  online = false
  assert.equal(await (await a('fetch', new Request(root))).text(), 'A')
  online = true
  const b = worker('B')
  await b('install')
  await b('activate')
  online = false
  for (const path of ['', 'main.dart.js', 'canvaskit/chromium/canvaskit.wasm']) {
    assert.equal(await (await b('fetch', new Request(root + path))).text(), 'B')
  }
  assert.equal(b('fetch', new Request(root + 'api/about')), undefined)
  assert.equal(b('fetch', new Request(root, {headers: {Authorization: 'fixture'}})), undefined)
  assert.equal(stores.size, 1)
})
