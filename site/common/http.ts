import { readFile } from 'node:fs/promises'
import { createServer, type IncomingMessage, type ServerResponse } from 'node:http'
import { extname, join, normalize, sep } from 'node:path'

export interface Result {
  status?: number
  body?: unknown
  html?: string
  cookies?: string[]
  location?: string
  headers?: Record<string, string>
}

export class HttpError extends Error {
  status: number
  constructor(status: number, message: string) {
    super(message)
    this.status = status
  }
}

const TYPES: Record<string, string> = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.svg': 'image/svg+xml',
}

export async function readJson(req: IncomingMessage, limit = 256 * 1024): Promise<Record<string, unknown>> {
  const chunks: Buffer[] = []
  let size = 0
  for await (const chunk of req) {
    size += chunk.length
    if (size > limit) throw new HttpError(413, 'Request too large')
    chunks.push(chunk)
  }
  try {
    const body = JSON.parse(Buffer.concat(chunks).toString() || '{}')
    if (typeof body === 'object' && body !== null) return body
  } catch {}
  throw new HttpError(400, 'Invalid JSON')
}

export function refuseCrossSite(req: IncomingMessage) {
  if (req.method === 'GET') return
  // Cross-site pages cannot send JSON without a CORS preflight, which is never approved.
  if (!req.headers['content-type']?.startsWith('application/json')) throw new HttpError(415, 'Expected JSON')
  if (req.headers['sec-fetch-site'] === 'cross-site') throw new HttpError(403, 'Cross-site request refused')
}

export interface WebServerOptions {
  /** Where the app lives on the site, with a slash at both ends. */
  base: string
  staticDir: string
  headers?: Record<string, string>
  /** Returns undefined for paths that belong to the built front end. */
  handle: (req: IncomingMessage, path: string, query: URLSearchParams) => Promise<Result | undefined>
}

export function createWebServer({ base, staticDir, headers = {}, handle }: WebServerOptions) {
  async function serveStatic(req: IncomingMessage, res: ServerResponse, path: string) {
    if (!path.startsWith(base) || !['GET', 'HEAD'].includes(req.method ?? '')) throw new HttpError(404, 'Not found')
    const relative = normalize(path === base ? '/index.html' : path.slice(base.length - 1))
    let file = join(staticDir, relative)
    if (!file.startsWith(normalize(staticDir + sep))) file = join(staticDir, 'index.html')
    let data: Buffer
    try {
      data = await readFile(file)
    } catch {
      file = join(staticDir, 'index.html')
      data = await readFile(file)
    }
    res.writeHead(200, {
      'Content-Type': TYPES[extname(file)] ?? 'application/octet-stream',
      // Private, so that a cache in front of the router does not serve an app to people without access.
      'Cache-Control': relative.startsWith('/assets/') ? 'private, max-age=31536000, immutable' : 'no-cache',
    })
    res.end(data)
  }

  return createServer(async (req, res) => {
    res.setHeader('X-Content-Type-Options', 'nosniff')
    res.setHeader('Referrer-Policy', 'no-referrer')
    res.setHeader('Content-Security-Policy', "default-src 'self'; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'")
    for (const [name, value] of Object.entries(headers)) res.setHeader(name, value)
    try {
      const [path, search] = (req.url ?? '/').split('?')
      const result = await handle(req, path, new URLSearchParams(search))
      if (!result) return await serveStatic(req, res, path)
      const { status = 200, body, html, cookies, location } = result
      for (const [name, value] of Object.entries(result.headers ?? {})) res.setHeader(name, value)
      if (cookies) res.setHeader('Set-Cookie', cookies)
      if (location) res.setHeader('Location', location)
      if (html !== undefined) {
        res.setHeader('Cache-Control', 'no-cache')
        return void res.writeHead(status, { 'Content-Type': 'text/html; charset=utf-8' }).end(html)
      }
      res.setHeader('Cache-Control', 'no-store')
      if (body === undefined) return void res.writeHead(status).end()
      res.writeHead(status, { 'Content-Type': 'application/json' }).end(JSON.stringify(body))
    } catch (error) {
      const status = error instanceof HttpError ? error.status : 500
      if (status === 500) console.error(error)
      const message = error instanceof HttpError ? error.message : 'Something went wrong'
      if (!res.headersSent) res.writeHead(status, { 'Content-Type': 'application/json' })
      res.end(JSON.stringify({ error: message }))
    }
  })
}
