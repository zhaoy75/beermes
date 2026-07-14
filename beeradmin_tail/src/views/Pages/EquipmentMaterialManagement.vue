<template>
  <AdminLayout>
    <PageBreadcrumb :pageTitle="pageTitle" />
    <div class="space-y-4">
      <header class="flex flex-col gap-3 md:flex-row md:items-center md:justify-between">
        <div>
          <h1 class="text-xl font-semibold text-gray-900">{{ pageTitle }}</h1>
          <p class="text-sm text-gray-500">{{ t('equipmentMaterialManagement.subtitle') }}</p>
        </div>
        <button class="inline-flex h-9 items-center gap-2 rounded border border-gray-300 px-3 text-sm hover:bg-gray-50" type="button" @click="refreshActivePage">
          <RefreshCw class="h-4 w-4" />{{ t('common.refresh') }}
        </button>
      </header>

      <div class="inline-flex flex-wrap rounded border border-gray-300 bg-white p-0.5">
        <button v-for="tab in tabs" :key="tab.value" class="h-8 px-3 text-sm" :class="activeTab === tab.value ? 'rounded bg-gray-900 text-white' : 'text-gray-600'" type="button" @click="openTab(tab.value)">{{ tab.label }}</button>
      </div>

      <KeepAlive>
        <EquipmentMaterialInventory v-if="activeTab === 'stock'" ref="inventoryPage" embedded />
        <EquipmentMaterialMovements v-else ref="movementsPage" embedded />
      </KeepAlive>
    </div>
  </AdminLayout>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRoute } from 'vue-router'
import { useRouter } from 'vue-router'
import { RefreshCw } from 'lucide-vue-next'
import AdminLayout from '@/components/layout/AdminLayout.vue'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import EquipmentMaterialInventory from '@/views/Pages/EquipmentMaterialInventory.vue'
import EquipmentMaterialMovements from '@/views/Pages/EquipmentMaterialMovements.vue'

type ManagementTab = 'stock' | 'history' | 'register' | 'dispose'
type RefreshablePage = { refresh: () => void | Promise<void> }

const { t } = useI18n()
const route = useRoute()
const router = useRouter()
const inventoryPage = ref<RefreshablePage | null>(null)
const movementsPage = ref<RefreshablePage | null>(null)
const pageTitle = computed(() => t('equipmentMaterialManagement.title'))
const tabs = computed(() => [
  { value: 'stock', label: t('equipmentMaterialManagement.tabs.stock') },
  { value: 'history', label: t('equipmentMaterialManagement.tabs.history') },
  { value: 'register', label: t('equipmentMaterialManagement.tabs.register') },
  { value: 'dispose', label: t('equipmentMaterialManagement.tabs.dispose') },
] as const)
const activeTab = computed<ManagementTab>(() => {
  const tab = String(route.query.tab ?? '')
  return tab === 'stock' || tab === 'register' || tab === 'dispose' ? tab : 'history'
})

function openTab(tab: ManagementTab) {
  void router.push({ path: '/equipment-materials', query: { tab } })
}

function refreshActivePage() {
  const page = activeTab.value === 'stock' ? inventoryPage.value : movementsPage.value
  void page?.refresh()
}
</script>
