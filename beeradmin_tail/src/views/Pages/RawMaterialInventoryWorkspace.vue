<template>
  <AdminLayout>
    <PageBreadcrumb :pageTitle="t('rawMaterialWorkspace.title')" />
    <section class="min-h-screen bg-gray-50">
      <RawMaterialWorkspaceTabs />
      <RawMaterialInventory v-if="activeTab === 'actual'" embedded />
      <MaterialPlanning v-else-if="activeTab === 'planning'" embedded />
      <PurchaseOrders v-else-if="activeTab === 'orders'" embedded />
      <RawMaterialStocktake v-else embedded />
    </section>
  </AdminLayout>
</template>

<script setup lang="ts">
import { computed, defineAsyncComponent } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRoute } from 'vue-router'
import AdminLayout from '@/components/layout/AdminLayout.vue'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import RawMaterialWorkspaceTabs, {
  type RawMaterialWorkspaceTab,
} from '@/components/inventory/RawMaterialWorkspaceTabs.vue'

const MaterialPlanning = defineAsyncComponent(() => import('@/views/Pages/MaterialPlanning.vue'))
const PurchaseOrders = defineAsyncComponent(() => import('@/views/Pages/PurchaseOrders.vue'))
const RawMaterialInventory = defineAsyncComponent(() => import('@/views/Pages/RawMaterialInventory.vue'))
const RawMaterialStocktake = defineAsyncComponent(() => import('@/views/Pages/RawMaterialStocktake.vue'))

const { t } = useI18n()
const route = useRoute()
const validTabs = new Set<RawMaterialWorkspaceTab>(['actual', 'planning', 'orders', 'stocktake'])
const activeTab = computed<RawMaterialWorkspaceTab>(() => {
  const value = String(route.query.tab ?? 'actual') as RawMaterialWorkspaceTab
  return validTabs.has(value) ? value : 'actual'
})
</script>
