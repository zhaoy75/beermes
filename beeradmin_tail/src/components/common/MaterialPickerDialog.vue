<template>
  <div v-if="open" class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4">
    <div class="flex max-h-[88vh] w-full max-w-5xl flex-col rounded-lg border border-gray-200 bg-white shadow-xl">
      <header class="flex items-start justify-between gap-3 border-b px-4 py-3">
        <div>
          <h3 class="text-base font-semibold text-gray-900">{{ title || t('materialPicker.title') }}</h3>
          <p class="mt-1 text-xs text-gray-500">{{ t('materialPicker.subtitle') }}</p>
        </div>
        <button class="rounded border border-gray-300 px-2 py-1 text-sm hover:bg-gray-50" type="button" @click="emit('close')">
          {{ t('common.close') }}
        </button>
      </header>

      <div v-if="errorMessage" class="border-b border-red-200 bg-red-50 px-4 py-2 text-sm text-red-700">
        {{ errorMessage }}
      </div>

      <div class="grid min-h-0 flex-1 grid-cols-1 overflow-hidden md:grid-cols-[280px_minmax(0,1fr)]">
        <aside class="min-h-0 border-b border-gray-200 bg-gray-50 md:border-b-0 md:border-r">
          <div class="space-y-2 border-b border-gray-200 p-3">
            <div class="flex items-center justify-between gap-2">
              <div class="text-sm font-semibold text-gray-800">{{ t('material.treeTitle') }}</div>
              <button
                v-if="allowCreateMaterialType"
                class="rounded border border-gray-300 bg-white px-2 py-1 text-xs hover:bg-gray-100 disabled:opacity-50"
                type="button"
                :disabled="loading"
                @click="startCreateType"
              >
                {{ t('materialPicker.addType') }}
              </button>
            </div>
            <input
              v-model.trim="typeSearch"
              class="h-9 w-full rounded border border-gray-300 bg-white px-2 text-sm"
              type="search"
              :placeholder="t('material.typeSearchPlaceholder')"
            />
          </div>

          <div class="max-h-[58vh] overflow-y-auto p-2">
            <div v-if="loading" class="px-2 py-4 text-sm text-gray-500">{{ t('common.loading') }}</div>
            <div v-else-if="typeTreeEntries.length === 0" class="px-2 py-4 text-sm text-gray-500">{{ t('material.empty.typeTree') }}</div>
            <ul v-else class="space-y-1">
              <li v-for="entry in typeTreeEntries" :key="entry.node.row.type_id">
                <div class="flex items-center gap-1" :style="{ paddingLeft: `${entry.depth * 14}px` }">
                  <button
                    v-if="isExpandableType(entry.node.row.type_id)"
                    class="flex h-7 w-7 items-center justify-center rounded text-gray-500 hover:bg-white"
                    type="button"
                    @click.stop="toggleType(entry.node.row.type_id)"
                  >
                    {{ isTypeExpanded(entry.node.row.type_id) ? '▾' : '▸' }}
                  </button>
                  <span v-else class="h-7 w-7" />
                  <button
                    class="min-w-0 flex-1 rounded px-2 py-1.5 text-left text-sm"
                    :class="typeButtonClass(entry.node.row)"
                    type="button"
                    :disabled="!isTypeSelectable(entry.node.row.type_id)"
                    @click="selectType(entry.node.row.type_id)"
                  >
                    <span class="block truncate">{{ displayTypeName(entry.node.row) }}</span>
                    <span class="block truncate font-mono text-[11px] text-gray-500">{{ entry.node.row.code }}</span>
                  </button>
                </div>
              </li>
            </ul>
          </div>
        </aside>

        <section class="min-h-0 overflow-y-auto">
          <div class="space-y-3 border-b p-3">
            <div class="flex flex-col gap-2 lg:flex-row lg:items-center lg:justify-between">
              <div>
                <div class="text-sm font-semibold text-gray-900">{{ selectedTypeLabel || t('material.empty.noTypeSelected') }}</div>
                <div v-if="selectedTypePathText" class="mt-0.5 text-xs text-gray-500">{{ selectedTypePathText }}</div>
              </div>
              <div v-if="mode === 'material'" class="flex flex-col gap-2 sm:flex-row sm:items-center">
                <input
                  v-model.trim="materialSearch"
                  class="h-9 rounded border border-gray-300 px-2 text-sm sm:w-64"
                  type="search"
                  :placeholder="t('material.searchPlaceholder')"
                />
                <button
                  v-if="allowCreateMaterial"
                  class="rounded border border-gray-300 px-3 py-2 text-sm hover:bg-gray-50 disabled:opacity-50"
                  type="button"
                  :disabled="!selectedTypeId || loading"
                  @click="startCreateMaterial"
                >
                  {{ t('materialPicker.addMaterial') }}
                </button>
              </div>
            </div>

            <form v-if="createTypeVisible" class="rounded border border-blue-100 bg-blue-50 p-3" @submit.prevent="saveType">
              <div class="grid grid-cols-1 gap-2 md:grid-cols-3">
                <label class="text-xs text-gray-700">
                  {{ t('materialPicker.typeCode') }}
                  <input v-model.trim="typeForm.code" class="mt-1 h-9 w-full rounded border px-2 text-sm" />
                </label>
                <label class="text-xs text-gray-700 md:col-span-2">
                  {{ t('materialPicker.typeName') }}
                  <input v-model.trim="typeForm.name" class="mt-1 h-9 w-full rounded border px-2 text-sm" />
                </label>
              </div>
              <div v-if="createError" class="mt-2 text-xs text-red-600">{{ createError }}</div>
              <div class="mt-3 flex justify-end gap-2">
                <button class="rounded border border-gray-300 bg-white px-3 py-1.5 text-xs hover:bg-gray-100" type="button" @click="createTypeVisible = false">
                  {{ t('common.cancel') }}
                </button>
                <button class="rounded bg-blue-600 px-3 py-1.5 text-xs text-white hover:bg-blue-700 disabled:opacity-50" type="submit" :disabled="saving">
                  {{ saving ? t('common.saving') : t('common.save') }}
                </button>
              </div>
            </form>

            <form v-if="createMaterialVisible" class="rounded border border-blue-100 bg-blue-50 p-3" @submit.prevent="saveMaterial">
              <div class="grid grid-cols-1 gap-2 md:grid-cols-2">
                <label class="text-xs text-gray-700">
                  {{ t('material.fields.code') }}
                  <input v-model.trim="materialForm.code" class="mt-1 h-9 w-full rounded border px-2 text-sm" />
                </label>
                <label class="text-xs text-gray-700">
                  {{ t('material.fields.name') }}
                  <input v-model.trim="materialForm.name" class="mt-1 h-9 w-full rounded border px-2 text-sm" />
                </label>
                <label class="text-xs text-gray-700">
                  {{ t('material.fields.uom') }}
                  <select v-model="materialForm.base_uom_id" class="mt-1 h-9 w-full rounded border bg-white px-2 text-sm">
                    <option value="">{{ t('common.select') }}</option>
                    <option v-for="uom in uomOptions" :key="uom.id" :value="uom.id">{{ uomLabel(uom) }}</option>
                  </select>
                </label>
                <div class="flex items-end gap-4 text-xs text-gray-700">
                  <label class="inline-flex items-center gap-2">
                    <input v-model="materialForm.is_lot_managed" type="checkbox" class="rounded border-gray-300" />
                    {{ t('materialPicker.lotManaged') }}
                  </label>
                  <label class="inline-flex items-center gap-2">
                    <input v-model="materialForm.is_batch_managed" type="checkbox" class="rounded border-gray-300" />
                    {{ t('materialPicker.batchManaged') }}
                  </label>
                </div>
              </div>
              <div v-if="createError" class="mt-2 text-xs text-red-600">{{ createError }}</div>
              <div class="mt-3 flex justify-end gap-2">
                <button class="rounded border border-gray-300 bg-white px-3 py-1.5 text-xs hover:bg-gray-100" type="button" @click="createMaterialVisible = false">
                  {{ t('common.cancel') }}
                </button>
                <button class="rounded bg-blue-600 px-3 py-1.5 text-xs text-white hover:bg-blue-700 disabled:opacity-50" type="submit" :disabled="saving">
                  {{ saving ? t('common.saving') : t('common.save') }}
                </button>
              </div>
            </form>
          </div>

          <div v-if="mode === 'material_type'" class="p-4 text-sm text-gray-600">
            {{ t('materialPicker.materialTypeModeHint') }}
          </div>

          <div v-else class="max-h-[46vh] overflow-auto">
            <table class="min-w-full divide-y divide-gray-200 text-sm">
              <thead class="bg-gray-50 text-xs uppercase text-gray-600">
                <tr>
                  <th class="px-3 py-2 text-left">{{ t('material.fields.code') }}</th>
                  <th class="px-3 py-2 text-left">{{ t('material.fields.name') }}</th>
                  <th class="px-3 py-2 text-left">{{ t('material.fields.type') }}</th>
                  <th class="px-3 py-2 text-left">{{ t('material.fields.uom') }}</th>
                  <th v-if="!requireActiveMaterial" class="px-3 py-2 text-left">{{ t('material.fields.status') }}</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                <tr v-if="filteredMaterials.length === 0">
                  <td class="px-3 py-6 text-center text-sm text-gray-500" :colspan="requireActiveMaterial ? 4 : 5">
                    {{ t('material.empty.noSearchResults') }}
                  </td>
                </tr>
                <tr
                  v-for="material in filteredMaterials"
                  :key="material.id"
                  class="cursor-pointer hover:bg-gray-50"
                  :class="selectedMaterialRowId === material.id ? 'bg-blue-50' : ''"
                  @click="selectMaterial(material)"
                  @dblclick="confirmSelection"
                >
                  <td class="px-3 py-2 font-mono text-xs text-gray-700">{{ material.material_code }}</td>
                  <td class="px-3 py-2 text-gray-900">{{ material.material_name }}</td>
                  <td class="px-3 py-2 text-gray-600">{{ typePathText(material.material_type_id) || '-' }}</td>
                  <td class="px-3 py-2 text-gray-600">{{ uomNameById(material.base_uom_id) || '-' }}</td>
                  <td v-if="!requireActiveMaterial" class="px-3 py-2 text-gray-600">{{ material.status }}</td>
                </tr>
              </tbody>
            </table>
          </div>
        </section>
      </div>

      <footer class="flex items-center justify-end gap-2 border-t px-4 py-3">
        <button class="rounded border border-gray-300 px-3 py-2 text-sm hover:bg-gray-50" type="button" @click="emit('close')">
          {{ t('common.cancel') }}
        </button>
        <button class="rounded bg-blue-600 px-3 py-2 text-sm text-white hover:bg-blue-700 disabled:opacity-50" type="button" :disabled="!canConfirm" @click="confirmSelection">
          {{ t('common.select') }}
        </button>
      </footer>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { supabase } from '@/lib/supabase'
