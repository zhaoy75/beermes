import { supabase } from '@/lib/supabase'

export type TraceJsonObject = Record<string, unknown>
export const TRACE_DATA_TYPES = ['text', 'number', 'date', 'time', 'timestamp', 'bool', 'select'] as const
export const TRACE_REPEAT_MODES = ['ad_hoc', 'daily', 'per_shift', 'hourly', 'per_sample', 'per_equipment'] as const
export const MATERIAL_ACTION_TRACE_TEMPLATE_CODE = 'MATERIAL_ACTION_CONFIRMATION'

export interface TraceFieldDefinition extends TraceJsonObject {
  field_code: string
  label: string
  data_type: string
  uom_code?: string
  required?: boolean
  min?: number
  max?: number
  precision?: number
  allowed_values?: unknown[]
}

export interface TraceTemplateDefinition extends TraceJsonObject {
  template_code: string
  template_name: string
  template_version: number
  repeat_mode: string
  timezone?: string
  required_for_completion?: boolean
  fields: TraceFieldDefinition[]
}

export type TraceValidationIssue = { code: string, params?: Record<string, string | number> }

function isObject(value: unknown): value is TraceJsonObject {
  return Boolean(value) && typeof value === 'object' && !Array.isArray(value)
}

function clone<T>(value: T): T {
  return JSON.parse(JSON.stringify(value)) as T
}

function text(value: unknown) {
  return typeof value === 'string' ? value.trim() : ''
}

function optionalNumber(value: unknown) {
  if (value == null || value === '') return undefined
  const parsed = Number(value)
  return Number.isFinite(parsed) ? parsed : undefined
}

export function createTraceFieldDefinition(): TraceFieldDefinition {
  return { field_code: '', label: '', data_type: 'text', required: false }
}

export function createTraceTemplateDefinition(): TraceTemplateDefinition {
  return {
    template_code: '',
    template_name: '',
    template_version: 1,
    repeat_mode: 'ad_hoc',
    timezone: 'Asia/Tokyo',
    required_for_completion: false,
    fields: [createTraceFieldDefinition()],
  }
}

export function normalizeTraceTemplateCodes(value: unknown): string[] {
  return Array.isArray(value)
    ? value.map(text).filter((code, index, values) => Boolean(code) && values.indexOf(code) === index)
    : []
}

export function normalizeTraceTemplateDefinitions(value: unknown): TraceTemplateDefinition[] {
  if (!Array.isArray(value)) return []
  return value.filter(isObject).map((template) => ({
    ...clone(template),
    template_code: text(template.template_code),
    template_name: text(template.template_name),
    template_version: Number.isInteger(Number(template.template_version)) && Number(template.template_version) > 0 ? Number(template.template_version) : 1,
    repeat_mode: text(template.repeat_mode) || 'ad_hoc',
    timezone: text(template.timezone) || 'Asia/Tokyo',
    required_for_completion: template.required_for_completion === true,
    fields: Array.isArray(template.fields) ? template.fields.filter(isObject).map((field) => ({
      ...clone(field),
      field_code: text(field.field_code),
      label: text(field.label),
      data_type: text(field.data_type) || 'text',
      uom_code: text(field.uom_code) || undefined,
      required: field.required === true,
      min: optionalNumber(field.min),
      max: optionalNumber(field.max),
      precision: optionalNumber(field.precision),
      allowed_values: Array.isArray(field.allowed_values) ? clone(field.allowed_values) : undefined,
    })) : [],
  }))
}

export function resolveEffectiveBatchTemplateKey(recipeBody: unknown) {
  if (!isObject(recipeBody)) return null
  const info = isObject(recipeBody.recipe_info) ? recipeBody.recipe_info : {}
  const ref = isObject(recipeBody.batch_template_ref) ? recipeBody.batch_template_ref : {}
  const execution = isObject(recipeBody.execution) ? recipeBody.execution : {}
  const key = [recipeBody.batch_template_key, recipeBody.default_batch_template_key, ref.def_key, execution.batch_template_key, info.batch_template_key]
    .map(text).find(Boolean)
  return key || (text(info.industry_type).toLowerCase() === 'craft_beer' ? 'craft_beer_batch_execution_v1' : null)
}

export async function loadEffectiveBatchTraceTemplates(recipeBody: unknown) {
  const key = resolveEffectiveBatchTemplateKey(recipeBody)
  if (!key) return { key: null, templates: [] as TraceTemplateDefinition[] }
  const { data, error } = await supabase.from('registry_def')
    .select('scope, spec, updated_at')
    .eq('kind', 'batch_template').eq('def_key', key).eq('is_active', true)
  if (error) throw error
  const rows = (data ?? []).filter((row) => isObject(row.spec)).sort((a, b) => {
    const scope = (a.scope === 'tenant' ? 0 : 1) - (b.scope === 'tenant' ? 0 : 1)
    return scope || String(b.updated_at ?? '').localeCompare(String(a.updated_at ?? ''))
  })
  const spec = rows[0]?.spec
  return {
    key,
    templates: isObject(spec)
      ? normalizeTraceTemplateDefinitions(spec.data_capture_templates).filter((row) => row.template_code !== MATERIAL_ACTION_TRACE_TEMPLATE_CODE)
      : [],
  }
}

