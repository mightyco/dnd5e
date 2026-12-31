import { spawn } from 'node:child_process'
import { HttpError } from '../common/http.ts'
import { fromRoot } from '../common/run.ts'

const MAX_OUTPUT = 64 * 1024 * 1024
const TOO_LARGE = 'This run is too large. Try fewer battles or combatants.'

export type Engine = (job: 'metadata' | 'run', input: unknown, signal: AbortSignal) => Promise<unknown>

/** Each job gets its own process, so that it can be stopped at any point and gives its memory back. */
export const runEngine: Engine = (job, input, signal) =>
  new Promise((resolve, reject) => {
    const child = spawn(process.env.RUBY ?? 'ruby', ['--yjit', fromRoot('../scripts/site_engine.rb'), job], {
      env: { PATH: process.env.PATH, HOME: '/nonexistent', LANG: 'C.UTF-8', DND5E_WORKERS: '1' },
      stdio: ['pipe', 'pipe', 'inherit'],
      signal,
      killSignal: 'SIGKILL',
    })
    const chunks: Buffer[] = []
    let size = 0
    child.stdout.on('data', (chunk: Buffer) => {
      size += chunk.length
      if (size > MAX_OUTPUT) child.kill('SIGKILL')
      else chunks.push(chunk)
    })
    child.on('error', reject)
    child.on('close', (code) => {
      if (code !== 0 && code !== 2) return reject(new HttpError(422, TOO_LARGE))
      const result = JSON.parse(Buffer.concat(chunks).toString())
      if (code === 2) reject(new HttpError(400, result.error))
      else resolve(result)
    })
    child.stdin.on('error', () => {}) // The process ended before reading everything. `close` reports why.
    child.stdin.end(JSON.stringify(input ?? null))
  })