import { getCurrentTenantContext } from '@/modules/tenant/services/tenantContext'

type PickerMode = 'material' | 'material_type'

type NameI18n = {
  ja?: string
  en?: string
  [key: string]: string | undefined
}

type MaterialTypeRow = {
  type_id: string
  code: string
  name: string
  name_i18n: NameI18n | null
  parent_type_id: string | null
  sort_order: number | null
}

type MaterialTreeNode = {
  row: MaterialTypeRow
  children: MaterialTreeNode[]
}

type MaterialTreeEntry = {
  node: MaterialTreeNode
  depth: number
}

type MaterialRow = {
  id: string
  material_code: string
  material_name: string
  material_type_id: string | null
  base_uom_id: string | null
  status: string
}

type UomRow = {
  id: string
  code: string
  name: string | null
}

type MaterialPickerSelection = {
  material_type_id: string
  material_type_code: string
  material_type_name: string
  material_id?: string
  material_code?: string
  material_name?: string
  base_uom_id?: string | null
  base_uom_code?: string | null
}

const props = withDefaults(defineProps<{
  open: boolean
  mode?: PickerMode
  title?: string
  rootMaterialTypeId?: string | null
  rootMaterialTypeCode?: string | null
  allowedMaterialTypeIds?: string[]
  selectedMaterialTypeId?: string | null
  selectedMaterialId?: string | null
  allowCreateMaterialType?: boolean
  allowCreateMaterial?: boolean
  requireActiveMaterial?: boolean
}>(), {
  mode: 'material',
  title: '',
  rootMaterialTypeId: null,
  rootMaterialTypeCode: null,
  allowedMaterialTypeIds: () => [],
  selectedMaterialTypeId: null,
  selectedMaterialId: null,
  allowCreateMaterialType: false,
  allowCreateMaterial: false,
  requireActiveMaterial: true,
})

