<template>
  <AdminLayout>
    <PageBreadcrumb :pageTitle="pageTitle" />
    <BatchLotDagDialog :open="true" :batch-id="batchId" @close="goBack" />
  </AdminLayout>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRoute, useRouter } from 'vue-router'
import BatchLotDagDialog from '@/components/batch/BatchLotDagDialog.vue'
import AdminLayout from '@/components/layout/AdminLayout.vue'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'

const route = useRoute()
const router = useRouter()
const { t } = useI18n()

const batchId = computed(() => route.params.batchId as string | undefined)
const fromPage = computed(() => (typeof route.query.from === 'string' ? route.query.from : 'edit'))
const pageTitle = computed(() => t('batch.edit.lotDagDialogTitle'))

async function goBack() {
  if (!batchId.value) {
    await router.push({ name: 'batches' })
    return
  }
  if (fromPage.value === 'packing') {
    await router.push({ name: 'batchPacking', params: { batchId: batchId.value } })
    return
  }
  await router.push({ name: 'batchEdit', params: { batchId: batchId.value } })
}
</script>
