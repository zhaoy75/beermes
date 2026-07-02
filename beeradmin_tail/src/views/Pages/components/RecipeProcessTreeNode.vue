<template>
  <div>
    <div
      class="h-1 rounded"
      :class="dropClass('before')"
      @dragover.prevent="$emit('drag-over', $event, { targetNodeId: node.node_id, parentNodeId, mode: 'before' })"
      @dragleave="$emit('drag-leave', { targetNodeId: node.node_id, parentNodeId, mode: 'before' })"
      @drop.prevent.stop="$emit('drop-node', $event, { targetNodeId: node.node_id, parentNodeId, mode: 'before' })"
    ></div>

    <div
      class="flex items-center gap-2 rounded px-2 py-1 text-sm transition"
      :class="rowClass"
      :style="indentStyle"
      @click="$emit('select-node', node.node_id)"
    >
      <button
        type="button"
        draggable="true"
        class="inline-flex h-6 w-6 cursor-grab items-center justify-center rounded border border-gray-200 bg-white text-gray-400 hover:border-blue-300 hover:text-blue-600 active:cursor-grabbing"
        :title="t('recipe.edit.processTreeDragHandle')"
        @dragstart="handleDragStart"
        @dragend="$emit('drag-end')"
      >
        <span class="text-sm leading-none">⋮⋮</span>
      </button>

      <button
        v-if="hasChildren"
        type="button"
        class="inline-flex h-5 w-5 shrink-0 items-center justify-center rounded border border-gray-200 bg-white text-[11px] text-gray-600 hover:bg-gray-100"
        :title="isCollapsed ? t('recipe.edit.expandNode') : t('recipe.edit.collapseNode')"
        @click="$emit('toggle', node.node_id)"
      >
        {{ isCollapsed ? '▸' : '▾' }}
      </button>
      <span v-else class="inline-flex h-5 w-5 shrink-0 items-center justify-center text-gray-300">·</span>

      <div class="flex min-w-0 flex-1 items-center gap-2">
        <button
          type="button"
          class="truncate text-left text-sm font-medium hover:text-blue-700 hover:underline"
          :class="selectedNodeId === node.node_id ? 'text-blue-700' : 'text-gray-900'"
          @click.stop="$emit('edit-node', node.node_id)"
        >
          {{ node.node_name }}
        </button>

        <span
          v-if="issue"
          class="inline-flex h-5 w-5 shrink-0 items-center justify-center rounded-full"
          :class="issue.severity === 'error' ? 'bg-red-50 text-red-700 ring-1 ring-red-200' : 'bg-amber-50 text-amber-700 ring-1 ring-amber-200'"
          :title="issue.message"
        >
          <AlertTriangle class="h-3.5 w-3.5" />
        </span>

      </div>

      <div class="w-24 px-2 text-xs text-gray-600">{{ node.duration_sec ?? t('common.none') }}</div>
      <div class="w-20 px-2 text-xs text-gray-600">{{ materialCount }}</div>
      <div class="w-20 px-2 text-xs text-gray-600">{{ node.parameters?.length ?? 0 }}</div>
      <div class="w-20 px-2 text-xs text-gray-600">{{ node.quality_checks?.length ?? 0 }}</div>
      <div class="flex w-20 items-center justify-end gap-1 px-2">
        <button
          type="button"
          class="inline-flex h-7 w-7 items-center justify-center rounded border border-gray-200 bg-white text-gray-500 hover:border-blue-300 hover:text-blue-700"
          :title="t('recipe.edit.duplicateNode')"
          :aria-label="t('recipe.edit.duplicateNode')"
          @click.stop="$emit('duplicate-node', node.node_id)"
        >
          <Copy class="h-3.5 w-3.5" />
        </button>
        <button
          type="button"
          class="inline-flex h-7 w-7 items-center justify-center rounded border border-red-200 bg-white text-red-600 hover:bg-red-50"
          :title="t('common.delete')"
          :aria-label="t('common.delete')"
          @click.stop="$emit('delete-node', node.node_id)"
        >
          <Trash2 class="h-3.5 w-3.5" />
        </button>
      </div>
    </div>

    <ul v-if="hasChildren && !isCollapsed">
      <li v-for="child in node.children" :key="child.node_id">
        <RecipeProcessTreeNode
          :node="child"
          :parent-node-id="node.node_id"
          :depth="depth + 1"
          :selected-node-id="selectedNodeId"
          :dragging-node-id="draggingNodeId"
          :drop-target="dropTarget"
          :collapsed-node-ids="collapsedNodeIds"
          :issue-by-node-id="issueByNodeId"
          :issue-by-node-code="issueByNodeCode"
          @toggle="$emit('toggle', $event)"
          @select-node="$emit('select-node', $event)"
          @edit-node="$emit('edit-node', $event)"
          @drag-start="$emit('drag-start', $event)"
          @drag-end="$emit('drag-end')"
          @drag-over="(event, target) => $emit('drag-over', event, target)"
          @drag-leave="$emit('drag-leave', $event)"
          @drop-node="(event, target) => $emit('drop-node', event, target)"
          @duplicate-node="$emit('duplicate-node', $event)"
          @delete-node="$emit('delete-node', $event)"
        />
      </li>
    </ul>

    <div
      class="h-1 rounded"
      :class="dropClass('after')"
      @dragover.prevent="$emit('drag-over', $event, { targetNodeId: node.node_id, parentNodeId, mode: 'after' })"
      @dragleave="$emit('drag-leave', { targetNodeId: node.node_id, parentNodeId, mode: 'after' })"
      @drop.prevent.stop="$emit('drop-node', $event, { targetNodeId: node.node_id, parentNodeId, mode: 'after' })"
    ></div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import { AlertTriangle, Copy, Trash2 } from 'lucide-vue-next'
