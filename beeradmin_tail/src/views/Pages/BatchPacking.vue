<template>
  <AdminLayout>
    <PageBreadcrumb :pageTitle="pageTitle" />

    <div v-if="loadingBatch" class="p-6 text-sm text-gray-500">{{ t('common.loading') }}</div>
    <div v-else-if="!batch" class="p-6 text-sm text-red-600">{{ t('batch.edit.notFound') }}</div>
    <div v-else class="space-y-6">
      <section v-if="!isPackingPage" class="bg-white rounded-xl shadow border border-gray-200 px-4 py-5">
        <header class="flex flex-col gap-3 md:flex-row md:items-center md:justify-between mb-4">
          <div>
            <h2 class="text-lg font-semibold text-gray-800">{{ t('batch.edit.infoTitle') }}</h2>
            <p class="text-xs text-gray-500">{{ t('batch.edit.infoSubtitle') }}</p>
          </div>
          <div class="flex items-center gap-2">
            <button class="px-3 py-2 rounded border hover:bg-gray-50" type="button" @click="openActualYieldDialog">
              {{ t('batch.edit.actualYieldDialogButton') }}
            </button>
            <button class="px-3 py-2 rounded border hover:bg-gray-50" type="button" @click="openRelationDialog()">
              {{ t('batch.relation.actions.add') }}
            </button>
            <button
              class="px-4 py-2 rounded bg-blue-600 text-white hover:bg-blue-700 disabled:opacity-50"
              type="button"
              :disabled="savingBatch"
              @click="saveBatch"
            >
              {{ savingBatch ? t('common.saving') : t('common.save') }}
            </button>
          </div>
        </header>

        <div v-if="batchSaveError" class="mb-4 rounded-lg border border-red-200 bg-red-50 px-3 py-2 text-sm text-red-700">
          {{ batchSaveError }}
        </div>

        <form class="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-4" @submit.prevent>
          <div>
            <label class="block text-sm text-gray-600 mb-1" for="batchCode">{{ t('batch.edit.batchCode') }}</label>
            <input
              id="batchCode"
              :value="batch?.batch_code ?? '—'"
              type="text"
              class="w-full h-[40px] border rounded px-3 bg-gray-50 text-gray-600"
              readonly
            />
          </div>
          <div>
            <label class="block text-sm text-gray-600 mb-1" for="batchStatus">{{ t('batch.edit.status') }}</label>
            <select id="batchStatus" v-model="batchForm.status" class="w-full h-[40px] border rounded px-3 bg-white" :disabled="batchStatusLoading">
              <option value="">{{ t('common.select') }}</option>
              <option v-for="option in batchStatusOptions" :key="option.value" :value="option.value">{{ option.label }}</option>
            </select>
          </div>
          <div>
            <label class="block text-sm text-gray-600 mb-1" for="batchProductName">{{ t('batch.edit.productName') }}</label>
            <input id="batchProductName" v-model.trim="batchForm.product_name" type="text" class="w-full h-[40px] border rounded px-3" />
          </div>
          <div>
            <label class="block text-sm text-gray-600 mb-1">{{ t('batch.edit.actualYield') }}</label>
            <div class="w-full h-[40px] border rounded px-3 bg-gray-50 text-gray-700 flex items-center justify-end">
              {{ batchActualYieldText }}
            </div>
          </div>
          <div>
            <label class="block text-sm text-gray-600 mb-1">{{ t('batch.edit.actualYieldInputAt') }}</label>
            <div class="w-full h-[40px] border rounded px-3 bg-gray-50 text-gray-700 flex items-center">
              {{ batchActualYieldInputAtText }}
            </div>
          </div>
          <div>
            <label class="block text-sm text-gray-600 mb-1" for="batchPlannedStart">{{ t('batch.edit.plannedStart') }}</label>
            <AppDateTimePicker id="batchPlannedStart" v-model="batchForm.planned_start" class="w-full h-[40px] border rounded px-3" />
          </div>
          <div>
            <label class="block text-sm text-gray-600 mb-1" for="batchPlannedEnd">{{ t('batch.edit.plannedEnd') }}</label>
            <AppDateTimePicker id="batchPlannedEnd" v-model="batchForm.planned_end" class="w-full h-[40px] border rounded px-3" />
          </div>
          <div>
            <label class="block text-sm text-gray-600 mb-1" for="batchActualStart">{{ t('batch.edit.actualStart') }}</label>
            <AppDateTimePicker id="batchActualStart" v-model="batchForm.actual_start" class="w-full h-[40px] border rounded px-3" />
          </div>
          <div>
            <label class="block text-sm text-gray-600 mb-1" for="batchActualEnd">{{ t('batch.edit.actualEnd') }}</label>
            <AppDateTimePicker id="batchActualEnd" v-model="batchForm.actual_end" class="w-full h-[40px] border rounded px-3" />
          </div>
        </form>

        <hr class="my-5 border-gray-200" />

        <div class="space-y-3">
          <div v-if="attrLoading" class="text-sm text-gray-500">{{ t('common.loading') }}</div>
          <div v-else-if="attrFields.length === 0" class="text-sm text-gray-500">{{ t('batch.edit.attrEmpty') }}</div>
          <div v-else class="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-4">
            <div v-for="field in attrFields" :key="field.attr_id">
              <label class="block text-sm text-gray-600 mb-1">
                {{ attrLabel(field) }}<span v-if="field.required" class="text-red-600">*</span>
              </label>
              <template v-if="field.data_type === 'ref'">
                <select v-model="field.value" class="w-full h-[40px] border rounded px-3 bg-white">
                  <option value="">{{ t('common.select') }}</option>
                  <option v-for="opt in field.options" :key="opt.value" :value="opt.value">{{ opt.label }}</option>
                </select>
              </template>
              <template v-else-if="field.data_type === 'number'">
                <div class="flex items-center gap-2">
                  <input v-model="field.value" type="number" step="any" class="w-full h-[40px] border rounded px-3" />
                  <span v-if="field.uom_code" class="text-xs text-gray-500">{{ field.uom_code }}</span>
                </div>
              </template>
              <template v-else-if="field.data_type === 'bool'">
                <label class="inline-flex items-center gap-2 text-sm text-gray-700">
                  <input v-model="field.value" type="checkbox" class="h-4 w-4" />
                  {{ t('common.yes') }}
                </label>
              </template>
              <template v-else-if="field.data_type === 'date'">
                <AppDateTimePicker v-model="field.value" class="w-full h-[40px] border rounded px-3" />
              </template>
              <template v-else-if="field.data_type === 'timestamp'">
                <AppDateTimePicker v-model="field.value" mode="datetime" class="w-full h-[40px] border rounded px-3" />
              </template>
              <template v-else-if="field.data_type === 'json'">
                <textarea v-model.trim="field.value" rows="3" class="w-full border rounded px-3 py-2 font-mono text-xs"></textarea>
              </template>
              <template v-else>
                <input v-model.trim="field.value" type="text" class="w-full h-[40px] border rounded px-3" />
              </template>
              <p v-if="field.error" class="mt-1 text-xs text-red-600">{{ field.error }}</p>
            </div>
          </div>
        </div>

        <hr class="my-5 border-gray-200" />

        <div v-if="relationLoading" class="text-sm text-gray-500">{{ t('common.loading') }}</div>
        <div v-else>
          <div class="flex flex-col md:flex-row md:items-center md:justify-between gap-3 mb-4">
            <div>
              <h3 class="text-base font-semibold text-gray-800">{{ t('batch.relation.title') }}</h3>
              <p class="text-xs text-gray-500">{{ t('batch.relation.subtitle') }}</p>
            </div>
            <div class="flex items-center gap-2">
              <button class="px-3 py-2 rounded border hover:bg-gray-50" type="button" :disabled="relationLoading" @click="openRelationDialog()">
                {{ t('batch.relation.actions.add') }}
              </button>
            </div>
          </div>

          <div class="overflow-x-auto border border-gray-200 rounded-lg">
          <table class="min-w-full text-sm divide-y divide-gray-200">
            <thead class="bg-gray-50 text-gray-600 uppercase text-xs">
              <tr>
                <th class="px-3 py-2 text-left">{{ t('batch.relation.columns.type') }}</th>
                <th class="px-3 py-2 text-left">{{ t('batch.relation.columns.src') }}</th>
                <th class="px-3 py-2 text-left">{{ t('batch.relation.columns.dst') }}</th>
                <th class="px-3 py-2 text-right">{{ t('batch.relation.columns.quantity') }}</th>
                <th class="px-3 py-2 text-left">{{ t('batch.relation.columns.uom') }}</th>
                <th class="px-3 py-2 text-right">{{ t('batch.relation.columns.ratio') }}</th>
                <th class="px-3 py-2 text-left">{{ t('batch.relation.columns.effectiveAt') }}</th>
                <th class="px-3 py-2 text-left">{{ t('common.actions') }}</th>
              </tr>
            </thead>
            <tbody class="divide-y divide-gray-100">
              <tr v-for="relation in batchRelations" :key="relation.id" class="hover:bg-gray-50">
                <td class="px-3 py-2 text-gray-700">{{ relationTypeLabel(relation.relation_type) }}</td>
                <td class="px-3 py-2 text-gray-700">{{ batchLabel(relation.src_batch_id) }}</td>
                <td class="px-3 py-2 text-gray-700">{{ batchLabel(relation.dst_batch_id) }}</td>
                <td class="px-3 py-2 text-right text-gray-700">{{ formatNumber(relation.quantity) }}</td>
                <td class="px-3 py-2 text-gray-700">{{ uomLabel(relation.uom_id) }}</td>
                <td class="px-3 py-2 text-right text-gray-700">{{ formatNumber(relation.ratio) }}</td>
                <td class="px-3 py-2 text-gray-600">{{ formatDateTime(relation.effective_at) }}</td>
                <td class="px-3 py-2 space-x-2">
                  <button class="px-2 py-1 text-xs rounded border hover:bg-gray-100" type="button" @click="openRelationDialog(relation)">
                    {{ t('batch.relation.actions.edit') }}
                  </button>
                  <button class="px-2 py-1 text-xs rounded bg-red-600 text-white hover:bg-red-700" type="button" @click="deleteRelation(relation)">
                    {{ t('batch.relation.actions.delete') }}
                  </button>
                </td>
              </tr>
              <tr v-if="batchRelations.length === 0">
                <td class="px-3 py-6 text-center text-gray-500" colspan="8">{{ t('batch.relation.empty') }}</td>
              </tr>
            </tbody>
          </table>
          </div>
        </div>
      </section>

      <section class="bg-white rounded-xl shadow border border-gray-200 px-4 py-5">
        <header class="flex flex-col md:flex-row md:items-center md:justify-between gap-3 mb-4">
          <div>
            <h2 class="text-lg font-semibold text-gray-800">{{ isPackingPage ? t('batch.packaging.dialog.title') : t('batch.edit.fillingTitle') }}</h2>
            <p class="text-xs text-gray-500">
              {{
                isPackingPage
                  ? t('batch.packaging.dialog.batchSummary', { code: batch?.batch_code ?? '—', name: batchForm.batch_label || '—' })
                  : t('batch.edit.fillingSubtitle')
              }}
            </p>
          </div>
          <div class="flex items-center gap-2">
            <span v-if="packingNotice" class="text-xs text-green-600">{{ packingNotice }}</span>
            <button
              v-if="isPackingPage"
              class="px-3 py-2 rounded border border-gray-300 hover:bg-gray-100 disabled:opacity-50"
              type="button"
              :disabled="!batchId"
              @click="backToBatchEdit"
            >
              {{ t('batch.packaging.actions.return') }}
            </button>
            <button
              class="px-3 py-2 rounded border border-gray-300 hover:bg-gray-100 disabled:opacity-50"
              type="button"
              :disabled="!batchId"
              @click="openLotDagPage"
            >
              {{ t('batch.edit.lotDagButton') }}
            </button>
            <button class="px-3 py-2 rounded bg-blue-600 text-white hover:bg-blue-700 disabled:opacity-50" type="button" :disabled="packingDialog.loading || !batch" @click="openPackingDialog">
              {{ isPackingPage ? t('common.new') : t('batch.packaging.openDialog') }}
            </button>
          </div>
        </header>

        <div class="grid grid-cols-1 md:grid-cols-3 gap-3 text-sm text-gray-600 mb-4">
          <div class="border border-gray-200 rounded-lg p-3">
            <div class="text-xs uppercase text-gray-500">{{ t('batch.edit.fillingSummaryTotal') }}</div>
            <div class="text-base font-semibold text-gray-800">{{ packingSummaryTotalText }}</div>
          </div>
          <div class="border border-gray-200 rounded-lg p-3">
            <div class="text-xs uppercase text-gray-500">{{ t('batch.edit.fillingSummaryProcessed') }}</div>
            <div class="text-base font-semibold text-gray-800">{{ packingSummaryProcessedText }}</div>
          </div>
          <div class="border border-gray-200 rounded-lg p-3">
            <div class="text-xs uppercase text-gray-500">{{ t('batch.edit.fillingSummaryRemaining') }}</div>
            <div class="text-base font-semibold" :class="packingRemainingVolumeClass">{{ packingSummaryRemainingText }}</div>
          </div>
        </div>

        <div class="overflow-x-auto border border-gray-200 rounded-lg">
          <table class="min-w-full text-sm divide-y divide-gray-200">
            <thead class="bg-gray-50 text-gray-600 uppercase text-xs">
              <tr>
                <th class="px-3 py-2 text-left">{{ t('batch.packaging.columns.date') }}</th>
                <th class="px-3 py-2 text-left">{{ t('batch.packaging.columns.beerCategory') }}</th>
                <th class="px-3 py-2 text-left">{{ t('batch.packaging.columns.packingType') }}</th>
                <th class="px-3 py-2 text-left">{{ t('batch.packaging.columns.tankNo') }}</th>
                <th class="px-3 py-2 text-right">{{ t('batch.packaging.columns.tankFillStartVolume') }}</th>
                <th class="px-3 py-2 text-right">{{ t('batch.packaging.columns.tankFillLeftVolume') }}</th>
                <th class="px-3 py-2 text-right">{{ t('batch.packaging.columns.fillingPayoutQty') }}</th>
                <th class="px-3 py-2 text-left">{{ t('batch.packaging.columns.packageInfo') }}</th>
                <th class="px-3 py-2 text-right">{{ t('batch.packaging.columns.number') }}</th>
                <th class="px-3 py-2 text-right">{{ t('batch.packaging.columns.totalLineVolume') }}</th>
                <th class="px-3 py-2 text-right">{{ t('batch.packaging.columns.fillingRemainingQty') }}</th>
                <th class="px-3 py-2 text-right">{{ t('batch.packaging.columns.loss') }}</th>
                <th class="px-3 py-2 text-left">{{ t('batch.packaging.columns.memo') }}</th>
                <th class="px-3 py-2 text-left">{{ t('common.actions') }}</th>
              </tr>
            </thead>
            <tbody class="divide-y divide-gray-100">
              <tr
                v-for="event in packingEvents"
                :key="event.id"
                :class="[
                  'hover:bg-gray-50',
                  highlightedPackingEventId === event.id ? 'bg-emerald-50' : '',
                ]"
              >
                <td class="px-3 py-2 text-gray-600">{{ formatPackingDate(event.event_time) }}</td>
                <CompactTableCell
                  :value="formatPackingBeerCategory()"
                  text-column="beerCategory"
                  truncate
                  focusable
                />
                <td class="px-3 py-2 font-medium text-gray-800">{{ formatPackingType(event.packing_type) }}</td>
                <CompactTableCell
                  :value="formatPackingTankNo(event)"
                  text-column="tankNo"
                  truncate
                  focusable
                />
                <td class="px-3 py-2 text-right text-gray-700">{{ formatPackingTankStartVolume(event) }}</td>
                <td class="px-3 py-2 text-right text-gray-700">{{ formatPackingTankLeftVolume(event) }}</td>
                <td class="px-3 py-2 text-right text-gray-700">{{ formatPackingFillingPayout(event) }}</td>
                <CompactTableCell
                  :value="formatPackingPackageInfo(event)"
                  text-column="packageInfo"
                  truncate
                  focusable
                />
                <td class="px-3 py-2 text-right text-gray-700">{{ formatPackingNumber(event) }}</td>
                <td class="px-3 py-2 text-right text-gray-700">{{ formatPackingTotalLineVolume(event) }}</td>
                <td class="px-3 py-2 text-right text-gray-700">{{ formatPackingFillingRemaining(event) }}</td>
                <td class="px-3 py-2 text-right text-gray-700">{{ formatPackingLoss(event) }}</td>
                <CompactTableCell
                  :value="event.memo"
                  text-column="notes"
                  truncate
                  focusable
                />
                <td class="px-3 py-2 space-x-2">
                  <button
                    class="px-2 py-1 text-xs rounded border hover:bg-gray-100"
                    type="button"
                    @click="openPackingEdit(event)"
                  >
                    {{ canEditPackingEvent(event) ? t('batch.packaging.actions.edit') : t('batch.packaging.actions.view') }}
                  </button>
                  <button
                    v-if="event.packing_type !== 'unpack'"
                    class="px-2 py-1 text-xs rounded bg-red-600 text-white hover:bg-red-700"
                    type="button"
                    @click="deletePackingEvent(event)"
                  >
                    {{ t('batch.packaging.actions.delete') }}
                  </button>
                </td>
              </tr>
              <tr v-if="packingEvents.length === 0">
                <td class="px-3 py-6 text-center text-gray-500" colspan="14">{{ t('batch.packaging.noData') }}</td>
              </tr>
            </tbody>
          </table>
        </div>
      </section>
    </div>

    <div
      v-if="packingDialog.open && packingDialog.form"
      :class="isPackingPage ? 'mt-4' : 'fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4'"
    >
      <div :class="isPackingPage ? 'w-full bg-white rounded-xl shadow border border-gray-200' : 'w-full max-w-4xl bg-white rounded-xl shadow-lg border border-gray-200'">
        <header class="flex items-start justify-between px-4 py-3 border-b gap-4">
          <div>
            <h3 class="text-lg font-semibold text-gray-800">{{ t('batch.packaging.dialog.title') }}</h3>
            <p class="text-xs text-gray-500">
              {{ t('batch.packaging.dialog.batchSummary', { code: batch?.batch_code ?? '—', name: batchForm.batch_label || '—' }) }}
            </p>
          </div>
          <button class="text-sm px-2 py-1 rounded border hover:bg-gray-100" type="button" @click="closePackingDialog">
            {{ t('common.close') }}
          </button>
        </header>
        <div class="p-4 space-y-4">
          <div v-if="packingDialog.globalError" class="text-sm text-red-600">{{ packingDialog.globalError }}</div>
          <fieldset :disabled="packingDialog.readOnly" class="space-y-4">
          <div class="border border-gray-200 rounded-lg p-3 space-y-3">
            <h4 class="text-sm font-semibold text-gray-700">{{ t('batch.packaging.dialog.summaryTitle') }}</h4>
            <div class="grid grid-cols-1 md:grid-cols-3 gap-3 text-sm text-gray-600">
              <div class="space-y-1">
                <div class="text-xs uppercase text-gray-500">{{ t('batch.packaging.dialog.summaryTotal') }}</div>
                <div class="text-base font-semibold text-gray-800">{{ packingSummaryTotalText }}</div>
              </div>
              <div class="space-y-1">
                <div class="text-xs uppercase text-gray-500">{{ t('batch.packaging.dialog.summaryProcessed') }}</div>
                <div class="text-base font-semibold text-gray-800">{{ packingSummaryProcessedText }}</div>
              </div>
              <div class="space-y-1">
                <div class="text-xs uppercase text-gray-500">{{ t('batch.packaging.dialog.summaryRemaining') }}</div>
                <div class="text-base font-semibold" :class="packingRemainingVolumeClass">
                  {{ packingSummaryRemainingText }}
                </div>
              </div>
            </div>
            <p class="text-xs text-gray-500">{{ t('batch.packaging.dialog.summaryHint') }}</p>
          </div>
          <div class="space-y-3">
            <div>
              <p class="text-xs uppercase text-gray-500 mb-2">{{ t('batch.packaging.dialog.packingType') }}</p>
              <div class="grid grid-cols-1 sm:grid-cols-5 gap-2">
                <button
                  v-for="option in packingTypeButtonOptions"
                  :key="option.value"
                  class="px-3 py-2 rounded border text-sm"
                  :class="packingDialog.form?.packing_type === option.value ? 'border-blue-600 bg-blue-50 text-blue-700' : 'border-gray-200 text-gray-600 hover:bg-gray-50'"
                  type="button"
                  :disabled="packingDialog.readOnly"
                  @click="selectPackingType(option.value)"
                >
                  {{ option.label }}
                </button>
              </div>
              <p v-if="packingDialog.errors.packing_type" class="mt-1 text-xs text-red-600">{{ packingDialog.errors.packing_type }}</p>
            </div>
            <div class="grid grid-cols-1 md:grid-cols-2 gap-3">
              <div>
                <label class="block text-sm text-gray-600 mb-1" for="packingEventTime">{{ t('batch.packaging.dialog.eventTime') }}</label>
                <AppDateTimePicker id="packingEventTime" v-model="packingDialog.form.event_time" class="w-full h-[40px] border rounded px-3" />
                <p v-if="packingDialog.errors.event_time" class="mt-1 text-xs text-red-600">{{ packingDialog.errors.event_time }}</p>
              </div>
              <div>
                <label class="block text-sm text-gray-600 mb-1" for="packingMemo">{{ t('batch.packaging.dialog.memo') }}</label>
                <input id="packingMemo" v-model.trim="packingDialog.form.memo" type="text" class="w-full h-[40px] border rounded px-3" />
              </div>
            </div>
          </div>

          <div v-if="showPackingVolumeSection" class="border border-gray-200 rounded-lg p-3 space-y-3">
            <h4 class="text-sm font-semibold text-gray-700">{{ t('batch.packaging.dialog.volumeSection') }}</h4>
            <div class="grid grid-cols-1 gap-3" :class="showVolumeTankField ? 'md:grid-cols-4' : 'md:grid-cols-3'">
              <div v-if="showVolumeTankField">
                <label class="block text-sm text-gray-600 mb-1" for="packingVolumeTank">{{ t('batch.packaging.dialog.volumeTank') }}</label>
                <select id="packingVolumeTank" v-model="packingDialog.form.tank_id" class="w-full h-[40px] border rounded px-3 bg-white">
                  <option value="">{{ t('common.select') }}</option>
                  <option v-for="option in tankOptions" :key="option.value" :value="option.value">{{ option.label }}</option>
                </select>
                <p v-if="packingDialog.errors.tank_id" class="mt-1 text-xs text-red-600">{{ packingDialog.errors.tank_id }}</p>
              </div>
              <div>
                <div class="mb-1 flex items-center justify-between gap-2">
                  <label class="block text-sm text-gray-600" for="packingVolumeQty">{{ t('batch.packaging.dialog.volumeQty') }}</label>
                  <button
                    v-if="showDisposeVolumeAutoFill"
                    class="text-xs px-2 py-1 rounded border border-gray-300 hover:bg-gray-100"
                    type="button"
                    @click="autoFillDisposeVolumeQty"
                  >
                    {{ t('batch.packaging.dialog.volumeAutoFill') }}
                  </button>
                </div>
                <input id="packingVolumeQty" v-model="packingDialog.form.volume_qty" type="number" min="0" step="0.001" class="w-full h-[40px] border rounded px-3 text-right" />
                <p v-if="packingDialog.errors.volume_qty" class="mt-1 text-xs text-red-600">{{ packingDialog.errors.volume_qty }}</p>
              </div>
              <div>
                <label class="block text-sm text-gray-600 mb-1" for="packingVolumeUom">{{ t('batch.packaging.dialog.volumeUom') }}</label>
                <select id="packingVolumeUom" v-model="packingDialog.form.volume_uom" class="w-full h-[40px] border rounded px-3 bg-white">
                  <option value="">{{ t('common.select') }}</option>
                  <option v-for="option in volumeUomOptions" :key="option.value" :value="option.value">{{ option.label }}</option>
                </select>
                <p v-if="packingDialog.errors.volume_uom" class="mt-1 text-xs text-red-600">{{ packingDialog.errors.volume_uom }}</p>
              </div>
              <div v-if="showPackingReason" class="md:col-span-2">
                <label class="block text-sm text-gray-600 mb-1" for="packingReason">{{ t('batch.packaging.dialog.reason') }}</label>
                <input id="packingReason" v-model.trim="packingDialog.form.reason" type="text" class="w-full h-[40px] border rounded px-3" />
              </div>
            </div>
          </div>

          <div v-if="showPackingFillingSection" class="border border-gray-200 rounded-lg p-3 space-y-3">
            <div class="flex items-center justify-between">
              <h4 class="text-sm font-semibold text-gray-700">{{ t('batch.packaging.dialog.fillingSection') }}</h4>
            </div>
            <div class="grid grid-cols-1 md:grid-cols-4 gap-3">
              <div class="md:col-span-4">
                <label class="block text-sm text-gray-600 mb-1">{{ t('batch.packaging.dialog.tankLossCalcMode') }}</label>
                <div class="inline-flex rounded border border-gray-300 bg-white p-1">
                  <label
                    v-for="option in tankLossCalcModeOptions"
                    :key="option.value"
                    class="inline-flex cursor-pointer items-center gap-2 rounded px-3 py-1.5 text-sm"
                    :class="packingDialog.form.tank_loss_calc_mode === option.value ? 'bg-blue-600 text-white' : 'text-gray-700 hover:bg-gray-50'"
                  >
                    <input
                      :checked="packingDialog.form.tank_loss_calc_mode === option.value"
                      type="radio"
                      class="sr-only"
                      :value="option.value"
                      @change="selectTankLossCalcMode(option.value)"
                    />
                    {{ option.label }}
                  </label>
                </div>
              </div>
              <div class="md:col-span-4 md:max-w-sm">
                <label class="block text-sm text-gray-600 mb-1" for="tankNo">{{ t('batch.packaging.dialog.tankNo') }}</label>
                <select id="tankNo" v-model="packingDialog.form.tank_id" class="w-full h-[36px] border rounded px-2 bg-white">
                  <option value="">{{ t('common.select') }}</option>
                  <option v-for="option in tankOptions" :key="option.value" :value="option.value">{{ option.label }}</option>
                </select>
                <p v-if="packingDialog.errors.tank_id" class="mt-1 text-xs text-red-600">{{ packingDialog.errors.tank_id }}</p>
              </div>
              <div>
                <label class="block text-sm text-gray-600 mb-1" for="tankFillStartDepth">{{ t('batch.packaging.dialog.tankFillStartDepth') }}</label>
                <input id="tankFillStartDepth" v-model="packingDialog.form.tank_fill_start_depth" type="number" min="0" step="0.001" class="w-full h-[36px] border rounded px-2 text-right" />
                <p v-if="packingDialog.errors.tank_fill_start_depth" class="mt-1 text-xs text-red-600">{{ packingDialog.errors.tank_fill_start_depth }}</p>
              </div>
              <div>
                <label class="block text-sm text-gray-600 mb-1" for="tankFillStart">{{ t('batch.packaging.dialog.tankFillStart') }}</label>
                <input id="tankFillStart" v-model="packingDialog.form.tank_fill_start_volume" type="number" step="0.001" class="w-full h-[36px] border rounded px-2 text-right" />
                <p v-if="packingDialog.errors.tank_fill_start_volume" class="mt-1 text-xs text-red-600">{{ packingDialog.errors.tank_fill_start_volume }}</p>
              </div>
              <div>
                <label class="block text-sm text-gray-600 mb-1" for="tankFillLeftDepth">{{ t('batch.packaging.dialog.tankFillLeftDepth') }}</label>
                <input id="tankFillLeftDepth" v-model="packingDialog.form.tank_fill_left_depth" type="number" min="0" step="0.001" class="w-full h-[36px] border rounded px-2 text-right disabled:bg-gray-50 disabled:text-gray-500" :disabled="packingDialog.form.tank_loss_calc_mode === 'ignore_loss'" />
                <p v-if="packingDialog.errors.tank_fill_left_depth" class="mt-1 text-xs text-red-600">{{ packingDialog.errors.tank_fill_left_depth }}</p>
              </div>
              <div>
                <label class="block text-sm text-gray-600 mb-1" for="tankLeft">{{ t('batch.packaging.dialog.tankLeft') }}</label>
                <input id="tankLeft" v-model="packingDialog.form.tank_left_volume" type="number" step="0.001" class="w-full h-[36px] border rounded px-2 text-right" :class="packingDialog.form.tank_loss_calc_mode === 'ignore_loss' ? 'bg-gray-50 text-gray-600' : ''" :readonly="packingDialog.form.tank_loss_calc_mode === 'ignore_loss'" />
                <p v-if="packingDialog.errors.tank_left_volume" class="mt-1 text-xs text-red-600">{{ packingDialog.errors.tank_left_volume }}</p>
              </div>
              <div>
                <label class="block text-sm text-gray-600 mb-1" for="sampleVolume">{{ t('batch.packaging.dialog.sampleVolume') }}</label>
                <input id="sampleVolume" v-model="packingDialog.form.sample_volume" type="number" min="0" step="0.001" class="w-full h-[36px] border rounded px-2 text-right" />
                <p v-if="packingDialog.errors.sample_volume" class="mt-1 text-xs text-red-600">{{ packingDialog.errors.sample_volume }}</p>
              </div>
              <div>
                <label class="block text-sm text-gray-600 mb-1">{{ t('batch.packaging.dialog.tankLoss') }}</label>
                <input :value="tankLossVolumeText" type="text" class="w-full h-[36px] border rounded px-2 text-right bg-gray-50 text-gray-600" readonly />
              </div>
            </div>
            <hr class="border-gray-200" />
            <div v-if="packingDialog.errors.filling_lines" class="text-xs text-red-600">{{ packingDialog.errors.filling_lines }}</div>
            <div class="flex flex-col gap-2 md:flex-row md:items-center md:justify-between">
              <div class="flex min-w-0 flex-wrap items-center gap-2">
                <span class="text-xs font-medium uppercase tracking-wide text-gray-500">
                  {{ t('batch.packaging.dialog.favoritePackages.label') }}
                </span>
                <button
                  v-for="option in favoritePackageShortcutOptions"
                  :key="option.value"
                  class="max-w-[12rem] truncate rounded-md border border-gray-200 bg-white px-2.5 py-1.5 text-xs font-medium text-gray-700 hover:bg-gray-50 disabled:cursor-not-allowed disabled:opacity-50"
                  type="button"
                  :disabled="packingDialog.readOnly || packingDialog.loading"
                  :title="option.label"
                  @click="addFillingLine(option.value, { focusQty: true })"
                >
                  {{ option.label }}
                </button>
                <span v-if="favoritePackageShortcutOptions.length === 0" class="text-xs text-gray-400">
                  {{ t('batch.packaging.dialog.favoritePackages.empty') }}
                </span>
              </div>
              <button
                class="inline-flex items-center gap-2 rounded bg-blue-600 px-4 py-2 text-sm font-semibold text-white shadow-sm hover:bg-blue-700 focus:outline-none focus:ring-2 focus:ring-blue-500 focus:ring-offset-2"
                type="button"
                :disabled="packingDialog.readOnly || packingDialog.loading"
                @click="addFillingLine()"
              >
                <span aria-hidden="true" class="text-base leading-none">+</span>
                {{ t('batch.packaging.dialog.addFilling') }}
              </button>
            </div>
            <div class="overflow-x-auto border border-gray-200 rounded-lg">
              <table class="min-w-full text-sm divide-y divide-gray-200">
                <thead class="bg-gray-50 text-gray-600 uppercase text-xs">
                  <tr>
                    <th class="px-3 py-2 text-left">{{ t('batch.packaging.dialog.fillingTable.packageType') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.packaging.dialog.fillingTable.lotCode') }}</th>
                    <th class="px-3 py-2 text-right">{{ t('batch.packaging.dialog.fillingTable.containerCount') }}</th>
                    <th class="px-3 py-2 text-right">{{ t('batch.packaging.dialog.fillingTable.capacityReference') }}</th>
                    <th class="px-3 py-2 text-right">{{ t('batch.packaging.dialog.fillingTable.totalVolume') }}</th>
                    <th class="px-3 py-2 text-center">{{ t('batch.packaging.dialog.fillingTable.sampleFlg') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('common.actions') }}</th>
                  </tr>
                </thead>
                <tbody class="divide-y divide-gray-100">
                  <tr v-for="(line, index) in packingDialog.form.filling_lines" :key="line.id">
                    <td class="px-3 py-2">
                      <div class="flex items-center gap-2">
                        <select v-model="line.package_type_id" class="h-[36px] min-w-[12rem] flex-1 rounded border bg-white px-2">
                          <option value="">{{ t('common.select') }}</option>
                          <option v-for="option in packageCategoryOptions" :key="option.value" :value="option.value">{{ option.label }}</option>
                        </select>
                        <button
                          class="inline-flex h-9 w-9 shrink-0 items-center justify-center rounded border border-gray-200 text-gray-300 hover:bg-gray-50 disabled:cursor-not-allowed disabled:opacity-40"
                          type="button"
                          :disabled="!line.package_type_id || packingDialog.readOnly || packingDialog.loading"
                          :title="isFavoritePackageType(line.package_type_id) ? t('batch.packaging.dialog.favoritePackages.remove') : t('batch.packaging.dialog.favoritePackages.add')"
                          :aria-label="isFavoritePackageType(line.package_type_id) ? t('batch.packaging.dialog.favoritePackages.remove') : t('batch.packaging.dialog.favoritePackages.add')"
                          @click="toggleFavoritePackageType(line.package_type_id)"
                        >
                          <StaredIcon
                            class="h-4 w-4"
                            :class="isFavoritePackageType(line.package_type_id) ? 'text-amber-500' : 'text-gray-300'"
                          />
                        </button>
                      </div>
                    </td>
                    <td class="px-3 py-2">
                      <input v-model.trim="line.lot_code" type="text" class="w-full h-[36px] border rounded px-2" />
                    </td>
                    <td class="px-3 py-2 text-right">
                      <input
                        :ref="(el) => setFillingQtyInputRef(el, line.id)"
                        v-model="line.qty"
                        type="number"
                        min="1"
                        step="1"
                        class="w-full h-[36px] border rounded px-2 text-right"
                      />
                    </td>
                    <td class="px-3 py-2 text-right text-gray-600">
                      <div>{{ formatFillingUnitVolume(line.package_type_id) }}</div>
                      <div v-if="formatFillingLineAverageVolume(line)" class="mt-1 text-xs text-gray-500">
                        {{ t('batch.packaging.dialog.fillingTable.averageVolume', { volume: formatFillingLineAverageVolume(line) }) }}
                      </div>
                    </td>
                    <td class="px-3 py-2 text-right">
                      <div
                        v-if="isPackageVolumeFixed(line.package_type_id)"
                        class="min-h-[36px] rounded border border-gray-200 bg-gray-50 px-2 py-2 text-right text-gray-600"
                      >
                        {{ formatFillingLineTotal(line) }}
                      </div>
                      <input
                        v-else
                        v-model="line.volume"
                        type="number"
                        min="0"
                        step="0.001"
                        class="w-full h-[36px] border rounded px-2 text-right"
                      />
                      <p v-if="isFillingLineCapacityExceeded(line)" class="mt-1 text-xs text-amber-600">
                        {{ t('batch.packaging.dialog.fillingTable.capacityWarning') }}
                      </p>
                    </td>
                    <td class="px-3 py-2 text-center">
                      <input v-model="line.sample_flg" type="checkbox" class="h-4 w-4" />
                    </td>
                    <td class="px-3 py-2">
                      <button class="text-xs px-2 py-1 rounded border border-gray-300 hover:bg-gray-100" type="button" @click="removeFillingLine(index)">
                        {{ t('batch.packaging.actions.delete') }}
                      </button>
                    </td>
                  </tr>
                  <tr v-if="packingDialog.form.filling_lines.length === 0">
                    <td class="px-3 py-4 text-center text-gray-500" colspan="7">{{ t('batch.packaging.dialog.noFillingLines') }}</td>
                  </tr>
                </tbody>
              </table>
            </div>
            <div class="grid grid-cols-1 md:grid-cols-2 gap-3 text-sm text-gray-600">
              <div>{{ t('batch.packaging.dialog.fillingTotals.units', { count: packingFillingTotals.totalUnits }) }}</div>
              <div>{{ t('batch.packaging.dialog.fillingTotals.volume', { volume: formatVolumeValue(packingFillingTotals.totalVolume) }) }}</div>
            </div>
          </div>

          <div v-if="showPackingMovementSection" class="border border-gray-200 rounded-lg p-3 space-y-3">
            <h4 class="text-sm font-semibold text-gray-700">{{ t('batch.packaging.dialog.movementSection') }}</h4>
            <div class="grid grid-cols-1 md:grid-cols-3 gap-3">
              <div class="md:col-span-2">
                <label class="block text-sm text-gray-600 mb-1" for="packingMovementSite">{{ t('batch.packaging.dialog.movementSite') }}</label>
                <select id="packingMovementSite" v-model="packingDialog.form.movement_site_id" class="w-full h-[40px] border rounded px-3 bg-white">
                  <option value="">{{ t('common.select') }}</option>
                  <option v-for="option in movementSiteOptions" :key="option.value" :value="option.value">{{ option.label }}</option>
                </select>
                <p v-if="packingDialog.errors.movement_site_id" class="mt-1 text-xs text-red-600">{{ packingDialog.errors.movement_site_id }}</p>
              </div>
              <div>
                <label class="block text-sm text-gray-600 mb-1" for="packingMovementQty">{{ t('batch.packaging.dialog.movementQty') }}</label>
                <input id="packingMovementQty" v-model="packingDialog.form.movement_qty" type="number" min="0" step="0.001" class="w-full h-[40px] border rounded px-3 text-right" @input="markMovementQtyTouched" />
                <p v-if="packingDialog.errors.movement_qty" class="mt-1 text-xs text-red-600">{{ packingDialog.errors.movement_qty }}</p>
              </div>
            </div>
            <div>
              <label class="block text-sm text-gray-600 mb-1" for="packingMovementMemo">{{ t('batch.packaging.dialog.movementMemo') }}</label>
              <input id="packingMovementMemo" v-model.trim="packingDialog.form.movement_memo" type="text" class="w-full h-[40px] border rounded px-3" />
            </div>
          </div>

          <div class="border border-gray-200 rounded-lg p-3 space-y-2">
            <h4 class="text-sm font-semibold text-gray-700">{{ t('batch.packaging.dialog.reviewTitle') }}</h4>
            <div class="grid grid-cols-1 md:grid-cols-2 gap-2 text-sm text-gray-600">
              <div>{{ t('batch.packaging.dialog.reviewType') }}: <span class="text-gray-800">{{ formatPackingType(packingDialog.form.packing_type) }}</span></div>
              <div>{{ t('batch.packaging.dialog.reviewVolume') }}: <span class="text-gray-800">{{ reviewVolumeText }}</span></div>
              <div>{{ t('batch.packaging.dialog.reviewMovement') }}: <span class="text-gray-800">{{ reviewMovementText }}</span></div>
              <div>{{ t('batch.packaging.dialog.reviewFilling') }}: <span class="text-gray-800">{{ reviewFillingText }}</span></div>
            </div>
            <p v-if="packingMismatchWarning" class="text-xs text-amber-600">{{ packingMismatchWarning }}</p>
          </div>
          </fieldset>
        </div>
        <footer class="flex items-center justify-end gap-2 px-4 py-3 border-t">
          <button class="px-3 py-2 rounded border border-gray-300 hover:bg-gray-100" type="button" :disabled="packingDialog.loading" @click="closePackingDialog">
            {{ packingDialog.readOnly ? t('common.close') : t('batch.packaging.dialog.cancel') }}
          </button>
          <button v-if="!packingDialog.readOnly" class="px-3 py-2 rounded bg-blue-600 text-white hover:bg-blue-700 disabled:opacity-50" type="button" :disabled="packingDialog.loading" @click="savePackingEvent(false)">
            {{ packingDialog.loading ? t('common.saving') : t('batch.packaging.dialog.save') }}
          </button>
        </footer>
      </div>
    </div>

    <div v-if="relationDialog.open" class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4">
      <div class="w-full max-w-3xl bg-white rounded-xl shadow-lg border border-gray-200">
        <header class="flex items-start justify-between px-4 py-3 border-b gap-4">
          <div>
            <h3 class="text-lg font-semibold text-gray-800">{{ relationDialog.editing ? t('batch.relation.dialog.editTitle') : t('batch.relation.dialog.title') }}</h3>
            <p class="text-xs text-gray-500">{{ t('batch.relation.dialog.subtitle') }}</p>
          </div>
          <button class="text-sm px-2 py-1 rounded border hover:bg-gray-100" type="button" @click="closeRelationDialog">
            {{ t('common.close') }}
          </button>
        </header>
        <div class="p-4 space-y-4">
          <div v-if="relationDialog.globalError" class="text-sm text-red-600">{{ relationDialog.globalError }}</div>
          <div class="grid grid-cols-1 md:grid-cols-2 gap-3">
            <div>
              <label class="block text-sm text-gray-600 mb-1">{{ t('batch.relation.fields.type') }}</label>
              <select v-model="relationDialog.form.relation_type" class="w-full h-[40px] border rounded px-3 bg-white">
                <option value="">{{ t('common.select') }}</option>
                <option v-for="option in relationTypeOptions" :key="option.value" :value="option.value">{{ option.label }}</option>
              </select>
              <p v-if="relationDialog.errors.relation_type" class="mt-1 text-xs text-red-600">{{ relationDialog.errors.relation_type }}</p>
            </div>
            <div>
              <label class="block text-sm text-gray-600 mb-1">{{ t('batch.relation.fields.effectiveAt') }}</label>
              <AppDateTimePicker v-model="relationDialog.form.effective_at" mode="datetime" class="w-full h-[40px] border rounded px-3" />
              <p v-if="relationDialog.errors.effective_at" class="mt-1 text-xs text-red-600">{{ relationDialog.errors.effective_at }}</p>
            </div>
            <div>
              <label class="block text-sm text-gray-600 mb-1">{{ t('batch.relation.fields.src') }}</label>
              <select v-model="relationDialog.form.src_batch_id" class="w-full h-[40px] border rounded px-3 bg-white">
                <option value="">{{ t('common.select') }}</option>
                <option v-for="option in batchAllOptions" :key="option.value" :value="option.value">{{ option.label }}</option>
              </select>
              <p v-if="relationDialog.errors.src_batch_id" class="mt-1 text-xs text-red-600">{{ relationDialog.errors.src_batch_id }}</p>
            </div>
            <div>
              <label class="block text-sm text-gray-600 mb-1">{{ t('batch.relation.fields.dst') }}</label>
              <select v-model="relationDialog.form.dst_batch_id" class="w-full h-[40px] border rounded px-3 bg-white">
                <option value="">{{ t('common.select') }}</option>
                <option v-for="option in batchAllOptions" :key="option.value" :value="option.value">{{ option.label }}</option>
              </select>
              <p v-if="relationDialog.errors.dst_batch_id" class="mt-1 text-xs text-red-600">{{ relationDialog.errors.dst_batch_id }}</p>
            </div>
            <div>
              <label class="block text-sm text-gray-600 mb-1">{{ t('batch.relation.fields.quantity') }}</label>
              <input v-model="relationDialog.form.quantity" type="number" step="0.000001" class="w-full h-[40px] border rounded px-3 text-right" />
              <p v-if="relationDialog.errors.quantity" class="mt-1 text-xs text-red-600">{{ relationDialog.errors.quantity }}</p>
            </div>
            <div>
              <label class="block text-sm text-gray-600 mb-1">{{ t('batch.relation.fields.uom') }}</label>
              <select v-model="relationDialog.form.uom_id" class="w-full h-[40px] border rounded px-3 bg-white">
                <option value="">{{ t('common.select') }}</option>
                <option v-for="option in uomOptions" :key="option.value" :value="option.value">{{ option.label }}</option>
              </select>
              <p v-if="relationDialog.errors.uom_id" class="mt-1 text-xs text-red-600">{{ relationDialog.errors.uom_id }}</p>
            </div>
            <div>
              <label class="block text-sm text-gray-600 mb-1">{{ t('batch.relation.fields.ratio') }}</label>
              <input v-model="relationDialog.form.ratio" type="number" step="0.000001" class="w-full h-[40px] border rounded px-3 text-right" />
            </div>
          </div>
        </div>
        <footer class="flex items-center justify-end gap-2 px-4 py-3 border-t">
          <button class="px-3 py-2 rounded border border-gray-300 hover:bg-gray-100" type="button" :disabled="relationDialog.loading" @click="closeRelationDialog">
            {{ t('common.cancel') }}
          </button>
          <button class="px-3 py-2 rounded bg-blue-600 text-white hover:bg-blue-700 disabled:opacity-50" type="button" :disabled="relationDialog.loading" @click="saveRelation">
            {{ relationDialog.loading ? t('common.saving') : t('common.save') }}
          </button>
        </footer>
      </div>
    </div>

    <div v-if="actualYieldDialog.open" class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4">
      <div class="w-full max-w-2xl bg-white rounded-xl shadow-lg border border-gray-200">
        <header class="flex items-start justify-between px-4 py-3 border-b gap-4">
          <div>
            <h3 class="text-lg font-semibold text-gray-800">{{ t('batch.edit.actualYieldDialogTitle') }}</h3>
            <p class="text-xs text-gray-500">{{ t('batch.edit.actualYieldDialogSubtitle') }}</p>
          </div>
          <button class="text-sm px-2 py-1 rounded border hover:bg-gray-100 disabled:opacity-50" type="button" :disabled="actualYieldDialog.loading" @click="closeActualYieldDialog">
            {{ t('common.close') }}
          </button>
        </header>
        <div class="p-4 space-y-4">
          <div v-if="actualYieldDialog.globalError" class="text-sm text-red-600">{{ actualYieldDialog.globalError }}</div>
          <div class="grid grid-cols-1 md:grid-cols-2 gap-3">
            <div>
              <label class="block text-sm text-gray-600 mb-1" for="actualYieldDialogInputDate">{{ t('batch.edit.actualYieldInputAt') }}</label>
              <AppDateTimePicker id="actualYieldDialogInputDate" v-model="actualYieldDialog.form.actual_input_date" class="w-full h-[40px] border rounded px-3" />
              <p v-if="actualYieldDialog.errors.actual_input_date" class="mt-1 text-xs text-red-600">{{ actualYieldDialog.errors.actual_input_date }}</p>
            </div>
            <div>
              <label class="block text-sm text-gray-600 mb-1" for="actualYieldDialogQty">{{ t('batch.edit.actualYield') }}</label>
              <input id="actualYieldDialogQty" v-model="actualYieldDialog.form.actual_yield" type="number" min="0" step="0.000001" class="w-full h-[40px] border rounded px-3 text-right" />
              <p v-if="actualYieldDialog.errors.actual_yield" class="mt-1 text-xs text-red-600">{{ actualYieldDialog.errors.actual_yield }}</p>
            </div>
            <div>
              <label class="block text-sm text-gray-600 mb-1" for="actualYieldDialogUom">{{ t('batch.edit.actualYieldUom') }}</label>
              <select id="actualYieldDialogUom" v-model="actualYieldDialog.form.actual_yield_uom" class="w-full h-[40px] border rounded px-3 bg-white">
                <option value="">{{ t('common.select') }}</option>
                <option v-for="option in volumeUomOptions" :key="option.value" :value="option.value">{{ option.label }}</option>
              </select>
              <p v-if="actualYieldDialog.errors.actual_yield_uom" class="mt-1 text-xs text-red-600">{{ actualYieldDialog.errors.actual_yield_uom }}</p>
            </div>
            <div>
              <label class="block text-sm text-gray-600 mb-1" for="actualYieldDialogSite">{{ t('batch.edit.actualYieldSite') }}</label>
              <select id="actualYieldDialogSite" v-model="actualYieldDialog.form.site_id" class="w-full h-[40px] border rounded px-3 bg-white">
                <option value="">{{ t('common.select') }}</option>
                <option v-for="option in allSiteOptions" :key="option.value" :value="option.value">{{ option.label }}</option>
              </select>
              <p v-if="actualYieldDialog.errors.site_id" class="mt-1 text-xs text-red-600">{{ actualYieldDialog.errors.site_id }}</p>
            </div>
          </div>
        </div>
        <footer class="flex items-center justify-end gap-2 px-4 py-3 border-t">
          <button class="px-3 py-2 rounded border border-gray-300 hover:bg-gray-100 disabled:opacity-50" type="button" :disabled="actualYieldDialog.loading" @click="closeActualYieldDialog">
            {{ t('common.cancel') }}
          </button>
          <button class="px-3 py-2 rounded bg-blue-600 text-white hover:bg-blue-700 disabled:opacity-50" type="button" :disabled="actualYieldDialog.loading" @click="saveActualYieldDialog">
            {{ actualYieldDialog.loading ? t('common.saving') : t('common.save') }}
          </button>
        </footer>
      </div>
    </div>

    <ConfirmActionDialog
      :open="confirmDialog.open"
      :title="confirmDialog.title"
      :message="confirmDialog.message"
      :confirm-label="confirmDialog.confirmLabel"
      :cancel-label="confirmDialog.cancelLabel"
      :tone="confirmDialog.tone"
      @cancel="cancelConfirmation"
      @confirm="acceptConfirmation"
    />

    <BatchLotDagDialog
      :open="lotDagDialog.open"
      :batch-id="lotDagDialog.batchId"
      @close="closeLotDagDialog"
    />
  </AdminLayout>
</template>

<script setup lang="ts">
/* eslint-disable @typescript-eslint/no-explicit-any */
import { computed, nextTick, onBeforeUnmount, onMounted, reactive, ref, watch, type ComponentPublicInstance } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRoute, useRouter } from 'vue-router'
import AppDateTimePicker from '@/components/common/AppDateTimePicker.vue'
import CompactTableCell from '@/components/common/CompactTableCell.vue'
import ConfirmActionDialog from '@/components/common/ConfirmActionDialog.vue'
import BatchLotDagDialog from '@/components/batch/BatchLotDagDialog.vue'
import AdminLayout from '@/components/layout/AdminLayout.vue'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import { StaredIcon } from '@/icons'
import { useConfirmDialog } from '@/composables/useConfirmDialog'
import {
  fillingUnitsFromEvent,
  litersToMilliliters,
  millilitersToLiters,
  normalizeTankLossCalcMode,
  packingFillingPayoutFromEvent as derivePackingFillingPayoutFromEvent,
  packingFillingRemainingFromEvent as derivePackingFillingRemainingFromEvent,
  packingLossFromEvent as derivePackingLossFromEvent,
  packingTotalLineVolumeFromEvent as derivePackingTotalLineVolumeFromEvent,
  processedFillingVolumeFromEvent,
  type TankLossCalcMode,
} from '@/lib/batchFilling'
import {
  buildAlcoholTypeLabelMap,
  loadAlcoholTypeReferenceData,
  resolveAlcoholTypeLabel,
} from '@/lib/alcoholTypeRegistry'
import {
  normalizeBatchAttrDataType,
  validateBatchAttrField,
} from '@/lib/batchAttrValidation'
import {
  dateOnlyToUtcStartOfDayIso,
  formatDateOnly,
  normalizeDateOnly,
} from '@/lib/dateOnly'
import {
  normalizeJstDateOnly,
  parseJstDateTimeInputToIso,
} from '@/lib/jstDateTime'
import { formatRpcErrorMessage, toRpcUserError } from '@/lib/rpcErrors'
import { supabase } from '@/lib/supabase'
import { VOLUME_DISPLAY_DECIMALS, formatVolume, formatVolumeNumber } from '@/lib/volumeFormat'
import { toast } from 'vue3-toastify'
import 'vue3-toastify/dist/index.css'

const route = useRoute()
const router = useRouter()
const { t, locale } = useI18n()
const { confirmDialog, requestConfirmation, cancelConfirmation, acceptConfirmation } = useConfirmDialog()

const batchId = computed(() => route.params.batchId as string | undefined)
const isPackingPage = computed(() => route.name === 'batchPacking')
const pageTitle = computed(() => (isPackingPage.value ? t('batch.packaging.dialog.title') : t('batch.edit.title')))
const ZERO_UUID = '00000000-0000-0000-0000-000000000000'
const PACKING_META_KEY = 'batch_packing'
const PACKING_FAVORITE_PACKAGES_META_KEY = 'favorite_package_types'
const FAVORITE_PACKAGE_SHORTCUT_LIMIT = 6
const DEFAULT_FILLING_TANK_LOSS_CALC_MODE: TankLossCalcMode = 'calculate_loss'

const tenantId = ref<string | null>(null)
const userId = ref<string | null>(null)
const batch = ref<any>(null)
const loadingBatch = ref(false)
const savingBatch = ref(false)
const lotDagDialog = reactive({
  open: false,
  batchId: null as string | null,
})

const batchForm = reactive({
  batch_label: '',
  status: '',
  product_name: '',
  actual_yield: '',
  actual_yield_uom: '',
  planned_start: '',
  planned_end: '',
  actual_start: '',
  actual_end: '',
  related_batch_id: '',
})

type AttrRuleRow = {
  attr_id: number
  required: boolean
  sort_order: number | null
  is_active: boolean
  attr_def?: {
    attr_id: number
    code: string
    name: string
    name_i18n: Record<string, string> | null
    data_type: string
    required: boolean
    uom_id: string | null
    num_min: number | null
    num_max: number | null
    text_regex: string | null
    allowed_values: unknown | null
    ref_kind: string | null
    ref_domain: string | null
  } | null
}

type AttrField = {
  attr_id: number
  code: string
  name: string
  name_i18n: Record<string, string> | null
  data_type: string
  required: boolean
  uom_id: string | null
  uom_code: string | null
  num_min: number | null
  num_max: number | null
  text_regex: string | null
  allowed_values: unknown | null
  ref_kind: string | null
  ref_domain: string | null
  value: any
  options: Array<{ value: string | number, label: string }>
  error: string
}

const attrFields = ref<AttrField[]>([])
const attrLoading = ref(false)
const refOptionsCache = new Map<string, Array<{ value: string | number, label: string }>>()

const batchOptions = ref<Array<{ value: string, label: string }>>([])
const batchAllOptions = ref<Array<{ value: string, label: string }>>([])
const batchOptionsLoading = ref(false)
const batchStatusRows = ref<Array<{ status_code: string, label_ja: string | null, label_en: string | null, sort_order: number | null }>>([])
const batchStatusLoading = ref(false)

const batchStatusOptions = computed(() => {
  const lang = String(locale.value ?? '').toLowerCase()
  const useJa = lang.startsWith('ja')
  return batchStatusRows.value
    .slice()
    .sort((a, b) => (a.sort_order ?? 0) - (b.sort_order ?? 0))
    .map((row) => {
      const label = useJa ? row.label_ja : row.label_en
      const fallback = row.label_en ?? row.label_ja ?? row.status_code
      return { value: row.status_code, label: String(label ?? fallback ?? row.status_code).trim() || row.status_code }
    })
})

interface PackageCategoryOption {
  id: string
  package_code: string
  name_i18n: Record<string, string> | null
  unit_volume: number | null
  max_volume: number | null
  volume_fix_flg: boolean | null
  volume_uom: string | null
}

interface SiteOption {
  value: string
  label: string
  site_type_key: string | null
}

interface BeerCategoryOption {
  value: string
  key: string
  label: string
}

interface TankOption {
  value: string
  code: string
  label: string
}

interface VolumeUomOption {
  id: string
  code: string
  name: string | null
}

type UomOption = {
  id: string
  code: string
  name: string | null
}

type PackingType = 'ship' | 'filling' | 'transfer' | 'loss' | 'dispose' | 'unpack'
const MOVEMENT_SITE_TYPE_KEYS: Record<Exclude<PackingType, 'unpack'>, string[]> = {
  ship: ['OTHER_BREWERY'],
  filling: [],
  transfer: ['BREWERY_STORAGE'],
  loss: [],
  dispose: [],
}

type PackingFillingLine = {
  id: string
  package_type_id: string
  qty: number | null
  volume: number | null
  lot_code?: string | null
  sample_flg: boolean
}

type PackingEvent = {
  id: string
  packing_type: PackingType
  event_time: string
  memo: string | null
  volume_qty: number | null
  volume_uom: string | null
  movement: { site_id: string | null, qty: number | null, memo: string | null } | null
  filling_lines: PackingFillingLine[]
  reason: string | null
  tank_id: string | null
  tank_no: string | null
  tank_fill_start_depth: number | null
  tank_fill_start_volume: number | null
  tank_fill_left_depth: number | null
  tank_left_volume: number | null
  tank_loss_calc_mode: TankLossCalcMode
  tank_loss_volume: number | null
  sample_volume: number | null
  loss_qty: number | null
  loss_uom: string | null
  source_lot_no: string | null
  source_package_id: string | null
  unpack_qty: number | null
  unpack_uom: string | null
  unpack_units: number | null
  source_remaining_qty: number | null
  source_remaining_uom: string | null
}

type PackingFillingLineForm = {
  id: string
  package_type_id: string
  qty: string
  volume: string
  lot_code: string
  sample_flg: boolean
}

type JsonRecord = Record<string, unknown>

type FavoritePackageShortcut = {
  packageTypeId: string
  lastUsedAt: string
}

type PackingFormState = {
  id?: string
  packing_type: PackingType
  event_time: string
  memo: string
  volume_qty: string
  volume_uom: string
  movement_site_id: string
  movement_qty: string
  movement_memo: string
  filling_lines: PackingFillingLineForm[]
  reason: string
  tank_id: string
  tank_fill_start_depth: string
  tank_fill_start_volume: string
  tank_fill_left_depth: string
  tank_left_volume: string
  tank_loss_calc_mode: TankLossCalcMode
  sample_volume: string
}

const packageCategories = ref<PackageCategoryOption[]>([])
const tankOptions = ref<TankOption[]>([])
const allSiteOptions = ref<SiteOption[]>([])
const beerCategories = ref<BeerCategoryOption[]>([])
const beerCategoryLabelMap = computed(() => {
  const map = new Map<string, string>()
  beerCategories.value.forEach((row) => {
    if (!row.label) return
    ;[row.value, row.key, row.label].forEach((key) => {
      const normalized = String(key ?? '').trim()
      if (normalized) map.set(normalized, row.label)
    })
  })
  return map
})
const recipeCategoryId = ref<string | null>(null)
const volumeUoms = ref<VolumeUomOption[]>([])
const uomOptionsRaw = ref<UomOption[]>([])
const packingEvents = ref<PackingEvent[]>([])
const tenantMemberMeta = ref<JsonRecord>({})
const favoritePackageShortcuts = ref<FavoritePackageShortcut[]>([])
const fillingQtyInputRefs = new Map<string, HTMLInputElement>()
const packingNotice = ref('')
const batchSaveError = ref('')
const highlightedPackingEventId = ref('')
let highlightedPackingTimer: number | null = null
const packingMovementQtyTouched = ref(false)
const DEFAULT_TANK_TEMPERATURE_C = 20
const TANK_VOLUME_CALC_DEBOUNCE_MS = 250
const tankVolumeRequestToken = reactive({ start: 0, left: 0 })
const suppressNextLeftTankVolumeCalc = ref(false)
let tankVolumeStartTimer: number | null = null
let tankVolumeLeftTimer: number | null = null
const packingDialog = reactive({
  open: false,
  editing: false,
  readOnly: false,
  loading: false,
  globalError: '',
  errors: {} as Record<string, string>,
  form: null as PackingFormState | null,
})

const actualYieldDialog = reactive({
  open: false,
  loading: false,
  globalError: '',
  errors: {} as Record<string, string>,
  form: {
    actual_input_date: '',
    actual_yield: '',
    actual_yield_uom: '',
    site_id: '',
  },
})

type BatchRelationRow = {
  id: string
  src_batch_id: string
  dst_batch_id: string
  relation_type: string
  quantity: number | null
  uom_id: string | null
  ratio: number | null
  effective_at: string | null
}

type RelationFormState = {
  id?: string
  relation_type: string
  src_batch_id: string
  dst_batch_id: string
  quantity: string
  uom_id: string
  ratio: string
  effective_at: string
}

const batchRelations = ref<BatchRelationRow[]>([])
const relationLoading = ref(false)
const relationDialog = reactive({
  open: false,
  editing: false,
  loading: false,
  globalError: '',
  errors: {} as Record<string, string>,
  form: {
    relation_type: '',
    src_batch_id: '',
    dst_batch_id: '',
    quantity: '',
    uom_id: '',
    ratio: '',
    effective_at: '',
  } as RelationFormState,
})

function resolveLang() {
  return String(locale.value ?? '').toLowerCase().startsWith('ja') ? 'ja' : 'en'
}

function resolveNameI18n(value: Record<string, string> | null | undefined) {
  if (!value) return ''
  const lang = resolveLang()
  if (value[lang]) return value[lang]
  const fallback = Object.values(value)[0]
  return fallback ?? ''
}

function resolveUomCode(value: string | null | undefined) {
  if (!value) return null
  const byId = volumeUoms.value.find((row) => row.id === value)
  if (byId) return byId.code
  const byCode = volumeUoms.value.find((row) => row.code === value)
  if (byCode) return byCode.code
  return value
}

function resolveUomId(value: string | null | undefined) {
  if (!value) return ''
  const byId = volumeUoms.value.find((row) => row.id === value)
  if (byId) return byId.id
  const byCode = volumeUoms.value.find((row) => row.code === value)
  if (byCode) return byCode.id
  return value
}

function defaultVolumeUomId() {
  const preferred = volumeUoms.value.find((row) => row.code === 'L')?.id
  return preferred || volumeUoms.value[0]?.id || ''
}



function formVolumeInLiters(form: PackingFormState) {
  const qty = toNumber(form.volume_qty)
  if (qty == null) return null
  return convertToLiters(qty, resolveUomCode(form.volume_uom))
}

function eventVolumeInLiters(event: PackingEvent) {
  if (event.volume_qty == null) return null
  return convertToLiters(event.volume_qty, resolveUomCode(event.volume_uom))
}

function resolvePackageOption(packageTypeId: string) {
  return packageCategories.value.find((item) => item.id === packageTypeId)
}

function isPackageVolumeFixed(packageTypeId: string) {
  const row = resolvePackageOption(packageTypeId)
  if (!row) return true
  return row.volume_fix_flg !== false
}

function resolveFillingLineVolumeFromForm(line: PackingFillingLineForm) {
  if (!line.package_type_id) return null
  if (isPackageVolumeFixed(line.package_type_id)) {
    const qty = toNumber(line.qty)
    const unitVolume = resolvePackageUnitVolume(line.package_type_id)
    if (qty == null || unitVolume == null) return null
    return normalizeLitersForCalculation(qty * unitVolume)
  }
  const inputVolume = toNumber(line.volume)
  if (inputVolume == null) return null
  return normalizeLitersForCalculation(inputVolume)
}

function fillingCalculationOptions() {
  return {
    isPackageVolumeFixed,
    resolvePackageUnitVolume,
  }
}

function processedVolumeFromPackingEvent(event: PackingEvent) {
  if (event.packing_type === 'filling') {
    return processedFillingVolumeFromEvent(event, fillingCalculationOptions())
  }
  if (event.packing_type === 'unpack') {
    const volume = eventVolumeInLiters(event)
    if (volume != null) return -volume
    if (event.movement?.qty != null && Number.isFinite(event.movement.qty)) return -event.movement.qty
    return 0
  }
  const volume = eventVolumeInLiters(event)
  if (volume != null) return volume
  if (event.movement?.qty != null && Number.isFinite(event.movement.qty)) return event.movement.qty
  return 0
}

function processedVolumeFromPackingForm(form: PackingFormState) {
  if (form.packing_type === 'filling') {
    const values = tankLossValuesFromForm(form)
    return (values.totalLineVolume ?? 0) + values.sampleVolume + (values.tankLossVolume ?? 0)
  }
  const volume = formVolumeInLiters(form)
  if (volume != null) return volume
  const movementQty = toNumber(form.movement_qty)
  if (movementQty != null && Number.isFinite(movementQty)) return movementQty
  return 0
}

function defaultPackageId() {
  // TODO: confirm mapping for volume-only events; fallback to first package for now.
  return packageCategories.value[0]?.id ?? ''
}

function resolveLitersUomId() {
  return volumeUoms.value.find((row) => row.code === 'L')?.id ?? defaultVolumeUomId()
}

function mapPackingDocType(type: PackingType) {
  switch (type) {
    case 'filling':
      return 'production_receipt'
    case 'ship':
      return 'sale'
    case 'transfer':
      return 'transfer'
    case 'loss':
      return 'adjustment'
    case 'dispose':
      return 'waste'
    default:
      return 'adjustment'
  }
}

const packingTypeOptions = computed(() => ([
  { value: 'filling', label: t('batch.packaging.types.filling') },
  { value: 'ship', label: t('batch.packaging.types.ship') },
  { value: 'transfer', label: t('batch.packaging.types.transfer') },
  { value: 'loss', label: t('batch.packaging.types.loss') },
  { value: 'dispose', label: t('batch.packaging.types.dispose') },
] as Array<{ value: Exclude<PackingType, 'unpack'>, label: string }>))

const packingTypeButtonOptions = computed(() => {
  if (packingDialog.readOnly && packingDialog.form?.packing_type === 'unpack') {
    return [
      ...packingTypeOptions.value,
      { value: 'unpack' as const, label: t('batch.packaging.types.unpack') },
    ]
  }
  return packingTypeOptions.value
})

const tankLossCalcModeOptions = computed(() => ([
  { value: 'ignore_loss', label: t('batch.packaging.dialog.tankLossCalcIgnore') },
  { value: 'calculate_loss', label: t('batch.packaging.dialog.tankLossCalcCalculate') },
] as Array<{ value: TankLossCalcMode, label: string }>))

const packageCategoryOptions = computed(() =>
  packageCategories.value.map((row) => ({
    value: row.id,
    label: formatPackageLabel(row),
  }))
)

const favoritePackageShortcutOptions = computed(() =>
  favoritePackageShortcuts.value
    .map((favorite) => packageCategoryOptions.value.find((option) => option.value === favorite.packageTypeId))
    .filter((option): option is { value: string, label: string } => !!option)
    .slice(0, FAVORITE_PACKAGE_SHORTCUT_LIMIT)
)

const volumeUomOptions = computed(() =>
  volumeUoms.value.map((row) => ({
    value: row.id,
    label: row.name ? `${row.code} - ${row.name}` : row.code,
  }))
)

const uomOptions = computed(() =>
  uomOptionsRaw.value.map((row) => ({
    value: row.id,
    label: row.name ? `${row.code} - ${row.name}` : row.code,
  }))
)

const relationTypeOptions = computed(() => ([
  { value: 'split', label: t('batch.relation.types.split') },
  { value: 'merge', label: t('batch.relation.types.merge') },
  { value: 'blend', label: t('batch.relation.types.blend') },
  { value: 'rework', label: t('batch.relation.types.rework') },
  { value: 'repackage', label: t('batch.relation.types.repackage') },
  { value: 'dilution', label: t('batch.relation.types.dilution') },
  { value: 'transfer', label: t('batch.relation.types.transfer') },
]))

function formatPackageLabel(row: PackageCategoryOption) {
  const name = resolveNameI18n(row.name_i18n)
  const namePart = name ? ` — ${name}` : ''
  const unitVolume = row.unit_volume != null ? convertToLiters(row.unit_volume, resolveUomCode(row.volume_uom)) : null
  const sizePart = unitVolume != null ? ` (${formatVolume(unitVolume, locale.value)})` : ''
  return `${row.package_code}${namePart}${sizePart}`
}

const batchActualYieldLiters = computed(() => {
  const qty = toNumber(batchForm.actual_yield)
  if (qty == null) return null
  return convertToLiters(qty, resolveUomCode(batchForm.actual_yield_uom))
})

const batchActualYieldText = computed(() => {
  const liters = batchActualYieldLiters.value
  if (liters == null) return '—'
  return formatVolumeValue(liters)
})

const batchActualYieldInputAtText = computed(() => {
  const inputDate = resolveMetaString(batch.value?.meta, 'actual_yield_input_date')
    || normalizeJstDateOnly(resolveMetaString(batch.value?.meta, 'actual_yield_input_at'))
  return inputDate || '—'
})

const totalProductVolume = computed(() => {
  if (batchActualYieldLiters.value != null) return batchActualYieldLiters.value
  return resolveBatchVolume(batch.value)
})

const persistedProcessedVolume = computed(() => {
  if (!packingEvents.value.length) return 0
  return packingEvents.value.reduce((sum, event) => sum + processedVolumeFromPackingEvent(event), 0)
})

const draftProcessedDelta = computed(() => {
  if (!packingDialog.open || !packingDialog.form || packingDialog.readOnly) return 0
  const draftProcessed = processedVolumeFromPackingForm(packingDialog.form)
  if (!packingDialog.form.id) return draftProcessed
  const existing = packingEvents.value.find((event) => event.id === packingDialog.form?.id)
  const existingProcessed = existing ? processedVolumeFromPackingEvent(existing) : 0
  return draftProcessed - existingProcessed
})

const packingProcessedVolume = computed(() => {
  return persistedProcessedVolume.value + draftProcessedDelta.value
})

const packingRemainingVolume = computed(() => {
  if (totalProductVolume.value == null) return null
  return Math.max(totalProductVolume.value - packingProcessedVolume.value, 0)
})

const packingSummaryTotalText = computed(() => {
  if (totalProductVolume.value == null) return '—'
  return formatVolumeValue(totalProductVolume.value)
})

const packingSummaryProcessedText = computed(() => {
  return formatVolumeValue(packingProcessedVolume.value)
})

const packingSummaryRemainingText = computed(() => {
  if (packingRemainingVolume.value == null) return '—'
  return formatVolumeValue(packingRemainingVolume.value)
})

const packingRemainingVolumeClass = computed(() => {
  if (packingRemainingVolume.value == null) return 'text-gray-800'
  if (packingRemainingVolume.value > 0) return 'text-amber-600'
  return 'text-emerald-600'
})

const showPackingVolumeSection = computed(() => {
  const type = packingDialog.form?.packing_type
  return type === 'ship' || type === 'transfer' || type === 'loss' || type === 'dispose'
})

const showVolumeTankField = computed(() => {
  const type = packingDialog.form?.packing_type
  return type === 'ship' || type === 'transfer'
})

const showDisposeVolumeAutoFill = computed(() => packingDialog.form?.packing_type === 'dispose')

const showPackingMovementSection = computed(() => {
  const type = packingDialog.form?.packing_type
  return type === 'ship' || type === 'transfer'
})

const showPackingFillingSection = computed(() => packingDialog.form?.packing_type === 'filling')

const showPackingReason = computed(() => {
  const type = packingDialog.form?.packing_type
  return type === 'loss' || type === 'dispose'
})

const movementSiteOptions = computed(() => {
  const type = packingDialog.form?.packing_type
  if (!type) return []
  if (type === 'unpack') return allSiteOptions.value
  const allowedKeys = MOVEMENT_SITE_TYPE_KEYS[type]
  if (!allowedKeys.length) return allSiteOptions.value
  const keySet = new Set(allowedKeys)
  return allSiteOptions.value.filter((row) => row.site_type_key && keySet.has(row.site_type_key))
})

const packingFillingTotals = computed(() => {
  const lines = packingDialog.form?.filling_lines ?? []
  return computeFillingTotals(lines)
})

const packingFillingSampleVolume = computed(() => {
  const lines = packingDialog.form?.filling_lines ?? []
  return computeFillingSampleVolume(lines)
})

function tankLossValuesFromForm(form: PackingFormState) {
  const mode = normalizeTankLossCalcMode(form.tank_loss_calc_mode)
  const startVolume = toNumber(form.tank_fill_start_volume)
  const sampleVolume = toNumber(form.sample_volume) ?? computeFillingSampleVolume(form.filling_lines)
  const totalLineVolume = computeFillingTotals(form.filling_lines).totalVolume
  const inputLeftVolume = toNumber(form.tank_left_volume)

  if (startVolume == null || totalLineVolume == null) {
    return {
      mode,
      startVolume,
      tankLeftVolume: inputLeftVolume,
      sampleVolume,
      totalLineVolume,
      tankLossVolume: null,
      effectiveLossVolume: null,
    }
  }

  if (mode === 'ignore_loss') {
    const tankLeftVolume = normalizeLitersForCalculation(startVolume - totalLineVolume - sampleVolume)
    return {
      mode,
      startVolume,
      tankLeftVolume,
      sampleVolume,
      totalLineVolume,
      tankLossVolume: 0,
      effectiveLossVolume: sampleVolume,
    }
  }

  if (inputLeftVolume == null) {
    return {
      mode,
      startVolume,
      tankLeftVolume: null,
      sampleVolume,
      totalLineVolume,
      tankLossVolume: null,
      effectiveLossVolume: null,
    }
  }

  const tankLossVolume = normalizeLitersForCalculation(startVolume - inputLeftVolume - totalLineVolume - sampleVolume)
  return {
    mode,
    startVolume,
    tankLeftVolume: inputLeftVolume,
    sampleVolume,
    totalLineVolume,
    tankLossVolume,
    effectiveLossVolume: tankLossVolume == null ? null : normalizeLitersForCalculation(tankLossVolume + sampleVolume),
  }
}

const tankLossVolume = computed(() => {
  if (!packingDialog.form) return null
  return tankLossValuesFromForm(packingDialog.form).tankLossVolume
})

const tankLossVolumeText = computed(() => {
  if (tankLossVolume.value == null) return '—'
  return formatVolumeValue(tankLossVolume.value)
})

const reviewVolumeText = computed(() => {
  if (!packingDialog.form) return '—'
  if (packingDialog.form.packing_type === 'filling') {
    const total = packingFillingTotals.value.totalVolume
    return total != null ? formatVolumeValue(total) : '—'
  }
  if (!showPackingVolumeSection.value) return '—'
  const qty = formVolumeInLiters(packingDialog.form)
  return qty != null ? formatVolumeValue(qty) : '—'
})

const reviewMovementText = computed(() => {
  if (!packingDialog.form) return '—'
  if (packingDialog.form.packing_type === 'filling') {
    const siteId = resolveProduceSiteId(batch.value) ?? null
    const site = siteLabel(siteId)
    const qty = packingFillingTotals.value.totalVolume
    const qtyLabel = qty != null ? formatVolumeValue(qty) : '—'
    return `${site} -> ${site} / ${qtyLabel}`
  }
  if (!showPackingMovementSection.value) return '—'
  const site = siteLabel(packingDialog.form.movement_site_id || null)
  const qty = toNumber(packingDialog.form.movement_qty)
  const qtyLabel = qty != null ? formatVolumeValue(qty) : '—'
  return `${site} / ${qtyLabel}`
})

const reviewFillingText = computed(() => {
  if (!showPackingFillingSection.value) return '—'
  return formatFillingTotals(packingFillingTotals.value)
})

const packingMismatchWarning = computed(() => {
  if (!packingDialog.form || !showPackingMovementSection.value) return ''
  const movementQty = toNumber(packingDialog.form.movement_qty)
  if (movementQty == null) return ''
  if (showPackingVolumeSection.value) {
    const volumeQty = formVolumeInLiters(packingDialog.form)
    if (volumeQty != null && Math.abs(movementQty - volumeQty) > 0.0001) {
      return t('batch.packaging.warnings.movementMismatch')
    }
  }
  return ''
})

function attrLabel(field: AttrField) {
  const lang = locale.value?.toString().toLowerCase().startsWith('ja') ? 'ja' : 'en'
  const label = field.name_i18n?.[lang]
  return label || field.name || field.code
}

async function ensureTenant() {
  if (tenantId.value && userId.value) return tenantId.value
  const { data, error } = await supabase.auth.getUser()
  if (error) throw error
  const id = data.user?.app_metadata?.tenant_id as string | undefined
  if (!id) throw new Error('Tenant not resolved')
  if (!data.user?.id) throw new Error('User not resolved')
  tenantId.value = id
  userId.value = data.user.id
  return id
}

function normalizeFavoritePackageShortcut(input: unknown): FavoritePackageShortcut | null {
  if (typeof input === 'string') {
    const packageTypeId = input.trim()
    return packageTypeId ? { packageTypeId, lastUsedAt: new Date(0).toISOString() } : null
  }
  if (!input || typeof input !== 'object') return null
  const row = input as Record<string, unknown>
  const packageTypeId = typeof row.packageTypeId === 'string'
    ? row.packageTypeId.trim()
    : typeof row.id === 'string'
      ? row.id.trim()
      : ''
  if (!packageTypeId) return null
  return {
    packageTypeId,
    lastUsedAt: typeof row.lastUsedAt === 'string' ? row.lastUsedAt : new Date(0).toISOString(),
  }
}

function normalizeFavoritePackageShortcutList(input: unknown) {
  if (!Array.isArray(input)) return []
  const seen = new Set<string>()
  return input
    .map((entry) => normalizeFavoritePackageShortcut(entry))
    .filter((entry): entry is FavoritePackageShortcut => {
      if (!entry || seen.has(entry.packageTypeId)) return false
      seen.add(entry.packageTypeId)
      return true
    })
}

function favoritePackageMetaPayload() {
  const currentMeta = tenantMemberMeta.value
  const currentSection =
    currentMeta[PACKING_META_KEY] && typeof currentMeta[PACKING_META_KEY] === 'object'
      ? (currentMeta[PACKING_META_KEY] as JsonRecord)
      : {}
  return {
    ...currentMeta,
    [PACKING_META_KEY]: {
      ...currentSection,
      [PACKING_FAVORITE_PACKAGES_META_KEY]: favoritePackageShortcuts.value.slice(0, 20),
    },
  } satisfies JsonRecord
}

async function loadFavoritePackageShortcuts() {
  await ensureTenant()
  if (!tenantId.value || !userId.value) return
  try {
    const { data, error } = await supabase
      .from('tenant_members')
      .select('meta')
      .eq('tenant_id', tenantId.value)
      .eq('user_id', userId.value)
      .maybeSingle()
    if (error) throw error
    const meta =
      data?.meta && typeof data.meta === 'object' && !Array.isArray(data.meta)
        ? (data.meta as JsonRecord)
        : {}
    tenantMemberMeta.value = meta
    const section =
      meta[PACKING_META_KEY] && typeof meta[PACKING_META_KEY] === 'object'
        ? (meta[PACKING_META_KEY] as JsonRecord)
        : {}
    favoritePackageShortcuts.value = normalizeFavoritePackageShortcutList(
      section[PACKING_FAVORITE_PACKAGES_META_KEY],
    )
  } catch (error) {
    console.warn('Failed to load BatchPacking favorite package shortcuts', error)
    tenantMemberMeta.value = {}
    favoritePackageShortcuts.value = []
  }
}

async function persistFavoritePackageShortcuts() {
  await ensureTenant()
  if (!tenantId.value || !userId.value) return
  const nextMeta = favoritePackageMetaPayload()
  const { data, error } = await supabase.rpc('tenant_member_meta_update', { p_meta: nextMeta })
  if (error) throw error
  tenantMemberMeta.value = data && typeof data === 'object' && !Array.isArray(data)
    ? (data as JsonRecord)
    : nextMeta
}

function isFavoritePackageType(packageTypeId: string | null | undefined) {
  const value = packageTypeId?.trim()
  if (!value) return false
  return favoritePackageShortcuts.value.some((favorite) => favorite.packageTypeId === value)
}

async function toggleFavoritePackageType(packageTypeId: string | null | undefined) {
  const value = packageTypeId?.trim()
  if (!value) return
  const previous = favoritePackageShortcuts.value
  if (isFavoritePackageType(value)) {
    favoritePackageShortcuts.value = previous.filter((favorite) => favorite.packageTypeId !== value)
  } else {
    favoritePackageShortcuts.value = [
      { packageTypeId: value, lastUsedAt: new Date().toISOString() },
      ...previous,
    ]
  }
  try {
    await persistFavoritePackageShortcuts()
  } catch (error) {
    favoritePackageShortcuts.value = previous
    packingDialog.globalError = error instanceof Error ? error.message : String(error)
  }
}

watch(batchId, (val) => {
  if (val) fetchBatch()
}, { immediate: true })

watch(isPackingPage, (enabled) => {
  if (enabled) {
    syncPackingPageEditor()
    return
  }
  if (packingDialog.open) {
    packingDialog.open = false
    packingDialog.form = null
    packingDialog.readOnly = false
    packingDialog.errors = {}
    packingDialog.globalError = ''
  }
})

watch(
  () => route.query.eventId,
  () => {
    if (isPackingPage.value) syncPackingPageEditor()
  }
)

async function fetchBatch() {
  if (!batchId.value) return
  try {
    loadingBatch.value = true
    await ensureTenant()
    await Promise.all([loadBatchOptions(), loadBatchStatusOptions(), loadSites(), loadBeerCategories(), loadTankOptions(), fetchPackageCategories(), loadVolumeUoms(), loadUoms(), loadFavoritePackageShortcuts()])
    const { data, error } = await supabase.rpc('batch_get_detail', {
      p_batch_id: batchId.value,
    })
    if (error) throw toRpcUserError(error)
    const detail = (data ?? null) as any
    const header = detail?.batch ?? null
    batch.value = header
    if (header) {
      batchForm.batch_label = header.batch_label ?? resolveMetaLabel(header.meta) ?? ''
      batchForm.status = header.status ?? ''
      batchForm.product_name = header.product_name ?? ''
      batchForm.actual_yield = header.actual_yield != null ? String(header.actual_yield) : ''
      batchForm.actual_yield_uom = header.actual_yield_uom ?? ''
      batchForm.planned_start = toInputDate(header.planned_start)
      batchForm.planned_end = toInputDate(header.planned_end)
      batchForm.actual_start = toInputDate(header.actual_start)
      batchForm.actual_end = toInputDate(header.actual_end)
      batchForm.related_batch_id = resolveMetaString(header.meta, 'related_batch_id') ?? ''
      recipeCategoryId.value = await loadRecipeCategory(header.mes_recipe_id ?? null)
      batchRelations.value = (Array.isArray(detail?.relations) ? detail.relations : []).map((row: any) => ({
        id: row.id,
        src_batch_id: row.src_batch_id,
        dst_batch_id: row.dst_batch_id,
        relation_type: row.relation_type,
        quantity: row.quantity != null ? Number(row.quantity) : null,
        uom_id: row.uom_id ?? null,
        ratio: row.ratio != null ? Number(row.ratio) : null,
        effective_at: row.effective_at ?? null,
      }))
      await loadPackingEvents()
      await loadBatchAttributes(header.id)
    } else {
      attrFields.value = []
      recipeCategoryId.value = null
      packingEvents.value = []
      batchRelations.value = []
    }
  } catch (err) {
    console.error(err)
    toast.error(formatRpcErrorMessage(err))
  } finally {
    loadingBatch.value = false
  }
}

async function loadBatchAttributes(batchUuid: string) {
  try {
    attrLoading.value = true
    const tenant = await ensureTenant()
    const { data: assigned, error: assignedError } = await supabase
      .from('entity_attr_set')
      .select('attr_set_id')
      .eq('entity_type', 'batch')
      .eq('entity_id', batchUuid)
      .eq('is_active', true)
    if (assignedError) throw assignedError
    const setIds = (assigned ?? []).map((row) => row.attr_set_id as number)
    if (setIds.length === 0) {
      attrFields.value = []
      return
    }

    const { data: ruleRows, error: ruleError } = await supabase
      .from('attr_set_rule')
      .select('attr_id, required, sort_order, is_active, attr_def:attr_def!fk_attr_set_rule_attr(attr_id, code, name, name_i18n, data_type, required, uom_id, num_min, num_max, text_regex, allowed_values, ref_kind, ref_domain)')
      .in('attr_set_id', setIds)
      .eq('is_active', true)
      .order('sort_order', { ascending: true })
    if (ruleError) throw ruleError

    const { data: valueRows, error: valueError } = await supabase
      .from('entity_attr')
      .select('attr_id, value_text, value_num, value_bool, value_date, value_ts, value_json, value_ref_type_id, uom_id')
      .eq('entity_type', 'batch')
      .eq('entity_id', batchUuid)
    if (valueError) throw valueError

    const valueMap = new Map<number, any>()
    ;(valueRows ?? []).forEach((row: any) => valueMap.set(Number(row.attr_id), row))

    const uomIds = new Set<string>()
    const refKeys = new Set<string>()
    for (const row of ruleRows ?? []) {
      const attr = row.attr_def as any
      if (!attr) continue
      if (attr.uom_id) uomIds.add(String(attr.uom_id))
      if (attr.data_type === 'ref' && attr.ref_kind && attr.ref_domain) {
        refKeys.add(`${attr.ref_kind}:${attr.ref_domain}`)
      }
    }

    const uomMap = new Map<string, string>()
    if (uomIds.size) {
      const { data: uomRows, error: uomError } = await supabase
        .from('mst_uom')
        .select('id, code')
        .eq('tenant_id', tenant)
        .in('id', Array.from(uomIds))
      if (uomError) throw uomError
      for (const row of uomRows ?? []) uomMap.set(String(row.id), row.code)
    }

    const refOptions = new Map<string, Array<{ value: string | number, label: string }>>()
    for (const key of Array.from(refKeys)) {
      if (refOptionsCache.has(key)) {
        refOptions.set(key, refOptionsCache.get(key) ?? [])
        continue
      }
      const [kind, domain] = key.split(':')
      let options: Array<{ value: string | number, label: string }> = []
      if (kind === 'registry_def') {
        const query = domain === 'alcohol_type'
          ? supabase.from('v_alcohol_type_options').select('def_id, def_key, spec').order('value', { ascending: true })
          : supabase.from('registry_def').select('def_id, def_key, spec').eq('kind', domain).eq('is_active', true).order('def_key', { ascending: true })
        const { data, error } = await query
        if (error) throw error
        options = (data ?? []).map((row: any) => ({
          value: row.def_id,
          label: row.spec?.name || row.def_key,
        }))
      } else if (kind === 'type_def') {
        const { data, error } = await supabase
          .from('type_def')
          .select('type_id, code, name')
          .eq('domain', domain)
          .eq('is_active', true)
          .order('sort_order', { ascending: true })
        if (error) throw error
        options = (data ?? []).map((row: any) => ({
          value: row.type_id,
          label: row.name || row.code,
        }))
      }
      refOptionsCache.set(key, options)
      refOptions.set(key, options)
    }

    const fields: AttrField[] = []
    for (const row of ruleRows ?? []) {
      const typedRow = row as unknown as AttrRuleRow
      const attrRaw = typedRow.attr_def as any
      const attr = Array.isArray(attrRaw) ? attrRaw[0] : attrRaw
      if (!attr) continue
      const valueRow = valueMap.get(attr.attr_id)
      let value: any = ''
      const dataType = normalizeBatchAttrDataType(attr.data_type)
      if (dataType === 'number') value = valueRow?.value_num ?? ''
      else if (dataType === 'bool') value = valueRow?.value_bool ?? false
      else if (dataType === 'date') value = normalizeDateOnly(valueRow?.value_date)
      else if (dataType === 'timestamp') value = toInputDateTime(valueRow?.value_ts)
      else if (dataType === 'json') value = valueRow?.value_json ? JSON.stringify(valueRow.value_json, null, 2) : ''
      else if (dataType === 'ref') {
        if (attr.ref_kind === 'registry_def') value = valueRow?.value_json?.def_id ?? ''
        else value = valueRow?.value_ref_type_id ?? ''
      } else value = valueRow?.value_text ?? ''

      const optionsKey = attr.ref_kind && attr.ref_domain ? `${attr.ref_kind}:${attr.ref_domain}` : ''
      fields.push({
        attr_id: attr.attr_id,
        code: attr.code,
        name: attr.name,
        name_i18n: attr.name_i18n ?? null,
        data_type: dataType,
        required: Boolean(typedRow.required || attr.required),
        uom_id: attr.uom_id ?? null,
        uom_code: attr.uom_id ? uomMap.get(String(attr.uom_id)) ?? null : null,
        num_min: attr.num_min ?? null,
        num_max: attr.num_max ?? null,
        text_regex: attr.text_regex ?? null,
        allowed_values: attr.allowed_values ?? null,
        ref_kind: attr.ref_kind ?? null,
        ref_domain: attr.ref_domain ?? null,
        value,
        options: optionsKey ? refOptions.get(optionsKey) ?? [] : [],
        error: '',
      })
    }
    attrFields.value = fields
  } catch (err) {
    console.error(err)
    attrFields.value = []
  } finally {
    attrLoading.value = false
  }
}

function validateBatchAttributes() {
  let hasError = false
  batchSaveError.value = ''

  for (const field of attrFields.value) {
    field.error = validateBatchAttrField(
      {
        code: field.code,
        name: attrLabel(field),
        data_type: field.data_type,
        required: field.required,
        num_min: field.num_min,
        num_max: field.num_max,
        text_regex: field.text_regex,
        allowed_values: field.allowed_values,
        ref_kind: field.ref_kind,
        value: field.value,
      },
      {
        required: (label) => t('errors.required', { field: label }),
        mustBeNumber: (label) => t('errors.mustBeNumber', { field: label }),
        minValue: (label, min) => t('batch.edit.errors.attrMin', { field: label, min }),
        maxValue: (label, max) => t('batch.edit.errors.attrMax', { field: label, max }),
        pattern: (label) => t('batch.edit.errors.attrPattern', { field: label }),
        allowedValues: (label) => t('batch.edit.errors.attrAllowedValues', { field: label }),
        invalidJson: (label) => t('batch.edit.errors.attrJson', { field: label }),
        invalidReference: (label) => t('batch.edit.errors.attrReference', { field: label }),
      },
    )
    if (field.error) hasError = true
  }

  if (hasError) {
    batchSaveError.value = t('batch.edit.errors.attrInvalid')
  }

  return !hasError
}

function ensureActualYieldAttributePrerequisites() {
  if (attrLoading.value) {
    const message = t('batch.edit.actualYieldAttrLoading')
    batchSaveError.value = message
    showPackingNotice(message)
    return false
  }
  if (!validateBatchAttributes()) {
    const message = t('batch.edit.actualYieldAttrRequired')
    batchSaveError.value = message
    showPackingNotice(message)
    return false
  }
  return true
}

async function saveBatchAttributes(batchUuid: string) {
  if (!validateBatchAttributes()) {
    throw new Error(batchSaveError.value || t('batch.edit.errors.attrInvalid'))
  }

  const tenant = await ensureTenant()
  const toUpsert: Array<Record<string, any>> = []
  const toDelete: number[] = []

  for (const field of attrFields.value) {
    const base = {
      tenant_id: tenant,
      entity_type: 'batch',
      entity_id: batchUuid,
      attr_id: field.attr_id,
      uom_id: field.uom_id ?? null,
    }

    const isEmpty =
      field.value === null ||
      field.value === undefined ||
      field.value === '' ||
      (field.data_type === 'json' && String(field.value).trim() === '')

    if (isEmpty) {
      toDelete.push(field.attr_id)
      continue
    }

    const row: Record<string, any> = { ...base }
    if (field.data_type === 'number') row.value_num = Number(field.value)
    else if (field.data_type === 'bool') row.value_bool = Boolean(field.value)
    else if (field.data_type === 'date') row.value_date = normalizeDateOnly(field.value)
    else if (field.data_type === 'timestamp') row.value_ts = fromInputDateTime(String(field.value))
    else if (field.data_type === 'json') row.value_json = parseJsonValue(String(field.value))
    else if (field.data_type === 'ref') {
      if (field.ref_kind === 'registry_def') {
        row.value_json = { def_id: field.value, kind: field.ref_domain }
      } else {
        row.value_ref_type_id = String(field.value).trim()
      }
    } else row.value_text = String(field.value)

    toUpsert.push(row)
  }

  if (toDelete.length) {
    const { error } = await supabase
      .from('entity_attr')
      .delete()
      .eq('tenant_id', tenant)
      .eq('entity_type', 'batch')
      .eq('entity_id', batchUuid)
      .in('attr_id', toDelete)
    if (error) throw error
  }

  if (toUpsert.length) {
    const { error } = await supabase
      .from('entity_attr')
      .upsert(toUpsert, { onConflict: 'tenant_id,entity_type,entity_id,attr_id' })
    if (error) throw error
  }
}

async function loadBatchOptions() {
  if (batchOptionsLoading.value) return
  try {
    batchOptionsLoading.value = true
    const { data, error } = await supabase.rpc('batch_search', {
      p_filter: {
        limit: 1000,
        offset: 0,
      },
    })
    if (error) throw error
    const all = (data ?? []).map((row: any) => ({ value: row.id, label: row.batch_code }))
    batchAllOptions.value = all
    batchOptions.value = all.filter((row: any) => row.value !== batchId.value)
  } catch (err) {
    console.error(err)
    toast.error(formatRpcErrorMessage(err))
  } finally {
    batchOptionsLoading.value = false
  }
}

async function loadBatchStatusOptions() {
  if (batchStatusLoading.value) return
  try {
    batchStatusLoading.value = true
    const { data, error } = await supabase
      .from('v_batch_status')
      .select('status_code, label_ja, label_en, sort_order')
      .order('sort_order')
    if (error) throw error
    batchStatusRows.value = (data ?? []).map((row: any) => ({
      status_code: String(row.status_code ?? '').trim(),
      label_ja: row.label_ja ?? null,
      label_en: row.label_en ?? null,
      sort_order: typeof row.sort_order === 'number' ? row.sort_order : Number(row.sort_order ?? 0),
    })).filter((row: any) => row.status_code)
  } catch (err) {
    console.error('Failed to load batch statuses', err)
    batchStatusRows.value = []
  } finally {
    batchStatusLoading.value = false
  }
}

async function loadSites() {
  try {
    const tenant = await ensureTenant()
    const [siteTypeResult, siteResult] = await Promise.all([
      supabase
        .from('registry_def')
        .select('def_id, def_key')
        .eq('kind', 'site_type')
        .eq('is_active', true),
      supabase
        .from('mst_sites')
        .select('id, name, site_type_id')
        .eq('tenant_id', tenant)
        .order('name'),
    ])
    if (siteTypeResult.error) throw siteTypeResult.error
    if (siteResult.error) throw siteResult.error

    const siteTypeById = new Map<string, string>()
    ;(siteTypeResult.data ?? []).forEach((row: any) => {
      if (!row?.def_id) return
      const key = normalizeSiteTypeKey(row.def_key)
      if (!key) return
      siteTypeById.set(String(row.def_id), key)
    })

    allSiteOptions.value = (siteResult.data ?? []).map((row: any) => ({
      value: row.id,
      label: row.name ?? row.id,
      site_type_key: row.site_type_id ? siteTypeById.get(String(row.site_type_id)) ?? null : null,
    }))
    if (packingDialog.form && !packingDialog.readOnly) {
      ensureMovementSiteSelection(packingDialog.form)
    }
  } catch (err) {
    console.error(err)
    allSiteOptions.value = []
  }
}

async function loadTankOptions() {
  try {
    const tenant = await ensureTenant()
    const { data: tankRows, error: tankError } = await supabase
      .from('mst_equipment_tank')
      .select('equipment_id')
    if (tankError) throw tankError
    const tankIds = (tankRows ?? [])
      .map((row: any) => row.equipment_id)
      .filter((value: any): value is string => typeof value === 'string' && value.length > 0)
    if (!tankIds.length) {
      tankOptions.value = []
      return
    }
    const { data: equipmentRows, error: equipmentError } = await supabase
      .from('mst_equipment')
      .select('id, equipment_code, name_i18n, equipment_kind, is_active')
      .eq('tenant_id', tenant)
      .eq('equipment_kind', 'tank')
      .eq('is_active', true)
      .in('id', tankIds)
      .order('equipment_code')
    if (equipmentError) throw equipmentError
    tankOptions.value = (equipmentRows ?? []).map((row: any) => {
      const code = String(row.equipment_code ?? row.id)
      const name = resolveNameI18n(row.name_i18n ?? null)
      return {
        value: String(row.id),
        code,
        label: name ? `${code} - ${name}` : code,
      }
    })
  } catch (err) {
    console.error(err)
    tankOptions.value = []
  }
}

async function loadBeerCategories() {
  try {
    const { optionRows, fallbackRows } = await loadAlcoholTypeReferenceData(supabase)
    const labelMap = buildAlcoholTypeLabelMap(
      optionRows as Array<Record<string, unknown>>,
      fallbackRows as Array<Record<string, unknown>>,
    )
    beerCategories.value = optionRows.map((row: any) => ({
      value: String(row.def_id),
      key: String(row.def_key ?? ''),
      label: resolveAlcoholTypeLabel(labelMap, row.def_id) ?? String(row.def_key ?? row.def_id),
    }))
  } catch (err) {
    console.error(err)
    beerCategories.value = []
  }
}

async function loadRecipeCategory(mesRecipeId: string | null | undefined) {
  if (!mesRecipeId) return null
  try {
    const tenant = await ensureTenant()
    const { data, error } = await supabase
      .schema('mes')
      .from('mst_recipe')
      .select('recipe_category')
      .eq('tenant_id', tenant)
      .eq('id', mesRecipeId)
      .maybeSingle()
    if (error) throw error
    if (!data?.recipe_category) return null
    return String(data.recipe_category)
  } catch (err) {
    console.error(err)
    return null
  }
}

async function loadVolumeUoms() {
  try {
    const { data, error } = await supabase
      .from('mst_uom')
      .select('id, code, name, dimension')
      .eq('dimension', 'volume')
      .order('code')
    if (error) throw error
    volumeUoms.value = (data ?? []).map((row: any) => ({
      id: row.id,
      code: row.code,
      name: row.name ?? null,
    }))
  } catch (err) {
    console.error(err)
    volumeUoms.value = []
  }
}

async function loadUoms() {
  try {
    const { data, error } = await supabase
      .from('mst_uom')
      .select('id, code, name')
      .order('code')
    if (error) throw error
    uomOptionsRaw.value = (data ?? []).map((row: any) => ({
      id: row.id,
      code: row.code,
      name: row.name ?? null,
    }))
  } catch (err) {
    console.error(err)
    uomOptionsRaw.value = []
  }
}

async function loadBatchRelations() {
  if (!batchId.value) return
  try {
    relationLoading.value = true
    const tenant = await ensureTenant()
    const { data, error } = await supabase
      .from('mes_batch_relation')
      .select('id, src_batch_id, dst_batch_id, relation_type, quantity, uom_id, ratio, effective_at')
      .eq('tenant_id', tenant)
      .or(`src_batch_id.eq.${batchId.value},dst_batch_id.eq.${batchId.value}`)
      .order('effective_at', { ascending: false })
    if (error) throw error
    batchRelations.value = (data ?? []).map((row: any) => ({
      id: row.id,
      src_batch_id: row.src_batch_id,
      dst_batch_id: row.dst_batch_id,
      relation_type: row.relation_type,
      quantity: row.quantity != null ? Number(row.quantity) : null,
      uom_id: row.uom_id ?? null,
      ratio: row.ratio != null ? Number(row.ratio) : null,
      effective_at: row.effective_at ?? null,
    }))
  } catch (err) {
    console.error(err)
    batchRelations.value = []
  } finally {
    relationLoading.value = false
  }
}

async function loadPackingEvents() {
  if (!batchId.value) return
  try {
    const { data: movementRows, error } = await supabase
      .from('inv_movements')
      .select('id, doc_no, doc_type, status, movement_at, src_site_id, dest_site_id, reason, notes, meta')
      .eq('meta->>source', 'packing')
      .eq('meta->>batch_id', batchId.value)
      .neq('status', 'void')
      .order('movement_at', { ascending: true })
    if (error) throw error
    const rows = (movementRows ?? []) as any[]
    if (!rows.length) {
      packingEvents.value = []
      syncPackingPageEditor()
      return
    }
    const movementIds = rows.map((row) => row.id)
    const { data: lineRows, error: lineError } = await supabase
      .from('inv_movement_lines')
      .select('movement_id, package_id, qty, uom_id, meta')
      .in('movement_id', movementIds)
    if (lineError) throw lineError
    const linesByMovement = new Map<string, any[]>()
    ;(lineRows ?? []).forEach((line: any) => {
      const list = linesByMovement.get(line.movement_id) ?? []
      list.push(line)
      linesByMovement.set(line.movement_id, list)
    })

    packingEvents.value = rows.map((row) => {
      const meta = (row.meta ?? {}) as Record<string, any>
      const movementLines = linesByMovement.get(row.id) ?? []
      const recoveredLineMeta = movementLines
        .map((line: any) => (line?.meta ?? {}) as Record<string, any>)
        .find((lineMeta) => String(lineMeta?.line_role ?? '') === 'RECOVERED')
      const rawTankNo = meta.tank_no != null ? String(meta.tank_no) : null
      const rawTankId = meta.tank_id != null ? String(meta.tank_id) : null
      const tankId = rawTankId || (rawTankNo && isUuidLike(rawTankNo) ? rawTankNo : null)
      const fillingLines = Array.isArray(meta.filling_lines)
        ? meta.filling_lines.map((line: any) => ({
          id: String(line?.id ?? generateLocalId()),
          package_type_id: String(line?.package_id ?? line?.package_type_id ?? ''),
          qty: line?.qty != null ? toNumber(line?.qty) : null,
          volume: line?.volume != null ? toNumber(line?.volume) : null,
          lot_code: typeof line?.lot_code === 'string' ? line.lot_code : '',
          sample_flg: line?.sample_flg === true || line?.sample_flg === 'true',
        }))
        : []
      return {
        id: row.id,
        packing_type: String(meta.packing_type ?? row.doc_type ?? '').trim() as PackingType,
        event_time: row.movement_at ?? new Date().toISOString(),
        memo: meta.memo ?? row.notes ?? null,
        volume_qty: meta.volume_qty != null ? toNumber(meta.volume_qty) : null,
        volume_uom: meta.volume_uom != null ? String(meta.volume_uom) : null,
        movement: {
          site_id: meta.movement_site_id != null ? String(meta.movement_site_id) : null,
          qty: meta.movement_qty != null ? toNumber(meta.movement_qty) : null,
          memo: meta.movement_memo != null ? String(meta.movement_memo) : null,
        },
        filling_lines: fillingLines,
        reason: meta.reason != null ? String(meta.reason) : row.reason ?? null,
        tank_id: tankId,
        tank_no: rawTankNo,
        tank_fill_start_depth: meta.tank_fill_start_depth != null ? toNumber(meta.tank_fill_start_depth) : null,
        tank_fill_start_volume: meta.tank_fill_start_volume != null ? toNumber(meta.tank_fill_start_volume) : null,
        tank_fill_left_depth: meta.tank_fill_left_depth != null ? toNumber(meta.tank_fill_left_depth) : null,
        tank_left_volume: meta.tank_left_volume != null ? toNumber(meta.tank_left_volume) : null,
        tank_loss_calc_mode: normalizeTankLossCalcMode(meta.tank_loss_calc_mode),
        tank_loss_volume: meta.tank_loss_volume != null ? toNumber(meta.tank_loss_volume) : null,
        sample_volume: meta.sample_volume != null ? toNumber(meta.sample_volume) : null,
        loss_qty: meta.loss_qty != null ? toNumber(meta.loss_qty) : null,
        loss_uom: meta.loss_uom != null ? String(meta.loss_uom) : null,
        source_lot_no: meta.source_lot_no != null ? String(meta.source_lot_no) : null,
        source_package_id: meta.source_package_id != null
          ? String(meta.source_package_id)
          : recoveredLineMeta?.source_package_id != null
            ? String(recoveredLineMeta.source_package_id)
            : null,
        unpack_qty: meta.unpack_qty != null
          ? toNumber(meta.unpack_qty)
          : (meta.volume_qty != null ? (toNumber(meta.volume_qty) ?? 0) + (toNumber(meta.loss_qty) ?? 0) : null),
        unpack_uom: meta.unpack_uom != null
          ? String(meta.unpack_uom)
          : meta.volume_uom != null
            ? String(meta.volume_uom)
            : null,
        unpack_units: meta.unpack_units != null ? toNumber(meta.unpack_units) : null,
        source_remaining_qty: meta.source_remaining_qty != null ? toNumber(meta.source_remaining_qty) : null,
        source_remaining_uom: meta.source_remaining_uom != null
          ? String(meta.source_remaining_uom)
          : meta.unpack_uom != null
            ? String(meta.unpack_uom)
            : meta.volume_uom != null
              ? String(meta.volume_uom)
              : null,
      } as PackingEvent
    })
    syncPackingPageEditor()
  } catch (err) {
    console.error(err)
    packingEvents.value = []
    syncPackingPageEditor()
  }
}

async function fetchPackageCategories() {
  try {
    let { data, error } = await supabase
      .from('mst_package')
      .select('id, package_code, name_i18n, unit_volume, max_volume, volume_fix_flg, volume_uom, is_active')
      .eq('is_active', true)
      .order('package_code', { ascending: true })
    if (error) {
      const fallback = await supabase
        .from('mst_package')
        .select('id, package_code, name_i18n, unit_volume, volume_uom, is_active')
        .eq('is_active', true)
        .order('package_code', { ascending: true })
      data = fallback.data as any
      error = fallback.error
    }
    if (error) throw error
    packageCategories.value = (data ?? []).map((row: any) => ({
      id: row.id,
      package_code: row.package_code,
      name_i18n: row.name_i18n ?? null,
      unit_volume: row.unit_volume != null ? Number(row.unit_volume) : null,
      max_volume: row.max_volume != null ? Number(row.max_volume) : null,
      volume_fix_flg: typeof row.volume_fix_flg === 'boolean' ? row.volume_fix_flg : null,
      volume_uom: row.volume_uom != null ? String(row.volume_uom) : null,
    }))
  } catch (err) {
    console.error(err)
  }
}

async function saveBatch() {
  if (!batchId.value) return
  try {
    savingBatch.value = true
    batchSaveError.value = ''
    if (!validateBatchAttributes()) return
    const meta = buildBatchMeta(batch.value?.meta)
    const trimmedBatchLabel = batchForm.batch_label.trim()
    const update: Record<string, any> = {
      status: batchForm.status || null,
      batch_label: trimmedBatchLabel || null,
      product_name: batchForm.product_name.trim() || null,
      actual_yield: toNumber(batchForm.actual_yield),
      actual_yield_uom: batchForm.actual_yield_uom || null,
      planned_start: fromInputDate(batchForm.planned_start),
      planned_end: fromInputDate(batchForm.planned_end),
      actual_start: fromInputDate(batchForm.actual_start),
      actual_end: fromInputDate(batchForm.actual_end),
      meta,
    }
    const { error } = await supabase.rpc('batch_save', {
      p_batch_id: batchId.value,
      p_patch: update,
    })
    if (error) throw toRpcUserError(error, { fallbackKey: 'batch.edit.errors.saveFailed' })
    await saveBatchAttributes(batchId.value)
    await fetchBatch()
  } catch (err) {
    console.error(err)
    batchSaveError.value = formatRpcErrorMessage(err, {
      fallbackKey: 'batch.edit.errors.saveFailed',
    })
    toast.error(batchSaveError.value)
  } finally {
    savingBatch.value = false
  }
}

function generateLocalId() {
  return `local-${Date.now()}-${Math.random().toString(16).slice(2, 8)}`
}

function openRelationDialog(row?: BatchRelationRow) {
  relationDialog.open = true
  relationDialog.editing = Boolean(row)
  relationDialog.loading = false
  relationDialog.globalError = ''
  relationDialog.errors = {}
  relationDialog.form = {
    id: row?.id,
    relation_type: row?.relation_type ?? '',
    src_batch_id: row?.src_batch_id ?? (batchId.value ?? ''),
    dst_batch_id: row?.dst_batch_id ?? '',
    quantity: row?.quantity != null ? String(row.quantity) : '',
    uom_id: row?.uom_id ?? '',
    ratio: row?.ratio != null ? String(row.ratio) : '',
    effective_at: toInputDateTime(row?.effective_at ?? new Date().toISOString()),
  }
}

function openActualYieldDialog() {
  if (!ensureActualYieldAttributePrerequisites()) return
  actualYieldDialog.open = true
  actualYieldDialog.loading = false
  actualYieldDialog.globalError = ''
  actualYieldDialog.errors = {}
  const savedInputDate = resolveMetaString(batch.value?.meta, 'actual_yield_input_date')
    || normalizeJstDateOnly(resolveMetaString(batch.value?.meta, 'actual_yield_input_at'))
  actualYieldDialog.form.actual_input_date = savedInputDate || normalizeJstDateOnly(new Date())
  actualYieldDialog.form.actual_yield = batchForm.actual_yield
  actualYieldDialog.form.actual_yield_uom = batchForm.actual_yield_uom || defaultVolumeUomId()
  actualYieldDialog.form.site_id = resolveProduceSiteId(batch.value) || ''
}

function closeActualYieldDialog() {
  if (actualYieldDialog.loading) return
  actualYieldDialog.open = false
  actualYieldDialog.globalError = ''
  actualYieldDialog.errors = {}
}

async function saveActualYieldDialog() {
  const errors: Record<string, string> = {}
  const inputDate = normalizeJstDateOnly(actualYieldDialog.form.actual_input_date)
  const inputAt = inputDate ? parseJstDateTimeInputToIso(inputDate) : null
  const qty = toNumber(actualYieldDialog.form.actual_yield)
  const uomId = actualYieldDialog.form.actual_yield_uom
  const siteId = actualYieldDialog.form.site_id
  if (!inputAt || !inputDate) errors.actual_input_date = t('batch.edit.actualYieldInputAtRequired')
  if (qty == null || qty <= 0) errors.actual_yield = t('batch.edit.actualYieldRequired')
  if (!uomId) errors.actual_yield_uom = t('batch.edit.actualYieldUomRequired')
  if (!siteId) errors.site_id = t('batch.edit.actualYieldSiteRequired')
  if (Object.keys(errors).length) {
    actualYieldDialog.errors = errors
    return
  }
  if (!batchId.value || !batch.value) {
    actualYieldDialog.globalError = t('batch.edit.actualYieldSaveFailed')
    return
  }
  if (!ensureActualYieldAttributePrerequisites()) {
    actualYieldDialog.globalError = t('batch.edit.actualYieldAttrRequired')
    return
  }

  actualYieldDialog.loading = true
  actualYieldDialog.globalError = ''
  let failedStage: 'attributes' | 'save' | 'produce' = 'attributes'
  try {
    await saveBatchAttributes(batchId.value)

    failedStage = 'save'
    const patch: Record<string, any> = {
      actual_yield: qty,
      actual_yield_uom: uomId,
      meta: {
        ...(batch.value?.meta && typeof batch.value.meta === 'object' && !Array.isArray(batch.value.meta) ? batch.value.meta : {}),
        manufacturing_site_id: siteId,
        actual_yield_input_date: inputDate,
      },
    }
    delete patch.meta.actual_yield_input_at
    if (!batch.value.actual_start) {
      patch.actual_start = inputDate
    }
    const { error: batchSaveError } = await supabase.rpc('batch_save', {
      p_batch_id: batchId.value,
      p_patch: patch,
    })
    if (batchSaveError) throw toRpcUserError(batchSaveError, {
      fallbackKey: 'batch.edit.actualYieldSaveFailed',
    })

    failedStage = 'produce'
    batchForm.actual_yield = String(qty)
    batchForm.actual_yield_uom = uomId
    batch.value.actual_yield = qty
    batch.value.actual_yield_uom = uomId
    batch.value.meta = patch.meta
    if (patch.actual_start) {
      batchForm.actual_start = patch.actual_start
      batch.value.actual_start = patch.actual_start
    }

    const movementAt = inputAt as string
    const batchCode = String(batch.value.batch_code ?? 'BATCH')
    const normalizedQty = Number(qty).toFixed(6)
    const idempotencyKey = `batch_actual_yield:${batchId.value}:${normalizedQty}:${uomId}`
    const produceDoc = {
      doc_no: `BP-${batchCode}-${Date.now()}`,
      movement_at: movementAt,
      src_site_id: siteId,
      dest_site_id: siteId,
      material_id: ZERO_UUID,
      batch_id: batchId.value,
      qty,
      uom_id: uomId,
      produced_at: movementAt,
      meta: {
        source: 'batch_actual_yield',
        batch_id: batchId.value,
        batch_code: batchCode,
        movement_intent: 'BREW_PRODUCE',
        idempotency_key: idempotencyKey,
      },
      line_meta: {
        source: 'batch_actual_yield',
      },
    }

    const { error: produceError } = await supabase.rpc('product_produce', {
      p_doc: produceDoc,
    })
    if (produceError) {
      const detail = formatRpcErrorMessage(produceError, {
        fallbackKey: 'batch.edit.actualYieldProduceFailed',
      })
      actualYieldDialog.globalError = detail || t('batch.edit.actualYieldProduceFailed')
      return
    }

    actualYieldDialog.open = false
    actualYieldDialog.errors = {}
    actualYieldDialog.globalError = ''
    showPackingNotice(t('batch.edit.actualYieldSaved'))
  } catch (err) {
    const detail = extractErrorMessage(err)
    const baseMessage = failedStage === 'attributes'
      ? t('batch.edit.actualYieldAttrSaveFailed')
      : failedStage === 'produce'
        ? t('batch.edit.actualYieldProduceFailed')
        : t('batch.edit.actualYieldSaveFailed')
    actualYieldDialog.globalError = detail
      ? `${baseMessage} (${detail})`
      : baseMessage
    toast.error(actualYieldDialog.globalError)
  } finally {
    actualYieldDialog.loading = false
  }
}

function closeRelationDialog() {
  relationDialog.open = false
  relationDialog.errors = {}
  relationDialog.globalError = ''
}

function openLotDagPage() {
  if (!batchId.value) return
  lotDagDialog.batchId = batchId.value
  lotDagDialog.open = true
}

function closeLotDagDialog() {
  lotDagDialog.open = false
}

async function backToBatchEdit() {
  if (!batchId.value) return
  const form = packingDialog.form
  if (packingDialog.open && !packingDialog.readOnly && form && isPackingFormDirty(form)) {
    const confirmed = await requestConfirmation({
      title: t('common.close'),
      message: t('batch.packaging.dialog.closeConfirm'),
      confirmLabel: t('common.close'),
      tone: 'warning',
    })
    if (!confirmed) return
  }
  await router.push({
    name: 'batchEdit',
    params: { batchId: batchId.value },
  })
}

async function goToPackingPage(eventId?: string) {
  if (!batchId.value) return
  const query = eventId ? { eventId } : undefined
  await router.push({
    name: 'batchPacking',
    params: { batchId: batchId.value },
    query,
  })
}

function openPackingDialogInternal(type: PackingType) {
  packingDialog.open = true
  packingDialog.editing = false
  packingDialog.readOnly = false
  packingDialog.loading = false
  packingDialog.globalError = ''
  packingDialog.errors = {}
  packingDialog.form = newPackingForm(type)
  syncIgnoredTankLeftVolume()
  packingMovementQtyTouched.value = false
}

async function openPackingDialog() {
  if (!isPackingPage.value) {
    await goToPackingPage()
    return
  }
  if (!packingDialog.readOnly && packingDialog.form && isPackingFormDirty(packingDialog.form)) {
    const confirmed = await requestConfirmation({
      title: t('common.continue'),
      message: t('batch.packaging.dialog.typeChangeConfirm'),
      confirmLabel: t('common.continue'),
      tone: 'warning',
    })
    if (!confirmed) return
  }
  if (routeEventId()) await clearPackingEventQuery()
  openPackingDialogInternal('filling')
}

function canEditPackingEvent(event: PackingEvent) {
  return (
    event.packing_type !== 'filling'
    && event.packing_type !== 'transfer'
    && event.packing_type !== 'ship'
    && event.packing_type !== 'unpack'
  )
}

function openPackingEditInternal(event: PackingEvent, readOnly = false) {
  packingDialog.open = true
  packingDialog.editing = !readOnly
  packingDialog.readOnly = readOnly
  packingDialog.loading = false
  packingDialog.globalError = ''
  packingDialog.errors = {}
  packingDialog.form = {
    id: event.id,
    packing_type: event.packing_type,
    event_time: toInputDate(event.event_time),
    memo: event.memo ?? '',
    volume_qty: event.volume_qty != null ? String(event.volume_qty) : '',
    volume_uom: resolveUomId(event.volume_uom) || defaultVolumeUomId(),
    movement_site_id: event.movement?.site_id ?? '',
    movement_qty: event.movement?.qty != null ? String(event.movement.qty) : '',
    movement_memo: event.movement?.memo ?? '',
    filling_lines: event.filling_lines.map((line) => ({
      id: line.id ?? generateLocalId(),
      package_type_id: line.package_type_id,
      qty: String(line.qty ?? ''),
      volume: line.volume != null ? String(line.volume) : '',
      lot_code: line.lot_code ?? '',
      sample_flg: Boolean(line.sample_flg),
    })),
    reason: event.reason ?? '',
    tank_id: event.tank_id ?? resolveTankIdByCode(event.tank_no) ?? '',
    tank_fill_start_depth: event.tank_fill_start_depth != null ? String(event.tank_fill_start_depth) : '0',
    tank_fill_start_volume: event.tank_fill_start_volume != null ? String(event.tank_fill_start_volume) : '',
    tank_fill_left_depth: event.tank_fill_left_depth != null ? String(event.tank_fill_left_depth) : '0',
    tank_left_volume: event.tank_left_volume != null ? String(event.tank_left_volume) : '',
    tank_loss_calc_mode: event.tank_loss_calc_mode,
    sample_volume: event.sample_volume != null ? String(event.sample_volume) : '',
  }
  packingMovementQtyTouched.value = true
}

function openPackingEdit(event: PackingEvent) {
  if (!isPackingPage.value) {
    void goToPackingPage(event.id)
    return
  }
  openPackingEditInternal(event, !canEditPackingEvent(event))
}

async function closePackingDialog() {
  const form = packingDialog.form
  if (!packingDialog.readOnly && form && isPackingFormDirty(form)) {
    const confirmed = await requestConfirmation({
      title: t('common.close'),
      message: t('batch.packaging.dialog.closeConfirm'),
      confirmLabel: t('common.close'),
      tone: 'warning',
    })
    if (!confirmed) return
  }
  packingDialog.open = false
  packingDialog.form = null
  packingDialog.editing = false
  packingDialog.readOnly = false
  packingDialog.errors = {}
  packingDialog.globalError = ''
  if (isPackingPage.value && routeEventId()) void clearPackingEventQuery()
}

function isPackingFormDirty(form: PackingFormState) {
  return Boolean(
    form.memo ||
    form.volume_qty ||
    form.volume_uom ||
    form.movement_site_id ||
    form.movement_qty ||
    form.movement_memo ||
    form.reason ||
    form.tank_id ||
    form.tank_fill_start_depth ||
    form.tank_fill_start_volume ||
    form.tank_fill_left_depth ||
    form.tank_left_volume ||
    form.sample_volume ||
    (form.filling_lines && form.filling_lines.length)
  )
}

function routeEventId() {
  const queryValue = route.query.eventId
  return typeof queryValue === 'string' && queryValue ? queryValue : ''
}

async function clearPackingEventQuery() {
  if (!isPackingPage.value) return
  if (!batchId.value) return
  if (!route.query.eventId) return
  const nextQuery = { ...route.query }
  delete nextQuery.eventId
  await router.replace({
    name: 'batchPacking',
    params: { batchId: batchId.value },
    query: nextQuery,
  })
}

function syncPackingPageEditor() {
  if (!isPackingPage.value) return
  const eventId = routeEventId()
  if (eventId) {
    const target = packingEvents.value.find((row) => row.id === eventId)
    if (target) {
      openPackingEditInternal(target, !canEditPackingEvent(target))
      return
    }
  }
  packingDialog.open = false
  packingDialog.form = null
  packingDialog.editing = false
  packingDialog.readOnly = false
  packingDialog.errors = {}
  packingDialog.globalError = ''
}

async function selectPackingType(value: PackingType) {
  if (!packingDialog.form) return
  if (packingDialog.form.packing_type === value) return
  if (shouldConfirmPackingTypeChange(packingDialog.form, value)) {
    const confirmed = await requestConfirmation({
      title: t('common.continue'),
      message: t('batch.packaging.dialog.typeChangeConfirm'),
      confirmLabel: t('common.continue'),
      tone: 'warning',
    })
    if (!confirmed) return
  }
  const prevType = packingDialog.form.packing_type
  packingDialog.form.packing_type = value
  resetPackingFormForType(packingDialog.form, prevType)
  packingMovementQtyTouched.value = false
}

function selectTankLossCalcMode(value: TankLossCalcMode) {
  const form = packingDialog.form
  if (!form || packingDialog.readOnly) return
  const nextMode = normalizeTankLossCalcMode(value)
  if (form.tank_loss_calc_mode === nextMode) return
  form.tank_loss_calc_mode = nextMode
  delete packingDialog.errors.tank_left_volume
  delete packingDialog.errors.tank_fill_left_depth

  if (nextMode === 'calculate_loss') {
    if (!form.tank_fill_left_depth) form.tank_fill_left_depth = '0'
    form.tank_left_volume = '0'
    suppressNextLeftTankVolumeCalc.value = true
  } else {
    suppressNextLeftTankVolumeCalc.value = false
    syncIgnoredTankLeftVolume()
  }
}

function shouldConfirmPackingTypeChange(form: PackingFormState, next: PackingType) {
  const wasFilling = form.packing_type === 'filling'
  const willBeFilling = next === 'filling'
  if (wasFilling && !willBeFilling && form.filling_lines.length) return true
  const wasVolume = isVolumeType(form.packing_type)
  const willVolume = isVolumeType(next)
  if (wasVolume && !willVolume && form.volume_qty) return true
  const wasMovement = isMovementType(form.packing_type)
  const willMovement = isMovementType(next)
  if (wasMovement && !willMovement && (form.movement_site_id || form.movement_qty || form.movement_memo)) return true
  if ((form.packing_type === 'loss' || form.packing_type === 'dispose') && !(next === 'loss' || next === 'dispose') && form.reason) return true
  return false
}

function resetPackingFormForType(form: PackingFormState, prevType: PackingType) {
  if (!isVolumeType(form.packing_type) || !isVolumeType(prevType)) {
    form.volume_qty = ''
    form.volume_uom = defaultVolumeUomId()
  }
  if (!isMovementType(form.packing_type) || !isMovementType(prevType)) {
    form.movement_site_id = ''
    form.movement_qty = ''
    form.movement_memo = ''
  }
  if (form.packing_type !== 'filling') {
    form.filling_lines = []
  }
  if (!(form.packing_type === 'loss' || form.packing_type === 'dispose')) {
    form.reason = ''
  }
  if (form.packing_type === 'loss' || form.packing_type === 'dispose') {
    form.tank_id = ''
  }
  if (form.packing_type !== 'filling') {
    form.tank_fill_start_depth = '0'
    form.tank_fill_start_volume = ''
    form.tank_fill_left_depth = '0'
    form.tank_left_volume = ''
    form.tank_loss_calc_mode = 'ignore_loss'
    form.sample_volume = ''
  } else if (prevType !== 'filling') {
    form.tank_fill_start_depth = '0'
    form.tank_fill_start_volume = defaultFillingStartVolumeInput()
    form.tank_fill_left_depth = '0'
    form.tank_left_volume = '0'
    form.tank_loss_calc_mode = DEFAULT_FILLING_TANK_LOSS_CALC_MODE
    form.sample_volume = ''
    suppressNextLeftTankVolumeCalc.value = true
  }
  ensureMovementSiteSelection(form)
}

function isVolumeType(type: PackingType) {
  return type === 'ship' || type === 'transfer' || type === 'loss' || type === 'dispose'
}

function isMovementType(type: PackingType) {
  return type === 'ship' || type === 'transfer'
}

function normalizeSiteTypeKey(value: unknown) {
  if (typeof value !== 'string') return ''
  return value.trim().toUpperCase()
}

function isMovementSiteAllowed(type: PackingType, siteId: string | null | undefined) {
  if (!isMovementType(type)) return true
  const value = siteId?.trim()
  if (!value) return false
  const allowed = MOVEMENT_SITE_TYPE_KEYS[type]
  if (!allowed.length) return true
  const site = allSiteOptions.value.find((row) => row.value === value)
  if (!site?.site_type_key) return false
  return allowed.includes(site.site_type_key)
}

function ensureMovementSiteSelection(form: PackingFormState) {
  if (!isMovementType(form.packing_type)) return
  if (!form.movement_site_id) return
  if (isMovementSiteAllowed(form.packing_type, form.movement_site_id)) return
  form.movement_site_id = ''
}

function setFillingQtyInputRef(el: Element | ComponentPublicInstance | null, lineId: string) {
  if (el instanceof HTMLInputElement) {
    fillingQtyInputRefs.set(lineId, el)
  } else {
    fillingQtyInputRefs.delete(lineId)
  }
}

async function focusFillingQtyInput(lineId: string) {
  await nextTick()
  const target = fillingQtyInputRefs.get(lineId)
  target?.focus()
  target?.select()
}

function addFillingLine(packageTypeId = '', options: { focusQty?: boolean } = {}) {
  if (!packingDialog.form || packingDialog.readOnly || packingDialog.loading) return
  const line = {
    id: generateLocalId(),
    package_type_id: packageTypeId,
    qty: '',
    volume: '',
    lot_code: '',
    sample_flg: false,
  }
  packingDialog.form.filling_lines.push(line)
  if (options.focusQty) void focusFillingQtyInput(line.id)
}

function isNativeEnterTarget(target: EventTarget | null) {
  if (!(target instanceof HTMLElement)) return false
  if (target.isContentEditable) return true
  return Boolean(target.closest('button,a,select,textarea,[contenteditable="true"]'))
}

function handlePackingShortcutKeydown(event: KeyboardEvent) {
  if (event.defaultPrevented) return
  if (event.key !== 'Enter' || event.isComposing || event.repeat) return
  if (!isPackingPage.value) return
  if (confirmDialog.open || relationDialog.open || actualYieldDialog.open) return
  if (!packingDialog.open || !packingDialog.form || packingDialog.readOnly || packingDialog.loading) return

  if (event.ctrlKey || event.metaKey) {
    event.preventDefault()
    void savePackingEvent(false)
    return
  }

  if (event.altKey || event.shiftKey) return
  if (packingDialog.form.packing_type !== 'filling') return
  if (isNativeEnterTarget(event.target)) return

  event.preventDefault()
  addFillingLine()
}

function removeFillingLine(index: number) {
  if (!packingDialog.form) return
  packingDialog.form.filling_lines.splice(index, 1)
}

function isUuidLike(value: string) {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value)
}

