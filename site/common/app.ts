import { createWebServer, HttpError, readJson, refuseCrossSite, type Result } from './http.ts'

export interface User { id: number; username: string }
export interface AppRequest {
  user: User
  method: string
  /** Relative to the app, such as `/api/battles`. */
  path: string
  body: Record<string, unknown>
}

export interface AppOptions {
  /** The app's id, which is also its path on the site. */
  name: string
  staticDir: string
  maxBody?: number
  api: (request: AppRequest) => Result | Promise<Result>
  /** Deletes everything stored for this account. May be called more than once. */
  forget: (userId: number) => void
}

/**
 * The server for an app behind the router. It believes the X-User headers, which is only safe because
 * the router replaces whatever the client sent and nobody else can connect to the app's socket.
 */
export function createApp({ name, staticDir, maxBody, api, forget }: AppOptions) {
  const base = `/${name}/`
  // Catches requests that were still arriving when their account was deleted. Ids are never reused.
  const forgotten = new Set<number>()

  return createWebServer({
    base,
    staticDir,
    async handle(req, path) {
      const { method = 'GET', headers } = req
      // Sent by the portal straight to the socket. The router only passes on paths under `base`.
      const removal = path.match(/^\/internal\/users\/(\d{1,12})$/)
      if (removal && method === 'DELETE' && headers['x-user-id'] === undefined) {
        const id = Number(removal[1])
        forgotten.add(id)
        forget(id)
        return { status: 204 }
      }
      if (!path.startsWith(`${base}api/`)) return
      const id = String(headers['x-user-id'] ?? '')
      if (!/^\d{1,12}$/.test(id)) throw new HttpError(401, 'Sign in required')
      const user = { id: Number(id), username: String(headers['x-user-name'] ?? '') }
      refuseCrossSite(req)
      const body = method === 'GET' ? {} : await readJson(req, maxBody)
      if (forgotten.has(user.id)) throw new HttpError(401, 'Sign in required')
      return api({ user, method, path: path.slice(base.length - 1), body })
    },
  })
}
