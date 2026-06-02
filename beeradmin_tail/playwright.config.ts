import { defineConfig, devices } from '@playwright/test'
import { appBaseUrl, isEnabled, loadEnvFile } from './e2e/fixtures/env'

loadEnvFile()

const shouldStartWebServer =
  isEnabled('E2E_RUN_FULL_OPERATION_CYCLE') &&
  !isEnabled('E2E_SKIP_WEB_SERVER') &&
  (appBaseUrl.startsWith('http://127.0.0.1:') || appBaseUrl.startsWith('http://localhost:'))

export default defineConfig({
  testDir: './e2e/specs',
  globalSetup: './e2e/global-setup.ts',
  fullyParallel: false,
  timeout: 120_000,
  expect: {
    timeout: 15_000,
  },
  reporter: [['list'], ['html', { open: 'never' }]],
  use: {
    baseURL: appBaseUrl,
    locale: 'ja-JP',
    timezoneId: 'Asia/Tokyo',
    trace: 'on-first-retry',
    screenshot: 'only-on-failure',
    video: 'retain-on-failure',
  },
  projects: [
    {
      name: 'chromium',
      use: { ...devices['Desktop Chrome'] },
    },
  ],
  webServer: shouldStartWebServer
    ? {
        command: 'npm run dev -- --host 127.0.0.1 --port 5173 --mode test',
        url: appBaseUrl,
        reuseExistingServer: !process.env.CI,
        timeout: 120_000,
      }
    : undefined,
})