async function calculateTankVolume(target: 'start' | 'left') {
  if (!packingDialog.form || packingDialog.form.packing_type !== 'filling') return
  if (packingDialog.readOnly) return
  if (target === 'left' && packingDialog.form.tank_loss_calc_mode === 'ignore_loss') return
  const tankId = packingDialog.form.tank_id
  if (!tankId) return
  const depth = target === 'start'
    ? toNumber(packingDialog.form.tank_fill_start_depth)
    : toNumber(packingDialog.form.tank_fill_left_depth)
  if (depth == null || depth < 0) return

  const token = ++tankVolumeRequestToken[target]
  try {
    const { data, error } = await supabase.rpc('get_volume_by_tank', {
      p_tank_id: tankId,
      p_depth_mm: depth,
      p_temperature_c: DEFAULT_TANK_TEMPERATURE_C,
    })
    if (error) throw toRpcUserError(error)
    if (token !== tankVolumeRequestToken[target]) return
    const volume = toNumber(data)
    if (volume == null) return
    if (!packingDialog.form) return
    if (target === 'start') {
      packingDialog.form.tank_fill_start_volume = formatVolumeInputValue(volume)
    } else {
      packingDialog.form.tank_left_volume = formatVolumeInputValue(volume)
    }
  } catch (err) {
    console.error(err)
    const key = target === 'start' ? 'tank_fill_start_depth' : 'tank_fill_left_depth'
    packingDialog.errors[key] = formatRpcErrorMessage(err, {
      fallbackKey: 'batch.packaging.errors.tankVolumeCalcFailed',
    })
    toast.error(packingDialog.errors[key])
  }
}