const emit = defineEmits<{
  close: []
  select: [selection: MaterialPickerSelection]
}>()

const { t, locale } = useI18n()
const mesClient = () => supabase.schema('mes')

const loading = ref(false)
const saving = ref(false)
const errorMessage = ref('')
const createError = ref('')
const currentTenantId = ref<string | null>(null)

const typeSearch = ref('')
const materialSearch = ref('')
const selectedTypeId = ref('')
const selectedMaterialRowId = ref('')
const expandedTypeIds = ref<Set<string>>(new Set())

const createTypeVisible = ref(false)
const createMaterialVisible = ref(false)
const typeForm = reactive({ code: '', name: '' })
const materialForm = reactive({
  code: '',
  name: '',
  base_uom_id: '',
  is_lot_managed: true,
  is_batch_managed: false,
})

const materialTypes = ref<MaterialTypeRow[]>([])
const materials = ref<MaterialRow[]>([])
const uomOptions = ref<UomRow[]>([])

const allowedTypeIdSet = computed(() => new Set((props.allowedMaterialTypeIds ?? []).filter(Boolean)))

const materialTypeMap = computed(() => {
  const map = new Map<string, MaterialTypeRow>()
  materialTypes.value.forEach((row) => map.set(row.type_id, row))
  return map
})

