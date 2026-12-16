import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

// base './' — o FiveM serve a NUI a partir de nui://pvp/web/dist/
export default defineConfig({
  plugins: [react()],
  base: './',
  build: { outDir: 'dist', emptyOutDir: true },
})
