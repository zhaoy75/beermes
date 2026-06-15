import { fileURLToPath, URL } from 'node:url'

import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'
import vueJsx from '@vitejs/plugin-vue-jsx'
import vueDevTools from 'vite-plugin-vue-devtools'

const srcPath = fileURLToPath(new URL('./src', import.meta.url))

// https://vite.dev/config/
export default defineConfig(({ command, mode }) => {
  const isProductionBuild = command === 'build' && (mode === 'production' || mode === 'prod')

  return {
    plugins: [
      vue(),
      vueJsx(),
      vueDevTools(),
    ],
    resolve: {
      alias: {
        '@': srcPath
      },
    },
    build: {
      cssMinify: true,
      sourcemap: isProductionBuild ? 'hidden' : true,
      minify: 'terser',
      terserOptions: {
        compress: {
          drop_debugger: true,
        },
        mangle: true,
        format: {
          comments: false,
        },
      },
      chunkSizeWarningLimit: 1200,
      rollupOptions: {
        output: {
          manualChunks(id) {
            if (id.includes('/node_modules/')) {
              return 'vendor'
            }

            if (id.startsWith(srcPath)) {
              return 'app'
            }
          },
        },
      },
    },
  }
})
