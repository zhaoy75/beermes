import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { getOptionalEnv, requireEnv } from './env'

export type E2ESupabase = SupabaseClient

export function createE2ESupabaseClient() {
  const url = getOptionalEnv('E2E_SUPABASE_URL') ?? getOptionalEnv('VITE_SUPABASE_URL')
  const key =
    getOptionalEnv('E2E_SUPABASE_SERVICE_ROLE_KEY') ??
    getOptionalEnv('E2E_SUPABASE_ANON_KEY') ??
    getOptionalEnv('VITE_SUPABASE_ANON_KEY')

  if (!url) throw new Error('Missing E2E_SUPABASE_URL or VITE_SUPABASE_URL')
  if (!key) throw new Error('Missing E2E_SUPABASE_SERVICE_ROLE_KEY, E2E_SUPABASE_ANON_KEY, or VITE_SUPABASE_ANON_KEY')

  return createClient(url, key, {
    auth: {
      persistSession: false,
      autoRefreshToken: false,
      detectSessionInUrl: false,
    },
  })
}

export async function signInSupabase(client: E2ESupabase) {
  const email = requireEnv('E2E_USER_EMAIL')
  const password = requireEnv('E2E_USER_PASSWORD')
  const { data, error } = await client.auth.signInWithPassword({ email, password })
  if (error) throw error
  return data
}

export async function expectReportExists(
  client: E2ESupabase,
  options: { taxYear: number; taxMonth: number; status?: string; declarationType?: string },
) {
  let query = client
    .from('tax_reports')
    .select('id, tax_year, tax_month, status, declaration_type, total_tax_amount')
    .eq('tax_year', options.taxYear)
    .eq('tax_month', options.taxMonth)
    .order('created_at', { ascending: false })
    .limit(1)

  if (options.status) query = query.eq('status', options.status)
  if (options.declarationType) query = query.eq('declaration_type', options.declarationType)

  const { data, error } = await query.maybeSingle()
  if (error) throw error
  if (!data) {
    throw new Error(`Expected tax report ${options.taxYear}/${options.taxMonth} to exist`)
  }
  return data
}

export async function expectAmendedReportExists(
  client: E2ESupabase,
  options: { taxYear: number; taxMonth: number; reasonCode?: string },
) {
  let query = client
    .from('tax_reports')
    .select('id, tax_year, tax_month, status, declaration_type, amendment_reason_code, correction_delta_tax_amount')
    .eq('tax_year', options.taxYear)
    .eq('tax_month', options.taxMonth)
    .eq('declaration_type', 'amended')
    .order('created_at', { ascending: false })
    .limit(1)

  if (options.reasonCode) query = query.eq('amendment_reason_code', options.reasonCode)

  const { data, error } = await query.maybeSingle()
  if (error) throw error
  if (!data) {
    throw new Error(`Expected amended tax report ${options.taxYear}/${options.taxMonth} to exist`)
  }
  return data
}
