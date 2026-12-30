import { defineConfig } from 'vite';

export default defineConfig({
  base: './',
  // 5199 por defecto; PORT lo sustituye cuando ese está ocupado.
  server: { port: Number(process.env.PORT) || 5199, strictPort: true },
  build: {
    target: 'safari17',
    outDir: 'dist',
    emptyOutDir: true,
    chunkSizeWarningLimit: 1500,
  },
});