function scheduleTankVolumeCalc(target: 'start' | 'left') {
  if (target === 'start') {
    if (tankVolumeStartTimer != null) window.clearTimeout(tankVolumeStartTimer)
    tankVolumeStartTimer = window.setTimeout(() => {
      tankVolumeStartTimer = null
      void calculateTankVolume('start')
    }, TANK_VOLUME_CALC_DEBOUNCE_MS)
    return
  }
  if (tankVolumeLeftTimer != null) window.clearTimeout(tankVolumeLeftTimer)
  tankVolumeLeftTimer = window.setTimeout(() => {
    tankVolumeLeftTimer = null
    void calculateTankVolume('left')
  }, TANK_VOLUME_CALC_DEBOUNCE_MS)
}

function markMovementQtyTouched() {
  packingMovementQtyTouched.value = true
}

function remainingVolumeForDisposeAutoFillLiters() {
  if (totalProductVolume.value == null) return null
  let processed = persistedProcessedVolume.value
  if (packingDialog.form?.id) {
    const existing = packingEvents.value.find((event) => event.id === packingDialog.form?.id)
    if (existing) processed -= processedVolumeFromPackingEvent(existing)
  }
  const remaining = totalProductVolume.value - processed
  if (!Number.isFinite(remaining)) return null
  return Math.max(remaining, 0)
}

