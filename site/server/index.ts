import { listen, staticDir } from '../common/run.ts'
import { createSim } from './app.ts'
import { runEngine } from './engine.ts'

await listen(createSim({ engine: runEngine, staticDir: staticDir() }), 'sim')
