<template>
  <div class="space-y-5">
    <div>
      <div class="mb-2 flex items-center justify-between gap-3">
        <h4 class="text-sm font-semibold text-gray-900">{{ t('traceEditor.reusableTitle') }}</h4>
        <span v-if="batchTemplateKey" class="font-mono text-xs text-gray-500">{{ batchTemplateKey }}</span>
      </div>
      <p v-if="loading" class="text-sm text-gray-500">{{ t('common.loading') }}</p>
      <p v-else-if="reusableError" class="text-sm text-amber-700">{{ reusableError }}</p>
      <div v-else-if="reusableTemplates.length" class="divide-y border-y">
        <label v-for="template in reusableTemplates" :key="template.template_code" class="flex cursor-pointer gap-3 py-3">
          <input type="checkbox" class="mt-1 h-4 w-4" :checked="selectedTemplateCodes.includes(template.template_code)" :disabled="disabled" @change="toggleReusable(template.template_code, checked($event))" />
          <span><strong class="font-medium">{{ template.template_name }}</strong> <span class="font-mono text-xs text-gray-500">{{ template.template_code }}</span><span class="block text-xs text-gray-500">{{ template.fields.map((field) => field.label || field.field_code).join(', ') }}</span></span>
        </label>
      </div>
      <p v-else class="text-sm text-gray-500">{{ t('traceEditor.noReusable') }}</p>
    </div>

    <div>
      <div class="mb-2 flex items-center justify-between gap-3">
        <h4 class="text-sm font-semibold text-gray-900">{{ t('traceEditor.customTitle') }}</h4>
        <button type="button" class="inline-flex h-8 items-center gap-1 rounded border px-2 text-sm hover:bg-gray-50" :disabled="disabled" @click="addTemplate"><Plus class="h-4 w-4" />{{ t('traceEditor.addTemplate') }}</button>
      </div>
      <div v-if="customTemplates.length" class="divide-y border-y">
        <section v-for="(template, ti) in customTemplates" :key="ti" class="space-y-3 py-4">
          <div class="grid grid-cols-1 gap-3 md:grid-cols-4">
            <input :value="template.template_code" class="h-9 rounded border px-2 font-mono text-xs" :placeholder="t('traceEditor.templateCode')" @input="setTemplate(ti, 'template_code', value($event))" />
            <input :value="template.template_name" class="h-9 rounded border px-2" :placeholder="t('traceEditor.templateName')" @input="setTemplate(ti, 'template_name', value($event))" />
            <select :value="template.repeat_mode" class="h-9 rounded border bg-white px-2" @change="setTemplate(ti, 'repeat_mode', value($event))"><option v-for="mode in TRACE_REPEAT_MODES" :key="mode" :value="mode">{{ t(`traceEditor.repeatModes.${mode}`) }}</option></select>
            <div class="flex items-center justify-between"><label class="flex items-center gap-2 text-sm"><input type="checkbox" :checked="template.required_for_completion === true" @change="setTemplate(ti, 'required_for_completion', checked($event))" />{{ t('traceEditor.requiredForCompletion') }}</label><button type="button" class="inline-flex h-8 w-8 items-center justify-center rounded border border-red-200 text-red-600" :title="t('common.delete')" @click="removeTemplate(ti)"><Trash2 class="h-4 w-4" /></button></div>
          </div>
          <div class="overflow-x-auto">
            <table class="min-w-[980px] divide-y text-sm">
              <thead class="bg-gray-50 text-left text-xs uppercase text-gray-500"><tr><th class="p-2">{{ t('traceEditor.fieldCode') }}</th><th class="p-2">{{ t('traceEditor.fieldLabel') }}</th><th class="p-2">{{ t('traceEditor.dataType') }}</th><th class="p-2">{{ t('traceEditor.uom') }}</th><th class="p-2">{{ t('traceEditor.required') }}</th><th class="p-2">{{ t('traceEditor.constraints') }}</th><th class="p-2"></th></tr></thead>
              <tbody class="divide-y"><tr v-for="(field, fi) in template.fields" :key="fi" class="align-top">
                <td class="p-2"><input :value="field.field_code" class="h-8 w-full rounded border px-2 font-mono text-xs" @input="setField(ti, fi, 'field_code', value($event))" /></td>
                <td class="p-2"><input :value="field.label" class="h-8 w-full rounded border px-2" @input="setField(ti, fi, 'label', value($event))" /></td>
                <td class="p-2"><select :value="field.data_type" class="h-8 w-full rounded border bg-white px-2" @change="changeType(ti, fi, value($event))"><option v-for="type in TRACE_DATA_TYPES" :key="type" :value="type">{{ t(`traceEditor.dataTypes.${type}`) }}</option></select></td>
                <td class="p-2"><select :value="field.uom_code || ''" class="h-8 w-full rounded border bg-white px-2" @change="setField(ti, fi, 'uom_code', value($event) || undefined)"><option value="">{{ t('common.none') }}</option><option v-for="uom in uomOptions" :key="uom.code" :value="uom.code">{{ uom.name ? `${uom.code} - ${uom.name}` : uom.code }}</option></select></td>
                <td class="p-2 text-center"><input type="checkbox" :checked="field.required === true" @change="setField(ti, fi, 'required', checked($event))" /></td>
                <td class="p-2"><div v-if="field.data_type === 'number'" class="grid grid-cols-3 gap-1"><input :value="field.min ?? ''" type="number" class="h-8 rounded border px-1" :placeholder="t('traceEditor.min')" @input="setNumber(ti, fi, 'min', value($event))" /><input :value="field.max ?? ''" type="number" class="h-8 rounded border px-1" :placeholder="t('traceEditor.max')" @input="setNumber(ti, fi, 'max', value($event))" /><input :value="field.precision ?? ''" type="number" min="0" class="h-8 rounded border px-1" :placeholder="t('traceEditor.precision')" @input="setNumber(ti, fi, 'precision', value($event))" /></div><textarea v-else-if="field.data_type === 'select'" :value="traceAllowedValuesText(field.allowed_values)" rows="2" class="w-full rounded border px-2 text-xs" :placeholder="t('traceEditor.allowedValuesPlaceholder')" @input="setField(ti, fi, 'allowed_values', parseTraceAllowedValues(value($event)))"></textarea></td>
                <td class="p-2 text-right"><button type="button" class="inline-flex h-8 w-8 items-center justify-center rounded border border-red-200 text-red-600" :title="t('common.delete')" @click="removeField(ti, fi)"><Trash2 class="h-4 w-4" /></button></td>
              </tr></tbody>
            </table>
          </div>
          <button type="button" class="inline-flex h-8 items-center gap-1 rounded border border-dashed px-2 text-sm" @click="addField(ti)"><Plus class="h-4 w-4" />{{ t('traceEditor.addField') }}</button>
        </section>
      </div>
      <p v-else class="text-sm text-gray-500">{{ t('traceEditor.noCustom') }}</p>
    </div>
    <p v-if="error" class="text-sm text-red-600">{{ error }}</p>
  </div>
