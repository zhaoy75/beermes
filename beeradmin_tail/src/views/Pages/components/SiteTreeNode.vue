<template>
  <div>
    <div
      class="h-1 rounded"
      :class="dropClass('before')"
      @dragover.prevent="handleDragOver('before')"
      @dragleave="clearDrop"
      @drop.prevent.stop="handleDrop('before')"
    ></div>
    <button
      type="button"
      class="w-full text-left px-2 py-1 rounded text-sm flex items-center gap-2"
      draggable="true"
      :class="buttonClass"
      @click="$emit('select', node)"
      @dragstart="handleDragStart"
      @dragend="$emit('drag-end')"
      @dragover.prevent="handleDragOver('inside')"
      @dragleave="clearDrop"
      @drop.prevent.stop="handleDrop('inside')"
    >
      <span v-if="hasChildren" class="text-gray-500" @click.stop="toggle">
        <svg v-if="expanded" width="14" height="14" viewBox="0 0 24 24" fill="none" aria-hidden="true">
          <path d="M7 10l5 5 5-5" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" />
        </svg>
        <svg v-else width="14" height="14" viewBox="0 0 24 24" fill="none" aria-hidden="true">
          <path d="M10 7l5 5-5 5" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" />
        </svg>
      </span>
      <span v-if="isFolderNode" class="text-amber-500">
        <svg width="16" height="16" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
          <path d="M10 4l2 2h6a2 2 0 012 2v8a3 3 0 01-3 3H7a3 3 0 01-3-3V6a2 2 0 012-2h4z"/>
        </svg>
      </span>
      <span>{{ node.name }}</span>
      <span
        class="ml-1 px-1.5 py-0.5 rounded text-[10px] font-medium border"
        :class="node.owner_type === 'OUTSIDE'
          ? 'bg-amber-50 text-amber-700 border-amber-200'
          : 'bg-blue-50 text-blue-700 border-blue-200'"
      >
        {{ node.owner_type === 'OUTSIDE' ? t('site.ownerType.outsideShort') : t('site.ownerType.ownShort') }}
      </span>
      <span
        v-if="!node.active"
        class="ml-auto rounded border border-gray-300 bg-gray-50 px-1.5 py-0.5 text-[10px] font-medium text-gray-600"
      >
        {{ t('site.tree.inactive') }}
      </span>
    </button>
    <ul v-if="hasChildren && expanded" class="ml-3 mt-1 space-y-1">
      <li v-for="child in node.children" :key="child.id">
        <SiteTreeNode
          :node="child"
          :selected-id="selectedId"
          :dragging-id="draggingId"
          @select="$emit('select', $event)"
          @drag-start="$emit('drag-start', $event)"
          @drag-end="$emit('drag-end')"
          @drop-node="$emit('drop-node', $event)"
        />
      </li>
    </ul>
    <div
      class="h-1 rounded"
      :class="dropClass('after')"
      @dragover.prevent="handleDragOver('after')"
      @dragleave="clearDrop"
      @drop.prevent.stop="handleDrop('after')"
    ></div>
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue'
import { useI18n } from 'vue-i18n'

type DropMode = 'inside' | 'before' | 'after'

type JsonRecord = Record<string, unknown>

interface SiteRow {
  id: string
  tenant_id?: string
  name: string
  site_type_id: string
  parent_site_id: string | null
  node_kind: string
  owner_type: string
  owner_name: string | null
  sort_order: number
  address: JsonRecord | null
  contact: JsonRecord | null
  notes: string | null
  active: boolean
  deactivated_at?: string | null
  deactivated_by?: string | null
  deactivation_reason?: string | null
  created_at: string | null
}

interface TreeNode {
  id: string
  name: string
  sort_order: number
  owner_type: string
  site_type_id: string
  parent_site_id: string | null
  node_kind: string
  active: boolean
  row: SiteRow
  children: TreeNode[]
}

const emit = defineEmits<{
  (e: 'select', node: TreeNode): void
  (e: 'drag-start', node: TreeNode): void
  (e: 'drag-end'): void
  (e: 'drop-node', payload: { targetId: string; mode: DropMode }): void
}>()

const props = defineProps<{ node: TreeNode; selectedId: string | null; draggingId: string | null }>()
const { t } = useI18n()

const expanded = ref(true)
const activeDropMode = ref<DropMode | null>(null)
const hasChildren = computed(() => Array.isArray(props.node.children) && props.node.children.length > 0)
const isFolderNode = computed(() => String(props.node.node_kind ?? '').toUpperCase() === 'LOCATION')
const isDraggingSelf = computed(() => props.draggingId === props.node.id)
const buttonClass = computed(() => {
  if (activeDropMode.value === 'inside' && !isDraggingSelf.value) return 'bg-emerald-50 text-emerald-800 ring-1 ring-emerald-300'
  if (props.selectedId === props.node.id) return 'bg-blue-50 text-blue-700'
  if (isDraggingSelf.value) return 'text-gray-400 opacity-60'
  return 'text-gray-700 hover:bg-gray-50'
})

function toggle() {
  if (!hasChildren.value) return
  expanded.value = !expanded.value
}

function handleDragStart(event: DragEvent) {
  event.dataTransfer?.setData('text/plain', props.node.id)
  event.dataTransfer?.setDragImage?.(event.currentTarget as Element, 12, 12)
  emit('drag-start', props.node)
}

function handleDragOver(mode: DropMode) {
  if (isDraggingSelf.value) return
  activeDropMode.value = mode
}

function handleDrop(mode: DropMode) {
  clearDrop()
  if (isDraggingSelf.value) return
  emit('drop-node', { targetId: props.node.id, mode })
}

function clearDrop() {
  activeDropMode.value = null
}

function dropClass(mode: DropMode) {
  return activeDropMode.value === mode && !isDraggingSelf.value ? 'bg-emerald-400' : 'bg-transparent'
}
</script>
