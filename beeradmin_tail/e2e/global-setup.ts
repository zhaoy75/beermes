import { execSync } from 'node:child_process'
import { appRootDir, getOptionalEnv, isEnabled, loadEnvFile } from './fixtures/env'

export default async function globalSetup() {
  loadEnvFile()

  const resetCommand = getOptionalEnv('E2E_DB_RESET_COMMAND')
  if (!resetCommand) return

  if (!isEnabled('E2E_RUN_DB_RESET')) {
    console.warn('E2E_DB_RESET_COMMAND is configured but E2E_RUN_DB_RESET is not enabled; skipping DB reset.')
    return
  }

  execSync(resetCommand, {
    cwd: appRootDir,
    stdio: 'inherit',
    shell: '/bin/sh',
  })
}
