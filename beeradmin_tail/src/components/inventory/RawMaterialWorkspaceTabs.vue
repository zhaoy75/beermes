<template>
  <nav
    class="overflow-x-auto border-b border-gray-200 bg-white"
    :aria-label="t('rawMaterialWorkspace.tabsLabel')"
  >
    <div class="flex min-w-max gap-1 px-4" role="tablist">
      <button
        v-for="tab in tabs"
        :key="tab.value"
        type="button"
        role="tab"
        class="border-b-2 px-4 py-3 text-sm font-medium transition"
        :class="activeTab === tab.value
          ? 'border-blue-600 text-blue-700'
          : 'border-transparent text-gray-600 hover:border-gray-300 hover:text-gray-900'"
        :aria-selected="activeTab === tab.value"
        @click="selectTab(tab.value)"
      >
        {{ tab.label }}
      </button>
    </div>
  </nav>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRoute, useRouter } from 'vue-router'

export type RawMaterialWorkspaceTab = 'actual' | 'planning' | 'orders' | 'stocktake'

const { t } = useI18n()
const route = useRoute()
const router = useRouter()
const validTabs = new Set<RawMaterialWorkspaceTab>(['actual', 'planning', 'orders', 'stocktake'])
const activeTab = computed<RawMaterialWorkspaceTab>(() => {
  const value = String(route.query.tab ?? 'actual') as RawMaterialWorkspaceTab
  return validTabs.has(value) ? value : 'actual'
})
const tabs = computed(() => [
  { value: 'actual' as const, label: t('rawMaterialWorkspace.tabs.actual') },
  { value: 'planning' as const, label: t('rawMaterialWorkspace.tabs.planning') },
  { value: 'orders' as const, label: t('rawMaterialWorkspace.tabs.orders') },
  { value: 'stocktake' as const, label: t('rawMaterialWorkspace.tabs.stocktake') },
])

function selectTab(tab: RawMaterialWorkspaceTab) {
  const query: Record<string, string | string[] | null | undefined> = { ...route.query, tab }
  delete query.orderId
  delete query.create
  delete query.stocktake_id
  void router.push({ path: '/rawMaterialInventory', query })
}
</script>
