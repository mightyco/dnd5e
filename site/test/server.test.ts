import assert from 'node:assert/strict'
import type { AddressInfo } from 'node:net'
import { after, test } from 'node:test'
import { createSim, LIMITS } from '../server/app.ts'
import { runEngine, type Engine } from '../server/engine.ts'
import type { Limits } from '../server/queue.ts'

type Headers = Record<string, string>
let users = 0
const newUser = (): Headers => ({ 'X-User-Id': String(++users), 'X-User-Name': `user${users}` })

/** A server with the real engine, unless told otherwise. */
async function start(engine: Engine = runEngine, limits: Partial<Limits> = {}) {
  const app = createSim({ engine, staticDir: '/nonexistent', limits: { ...LIMITS, ...limits } })
  await new Promise<void>((resolve) => app.listen(0, '127.0.0.1', resolve))
  after(() => app.close())
  const base = `http://127.0.0.1:${(app.address() as AddressInfo).port}`
  return async (method: string, path: string, headers: Headers = {}, body?: unknown) => {
    const response = await fetch(base + path, {
      method,
      headers: method === 'GET' || path.startsWith('/internal') ? headers : { 'Content-Type': 'application/json', ...headers },
      body: body === undefined ? undefined : JSON.stringify(body),
    })
    const text = await response.text()
    return { status: response.status, body: text ? JSON.parse(text) : null }
  }
}

/** An engine whose runs last until `finish`. */
function heldEngine() {
  const running: { finish: () => void; signal: AbortSignal }[] = []
  const engine: Engine = (_job, _input, signal) =>
    new Promise((resolve, reject) => {
      running.push({ finish: () => resolve({ results: [] }), signal })
      signal.addEventListener('abort', () => reject(signal.reason))
    })
  const started = async (count: number) => {
    while (running.length < count) await new Promise((resolve) => setTimeout(resolve, 5))
  }
  return { engine, running, started }
}

const battle = (extra = {}) => ({
  num_simulations: 2,
  teams: [
    { name: 'Heroes', members: [{ name: 'Hero', type: 'fighter' }] },
    { name: 'Monsters', count: '2', template: { name: 'Goblin', type: 'goblin' } },
  ],
  ...extra,
})

test('runs presets and custom battles', async () => {
  const call = await start()
  const user = newUser()
  const presets = await call('GET', '/sim/api/simulations', user)
  assert.ok(presets.body.some((p: { id: string }) => p.id === 'party-vs-boss'))
  assert.equal((await call('GET', '/sim/api/simulations/party-vs-boss', user)).body.teams.length, 2)
  assert.equal((await call('POST', '/sim/api/simulations/run/party-vs-boss', user)).body.results[0].data.length, 100)
  const custom = await call('POST', '/sim/api/run', user, battle({ level: '{{level}}', variables: { level: [1, 5] } }))
  assert.deepEqual(custom.body.results.map((r: { parameters: object }) => r.parameters), [{ level: 1 }, { level: 5 }])
  assert.ok((await call('GET', '/sim/api/metadata', user)).body.ui_schema.character_fields.length > 0)
  for (const id of ['nope', '..%2f..%2fschemas%2fui_schema']) {
    assert.equal((await call('GET', `/sim/api/simulations/${id}`, user)).status, 404)
  }
})

test('refuses runs that are malformed or too large', async () => {
  const call = await start()
  const refused = async (payload: object, reason: RegExp) => {
    const { status, body } = await call('POST', '/sim/api/run', newUser(), payload)
    assert.equal(status, 400, JSON.stringify(body))
    assert.match(body.error, reason)
  }
  const goblins = (count: unknown) => ({ name: 'Goblins', count, template: { name: 'Goblin', type: 'goblin' } })
  await refused({}, /two teams/)
  await refused(battle({ num_simulations: 501 }), /Num simulations/)
  await refused(battle({ num_simulations: 1e300 }), /Num simulations/)
  await refused(battle({ distance: 605 }), /Distance/)
  await refused(battle({ teams: [goblins(11), goblins(10)] }), /20 combatants/)
  await refused(battle({ teams: [goblins('1e9'), goblins(1)] }), /Count/)
  await refused(battle({ num_simulations: 100, variables: { level: [1, 2, 3, 4, 5, 6] } }), /500 battles/)
  const sweep = Array.from({ length: 100 }, (_, i) => i)
  await refused(battle({ variables: { a: sweep, b: sweep, c: sweep, d: sweep } }), /500 battles/)
  await refused(battle({ teams: [goblins(1), { name: 'X', members: [{ name: 'X', type: 'exit' }] }] }), /class or monster/)
})

test('needs a well-formed identity and refuses cross-site writes', async () => {
  const call = await start()
  for (const id of ['', '0x1', '1, 2', '-1', 'alice']) {
    assert.equal((await call('GET', '/sim/api/simulations', { 'X-User-Id': id })).status, 401, id)
  }
  const run = '/sim/api/simulations/run/party-vs-boss'
  assert.equal((await call('POST', run, { ...newUser(), 'Content-Type': 'text/plain' })).status, 415)
  assert.equal((await call('POST', run, { ...newUser(), 'Sec-Fetch-Site': 'cross-site' })).status, 403)
  assert.equal((await call('GET', run, newUser())).status, 404)
})

test('runs one at a time, for each person and overall', async () => {
  const { engine, running, started } = heldEngine()
  const call = await start(engine, { waitMs: 100 })
  const [ann, ben, cat] = [newUser(), newUser(), newUser()]
  const first = call('POST', '/sim/api/run', ann, battle())
  await started(1)
  assert.equal((await call('POST', '/sim/api/run', ann, battle())).status, 429)
  assert.equal((await call('POST', '/sim/api/run', ben, battle())).status, 503)
  const next = call('POST', '/sim/api/run', cat, battle())
  await new Promise((resolve) => setTimeout(resolve, 20))
  running[0].finish()
  assert.equal((await first).status, 200)
  await started(2)
  running[1].finish()
  assert.equal((await next).status, 200)
})

test('stops runs that take too long, and limits the time per hour', async () => {
  const call = await start(heldEngine().engine, { runMs: 50, hourlyMs: 40 })
  const user = newUser()
  const slow = await call('POST', '/sim/api/run', user, battle())
  assert.deepEqual([slow.status, /took longer/.test(slow.body.error)], [422, true])
  assert.match((await call('POST', '/sim/api/run', user, battle())).body.error, /this hour/)
  assert.equal((await call('POST', '/sim/api/run', newUser(), battle())).status, 422)
})

test('forgets a deleted account and stops its run', async () => {
  const { engine, running, started } = heldEngine()
  const call = await start(engine)
  const [gone, stays] = [newUser(), newUser()]
  const path = `/internal/users/${gone['X-User-Id']}`
  const run = call('POST', '/sim/api/run', gone, battle())
  await started(1)
  assert.equal((await call('DELETE', path, stays)).status, 404)
  assert.equal((await call('DELETE', path)).status, 204)
  assert.equal((await call('DELETE', path)).status, 204)
  assert.ok(running[0].signal.aborted)
  assert.notEqual((await run).status, 200)
  assert.equal((await call('GET', '/sim/api/me', gone)).status, 401)
  assert.equal((await call('GET', '/sim/api/me', stays)).status, 200)
})