const materialMap = computed(() => {
  const map = new Map<string, MaterialRow>()
  materials.value.forEach((row) => map.set(row.id, row))
  return map
})

const uomMap = computed(() => {
  const map = new Map<string, UomRow>()
  uomOptions.value.forEach((row) => map.set(row.id, row))
  return map
})

const rootType = computed(() => {
  if (props.rootMaterialTypeId) return materialTypeMap.value.get(props.rootMaterialTypeId) ?? null
  if (props.rootMaterialTypeCode) return materialTypes.value.find((row) => row.code === props.rootMaterialTypeCode) ?? null
  return null
})

const materialTypeForest = computed<MaterialTreeNode[]>(() => {
  const childrenByParent = new Map<string | null, MaterialTypeRow[]>()
  for (const row of materialTypes.value) {
    const key = row.parent_type_id ?? null
    const list = childrenByParent.get(key) ?? []
    list.push(row)
    childrenByParent.set(key, list)
  }

  const buildNode = (row: MaterialTypeRow): MaterialTreeNode => ({
    row,
    children: sortTypeRows(childrenByParent.get(row.type_id) ?? []).map((child) => buildNode(child)),
  })

  if (rootType.value) return [buildNode(rootType.value)]

  const roots = materialTypes.value.filter((row) => !row.parent_type_id || !materialTypeMap.value.has(row.parent_type_id))
  return sortTypeRows(roots).map((row) => buildNode(row))
})

const visibleMaterialTypeForest = computed(() => {
  const query = typeSearch.value.trim().toLowerCase()
  if (!query) return materialTypeForest.value

  const filterNode = (node: MaterialTreeNode): MaterialTreeNode | null => {
    const label = displayTypeName(node.row).toLowerCase()
    const selfMatches = label.includes(query) || node.row.code.toLowerCase().includes(query)
    const children = node.children
      .map((child) => filterNode(child))
      .filter((child): child is MaterialTreeNode => Boolean(child))
    if (!selfMatches && children.length === 0) return null
    return { row: node.row, children: selfMatches ? node.children : children }
  }

  return materialTypeForest.value
    .map((node) => filterNode(node))
    .filter((node): node is MaterialTreeNode => Boolean(node))
})

const typeTreeEntries = computed<MaterialTreeEntry[]>(() => {
  const entries: MaterialTreeEntry[] = []
  const visit = (node: MaterialTreeNode, depth: number) => {
    entries.push({ node, depth })
    if (node.children.length === 0 || isTypeExpanded(node.row.type_id)) {
      node.children.forEach((child) => visit(child, depth + 1))
    }
  }
  visibleMaterialTypeForest.value.forEach((node) => visit(node, 0))
  return entries
})

const expandableTypeIds = computed(() => {
  const ids = new Set<string>()
  materialTypes.value.forEach((row) => {
    if (row.parent_type_id) ids.add(row.parent_type_id)
  })
  return ids
})

const selectedType = computed(() => selectedTypeId.value ? materialTypeMap.value.get(selectedTypeId.value) ?? null : null)
const selectedMaterial = computed(() => selectedMaterialRowId.value ? materialMap.value.get(selectedMaterialRowId.value) ?? null : null)
const selectedTypeLabel = computed(() => selectedType.value ? displayTypeName(selectedType.value) : '')
const selectedTypePathText = computed(() => typePathText(selectedTypeId.value))

