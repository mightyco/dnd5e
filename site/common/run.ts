import { chmodSync, mkdirSync, rmSync } from 'node:fs'
import type { Server } from 'node:http'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

export const fromRoot = (path: string) => fileURLToPath(new URL(`../${path}`, import.meta.url))

export const staticDir = () => fromRoot('dist')
/** RUN_DIR holds one directory per app. */
export const socketPath = (app: string) => join(process.env.RUN_DIR ?? fromRoot('tmp'), app, 'app.sock')

/** Apps listen only here, never on a port: who may connect is decided by file permissions. */
export function listen(server: Server, app: string): Promise<void> {
  const path = socketPath(app)
  mkdirSync(dirname(path), { recursive: true, mode: 0o750 })
  rmSync(path, { force: true })
  return new Promise((resolve, reject) => {
    server.once('error', reject)
    server.listen(path, () => {
      chmodSync(path, 0o660)
      console.log(`Listening on ${path}`)
      resolve()
    })
  })
}