function allowedIdentity(value: unknown) {
  if (typeof value === 'string' || typeof value === 'number') return String(value).trim()
  if (!isObject(value)) return ''
  return text(value.value) || text(value.code) || text(value.label)
}

export function traceAllowedValuesText(value: unknown) {
  return Array.isArray(value) ? value.map(allowedIdentity).filter(Boolean).join('\n') : ''
}

export function parseTraceAllowedValues(value: string) {
  return value.split(/[\n,]/).map((item) => item.trim()).filter(Boolean)
}

export function validateTraceDefinitions(input: {
  selectedTemplateCodes: unknown
  customTemplates: unknown
  reusableTemplates: unknown
  uomCodes?: Iterable<string>
}): TraceValidationIssue[] {
  const selected = normalizeTraceTemplateCodes(input.selectedTemplateCodes)
  const custom = normalizeTraceTemplateDefinitions(input.customTemplates)
  const reusableCodes = new Set(normalizeTraceTemplateDefinitions(input.reusableTemplates).map((row) => row.template_code))
  const uoms = input.uomCodes ? new Set(Array.from(input.uomCodes)) : null
  const issues: TraceValidationIssue[] = []
  selected.forEach((code) => {
    if (code === MATERIAL_ACTION_TRACE_TEMPLATE_CODE) issues.push({ code: 'materialActionReserved', params: { template: code } })
    else if (!reusableCodes.has(code)) issues.push({ code: 'reusableUnknown', params: { template: code } })
  })
  const templateCodes = new Set<string>()
  custom.forEach((template) => {
    const code = template.template_code
    if (!code) issues.push({ code: 'templateCodeRequired' })
    else if (!/^[A-Za-z][A-Za-z0-9_.-]*$/.test(code)) issues.push({ code: 'templateCodeInvalid', params: { template: code } })
    else if (code === MATERIAL_ACTION_TRACE_TEMPLATE_CODE) issues.push({ code: 'materialActionReserved', params: { template: code } })
    else if (templateCodes.has(code)) issues.push({ code: 'templateCodeDuplicate', params: { template: code } })
    else if (reusableCodes.has(code)) issues.push({ code: 'templateCodeConflict', params: { template: code } })
    templateCodes.add(code)
    if (!template.template_name) issues.push({ code: 'templateNameRequired', params: { template: code } })
    if (!template.fields.length) issues.push({ code: 'templateFieldsRequired', params: { template: code } })
    const fieldCodes = new Set<string>()
    template.fields.forEach((field) => {
      const fieldCode = field.field_code
      if (!fieldCode) issues.push({ code: 'fieldCodeRequired', params: { template: code } })
      else if (!/^[A-Za-z][A-Za-z0-9_.-]*$/.test(fieldCode)) issues.push({ code: 'fieldCodeInvalid', params: { field: fieldCode } })
      else if (fieldCodes.has(fieldCode)) issues.push({ code: 'fieldCodeDuplicate', params: { field: fieldCode } })
      fieldCodes.add(fieldCode)
      if (!field.label) issues.push({ code: 'fieldLabelRequired', params: { field: fieldCode } })
      if (!TRACE_DATA_TYPES.includes(field.data_type as (typeof TRACE_DATA_TYPES)[number])) issues.push({ code: 'fieldTypeInvalid', params: { field: fieldCode } })
      if (field.uom_code && uoms && !uoms.has(field.uom_code)) issues.push({ code: 'fieldUomUnknown', params: { field: fieldCode, uom: field.uom_code } })
      if (field.min != null && field.max != null && field.min > field.max) issues.push({ code: 'fieldNumberRangeInvalid', params: { field: fieldCode } })
      if (field.precision != null && (!Number.isInteger(field.precision) || field.precision < 0)) issues.push({ code: 'fieldPrecisionInvalid', params: { field: fieldCode } })
      if (field.data_type === 'select') {
        const values = (field.allowed_values ?? []).map(allowedIdentity).filter(Boolean)
        if (!values.length) issues.push({ code: 'fieldAllowedValuesRequired', params: { field: fieldCode } })
        else if (new Set(values).size !== values.length) issues.push({ code: 'fieldAllowedValuesDuplicate', params: { field: fieldCode } })
      }
    })
  })
  return issues
}

export function resolveConcreteTraceTemplates(selected: unknown, custom: unknown, reusable: unknown) {
  const byCode = new Map(normalizeTraceTemplateDefinitions(reusable).map((row) => [row.template_code, row]))
  return [
    ...normalizeTraceTemplateCodes(selected).map((code) => byCode.get(code)).filter((row): row is TraceTemplateDefinition => Boolean(row)),
    ...normalizeTraceTemplateDefinitions(custom),
  ].map(clone)
}