const selectedTypeDescendantIds = computed(() => {
  if (!selectedTypeId.value) return new Set<string>()
  const ids = new Set<string>()
  const visit = (typeId: string) => {
    if (ids.has(typeId)) return
    ids.add(typeId)
    materialTypes.value.forEach((row) => {
      if (row.parent_type_id === typeId) visit(row.type_id)
    })
  }
  visit(selectedTypeId.value)
  return ids
})

const filteredMaterials = computed(() => {
  const query = materialSearch.value.trim().toLowerCase()
  const selectedIds = selectedTypeDescendantIds.value
  return materials.value
    .filter((row) => {
      if (props.requireActiveMaterial && row.status !== 'active') return false
      if (selectedIds.size > 0 && (!row.material_type_id || !selectedIds.has(row.material_type_id))) return false
      if (allowedTypeIdSet.value.size > 0 && (!row.material_type_id || !allowedTypeIdSet.value.has(row.material_type_id))) return false
      if (!query) return true
      return row.material_code.toLowerCase().includes(query) || row.material_name.toLowerCase().includes(query)
    })
    .slice()
    .sort((left, right) => left.material_code.localeCompare(right.material_code))
})

const canConfirm = computed(() => {
  if (props.mode === 'material_type') return Boolean(selectedType.value && isTypeSelectable(selectedType.value.type_id))
  return Boolean(selectedMaterial.value)
})

watch(
  () => props.open,
  (open) => {
    if (open) void loadDialog()
  },
  { immediate: true },
)

function sortTypeRows(rows: MaterialTypeRow[]) {
  return rows.slice().sort((left, right) => {
    const sortDiff = (left.sort_order ?? 0) - (right.sort_order ?? 0)
    if (sortDiff !== 0) return sortDiff
    return left.code.localeCompare(right.code)
  })
}

function asRecord(value: unknown) {
  return value && typeof value === 'object' && !Array.isArray(value) ? value as Record<string, unknown> : null
}

function asNameI18n(value: unknown): NameI18n | null {
  const record = asRecord(value)
  if (!record) return null
  const result: NameI18n = {}
  Object.entries(record).forEach(([key, item]) => {
    if (typeof item === 'string') result[key] = item
  })
  return Object.keys(result).length ? result : null
}

function displayTypeName(row: Pick<MaterialTypeRow, 'name' | 'code' | 'name_i18n'> | null) {
  if (!row) return ''
  const lang = locale.value.toLowerCase().startsWith('ja') ? 'ja' : 'en'
  const primary = row.name_i18n?.[lang]?.trim()
  const fallback = Object.values(row.name_i18n ?? {}).find((value) => typeof value === 'string' && value.trim())
  return primary || row.name || fallback || row.code
}

function typePathText(typeId: string | null | undefined) {
  if (!typeId) return ''
  const visited = new Set<string>()
  const parts: string[] = []
  let current = materialTypeMap.value.get(typeId) ?? null
  while (current && !visited.has(current.type_id)) {
    visited.add(current.type_id)
    parts.unshift(displayTypeName(current))
    current = current.parent_type_id ? materialTypeMap.value.get(current.parent_type_id) ?? null : null
  }
  return parts.join(' / ')
}

function isExpandableType(typeId: string) {
  return expandableTypeIds.value.has(typeId)
}

function isTypeExpanded(typeId: string) {
  if (typeSearch.value.trim()) return true
  return expandedTypeIds.value.has(typeId)
}

function toggleType(typeId: string) {
  const next = new Set(expandedTypeIds.value)
  if (next.has(typeId)) next.delete(typeId)
  else next.add(typeId)
  expandedTypeIds.value = next
}

function isTypeSelectable(typeId: string) {
  return allowedTypeIdSet.value.size === 0 || allowedTypeIdSet.value.has(typeId)
}

function typeButtonClass(row: MaterialTypeRow) {
  if (!isTypeSelectable(row.type_id)) return 'cursor-not-allowed text-gray-400'
  return selectedTypeId.value === row.type_id
    ? 'bg-blue-50 text-blue-700 ring-1 ring-blue-200'
    : 'text-gray-700 hover:bg-white'
}

function selectType(typeId: string) {
  if (!isTypeSelectable(typeId)) return
  selectedTypeId.value = typeId
  const material = selectedMaterial.value
  if (material?.material_type_id && !selectedTypeDescendantIds.value.has(material.material_type_id)) {
    selectedMaterialRowId.value = ''
  }
  expandTypePath(typeId)
}