function autoFillDisposeVolumeQty() {
  if (!packingDialog.form || packingDialog.form.packing_type !== 'dispose') return
  const remainingLiters = remainingVolumeForDisposeAutoFillLiters()
  if (remainingLiters == null) return
  const qty = convertFromLiters(remainingLiters, resolveUomCode(packingDialog.form.volume_uom)) ?? remainingLiters
  if (!Number.isFinite(qty)) return
  packingDialog.form.volume_qty = String(qty)
  delete packingDialog.errors.volume_qty
}

function defaultFillingStartVolumeInput() {
  if (totalProductVolume.value == null) return ''
  const remaining = totalProductVolume.value - persistedProcessedVolume.value
  if (!Number.isFinite(remaining)) return ''
  return formatVolumeInputValue(Math.max(remaining, 0))
}

async function savePackingEvent(addAnother: boolean) {
  if (packingDialog.readOnly) return
  if (!packingDialog.form || !batchId.value) return
  packingDialog.errors = {}
  packingDialog.globalError = ''
  const errors = validatePackingForm(packingDialog.form)
  if (Object.keys(errors).length) {
    packingDialog.errors = errors
    return
  }
  try {
    const savedEventId = packingDialog.form.id ?? null
    const savedType = packingDialog.form.packing_type
    const wasEditing = packingDialog.editing
    packingDialog.loading = true
    await persistPackingEvent(packingDialog.form, packingDialog.editing)
    await loadPackingEvents()
    showPackingNotice(t('batch.packaging.toast.saved'))
    const highlightId = wasEditing
      ? savedEventId
      : (packingEvents.value[packingEvents.value.length - 1]?.id ?? null)
    if (highlightId) highlightPackingEvent(highlightId)
    if (addAnother) {
      packingDialog.open = true
      packingDialog.form = newPackingForm(savedType)
      syncIgnoredTankLeftVolume()
      packingDialog.editing = false
      packingDialog.readOnly = false
      packingMovementQtyTouched.value = false
    } else {
      packingDialog.open = false
      packingDialog.form = null
      packingDialog.editing = false
      packingDialog.readOnly = false
      if (isPackingPage.value && routeEventId()) void clearPackingEventQuery()
    }
  } catch (err) {
    console.error(err)
    const detail = extractErrorMessage(err)
    packingDialog.globalError = detail
      ? `${t('batch.packaging.errors.saveFailed')} (${detail})`
      : t('batch.packaging.errors.saveFailed')
    toast.error(packingDialog.globalError)
  } finally {
    packingDialog.loading = false
  }
}

