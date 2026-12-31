import { readdirSync, readFileSync } from 'node:fs'
import { basename, join } from 'node:path'
import { createApp, type AppRequest } from '../common/app.ts'
import { HttpError, type Result } from '../common/http.ts'
import { fromRoot } from '../common/run.ts'
import type { Engine } from './engine.ts'
import { createQueue, type Limits } from './queue.ts'

export const LIMITS: Limits = { slots: 1, waitMs: 20_000, runMs: 60_000, hourlyMs: 10 * 60_000 }
const METADATA_MS = 20_000

interface Preset { name: string; description: string; level: number; num_simulations: number; variables?: object }

function loadPresets(): Map<string, Preset> {
  const dir = fromRoot('../data/simulations/presets')
  const files = readdirSync(dir).filter((file) => file.endsWith('.json')).sort()
  return new Map(files.map((file) => [basename(file, '.json'), JSON.parse(readFileSync(join(dir, file), 'utf8'))]))
}

export function createSim({ engine, staticDir, limits = LIMITS }: { engine: Engine; staticDir: string; limits?: Limits }) {
  const presets = loadPresets()
  const queue = createQueue(limits)
  let metadata: Promise<unknown> | undefined

  /** The same for everyone until the next release, so the engine is only asked once. */
  function loadMetadata() {
    metadata ??= engine('metadata', null, AbortSignal.timeout(METADATA_MS)).catch((error) => {
      metadata = undefined
      throw error
    })
    return metadata
  }

  function preset(id: string): Preset {
    const found = presets.get(id)
    if (!found) throw new HttpError(404, 'Simulation not found')
    return found
  }

  async function api({ user, method, path, body }: AppRequest): Promise<Result> {
    const route = `${method} ${path}`
    const run = async (payload: unknown) => ({ body: await queue.run(user.id, (signal) => engine('run', payload, signal)) })
    if (route === 'GET /api/me') return { body: { username: user.username } }
    if (route === 'GET /api/metadata') return { body: await loadMetadata() }
    if (route === 'GET /api/simulations') {
      return {
        body: [...presets].map(([id, { name, description, level, num_simulations, variables }]) => ({
          id, name, description, type: 'preset', level, num_simulations, is_variable: variables !== undefined,
        })),
      }
    }
    if (route === 'POST /api/run') return run(body)
    const match = path.match(/^\/api\/simulations\/(run\/)?([\w-]+)$/)
    if (match && !match[1] && method === 'GET') return { body: preset(match[2]) }
    if (match?.[1] && method === 'POST') return run(preset(match[2]))
    throw new HttpError(404, 'Not found')
  }

  return createApp({ name: 'sim', staticDir, api, forget: queue.forget })
}
