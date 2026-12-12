import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

const basePath = (globalThis as { process?: { env?: Record<string, string | undefined> } }).process?.env?.MKTHOT_BASE_PATH ?? '/';

export default defineConfig({
  base: basePath,
  plugins: [react()],
  server: { host: '127.0.0.1', port: 5210 },
  preview: { host: '127.0.0.1', port: 5211 },
  build: { outDir: 'dist', emptyOutDir: true },
});
