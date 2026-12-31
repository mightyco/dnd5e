import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

// https://vite.dev/config/
const publicHost = process.env.DEV_HOST

export default defineConfig({
  plugins: [react()],
  define: {
    __APP_VERSION__: JSON.stringify(`BUILD-${Date.now()}`),
  },
  // Used on the dev server, behind the site's router. DEV_HOST is its host name.
  server: publicHost ? {
    host: '127.0.0.1',
    port: 5176,
    strictPort: true,
    allowedHosts: [publicHost],
    hmr: { protocol: 'wss', clientPort: 443 },
  } : {},
  test: {
    environment: 'jsdom',
    globals: true,
    setupFiles: './src/setupTests.ts',
  },
})