function validateRelationForm(form: RelationFormState) {
  const errors: Record<string, string> = {}
  if (!form.relation_type) errors.relation_type = t('batch.relation.errors.typeRequired')
  if (!form.src_batch_id) errors.src_batch_id = t('batch.relation.errors.srcRequired')
  if (!form.dst_batch_id) errors.dst_batch_id = t('batch.relation.errors.dstRequired')
  if (form.src_batch_id && form.dst_batch_id && form.src_batch_id === form.dst_batch_id) {
    errors.dst_batch_id = t('batch.relation.errors.sameBatch')
  }
  const qty = toNumber(form.quantity)
  if (form.quantity && qty == null) errors.quantity = t('batch.relation.errors.quantityInvalid')
  if (qty != null && !form.uom_id) errors.uom_id = t('batch.relation.errors.uomRequired')
  if (!form.effective_at) errors.effective_at = t('batch.relation.errors.effectiveRequired')
  return errors
}

async function saveRelation() {
  if (!relationDialog.form) return
  relationDialog.errors = {}
  relationDialog.globalError = ''
  const errors = validateRelationForm(relationDialog.form)
  if (Object.keys(errors).length) {
    relationDialog.errors = errors
    return
  }
  try {
    relationDialog.loading = true
    const tenant = await ensureTenant()
    const payload = {
      tenant_id: tenant,
      src_batch_id: relationDialog.form.src_batch_id,
      dst_batch_id: relationDialog.form.dst_batch_id,
      relation_type: relationDialog.form.relation_type,
      quantity: toNumber(relationDialog.form.quantity),
      uom_id: relationDialog.form.uom_id || null,
      ratio: toNumber(relationDialog.form.ratio),
      effective_at: fromInputDateTime(relationDialog.form.effective_at) ?? new Date().toISOString(),
    }
    if (relationDialog.editing && relationDialog.form.id) {
      const { error } = await supabase
        .from('mes_batch_relation')
        .update(payload)
        .eq('id', relationDialog.form.id)
      if (error) throw error
    } else {
      const { error } = await supabase
        .from('mes_batch_relation')
        .insert(payload)
      if (error) throw error
    }
    relationDialog.open = false
    await loadBatchRelations()
  } catch (err) {
    console.error(err)
    relationDialog.globalError = t('batch.relation.errors.saveFailed')
  } finally {
    relationDialog.loading = false
  }
}

