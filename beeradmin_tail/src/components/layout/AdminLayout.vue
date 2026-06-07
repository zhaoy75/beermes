<template>
  <div class="min-h-screen xl:flex">
    <app-sidebar />
    <Backdrop />
    <div
      class="flex-1 transition-all duration-300 ease-in-out"
      :class="[isExpanded || isHovered ? 'lg:ml-[220px]' : 'lg:ml-[80px]']"
    >
      <app-header />
      <div class="w-full p-2 md:p-3">
        <slot></slot>
      </div>
    </div>

    <InventorySearchModal
      v-if="isInventorySearchOpen"
      ref="inventorySearchModalRef"
      :site-id="inventorySearchOptions.siteId ?? ''"
      :site-locked="Boolean(inventorySearchOptions.siteLocked)"
      :selectable="Boolean(inventorySearchOptions.onSelect)"
      :can-apply-selection="Boolean(inventorySearchOptions.onSelectMany)"
      :apply-selection-label="inventorySearchOptions.selectManyLabel ?? ''"
      @close="closeInventorySearch"
      @select="handleInventorySearchSelect"
      @select-many="handleInventorySearchSelectMany"
    />

    <TypeDefGraphModal
      v-if="isTypeDefGraphOpen"
      ref="typeDefGraphModalRef"
      @close="closeTypeDefGraph"
      @select="handleTypeDefGraphSelect"
    />

    <BatchLotDagDialog
      v-if="isBatchLotDagOpen"
      ref="batchLotDagDialogRef"
      :open="true"
      :batch-id="batchLotDagOptions.batchId"
      @close="closeBatchLotDag"
    />
  </div>
</template>

<script setup lang="ts">
import { nextTick, onBeforeUnmount, onMounted, ref } from 'vue'
import BatchLotDagDialog from '@/components/batch/BatchLotDagDialog.vue'
import InventorySearchModal from '@/components/inventory/InventorySearchModal.vue'
import TypeDefGraphModal from '@/components/type-def/TypeDefGraphModal.vue'
import {
  closeBatchLotDag as closeBatchLotDagState,
  openBatchLotDag as openBatchLotDagState,
  useBatchLotDagDialog,
} from '@/composables/useBatchLotDagDialog'
import {
  closeInventorySearch as closeInventorySearchState,
  openInventorySearch as openInventorySearchState,
  resolveInventorySearchOpenOptions,
  useInventorySearchModal,
  type InventorySearchSelection,
} from '@/composables/useInventorySearchModal'
import {
  closeTypeDefGraph as closeTypeDefGraphState,
  openTypeDefGraph as openTypeDefGraphState,
  useTypeDefGraphModal,
  type TypeDefGraphSelection,
} from '@/composables/useTypeDefGraphModal'
import { useSidebar } from '@/composables/useSidebar'
import AppSidebar from './AppSidebar.vue'
import AppHeader from './AppHeader.vue'
import Backdrop from './Backdrop.vue'

type InventorySearchModalExposed = {
  focusFirstField: () => Promise<void> | void
}

type TypeDefGraphModalExposed = {
  focusFirstField: () => Promise<void> | void
}

type BatchLotDagDialogExposed = {
  focusFirstField: () => Promise<void> | void
}

const { isExpanded, isHovered } = useSidebar()

const { isInventorySearchOpen, inventorySearchOptions } = useInventorySearchModal()
const { isTypeDefGraphOpen, typeDefGraphOptions } = useTypeDefGraphModal()
const { isBatchLotDagOpen, batchLotDagOptions } = useBatchLotDagDialog()
const inventorySearchModalRef = ref<InventorySearchModalExposed | null>(null)
const typeDefGraphModalRef = ref<TypeDefGraphModalExposed | null>(null)
const batchLotDagDialogRef = ref<BatchLotDagDialogExposed | null>(null)
const previouslyFocusedElement = ref<HTMLElement | null>(null)

async function focusInventorySearch() {
  await nextTick()
  await inventorySearchModalRef.value?.focusFirstField?.()
}

async function focusTypeDefGraph() {
  await nextTick()
  await typeDefGraphModalRef.value?.focusFirstField?.()
}

async function focusBatchLotDag() {
  await nextTick()
  await batchLotDagDialogRef.value?.focusFirstField?.()
}

async function openInventorySearch() {
  if (isTypeDefGraphOpen.value || isBatchLotDagOpen.value) return
  if (!isInventorySearchOpen.value) {
    previouslyFocusedElement.value =
      document.activeElement instanceof HTMLElement ? document.activeElement : null
    openInventorySearchState(resolveInventorySearchOpenOptions())
  }
  await focusInventorySearch()
}