function selectMaterial(material: MaterialRow) {
  selectedMaterialRowId.value = material.id
  if (material.material_type_id) {
    selectedTypeId.value = material.material_type_id
    expandTypePath(material.material_type_id)
  }
}

function expandTypePath(typeId: string | null | undefined) {
  if (!typeId) return
  const next = new Set(expandedTypeIds.value)
  let current = materialTypeMap.value.get(typeId) ?? null
  while (current?.parent_type_id) {
    next.add(current.parent_type_id)
    current = materialTypeMap.value.get(current.parent_type_id) ?? null
  }
  if (typeId) next.add(typeId)
  expandedTypeIds.value = next
}

function uomLabel(row: UomRow) {
  return row.name ? `${row.code} - ${row.name}` : row.code
}

function uomNameById(uomId: string | null | undefined) {
  if (!uomId) return ''
  const row = uomMap.value.get(uomId)
  return row ? uomLabel(row) : uomId
}

function messageText(error: unknown) {
  if (error instanceof Error) return error.message
  const record = asRecord(error)
  if (typeof record?.message === 'string') return record.message
  return String(error)
}

async function loadDialog() {
  loading.value = true
  errorMessage.value = ''
  createError.value = ''
  createTypeVisible.value = false
  createMaterialVisible.value = false

  try {
    const tenantContext = await getCurrentTenantContext()
    currentTenantId.value = tenantContext.tenantId
    const materialQuery = mesClient()
      .from('mst_material')
      .select('id, material_code, material_name, material_type_id, base_uom_id, status')
      .order('material_code', { ascending: true })
    if (props.requireActiveMaterial) materialQuery.eq('status', 'active')

    const [typeResult, materialResult, uomResult] = await Promise.all([
      supabase
        .from('type_def')
        .select('type_id, code, name, name_i18n, parent_type_id, sort_order')
        .eq('domain', 'material_type')
        .eq('is_active', true)
        .order('sort_order', { ascending: true })
        .order('code', { ascending: true }),
      materialQuery,
      supabase.from('mst_uom').select('id, code, name').order('code', { ascending: true }),
    ])

    if (typeResult.error) throw typeResult.error
    if (materialResult.error) throw materialResult.error
    if (uomResult.error) throw uomResult.error

    materialTypes.value = (typeResult.data ?? []).map((row) => ({
      type_id: String(row.type_id ?? ''),
      code: String(row.code ?? ''),
      name: String(row.name ?? row.code ?? ''),
      name_i18n: asNameI18n(row.name_i18n),
      parent_type_id: typeof row.parent_type_id === 'string' ? row.parent_type_id : null,
      sort_order: typeof row.sort_order === 'number' ? row.sort_order : Number(row.sort_order ?? 0),
    })).filter((row) => row.type_id)
    materials.value = (materialResult.data ?? []).map((row) => ({
      id: String(row.id ?? ''),
      material_code: String(row.material_code ?? ''),
      material_name: String(row.material_name ?? row.material_code ?? ''),
      material_type_id: typeof row.material_type_id === 'string' ? row.material_type_id : null,
      base_uom_id: typeof row.base_uom_id === 'string' ? row.base_uom_id : null,
      status: String(row.status ?? 'active'),
    })).filter((row) => row.id)
    uomOptions.value = (uomResult.data ?? []).map((row) => ({
      id: String(row.id ?? ''),
      code: String(row.code ?? ''),
      name: typeof row.name === 'string' ? row.name : null,
    })).filter((row) => row.id)

    initializeSelection()
  } catch (error) {
    errorMessage.value = t('materialPicker.loadFailed', { message: messageText(error) })
  } finally {
    loading.value = false
  }
}

function initializeSelection() {
  selectedMaterialRowId.value = ''
  selectedTypeId.value = ''

  const material = props.selectedMaterialId ? materialMap.value.get(props.selectedMaterialId) ?? null : null
  if (material) {
    selectMaterial(material)
    return
  }

  const initialTypeId = props.selectedMaterialTypeId || rootType.value?.type_id || typeTreeEntries.value.find((entry) => isTypeSelectable(entry.node.row.type_id))?.node.row.type_id || ''
  if (initialTypeId) selectType(initialTypeId)
}