async function deleteRelation(row: BatchRelationRow) {
  const confirmed = await requestConfirmation({
    title: t('common.delete'),
    message: t('batch.relation.confirmDelete'),
    confirmLabel: t('common.delete'),
    tone: 'danger',
  })
  if (!confirmed) return
  try {
    const { error } = await supabase
      .from('mes_batch_relation')
      .delete()
      .eq('id', row.id)
    if (error) throw error
    await loadBatchRelations()
  } catch (err) {
    console.error(err)
  }
}

async function deletePackingEvent(event: PackingEvent) {
  const confirmed = await requestConfirmation({
    title: t('common.delete'),
    message: t('batch.packaging.confirmDelete'),
    confirmLabel: t('common.delete'),
    tone: 'danger',
  })
  if (!confirmed) return
  try {
    if (event.packing_type === 'filling') {
      await rollbackFillingPackingEvent(event)
    } else {
      const { error } = await supabase
        .from('inv_movements')
        .update({ status: 'void' })
        .eq('id', event.id)
      if (error) throw error
    }
    await loadPackingEvents()
    if (highlightedPackingEventId.value === event.id) clearHighlightedPackingEvent()
    showPackingNotice(t('batch.packaging.toast.deleted'))
  } catch (err) {
    console.error(err)
    packingDialog.globalError = t('batch.packaging.errors.deleteFailed')
    toast.error(formatRpcErrorMessage(err, {
      fallbackKey: 'batch.packaging.errors.deleteFailed',
    }))
  }
}

async function rollbackFillingPackingEvent(event: PackingEvent) {
  const batchCode = batch.value?.batch_code || 'BATCH'
  const rollbackDoc = {
    doc_no: `PFR-${batchCode}-${Date.now()}-${Math.random().toString(16).slice(2, 8)}`,
    movement_at: new Date().toISOString(),
    filling_movement_id: event.id,
    reason: 'packing_event_deleted',
    notes: 'Rollback deleted filling packing event',
    meta: {
      source: 'packing',
      movement_intent: 'PACKAGE_FILL_ROLLBACK',
      idempotency_key: `packing_filling_rollback:${event.id}`,
    },
  }
  const { error } = await supabase.rpc('product_filling_rollback', {
    p_doc: rollbackDoc,
  })
  if (error) throw toRpcUserError(error)
}