async function openTypeDefGraph() {
  if (isInventorySearchOpen.value || isBatchLotDagOpen.value) return
  if (!isTypeDefGraphOpen.value) {
    previouslyFocusedElement.value =
      document.activeElement instanceof HTMLElement ? document.activeElement : null
    openTypeDefGraphState()
  }
  await focusTypeDefGraph()
}

async function openBatchLotDag() {
  if (isInventorySearchOpen.value || isTypeDefGraphOpen.value) return
  if (!isBatchLotDagOpen.value) {
    previouslyFocusedElement.value =
      document.activeElement instanceof HTMLElement ? document.activeElement : null
    openBatchLotDagState()
  }
  await focusBatchLotDag()
}

async function closeInventorySearch(focusOverride?: (() => void) | null) {
  closeInventorySearchState()
  const previous = previouslyFocusedElement.value
  previouslyFocusedElement.value = null
  await nextTick()
  if (focusOverride) {
    focusOverride()
    return
  }
  if (previous && previous.isConnected) previous.focus()
}

async function closeTypeDefGraph(focusOverride?: (() => void) | null) {
  const shouldRestoreFocus = typeDefGraphOptions.value.restoreFocusOnClose !== false
  closeTypeDefGraphState()
  const previous = previouslyFocusedElement.value
  previouslyFocusedElement.value = null
  await nextTick()
  if (!shouldRestoreFocus) return
  if (focusOverride) {
    focusOverride()
    return
  }
  if (previous && previous.isConnected) previous.focus()
}

async function closeBatchLotDag() {
  const shouldRestoreFocus = batchLotDagOptions.value.restoreFocusOnClose !== false
  closeBatchLotDagState()
  const previous = previouslyFocusedElement.value
  previouslyFocusedElement.value = null
  await nextTick()
  if (shouldRestoreFocus && previous && previous.isConnected) previous.focus()
}

async function handleInventorySearchSelect(row: InventorySearchSelection) {
  const onSelect = inventorySearchOptions.value.onSelect
  const afterSelectFocus = inventorySearchOptions.value.afterSelectFocus
  onSelect?.(row)
  await closeInventorySearch(afterSelectFocus ? () => afterSelectFocus(row) : null)
}

async function handleInventorySearchSelectMany(rows: InventorySearchSelection[]) {
  const onSelectMany = inventorySearchOptions.value.onSelectMany
  const afterSelectManyFocus = inventorySearchOptions.value.afterSelectManyFocus
  onSelectMany?.(rows)
  await closeInventorySearch(afterSelectManyFocus ? () => afterSelectManyFocus(rows) : null)
}

async function handleTypeDefGraphSelect(row: TypeDefGraphSelection) {
  const onSelect = typeDefGraphOptions.value.onSelect
  onSelect?.(row)
  await closeTypeDefGraph()
}

function handleGlobalKeydown(event: KeyboardEvent) {
  if (event.defaultPrevented) return
  const isInventoryShortcut =
    event.key.toLowerCase() === 'i' &&
    (event.ctrlKey || event.metaKey) &&
    !event.altKey &&
    !event.shiftKey
  const isTypeDefShortcut =
    event.key.toLowerCase() === 't' &&
    (event.ctrlKey || event.metaKey) &&
    !event.altKey &&
    !event.shiftKey
  const isBatchLotDagShortcut =
    event.key.toLowerCase() === 'l' &&
    (event.ctrlKey || event.metaKey) &&
    !event.altKey &&
    !event.shiftKey

  if (isInventoryShortcut) {
    event.preventDefault()
    openInventorySearch().catch?.(() => undefined)
    return
  }

  if (isTypeDefShortcut) {
    event.preventDefault()
    openTypeDefGraph().catch?.(() => undefined)
    return
  }

  if (isBatchLotDagShortcut) {
    event.preventDefault()
    openBatchLotDag().catch?.(() => undefined)
    return
  }

  if (event.key === 'Escape' && isBatchLotDagOpen.value) {
    event.preventDefault()
    closeBatchLotDag().catch?.(() => undefined)
    return
  }

  if (event.key === 'Escape' && isTypeDefGraphOpen.value) {
    event.preventDefault()
    closeTypeDefGraph().catch?.(() => undefined)
    return
  }

  if (event.key === 'Escape' && isInventorySearchOpen.value) {
    event.preventDefault()
    closeInventorySearch().catch?.(() => undefined)
  }
}

onMounted(() => {
  window.addEventListener('keydown', handleGlobalKeydown)
})

onBeforeUnmount(() => {
  window.removeEventListener('keydown', handleGlobalKeydown)
})
</script>
