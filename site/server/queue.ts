import { HttpError } from '../common/http.ts'

export interface Limits {
  /** Runs at the same time, for everyone together. Each person can have one. */
  slots: number
  waitMs: number
  runMs: number
  /** Run time one person can use per hour. */
  hourlyMs: number
}

const HOUR = 60 * 60 * 1000

/** Decides whose run may start. Usage is kept in memory, so a restart clears it. */
export function createQueue({ slots, waitMs, runMs, hourlyMs }: Limits) {
  const active = new Map<number, AbortController>()
  const waiting: (() => void)[] = []
  const used = new Map<number, { at: number; ms: number }[]>()
  let free = slots

  function recentUse(userId: number): number {
    const recent = (used.get(userId) ?? []).filter(({ at }) => at > Date.now() - HOUR)
    if (recent.length) used.set(userId, recent)
    else used.delete(userId)
    return recent.reduce((sum, { ms }) => sum + ms, 0)
  }

  function takeSlot(signal: AbortSignal): Promise<void> {
    if (free > 0) return void free--, Promise.resolve()
    return new Promise((resolve, reject) => {
      const start = () => {
        clearTimeout(timer)
        signal.removeEventListener('abort', leave)
        resolve()
      }
      const leave = () => {
        clearTimeout(timer)
        waiting.splice(waiting.indexOf(start), 1)
        reject(new HttpError(503, 'The simulator is busy. Try again in a minute.'))
      }
      const timer = setTimeout(leave, waitMs)
      signal.addEventListener('abort', leave, { once: true })
      waiting.push(start)
    })
  }

  function giveSlot() {
    const next = waiting.shift()
    if (next) next()
    else free++
  }

  async function run<T>(userId: number, work: (signal: AbortSignal) => Promise<T>): Promise<T> {
    if (active.has(userId)) throw new HttpError(429, 'You already have a simulation running. Wait for it to finish.')
    if (recentUse(userId) >= hourlyMs) throw new HttpError(429, 'You have used your simulation time for this hour. Try again later.')
    const stop = new AbortController()
    active.set(userId, stop)
    try {
      await takeSlot(stop.signal)
      const at = Date.now()
      const timeout = AbortSignal.timeout(runMs)
      try {
        return await work(AbortSignal.any([stop.signal, timeout]))
      } catch (error) {
        if (stop.signal.aborted) throw new HttpError(401, 'Sign in required')
        if (timeout.aborted) throw new HttpError(422, `This run took longer than ${runMs / 1000} seconds. Try fewer battles or combatants.`)
        throw error
      } finally {
        if (!stop.signal.aborted) used.set(userId, [...(used.get(userId) ?? []), { at, ms: Date.now() - at }])
        giveSlot()
      }
    } finally {
      active.delete(userId)
    }
  }

  function forget(userId: number) {
    active.get(userId)?.abort()
    used.delete(userId)
  }

  return { run, forget }
}