type RootSourceLot = {
  id: string
  uom_id: string
  site_id: string
  lot_no: string | null
  produced_at: string | null
}

async function resolveRootSourceLot(batchIdValue: string, preferredSiteId?: string | null): Promise<RootSourceLot | null> {
  const { data: candidates, error: candidateError } = await supabase
    .from('lot')
    .select('id, uom_id, site_id, lot_no, produced_at')
    .eq('batch_id', batchIdValue)
    .neq('status', 'void')
    .gt('qty', 0)
    .order('produced_at', { ascending: false })
    .order('created_at', { ascending: false })
    .limit(50)
  let filteredCandidates = candidates
  if (!candidateError && preferredSiteId) {
    filteredCandidates = (candidates ?? []).filter((row: any) => row.site_id === preferredSiteId)
  }
  if (candidateError) throw candidateError
  if (!filteredCandidates?.length) return null

  const candidateIds = filteredCandidates
    .map((row) => row.id)
    .filter((value): value is string => typeof value === 'string' && !!value)
  if (!candidateIds.length) return null

  const { data: roots, error: rootError } = await supabase
    .from('lot_edge')
    .select('to_lot_id')
    .is('from_lot_id', null)
    .eq('edge_type', 'PRODUCE')
    .in('to_lot_id', candidateIds)
  if (rootError) throw rootError
  if (!roots?.length) return null

  const rootLotIds = new Set(
    roots
      .map((row) => row.to_lot_id)
      .filter((value): value is string => typeof value === 'string' && !!value),
  )
  for (const candidate of filteredCandidates) {
    if (rootLotIds.has(candidate.id) && candidate.uom_id && candidate.site_id) {
      return {
        id: candidate.id as string,
        uom_id: candidate.uom_id as string,
        site_id: candidate.site_id as string,
        lot_no: typeof candidate.lot_no === 'string' ? candidate.lot_no : null,
        produced_at: typeof candidate.produced_at === 'string' ? candidate.produced_at : null,
      }
    }
  }
  return null
}

async function resolveFillingSourceLot(batchIdValue: string) {
  const { data: sourceLotId, error: rpcError } = await supabase.rpc('get_packing_source_lotid', {
    p_batch_id: batchIdValue,
  })
  if (rpcError) throw toRpcUserError(rpcError)
  if (!sourceLotId || typeof sourceLotId !== 'string') return null

  const { data: lotRow, error: lotError } = await supabase
    .from('lot')
    .select('id, uom_id, site_id, lot_no, produced_at')
    .eq('id', sourceLotId)
    .maybeSingle()
  if (lotError) throw lotError
  if (!lotRow?.id || !lotRow?.uom_id || !lotRow?.site_id) return null

  return {
    id: String(lotRow.id),
    uom_id: String(lotRow.uom_id),
    site_id: String(lotRow.site_id),
    lot_no: typeof lotRow.lot_no === 'string' ? lotRow.lot_no : null,
    produced_at: typeof lotRow.produced_at === 'string' ? lotRow.produced_at : null,
  }
}

function packingChronologyErrorMessage(sourceLot: RootSourceLot, movementDate: string, sourceDate: string, sourceLabel: string) {
  const lotLabel = sourceLot.lot_no || sourceLot.id
  if (String(locale.value ?? '').toLowerCase().startsWith('ja')) {
    return `移動日は${sourceLabel}より前にできません。 ロット: ${lotLabel} 移動日: ${movementDate} ${sourceLabel}: ${sourceDate}`
  }
  return `Movement date cannot be before ${sourceLabel}. Lot: ${lotLabel} Movement date: ${movementDate} ${sourceLabel}: ${sourceDate}`
}

function assertPackingSourceLotChronology(sourceLot: RootSourceLot, movementAt: string) {
  const movementDate = normalizeDateOnly(movementAt)
  if (!movementDate) return

  const batchActualStartDate = normalizeDateOnly(batch.value?.actual_start)
  const sourceProducedDate = normalizeDateOnly(sourceLot.produced_at)
  const sourceDate = batchActualStartDate || sourceProducedDate
  if (!sourceDate) {
    console.warn('Packing source lot chronology check skipped because batch actual_start and lot produced_at are unavailable', {
      lotId: sourceLot.id,
    })
    return
  }

  if (movementDate < sourceDate) {
    const sourceLabel = batchActualStartDate
      ? (String(locale.value ?? '').toLowerCase().startsWith('ja') ? 'バッチ実績開始日' : 'batch actual start date')
      : (String(locale.value ?? '').toLowerCase().startsWith('ja') ? 'ロット製造日' : 'lot produced date')
    throw new Error(packingChronologyErrorMessage(sourceLot, movementDate, sourceDate, sourceLabel))
  }
}

async function callProductFilling(payload: Record<string, any>) {
  const { error } = await supabase.rpc('product_filling', { p_doc: payload })
  if (error) throw toRpcUserError(error, { fallbackKey: 'batch.packaging.errors.saveFailed' })
}

async function callProductMove(payload: Record<string, any>) {
  const { error } = await supabase.rpc('product_move', { p_doc: payload })
  if (error) throw toRpcUserError(error, { fallbackKey: 'batch.packaging.errors.saveFailed' })
}

async function persistPackingEvent(form: PackingFormState, isEditing: boolean) {
  if (!batchId.value) return
  const batchCode = batch.value?.batch_code ?? ''
  const volumeQty = isVolumeType(form.packing_type) ? toNumber(form.volume_qty) : null
  const volumeUomId = resolveUomId(form.volume_uom)
  const lineUomId = resolveLitersUomId()
  const packingId = form.id ?? generateLocalId()
  const movementAt = dateOnlyToUtcStartOfDayIso(form.event_time)
  if (!movementAt) throw new Error(t('batch.packaging.errors.eventTimeRequired'))
  const docNo = `PACK-${batchCode}-${Date.now()}`
  const includeTank = form.packing_type === 'filling' || form.packing_type === 'ship' || form.packing_type === 'transfer'
  const selectedTank = tankOptions.value.find((row) => row.value === form.tank_id)
  const fillingLinesMeta = form.filling_lines.map((line) => ({
    id: line.id,
    package_id: line.package_type_id,
    package_type_id: line.package_type_id,
    qty: toNumber(line.qty),
    volume: isPackageVolumeFixed(line.package_type_id) ? null : resolveFillingLineVolumeFromForm(line),
    lot_code: line.lot_code ? line.lot_code.trim() : null,
    sample_flg: Boolean(line.sample_flg),
  }))
  const derivedFillingQty = form.packing_type === 'filling'
    ? computeFillingTotals(form.filling_lines).totalVolume
    : null
  const derivedFillingSiteId = form.packing_type === 'filling'
    ? resolveProduceSiteId(batch.value)
    : null
  const tankValues = form.packing_type === 'filling' ? tankLossValuesFromForm(form) : null
  const packingMeta = {
    source: 'packing',
    batch_id: batchId.value,
    batch_code: batchCode,
    packing_id: packingId,
    packing_type: form.packing_type,
    memo: form.memo ? form.memo.trim() : null,
    volume_qty: volumeQty,
    volume_uom: volumeUomId || null,
    movement_site_id: form.packing_type === 'filling'
      ? (derivedFillingSiteId || null)
      : (form.movement_site_id || null),
    movement_qty: form.packing_type === 'filling'
      ? derivedFillingQty
      : (form.movement_qty ? toNumber(form.movement_qty) : null),
    movement_memo: form.packing_type === 'filling'
      ? null
      : (form.movement_memo ? form.movement_memo.trim() : null),
    filling_lines: fillingLinesMeta,
    tank_id: includeTank ? (form.tank_id || null) : null,
    tank_no: includeTank ? (selectedTank?.code ?? null) : null,
    tank_fill_start_depth: toNumber(form.tank_fill_start_depth),
    tank_fill_start_volume: tankValues?.startVolume ?? toNumber(form.tank_fill_start_volume),
    tank_fill_left_depth: toNumber(form.tank_fill_left_depth),
    tank_left_volume: tankValues?.tankLeftVolume ?? toNumber(form.tank_left_volume),
    sample_volume: tankValues?.sampleVolume ?? toNumber(form.sample_volume),
    tank_loss_calc_mode: form.packing_type === 'filling' ? (tankValues?.mode ?? form.tank_loss_calc_mode) : null,
    tank_loss_volume: form.packing_type === 'filling' ? (tankValues?.tankLossVolume ?? tankLossVolume.value) : null,
  }

  if (form.packing_type === 'filling') {
    if (isEditing) {
      throw new Error('Editing Filling events is not supported. Delete and re-create the event.')
    }
    const sourceLot = await resolveFillingSourceLot(batchId.value)
    if (!sourceLot) {
      throw new Error('Source lot for filling is not found. Run product_produce first.')
    }
    await assertPackingSourceLotChronology(sourceLot, movementAt)
    const sourceSiteId = sourceLot.site_id
    const sourceUomId = sourceLot.uom_id
    const sourceUomCode = resolveUomCode(sourceUomId)
    const tankLossQtyLiters = tankValues?.tankLossVolume ?? 0
    if (tankLossQtyLiters < 0) {
      throw new Error('Tank loss volume must be greater than or equal to 0.')
    }
    const sampleQtyLiters = tankValues?.sampleVolume ?? toNumber(form.sample_volume) ?? computeFillingSampleVolume(form.filling_lines)
    if (sampleQtyLiters < 0) {
      throw new Error('Sample volume must be greater than or equal to 0.')
    }
    const effectiveLossQtyLiters = tankValues?.effectiveLossVolume ?? normalizeLitersForCalculation(tankLossQtyLiters + sampleQtyLiters) ?? 0
    const lossQtySourceUom = convertFromLitersStrict(effectiveLossQtyLiters, sourceUomCode)
    if (lossQtySourceUom == null) {
      throw new Error(t('batch.packaging.errors.fillingUomConversionFailed'))
    }

    const lines = form.filling_lines
      .filter((line) => !line.sample_flg)
      .map((line, index) => {
        const volumeFix = isPackageVolumeFixed(line.package_type_id)
        const qtyUnits = toNumber(line.qty)
        const lineVolumeLiters = resolveFillingLineVolumeFromForm(line)
        if (lineVolumeLiters == null || lineVolumeLiters <= 0) return null
        if (volumeFix && (qtyUnits == null || qtyUnits <= 0 || !Number.isInteger(qtyUnits))) return null
        if (!volumeFix && qtyUnits != null && (qtyUnits <= 0 || !Number.isInteger(qtyUnits))) return null
        const lineQtySourceUom = convertFromLitersStrict(lineVolumeLiters, sourceUomCode)
        if (lineQtySourceUom == null) {
          throw new Error(t('batch.packaging.errors.fillingUomConversionFailed'))
        }
        return {
          line_no: index + 1,
          lot_no: line.lot_code ? line.lot_code.trim() : null,
          package_id: line.package_type_id || null,
          qty: lineQtySourceUom,
          unit: qtyUnits ?? null,
          meta: {
            unit_count: qtyUnits ?? null,
            input_volume_l: volumeFix ? null : lineVolumeLiters,
            volume_fix_flg: volumeFix,
            sample_flg: false,
          },
        }
      })
      .filter((line): line is NonNullable<typeof line> => line !== null)
    if (!lines.length) {
      throw new Error(t('batch.packaging.errors.nonSampleRequired'))
    }
    const totalFillQty = computeFillingTotals(form.filling_lines).totalVolume ?? 0

    const fillPayload = {
      doc_no: docNo,
      movement_at: movementAt,
      src_site_id: sourceSiteId,
      dest_site_id: sourceSiteId,
      batch_id: batchId.value,
      from_lot_id: sourceLot.id,
      uom_id: sourceUomId,
      tank_id: form.tank_id || null,
      loss_qty: lossQtySourceUom,
      notes: form.memo ? form.memo.trim() : null,
      meta: {
        ...packingMeta,
        movement_site_id: sourceSiteId,
        movement_qty: totalFillQty,
        movement_intent: 'PACKAGE_FILL',
        idempotency_key: `packing_fill:${batchId.value}:${packingId}`,
      },
      lines,
    }
    await callProductFilling(fillPayload)
    return
  }

  if (form.packing_type === 'transfer') {
    if (isEditing) {
      throw new Error('Editing Transfer events is not supported. Delete and re-create the event.')
    }

    const dstSiteId = form.movement_site_id || null
    if (!dstSiteId) throw new Error(t('batch.packaging.errors.siteRequired'))

    const preferredSrcSiteId = resolveProduceSiteId(batch.value)
    const sourceLot = await resolveRootSourceLot(batchId.value, preferredSrcSiteId)
      ?? await resolveRootSourceLot(batchId.value, null)
    if (!sourceLot) {
      throw new Error('Root source lot for transfer is not found. Run product_produce first.')
    }
    await assertPackingSourceLotChronology(sourceLot, movementAt)

    const movementQty = toNumber(form.movement_qty)
    if (movementQty == null || movementQty <= 0) {
      throw new Error(t('batch.packaging.errors.movementQtyRequired'))
    }

    const movementQtyLiters = convertToLiters(movementQty, resolveUomCode(volumeUomId)) ?? movementQty
    const sourceUomCode = resolveUomCode(sourceLot.uom_id)
    const sourceQty = convertFromLiters(movementQtyLiters, sourceUomCode) ?? movementQtyLiters

    const movePayload = {
      doc_no: docNo,
      movement_at: movementAt,
      movement_intent: 'INTERNAL_TRANSFER',
      src_site: sourceLot.site_id,
      dst_site: dstSiteId,
      src_lot_id: sourceLot.id,
      qty: sourceQty,
      uom_id: sourceLot.uom_id,
      tax_decision_code: 'NON_TAXABLE_REMOVAL',
      reason: form.reason ? form.reason.trim() : null,
      notes: form.memo ? form.memo.trim() : null,
      meta: {
        ...packingMeta,
        movement_intent: 'INTERNAL_TRANSFER',
        idempotency_key: `packing_transfer:${batchId.value}:${packingId}`,
      },
    }

    await callProductMove(movePayload)
    return
  }

  if (form.packing_type === 'ship') {
    if (isEditing) {
      throw new Error('Editing Ship events is not supported. Delete and re-create the event.')
    }

    const dstSiteId = form.movement_site_id || null
    if (!dstSiteId) throw new Error(t('batch.packaging.errors.siteRequired'))

    const preferredSrcSiteId = resolveProduceSiteId(batch.value)
    const sourceLot = await resolveRootSourceLot(batchId.value, preferredSrcSiteId)
      ?? await resolveRootSourceLot(batchId.value, null)
    if (!sourceLot) {
      throw new Error('Root source lot for ship is not found. Run product_produce first.')
    }
    await assertPackingSourceLotChronology(sourceLot, movementAt)

    const movementQty = toNumber(form.movement_qty)
    if (movementQty == null || movementQty <= 0) {
      throw new Error(t('batch.packaging.errors.movementQtyRequired'))
    }

    const movementQtyLiters = convertToLiters(movementQty, resolveUomCode(volumeUomId)) ?? movementQty
    const sourceUomCode = resolveUomCode(sourceLot.uom_id)
    const sourceQty = convertFromLiters(movementQtyLiters, sourceUomCode) ?? movementQtyLiters

    const movePayload = {
      doc_no: docNo,
      movement_at: movementAt,
      movement_intent: 'SHIP_DOMESTIC',
      src_site: sourceLot.site_id,
      dst_site: dstSiteId,
      src_lot_id: sourceLot.id,
      qty: sourceQty,
      uom_id: sourceLot.uom_id,
      tax_decision_code: 'NON_TAXABLE_REMOVAL',
      reason: form.reason ? form.reason.trim() : null,
      notes: form.memo ? form.memo.trim() : null,
      meta: {
        ...packingMeta,
        movement_intent: 'SHIP_DOMESTIC',
        idempotency_key: `packing_ship:${batchId.value}:${packingId}`,
      },
    }

    await callProductMove(movePayload)
    return
  }

  const movementPayload = {
    doc_no: isEditing ? undefined : docNo,
    doc_type: mapPackingDocType(form.packing_type),
    status: 'posted',
    movement_at: movementAt,
    src_site_id: null,
    dest_site_id: isMovementType(form.packing_type) ? (form.movement_site_id || null) : null,
    reason: form.reason ? form.reason.trim() : null,
    notes: form.memo ? form.memo.trim() : null,
    meta: packingMeta,
  }

  let movementId = form.id ?? ''
  if (isEditing && form.id) {
    const { error } = await supabase
      .from('inv_movements')
      .update(movementPayload)
      .eq('id', form.id)
    if (error) throw error
    movementId = form.id
    const { error: deleteError } = await supabase
      .from('inv_movement_lines')
      .delete()
      .eq('movement_id', movementId)
    if (deleteError) throw deleteError
  } else {
    const { data, error } = await supabase
      .from('inv_movements')
      .insert(movementPayload)
      .select('id')
      .single()
    if (error) throw error
    movementId = data.id
  }

  const lines: Array<Record<string, any>> = []
  if (volumeQty != null) {
    const packageId = defaultPackageId()
    if (!packageId) {
      throw new Error('No package configured for volume-only movement.')
    }
    const volumeLiters = convertToLiters(volumeQty, resolveUomCode(volumeUomId))
    lines.push({
      movement_id: movementId,
      line_no: 1,
      package_id: packageId,
      batch_id: batchId.value,
      qty: volumeLiters ?? volumeQty,
      uom_id: lineUomId,
      notes: null,
      meta: { volume_uom_id: volumeUomId || null },
    })
  }

  if (lines.length) {
    const { error: lineError } = await supabase.from('inv_movement_lines').insert(lines)
    if (lineError) throw lineError
  }
}

function validatePackingForm(form: PackingFormState) {
  const errors: Record<string, string> = {}
  if (!form.packing_type) errors.packing_type = t('batch.packaging.errors.typeRequired')
  if (!normalizeDateOnly(form.event_time)) errors.event_time = t('batch.packaging.errors.eventTimeRequired')
  if (isVolumeType(form.packing_type)) {
    const qty = toNumber(form.volume_qty)
    if (qty == null || qty <= 0) errors.volume_qty = t('batch.packaging.errors.volumeRequired')
    if (!form.volume_uom) errors.volume_uom = t('batch.packaging.errors.volumeUomRequired')
  }
  if (isMovementType(form.packing_type)) {
    if (!form.movement_site_id) errors.movement_site_id = t('batch.packaging.errors.siteRequired')
    else if (!isMovementSiteAllowed(form.packing_type, form.movement_site_id)) {
      errors.movement_site_id = t('batch.packaging.errors.siteTypeInvalid')
    }
    const qty = toNumber(form.movement_qty)
    if (qty == null || qty <= 0) errors.movement_qty = t('batch.packaging.errors.movementQtyRequired')
  }
  if (form.packing_type === 'filling') {
    const startDepth = toNumber(form.tank_fill_start_depth)
    if (startDepth == null || startDepth < 0) errors.tank_fill_start_depth = t('batch.packaging.errors.depthRequired')
    const leftDepth = toNumber(form.tank_fill_left_depth)
    if (leftDepth == null || leftDepth < 0) errors.tank_fill_left_depth = t('batch.packaging.errors.depthRequired')
    const tankValues = tankLossValuesFromForm(form)
    if (tankValues.startVolume == null || tankValues.startVolume < 0) {
      errors.tank_fill_start_volume = t('batch.packaging.errors.tankFillStartRequired')
    }
    const enteredSampleVolume = toNumber(form.sample_volume)
    if (enteredSampleVolume != null && enteredSampleVolume < 0) {
      errors.sample_volume = t('batch.packaging.errors.sampleVolumeNegative')
    }
    if (tankValues.mode === 'ignore_loss' && tankValues.tankLeftVolume != null && tankValues.tankLeftVolume < 0) {
      errors.tank_left_volume = t('batch.packaging.errors.tankLeftNegative')
    }
    if (tankValues.mode === 'calculate_loss' && (tankValues.tankLeftVolume == null || tankValues.tankLeftVolume < 0)) {
      errors.tank_left_volume = t('batch.packaging.errors.tankLeftRequired')
    }
    if (tankValues.mode === 'calculate_loss' && tankValues.tankLossVolume != null && tankValues.tankLossVolume < 0) {
      errors.tank_left_volume = t('batch.packaging.errors.tankLossNegative')
    }
    if (!form.filling_lines.length) {
      errors.filling_lines = t('batch.packaging.errors.fillingRequired')
    } else {
      const hasInventoryLine = form.filling_lines.some((line) => !line.sample_flg)
      if (!hasInventoryLine) {
        errors.filling_lines = t('batch.packaging.errors.nonSampleRequired')
      }
      const invalid = form.filling_lines.some((line) => {
        if (!line.package_type_id) return true
        const volumeFix = isPackageVolumeFixed(line.package_type_id)
        if (volumeFix) {
          const qty = toNumber(line.qty)
          if (qty == null || qty < 1 || !Number.isInteger(qty)) return true
          const unitVolume = resolvePackageUnitVolume(line.package_type_id)
          if (unitVolume == null || unitVolume <= 0) return true
        } else {
          const volume = toNumber(line.volume)
          if (volume == null || volume <= 0) return true
          const qty = toNumber(line.qty)
          if (qty != null && (qty < 1 || !Number.isInteger(qty))) return true
        }
        return typeof line.sample_flg !== 'boolean'
      })
      if (invalid) errors.filling_lines = t('batch.packaging.errors.fillingLineInvalid')
    }
  }
  return errors
}

function computeFillingTotals(lines: PackingFillingLineForm[]) {
  let totalUnits = 0
  let totalMilliliters = 0
  let hasMissing = false
  lines.forEach((line) => {
    if (line.sample_flg) return
    const lineVolume = resolveFillingLineVolumeFromForm(line)
    if (lineVolume == null) {
      hasMissing = true
      return
    }
    const qty = toNumber(line.qty)
    if (qty != null && Number.isFinite(qty)) totalUnits += qty
    totalMilliliters += litersToMilliliters(lineVolume) ?? 0
  })
  return {
    totalUnits,
    totalVolume: hasMissing ? null : millilitersToLiters(totalMilliliters),
  }
}

function computeFillingSampleVolume(lines: PackingFillingLineForm[]) {
  const totalMilliliters = lines.reduce((sum, line) => {
    if (!line.sample_flg) return sum
    const lineVolume = resolveFillingLineVolumeFromForm(line)
    if (lineVolume == null) return sum
    return sum + (litersToMilliliters(lineVolume) ?? 0)
  }, 0)
  return millilitersToLiters(totalMilliliters) ?? 0
}