import type { RecipeProcessNode } from '@/lib/recipeProcessTree'

defineOptions({ name: 'RecipeProcessTreeNode' })

type DropMode = 'before' | 'after'
type DropTarget = {
  targetNodeId: string
  parentNodeId: string | null
  mode: DropMode
}
type RowIssue = {
  severity: 'error' | 'warning'
  message: string
}

const emit = defineEmits<{
  (e: 'toggle', nodeId: string): void
  (e: 'select-node', nodeId: string): void
  (e: 'edit-node', nodeId: string): void
  (e: 'drag-start', node: RecipeProcessNode): void
  (e: 'drag-end'): void
  (e: 'drag-over', event: DragEvent, target: DropTarget): void
  (e: 'drag-leave', target: DropTarget): void
  (e: 'drop-node', event: DragEvent, target: DropTarget): void
  (e: 'duplicate-node', nodeId: string): void
  (e: 'delete-node', nodeId: string): void
}>()

const props = withDefaults(defineProps<{
  node: RecipeProcessNode
  parentNodeId: string | null
  depth?: number
  selectedNodeId: string | null
  draggingNodeId: string | null
  dropTarget: DropTarget | null
  collapsedNodeIds: string[]
  issueByNodeId: Record<string, RowIssue>
  issueByNodeCode: Record<string, RowIssue>
}>(), {
  depth: 0,
})

const { t } = useI18n()

const hasChildren = computed(() => Array.isArray(props.node.children) && props.node.children.length > 0)
const isCollapsed = computed(() => props.collapsedNodeIds.includes(props.node.node_id))
const isDraggingSelf = computed(() => props.draggingNodeId === props.node.node_id)
const materialCount = computed(() => {
  if (Array.isArray(props.node.material_requirements) && props.node.material_requirements.length > 0) {
    return props.node.material_requirements.length
  }
  return (props.node.material_inputs?.length ?? 0) + (props.node.material_outputs?.length ?? 0)
})
const issue = computed(() => props.issueByNodeId[props.node.node_id] ?? props.issueByNodeCode[props.node.node_code] ?? null)
const indentStyle = computed(() => ({
  paddingLeft: `${props.depth * 18 + 8}px`,
}))
const rowClass = computed(() => {
  if (props.selectedNodeId === props.node.node_id) return 'bg-blue-50 text-blue-700'
  if (isDraggingSelf.value) return 'bg-gray-50 text-gray-400 opacity-60'
  if (props.node.execution_mode === 'milestone') return 'bg-amber-50/50 hover:bg-amber-50'
  if (props.node.execution_mode === 'group') return 'bg-gray-50 hover:bg-gray-100'
  return 'bg-white hover:bg-blue-50/40'
})

function handleDragStart(event: DragEvent) {
  event.dataTransfer?.setData('text/plain', props.node.node_id)
  event.dataTransfer?.setDragImage?.(event.currentTarget as Element, 12, 12)
  emit('drag-start', props.node)
}

function dropClass(mode: DropMode) {
  return props.dropTarget?.targetNodeId === props.node.node_id && props.dropTarget.mode === mode && !isDraggingSelf.value
    ? 'bg-blue-500'
    : 'bg-transparent'
}
</script>