</template>

<script setup lang="ts">
import { Plus, Trash2 } from 'lucide-vue-next'
import { useI18n } from 'vue-i18n'
import { TRACE_DATA_TYPES, TRACE_REPEAT_MODES, createTraceFieldDefinition, createTraceTemplateDefinition, parseTraceAllowedValues, traceAllowedValuesText, type TraceTemplateDefinition } from '@/lib/traceDefinitions'

const props = withDefaults(defineProps<{ selectedTemplateCodes: string[], customTemplates: TraceTemplateDefinition[], reusableTemplates: TraceTemplateDefinition[], uomOptions?: Array<{ code: string, name?: string | null }>, batchTemplateKey?: string | null, loading?: boolean, disabled?: boolean, reusableError?: string, error?: string }>(), { uomOptions: () => [], batchTemplateKey: null, loading: false, disabled: false, reusableError: '', error: '' })
const emit = defineEmits<{ 'update:selectedTemplateCodes': [string[]], 'update:customTemplates': [TraceTemplateDefinition[]] }>()
const { t } = useI18n()
const copy = () => JSON.parse(JSON.stringify(props.customTemplates)) as TraceTemplateDefinition[]
const value = (event: Event) => (event.target as HTMLInputElement).value
const checked = (event: Event) => (event.target as HTMLInputElement).checked
function toggleReusable(code: string, on: boolean) { const next = props.selectedTemplateCodes.filter((item) => item !== code); if (on) next.push(code); emit('update:selectedTemplateCodes', next) }
function addTemplate() { emit('update:customTemplates', [...copy(), createTraceTemplateDefinition()]) }
function removeTemplate(index: number) { const next = copy(); next.splice(index, 1); emit('update:customTemplates', next) }
function setTemplate(index: number, key: string, val: unknown) { const next = copy(); next[index] = { ...next[index], [key]: val }; emit('update:customTemplates', next) }
function addField(index: number) { const next = copy(); next[index].fields.push(createTraceFieldDefinition()); emit('update:customTemplates', next) }
function removeField(ti: number, fi: number) { const next = copy(); next[ti].fields.splice(fi, 1); emit('update:customTemplates', next) }
function setField(ti: number, fi: number, key: string, val: unknown) { const next = copy(); next[ti].fields[fi] = { ...next[ti].fields[fi], [key]: val }; emit('update:customTemplates', next) }
function setNumber(ti: number, fi: number, key: string, raw: string) { setField(ti, fi, key, raw.trim() ? Number(raw) : undefined) }
function changeType(ti: number, fi: number, type: string) { const next = copy(); const field = { ...next[ti].fields[fi], data_type: type }; if (type !== 'number') { delete field.min; delete field.max; delete field.precision } if (type !== 'select') delete field.allowed_values; next[ti].fields[fi] = field; emit('update:customTemplates', next) }
</script>