function resolvePackageUnitVolume(packageTypeId: string) {
  const row = resolvePackageOption(packageTypeId)
  if (!row || row.unit_volume == null) return null
  return convertToLitersStrict(row.unit_volume, resolveUomCode(row.volume_uom))
}

function formatFillingUnitVolume(packageTypeId: string) {
  const row = resolvePackageOption(packageTypeId)
  if (!row) return '—'
  const referenceValue = row.volume_fix_flg === false
    ? (row.max_volume ?? row.unit_volume)
    : row.unit_volume
  if (referenceValue == null) return '—'
  const uomCode = resolveUomCode(row.volume_uom)
  const qty = Number(referenceValue)
  const display = Number.isFinite(qty) ? formatVolumeNumber(qty, locale.value) : String(row.unit_volume)
  return uomCode ? `${display} ${uomCode}` : display
}

function resolvePackageCapacityReferenceLiters(packageTypeId: string) {
  const row = resolvePackageOption(packageTypeId)
  if (!row) return null
  const referenceValue = row.max_volume ?? row.unit_volume
  const liters = convertToLitersStrict(referenceValue, resolveUomCode(row.volume_uom))
  return normalizeLitersForCalculation(liters)
}

function isFillingLineCapacityExceeded(line: PackingFillingLineForm) {
  if (!line.package_type_id || isPackageVolumeFixed(line.package_type_id)) return false
  const lineVolumeLiters = resolveFillingLineVolumeFromForm(line)
  const capacityLiters = resolvePackageCapacityReferenceLiters(line.package_type_id)
  if (lineVolumeLiters == null || capacityLiters == null || capacityLiters <= 0) return false
  const count = toNumber(line.qty)
  const limitLiters = count != null && count > 0 ? capacityLiters * count : capacityLiters
  const lineMilliliters = litersToMilliliters(lineVolumeLiters)
  const limitMilliliters = litersToMilliliters(limitLiters)
  if (lineMilliliters == null || limitMilliliters == null) return false
  return lineMilliliters > limitMilliliters
}

function formatFillingLineAverageVolume(line: PackingFillingLineForm) {
  if (!line.package_type_id || isPackageVolumeFixed(line.package_type_id)) return ''
  const count = toNumber(line.qty)
  if (count == null || count <= 0) return ''
  const lineVolumeLiters = resolveFillingLineVolumeFromForm(line)
  if (lineVolumeLiters == null) return ''
  const average = normalizeLitersForCalculation(lineVolumeLiters / count)
  return average == null ? '' : formatVolumeValue(average)
}

function formatFillingLineTotal(line: PackingFillingLineForm) {
  const lineVolume = resolveFillingLineVolumeFromForm(line)
  if (lineVolume == null) return '—'
  return formatVolumeValue(lineVolume)
}

function formatFillingTotals(totals: { totalUnits: number, totalVolume: number | null }) {
  const volumeLabel = totals.totalVolume != null ? formatVolumeValue(totals.totalVolume) : '—'
  return t('batch.packaging.dialog.fillingTotals.summary', { units: totals.totalUnits, volume: volumeLabel })
}

function formatPackingType(type: PackingType) {
  if (type === 'unpack') return t('batch.packaging.types.unpack')
  const match = packingTypeOptions.value.find((option) => option.value === type)
  return match?.label ?? type
}

function formatPackingDate(value: string) {
  if (!value) return '—'
  return formatDateOnly(value, locale.value)
}

function beerCategoryLabel(categoryValue: string | null | undefined) {
  if (!categoryValue) return '—'
  const normalized = categoryValue.trim()
  if (!normalized) return '—'
  return resolveAlcoholTypeLabel(beerCategoryLabelMap.value, normalized) ?? normalized
}

function formatPackingBeerCategory() {
  const attr = attrFields.value.find((field) => field.code === 'beer_category')
  const attrValue = attr?.value != null ? String(attr.value).trim() : ''
  if (attrValue) {
    const option = attr?.options.find((item) => String(item.value) === attrValue)
    if (option?.label) return option.label
    return beerCategoryLabel(attrValue)
  }
  if (recipeCategoryId.value) return beerCategoryLabel(recipeCategoryId.value)
  const metaValue =
    resolveMetaString(batch.value?.meta, 'beer_category') ??
    resolveMetaString(batch.value?.meta, 'category')
  if (metaValue) return beerCategoryLabel(metaValue)
  return '—'
}

function resolveTankCodeById(tankId: string | null | undefined) {
  if (!tankId) return ''
  const match = tankOptions.value.find((row) => row.value === tankId)
  return match?.code ?? ''
}

function formatPackingTankNo(event: PackingEvent) {
  const code = event.tank_no?.trim() || resolveTankCodeById(event.tank_id)
  return code || '—'
}

function resolvePackageCode(packageTypeId: string) {
  const row = packageCategories.value.find((item) => item.id === packageTypeId)
  return row?.package_code ?? packageTypeId
}

function formatPackingPackageInfo(event: PackingEvent) {
  if (event.packing_type === 'unpack') {
    const parts: string[] = []
    const packageCode = event.source_package_id ? resolvePackageCode(event.source_package_id) : ''
    const sourceLotNo = event.source_lot_no?.trim() ?? ''
    if (packageCode) parts.push(packageCode)
    if (sourceLotNo) parts.push(sourceLotNo)
    return parts.length ? parts.join(' / ') : '—'
  }
  if (!event.filling_lines.length) return '—'
  const codes = event.filling_lines
    .map((line) => resolvePackageCode(line.package_type_id))
    .filter((value, index, arr) => value && arr.indexOf(value) === index)
  if (!codes.length) return '—'
  return codes.join(', ')
}

function formatPackingNumber(event: PackingEvent) {
  if (event.packing_type === 'unpack') {
    let unpackUnits = event.unpack_units
    if ((unpackUnits == null || !Number.isFinite(unpackUnits)) && event.source_package_id) {
      const unpackVolume = packingTotalLineVolumeFromEvent(event)
      const packageUnitVolume = resolvePackageUnitVolume(event.source_package_id)
      if (unpackVolume != null && packageUnitVolume != null && packageUnitVolume > 0) {
        unpackUnits = unpackVolume / packageUnitVolume
      }
    }
    if (unpackUnits == null || !Number.isFinite(unpackUnits)) return '—'
    return unpackUnits.toLocaleString(undefined, { maximumFractionDigits: 3 })
  }
  if (!event.filling_lines.length) return '—'
  const totalUnits = fillingUnitsFromEvent(event.filling_lines, fillingCalculationOptions())
  if (!Number.isFinite(totalUnits)) return '—'
  return totalUnits.toLocaleString(undefined, { maximumFractionDigits: 0 })
}

function packingTankStartVolumeFromEvent(event: PackingEvent) {
  if (event.packing_type !== 'filling') return null
  if (event.tank_fill_start_volume == null) return null
  return Number.isFinite(event.tank_fill_start_volume) ? event.tank_fill_start_volume : null
}

function packingTankLeftVolumeFromEvent(event: PackingEvent) {
  if (event.packing_type !== 'filling') return null
  if (event.tank_left_volume == null) return null
  return Number.isFinite(event.tank_left_volume) ? event.tank_left_volume : null
}

function packingFillingPayoutFromEvent(event: PackingEvent) {
  if (event.packing_type === 'unpack') return eventVolumeInLiters(event)
  return derivePackingFillingPayoutFromEvent(event)
}

function packingTotalLineVolumeFromEvent(event: PackingEvent) {
  if (event.packing_type === 'unpack') {
    if (event.unpack_qty == null) return null
    return convertToLiters(event.unpack_qty, resolveUomCode(event.unpack_uom))
  }
  if (event.packing_type !== 'filling') return null
  return derivePackingTotalLineVolumeFromEvent(event, fillingCalculationOptions())
}

function packingFillingRemainingFromEvent(event: PackingEvent) {
  if (event.packing_type === 'unpack') {
    if (event.source_remaining_qty == null) return null
    return convertToLiters(event.source_remaining_qty, resolveUomCode(event.source_remaining_uom))
  }
  if (event.packing_type !== 'filling') return null
  return derivePackingFillingRemainingFromEvent(event, fillingCalculationOptions())
}

function formatPackingTankStartVolume(event: PackingEvent) {
  const value = packingTankStartVolumeFromEvent(event)
  if (value == null) return '—'
  return formatVolumeValue(value)
}

function formatPackingTankLeftVolume(event: PackingEvent) {
  const value = packingTankLeftVolumeFromEvent(event)
  if (value == null) return '—'
  return formatVolumeValue(value)
}

function formatPackingFillingPayout(event: PackingEvent) {
  const value = packingFillingPayoutFromEvent(event)
  if (value == null) return '—'
  return formatVolumeValue(value)
}

function formatPackingTotalLineVolume(event: PackingEvent) {
  const value = packingTotalLineVolumeFromEvent(event)
  if (value == null) return '—'
  return formatVolumeValue(value)
}

function formatPackingFillingRemaining(event: PackingEvent) {
  const value = packingFillingRemainingFromEvent(event)
  if (value == null) return '—'
  return formatVolumeValue(value)
}

function packingLossFromEvent(event: PackingEvent) {
  if (event.packing_type === 'unpack') {
    if (event.loss_qty == null) return null
    return convertToLiters(event.loss_qty, resolveUomCode(event.loss_uom))
  }
  if (event.packing_type !== 'filling') return null
  return derivePackingLossFromEvent(event, fillingCalculationOptions())
}

function formatPackingLoss(event: PackingEvent) {
  const loss = packingLossFromEvent(event)
  if (loss == null) return '—'
  return formatVolumeValue(loss)
}

function relationTypeLabel(value: string) {
  const match = relationTypeOptions.value.find((option) => option.value === value)
  return match?.label ?? value
}

function batchLabel(batchIdValue: string | null | undefined) {
  if (!batchIdValue) return '—'
  const match = batchAllOptions.value.find((row) => row.value === batchIdValue)
  return match?.label ?? batchIdValue
}

function uomLabel(uomId: string | null | undefined) {
  if (!uomId) return '—'
  const match = uomOptionsRaw.value.find((row) => row.id === uomId)
  if (match) return match.name ? `${match.code} - ${match.name}` : match.code
  return uomId
}

function formatDateTime(value: string | null | undefined) {
  if (!value) return '—'
  try {
    return new Date(value).toLocaleString()
  } catch {
    return value
  }
}

function formatNumber(value: number | null | undefined) {
  if (value == null || Number.isNaN(value)) return '—'
  return Number(value).toLocaleString(undefined, { maximumFractionDigits: 6 })
}

function resolveTankIdByCode(tankNo: string | null | undefined) {
  if (!tankNo) return null
  const value = tankNo.trim()
  if (!value) return null
  const match = tankOptions.value.find((row) => row.code === value)
  return match?.value ?? null
}

function showPackingNotice(message: string) {
  packingNotice.value = message
  window.setTimeout(() => {
    if (packingNotice.value === message) packingNotice.value = ''
  }, 3000)
}

function clearHighlightedPackingEvent() {
  highlightedPackingEventId.value = ''
  if (highlightedPackingTimer != null) {
    window.clearTimeout(highlightedPackingTimer)
    highlightedPackingTimer = null
  }
}

function highlightPackingEvent(eventId: string) {
  clearHighlightedPackingEvent()
  highlightedPackingEventId.value = eventId
  highlightedPackingTimer = window.setTimeout(() => {
    if (highlightedPackingEventId.value === eventId) {
      highlightedPackingEventId.value = ''
    }
    highlightedPackingTimer = null
  }, 3000)
}

watch(
  () => [packingDialog.form?.volume_qty, packingDialog.form?.packing_type],
  () => {
    if (!packingDialog.form || !showPackingMovementSection.value) return
    if (packingMovementQtyTouched.value) return
    if (packingDialog.form.packing_type === 'ship' || packingDialog.form.packing_type === 'transfer') {
      packingDialog.form.movement_qty = packingDialog.form.volume_qty || ''
    }
  }
)

watch(
  () => packingFillingSampleVolume.value,
  (total) => {
    if (!packingDialog.form || packingDialog.form.packing_type !== 'filling') return
    if (packingDialog.readOnly) return
    const hasSampleLine = packingDialog.form.filling_lines.some((line) => line.sample_flg)
    packingDialog.form.sample_volume = hasSampleLine ? String(total) : ''
  }
)

function syncIgnoredTankLeftVolume() {
  const form = packingDialog.form
  if (!form || form.packing_type !== 'filling') return
  if (form.tank_loss_calc_mode !== 'ignore_loss') return
  const values = tankLossValuesFromForm(form)
  form.tank_fill_left_depth = '0'
  form.tank_left_volume = values.tankLeftVolume == null ? '' : formatVolumeInputValue(values.tankLeftVolume)
}

watch(
  () => [
    packingDialog.form?.packing_type,
    packingDialog.form?.tank_loss_calc_mode,
    packingDialog.form?.tank_fill_start_volume,
    packingDialog.form?.sample_volume,
    packingFillingTotals.value.totalVolume,
  ],
  () => {
    if (packingDialog.readOnly) return
    syncIgnoredTankLeftVolume()
  }
)

watch(
  () => [packingDialog.form?.packing_type, packingDialog.form?.tank_fill_start_depth],
  () => {
    if (!packingDialog.form || packingDialog.form.packing_type !== 'filling') return
    const depth = toNumber(packingDialog.form.tank_fill_start_depth)
    if (!packingDialog.form.tank_id || depth == null || depth < 0) return
    delete packingDialog.errors.tank_fill_start_depth
    scheduleTankVolumeCalc('start')
  }
)

watch(
  () => [packingDialog.form?.packing_type, packingDialog.form?.tank_id, packingDialog.form?.tank_fill_left_depth, packingDialog.form?.tank_loss_calc_mode],
  () => {
    if (!packingDialog.form || packingDialog.form.packing_type !== 'filling') return
    if (packingDialog.form.tank_loss_calc_mode === 'ignore_loss') return
    const depth = toNumber(packingDialog.form.tank_fill_left_depth)
    if (!packingDialog.form.tank_id || depth == null || depth < 0) return
    if (suppressNextLeftTankVolumeCalc.value && depth === 0) {
      suppressNextLeftTankVolumeCalc.value = false
      return
    }
    suppressNextLeftTankVolumeCalc.value = false
    delete packingDialog.errors.tank_fill_left_depth
    scheduleTankVolumeCalc('left')
  }
)

function siteLabel(siteId?: string | null) {
  if (!siteId) return '—'
  const match = allSiteOptions.value.find((row) => row.value === siteId)
  return match?.label ?? '—'
}

function resolveBatchVolume(source: any): number | null {
  if (!source) return null
  if (source.actual_yield != null) {
    const uomCode = resolveUomCode(source.actual_yield_uom)
    const liters = convertToLiters(Number(source.actual_yield), uomCode)
    if (liters != null) return liters
  }
  const kpiRows = parseKpiArray(source.kpi)
  const actual = findKpiValue(kpiRows, 'volume', 'actual') ?? findKpiValue(kpiRows, 'volume_l', 'actual')
  if (actual != null) return actual
  const planned = findKpiValue(kpiRows, 'volume', 'planed') ?? findKpiValue(kpiRows, 'volume_l', 'planed')
  if (planned != null) return planned
  return resolveMetaNumber(source.meta, 'actual_product_volume')
}

function parseKpiArray(value: unknown) {
  if (!value) return []
  if (Array.isArray(value)) return value
  if (typeof value === 'string') {
    try {
      const parsed = JSON.parse(value)
      return Array.isArray(parsed) ? parsed : []
    } catch {
      return []
    }
  }
  return []
}

function findKpiValue(rows: any[], id: string, key: 'planed' | 'actual') {
  const match = rows.find((row) => row?.id === id)
  if (!match) return null
  return toNumber(match[key])
}

function resolveMetaLabel(meta: unknown) {
  if (!meta || typeof meta !== 'object' || Array.isArray(meta)) return null
  const label = (meta as Record<string, unknown>).label
  if (typeof label !== 'string') return null
  const trimmed = label.trim()
  return trimmed.length ? trimmed : null
}

function resolveMetaString(meta: unknown, key: string) {
  if (!meta || typeof meta !== 'object' || Array.isArray(meta)) return null
  const value = (meta as Record<string, unknown>)[key]
  if (typeof value !== 'string') return null
  const trimmed = value.trim()
  return trimmed.length ? trimmed : null
}

function resolveMetaNumber(meta: unknown, key: string) {
  if (!meta || typeof meta !== 'object' || Array.isArray(meta)) return null
  const value = (meta as Record<string, unknown>)[key]
  if (value === null || value === undefined) return null
  const num = Number(value)
  return Number.isNaN(num) ? null : num
}

function resolveProduceSiteId(source: any) {
  if (!source) return null
  const meta = (source.meta && typeof source.meta === 'object' && !Array.isArray(source.meta))
    ? source.meta as Record<string, any>
    : {}
  const candidates = [
    meta.manufacturing_site_id,
    meta.manufacture_site_id,
    meta.brew_site_id,
    meta.site_id,
    meta.dest_site_id,
    meta.movement_site_id,
  ]
  for (const value of candidates) {
    if (typeof value === 'string' && value.trim()) return value.trim()
  }
  return null
}

function extractErrorMessage(err: unknown) {
  if (!err) return ''
  if (typeof err === 'string') return err
  if (err instanceof Error) return err.message
  const rec = err as Record<string, unknown>
  const message = rec.message
  if (typeof message === 'string' && message.trim()) return message
  const details = rec.details
  if (typeof details === 'string' && details.trim()) return details
  const hint = rec.hint
  if (typeof hint === 'string' && hint.trim()) return hint
  return ''
}

function buildBatchMeta(meta: unknown) {
  const base = (meta && typeof meta === 'object' && !Array.isArray(meta))
    ? { ...(meta as Record<string, unknown>) }
    : {}
  const trimmed = batchForm.batch_label.trim()
  if (trimmed) base.label = trimmed
  else delete base.label

  const related = batchForm.related_batch_id
  if (related) base.related_batch_id = related
  else delete base.related_batch_id
  return base
}

function parseJsonValue(value: string) {
  const trimmed = value.trim()
  if (!trimmed) return null
  return JSON.parse(trimmed)
}

function toNumber(value: any): number | null {
  if (value === null || value === undefined || value === '') return null
  const num = Number(value)
  return Number.isFinite(num) ? num : null
}

function toInputDate(value: string | null | undefined) {
  return normalizeDateOnly(value)
}

function toInputDateTime(value: string | null | undefined) {
  if (!value) return ''
  try {
    const d = new Date(value)
    const pad = (n: number) => String(n).padStart(2, '0')
    const yyyy = d.getFullYear()
    const mm = pad(d.getMonth() + 1)
    const dd = pad(d.getDate())
    const hh = pad(d.getHours())
    const mi = pad(d.getMinutes())
    return `${yyyy}-${mm}-${dd}T${hh}:${mi}`
  } catch {
    return ''
  }
}

function fromInputDate(value: string) {
  return normalizeDateOnly(value) || null
}

function fromInputDateTime(value: string) {
  if (!value) return null
  try {
    return new Date(value).toISOString()
  } catch {
    return value
  }
}

function convertToLiters(size: number | null | undefined, uomCode: string | null | undefined) {
  if (size == null || Number.isNaN(Number(size))) return null
  if (!uomCode) return Number(size)
  switch (uomCode) {
    case 'L':
      return Number(size)
    case 'mL':
      return Number(size) / 1000
    case 'gal_us':
      return Number(size) * 3.78541
    default:
      return Number(size)
  }
}

function convertToLitersStrict(size: number | null | undefined, uomCode: string | null | undefined) {
  if (size == null || Number.isNaN(Number(size)) || !uomCode) return null
  switch (uomCode) {
    case 'L':
      return Number(size)
    case 'mL':
      return Number(size) / 1000
    case 'gal_us':
      return Number(size) * 3.78541
    default:
      return null
  }
}

function convertFromLiters(sizeInLiters: number | null | undefined, uomCode: string | null | undefined) {
  if (sizeInLiters == null || Number.isNaN(Number(sizeInLiters))) return null
  if (!uomCode) return Number(sizeInLiters)
  switch (uomCode) {
    case 'L':
      return Number(sizeInLiters)
    case 'mL':
      return Number(sizeInLiters) * 1000
    case 'gal_us':
      return Number(sizeInLiters) / 3.78541
    default:
      return Number(sizeInLiters)
  }
}

function normalizeLitersForCalculation(value: number | null | undefined) {
  const milliliters = litersToMilliliters(value)
  return millilitersToLiters(milliliters)
}

function convertFromLitersStrict(sizeInLiters: number | null | undefined, uomCode: string | null | undefined) {
  const normalizedLiters = normalizeLitersForCalculation(sizeInLiters)
  if (normalizedLiters == null || !uomCode) return null
  switch (uomCode) {
    case 'L':
      return normalizedLiters
    case 'mL':
      return litersToMilliliters(normalizedLiters)
    case 'gal_us':
      return normalizedLiters / 3.78541
    default:
      return null
  }
}

function formatVolumeValue(value: number | null | undefined) {
  return formatVolume(value, locale.value)
}

function formatVolumeInputValue(value: number | null | undefined) {
  if (value == null || Number.isNaN(Number(value))) return ''
  return Number(value).toFixed(VOLUME_DISPLAY_DECIMALS)
}

function newPackingForm(type: PackingType): PackingFormState {
  const isFilling = type === 'filling'
  return {
    packing_type: type,
    event_time: '',
    memo: '',
    volume_qty: '',
    volume_uom: defaultVolumeUomId(),
    movement_site_id: '',
    movement_qty: '',
    movement_memo: '',
    filling_lines: [],
    reason: '',
    tank_id: '',
    tank_fill_start_depth: '0',
    tank_fill_start_volume: isFilling ? defaultFillingStartVolumeInput() : '',
    tank_fill_left_depth: '0',
    tank_left_volume: isFilling ? '0' : '',
    tank_loss_calc_mode: isFilling ? DEFAULT_FILLING_TANK_LOSS_CALC_MODE : 'ignore_loss',
    sample_volume: '',
  }
}

onMounted(async () => {
  window.addEventListener('keydown', handlePackingShortcutKeydown)
  try {
    await ensureTenant()
    await Promise.all([loadBatchOptions(), loadBatchStatusOptions(), loadSites(), loadBeerCategories(), loadTankOptions(), loadVolumeUoms(), loadUoms(), fetchPackageCategories(), loadPackingEvents(), loadBatchRelations()])
  } catch (err) {
    console.error(err)
    toast.error(formatRpcErrorMessage(err))
  }
})

onBeforeUnmount(() => {
  window.removeEventListener('keydown', handlePackingShortcutKeydown)
  clearHighlightedPackingEvent()
  if (tankVolumeStartTimer != null) {
    window.clearTimeout(tankVolumeStartTimer)
    tankVolumeStartTimer = null
  }
  if (tankVolumeLeftTimer != null) {
    window.clearTimeout(tankVolumeLeftTimer)
    tankVolumeLeftTimer = null
  }
})
</script>
