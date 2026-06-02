import { expect, type Page } from '@playwright/test'
import { requireEnv } from './env'

export async function signInThroughUi(page: Page) {
  await page.goto('/signin')
  await page.locator('#email').fill(requireEnv('E2E_USER_EMAIL'))
  await page.locator('#password').fill(requireEnv('E2E_USER_PASSWORD'))
  await page.locator('button[type="submit"]').click()
  await expect(page).not.toHaveURL(/\/signin(?:\?|$)/, { timeout: 45_000 })
}

