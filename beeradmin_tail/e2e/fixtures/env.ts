import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const fixtureDir = path.dirname(fileURLToPath(import.meta.url))
export const e2eDir = path.resolve(fixtureDir, '..')
export const appRootDir = path.resolve(e2eDir, '..')

function parseEnvLine(line: string) {
  const trimmed = line.trim()
  if (!trimmed || trimmed.startsWith('#')) return null
  const separator = trimmed.indexOf('=')
  if (separator <= 0) return null
  const key = trimmed.slice(0, separator).trim()
  let value = trimmed.slice(separator + 1).trim()
  if (
    (value.startsWith('"') && value.endsWith('"')) ||
    (value.startsWith("'") && value.endsWith("'"))
  ) {
    value = value.slice(1, -1)
  }
  return { key, value }
}

export function loadEnvFile(filePath = path.join(e2eDir, '.env')) {
  if (!fs.existsSync(filePath)) return
  const raw = fs.readFileSync(filePath, 'utf8')
  for (const line of raw.split(/\r?\n/)) {
    const parsed = parseEnvLine(line)
    if (!parsed || process.env[parsed.key] !== undefined) continue
    process.env[parsed.key] = parsed.value
  }
}

loadEnvFile()

export function getOptionalEnv(name: string) {
  const value = process.env[name]
  return value && value.trim() ? value.trim() : undefined
}

export function requireEnv(name: string) {
  const value = getOptionalEnv(name)
  if (!value) {
    throw new Error(`Missing required E2E environment variable: ${name}`)
  }
  return value
}

export function isEnabled(name: string) {
  const value = getOptionalEnv(name)?.toLowerCase()
  return value === '1' || value === 'true' || value === 'yes' || value === 'on'
}

export const appBaseUrl = getOptionalEnv('E2E_BASE_URL') ?? 'http://127.0.0.1:5173'

