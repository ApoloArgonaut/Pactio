import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import path from 'path';

export default defineConfig({
  plugins: [react()],
  resolve: {
    alias: {
      '@': path.resolve(__dirname, './src'),
    },
  },
  server: {
    // Solo loopback. Un dev server no es producción y no debe escuchar en
    // todas las interfaces: sirve el proyecto entero, incluidos los .map.
    host: '127.0.0.1',
    port: 3001,
    strictPort: true,
    // Lista explícita en lugar de `true`. Con `allowedHosts: true` cualquier
    // Host header entra, lo que habilita DNS rebinding contra el dev server.
    allowedHosts: ['localhost', '127.0.0.1', '[::1]'],
    // Sin CORS abierto: el dev server es del mismo origen.
    cors: false,
  },
});