function startCreateType() {
  typeForm.code = ''
  typeForm.name = ''
  createError.value = ''
  createMaterialVisible.value = false
  createTypeVisible.value = true
}

function startCreateMaterial() {
  materialForm.code = ''
  materialForm.name = ''
  materialForm.base_uom_id = ''
  materialForm.is_lot_managed = true
  materialForm.is_batch_managed = false
  createError.value = ''
  createTypeVisible.value = false
  createMaterialVisible.value = true
}

async function saveType() {
  const code = typeForm.code.trim()
  const name = typeForm.name.trim()
  if (!code || !name) {
    createError.value = t('materialPicker.requiredFields')
    return
  }
  if (!currentTenantId.value) {
    createError.value = t('materialPicker.tenantRequired')
    return
  }

  saving.value = true
  createError.value = ''
  try {
    const lang = locale.value.toLowerCase().startsWith('ja') ? 'ja' : 'en'
    const { data, error } = await supabase
      .from('type_def')
      .insert({
        tenant_id: currentTenantId.value,
        scope: 'tenant',
        owner_id: currentTenantId.value,
        domain: 'material_type',
        code,
        name,
        name_i18n: { [lang]: name },
        parent_type_id: selectedTypeId.value || null,
        sort_order: 0,
        is_active: true,
      })
      .select('type_id, code, name, name_i18n, parent_type_id, sort_order')
      .single()
    if (error) throw error
    const row: MaterialTypeRow = {
      type_id: String(data.type_id ?? ''),
      code: String(data.code ?? ''),
      name: String(data.name ?? data.code ?? ''),
      name_i18n: asNameI18n(data.name_i18n),
      parent_type_id: typeof data.parent_type_id === 'string' ? data.parent_type_id : null,
      sort_order: typeof data.sort_order === 'number' ? data.sort_order : Number(data.sort_order ?? 0),
    }
    materialTypes.value = [...materialTypes.value, row]
    createTypeVisible.value = false
    selectType(row.type_id)
  } catch (error) {
    createError.value = t('materialPicker.saveTypeFailed', { message: messageText(error) })
  } finally {
    saving.value = false
  }
}

async function saveMaterial() {
  if (!selectedTypeId.value || !materialForm.code.trim() || !materialForm.name.trim() || !materialForm.base_uom_id) {
    createError.value = t('materialPicker.requiredFields')
    return
  }

  saving.value = true
  createError.value = ''
  try {
    const { data, error } = await mesClient()
      .from('mst_material')
      .insert({
        material_code: materialForm.code.trim(),
        material_name: materialForm.name.trim(),
        material_type_id: selectedTypeId.value,
        base_uom_id: materialForm.base_uom_id,
        is_lot_managed: materialForm.is_lot_managed,
        is_batch_managed: materialForm.is_batch_managed,
        status: 'active',
      })
      .select('id, material_code, material_name, material_type_id, base_uom_id, status')
      .single()
    if (error) throw error
    const row: MaterialRow = {
      id: String(data.id ?? ''),
      material_code: String(data.material_code ?? ''),
      material_name: String(data.material_name ?? data.material_code ?? ''),
      material_type_id: typeof data.material_type_id === 'string' ? data.material_type_id : null,
      base_uom_id: typeof data.base_uom_id === 'string' ? data.base_uom_id : null,
      status: String(data.status ?? 'active'),
    }
    materials.value = [...materials.value, row]
    createMaterialVisible.value = false
    selectMaterial(row)
  } catch (error) {
    createError.value = t('materialPicker.saveMaterialFailed', { message: messageText(error) })
  } finally {
    saving.value = false
  }
}

function confirmSelection() {
  if (!canConfirm.value || !selectedType.value) return
  const base: MaterialPickerSelection = {
    material_type_id: selectedType.value.type_id,
    material_type_code: selectedType.value.code,
    material_type_name: displayTypeName(selectedType.value),
  }

  if (props.mode === 'material_type') {
    emit('select', base)
    return
  }

  if (!selectedMaterial.value) return
  const uom = selectedMaterial.value.base_uom_id ? uomMap.value.get(selectedMaterial.value.base_uom_id) ?? null : null
  emit('select', {
    ...base,
    material_id: selectedMaterial.value.id,
    material_code: selectedMaterial.value.material_code,
    material_name: selectedMaterial.value.material_name,
    base_uom_id: selectedMaterial.value.base_uom_id,
    base_uom_code: uom?.code ?? null,
  })
}
</script>
