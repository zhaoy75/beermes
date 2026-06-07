import { ref } from 'vue'

export type BatchLotDagOpenOptions = {
  batchId?: string | null
  restoreFocusOnClose?: boolean
}

const isBatchLotDagOpen = ref(false)
const DEFAULT_OPTIONS = {
  batchId: null as string | null,
  restoreFocusOnClose: true,
}
const batchLotDagOptions = ref({ ...DEFAULT_OPTIONS })

export function openBatchLotDag(options?: BatchLotDagOpenOptions) {
  batchLotDagOptions.value = {
    batchId: options?.batchId ?? null,
    restoreFocusOnClose: options?.restoreFocusOnClose ?? true,
  }
  isBatchLotDagOpen.value = true
}

export function closeBatchLotDag() {
  isBatchLotDagOpen.value = false
  batchLotDagOptions.value = { ...DEFAULT_OPTIONS }
}

export function useBatchLotDagDialog() {
  return {
    isBatchLotDagOpen,
    batchLotDagOptions,
  }
}
