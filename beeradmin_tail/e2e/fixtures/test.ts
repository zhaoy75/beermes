import { test as base, expect, type Page } from '@playwright/test'
import { signInThroughUi } from './auth'
import { createE2ESupabaseClient, type E2ESupabase } from './supabase'

type E2EFixtures = {
  authedPage: Page
  supabase: E2ESupabase
}

export const test = base.extend<E2EFixtures>({
  supabase: async ({}, use) => {
    const client = createE2ESupabaseClient()
    await use(client)
  },
  authedPage: async ({ page }, use) => {
    await signInThroughUi(page)
    await use(page)
  },
})

export { expect }

