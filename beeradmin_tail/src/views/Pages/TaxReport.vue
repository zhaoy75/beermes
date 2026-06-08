<template>
  <AdminLayout>
    <PageBreadcrumb :pageTitle="pageTitle" />
    <div class="min-h-screen bg-white p-4 text-gray-900">
      <div class="w-full space-y-4">
        <header class="flex flex-col gap-3 md:flex-row md:items-center md:justify-between">
          <div>
            <h1 class="text-xl font-semibold">{{ t('taxReport.title') }}</h1>
            <p class="text-sm text-gray-500">{{ t('taxReport.subtitle') }}</p>
          </div>
          <div class="flex flex-wrap items-center gap-2">
            <button
              class="rounded border border-gray-300 px-3 py-2 hover:bg-gray-50 disabled:opacity-50"
              :disabled="!hasColumnFilters"
              type="button"
              @click="clearColumnFilters"
            >
              {{ t('common.clearFilters') }}
            </button>
            <button class="rounded bg-blue-600 px-3 py-2 text-white hover:bg-blue-700" @click="openCreate">
              {{ t('taxReport.actions.new') }}
            </button>
            <button
              class="rounded border border-gray-300 px-3 py-2 hover:bg-gray-50 disabled:opacity-50"
              :disabled="loading"
              @click="fetchReports"
            >
              {{ t('common.refresh') }}
            </button>
          </div>
        </header>

        <section class="rounded-xl border border-gray-200 bg-white p-4 shadow-sm">
          <form class="grid grid-cols-1 gap-3 md:grid-cols-6" @submit.prevent>
            <div>
              <label class="mb-1 block text-sm text-gray-600">{{ t('taxReport.filters.taxType') }}</label>
              <select v-model="filters.taxType" class="h-[40px] w-full rounded border bg-white px-3">
                <option value="">{{ t('common.all') }}</option>
                <option v-for="type in taxTypeOptions" :key="type" :value="type">{{ taxTypeLabel(type) }}</option>
              </select>
            </div>
            <div>
              <label class="mb-1 block text-sm text-gray-600">{{ t('taxReport.filters.taxYear') }}</label>
              <select v-model="filters.taxYear" class="h-[40px] w-full rounded border bg-white px-3">
                <option value="">{{ t('common.all') }}</option>
                <option v-for="year in yearOptions" :key="year" :value="String(year)">{{ year }}</option>
              </select>
            </div>
            <div>
              <label class="mb-1 block text-sm text-gray-600">{{ t('taxReport.filters.taxMonth') }}</label>
              <select
                v-model="filters.taxMonth"
                class="h-[40px] w-full rounded border bg-white px-3"
                :disabled="filters.taxType === 'yearly'"
              >
                <option value="">{{ t('common.all') }}</option>
                <option v-for="month in monthOptions" :key="month" :value="String(month)">{{ month }}</option>
              </select>
            </div>
            <div>
              <label class="mb-1 block text-sm text-gray-600">{{ t('taxReport.filters.declarationType') }}</label>
              <select v-model="filters.declarationType" class="h-[40px] w-full rounded border bg-white px-3">
                <option value="">{{ t('common.all') }}</option>
                <option v-for="type in declarationTypeOptions" :key="type" :value="type">{{ declarationTypeLabel(type) }}</option>
              </select>
            </div>
            <div>
              <label class="mb-1 block text-sm text-gray-600">{{ t('taxReport.filters.status') }}</label>
              <select v-model="filters.status" class="h-[40px] w-full rounded border bg-white px-3">
                <option value="">{{ t('common.all') }}</option>
                <option v-for="status in statusOptions" :key="status" :value="status">{{ statusLabel(status) }}</option>
              </select>
            </div>
            <label class="flex items-end gap-2 pb-2 text-sm text-gray-700">
              <input v-model="showVoidedReports" type="checkbox" class="h-4 w-4 rounded border-gray-300" />
              <span>{{ t('taxReport.filters.showVoided') }}</span>
            </label>
          </form>
        </section>

        <section class="overflow-x-auto rounded-xl border border-gray-200 bg-white shadow-sm">
          <table class="min-w-full text-sm">
            <thead class="bg-gray-50 text-xs uppercase text-gray-500">
              <tr>
                <th class="px-3 py-2 text-left">
                  <TableColumnHeader
                    v-model:filter-value="columnFilters.taxType"
                    :active-sort-key="sortKey"
                    :all-label="t('common.all')"
                    :filter-options="taxTypeColumnFilterOptions"
                    filter-type="select"
                    :label="t('taxReport.card.taxType')"
                    sort-key="taxType"
                    :sort-direction="sortDirection"
                    @sort="setColumnSort"
                  />
                </th>
                <th class="px-3 py-2 text-left">
                  <TableColumnHeader
                    v-model:filter-value="columnFilters.period"
                    :active-sort-key="sortKey"
                    :filter-placeholder="t('common.search')"
                    :label="t('taxReport.card.period')"
                    sort-key="period"
                    :sort-direction="sortDirection"
                    @sort="setColumnSort"
                  />
                </th>
                <th class="px-3 py-2 text-left">
                  <TableColumnHeader
                    v-model:filter-value="columnFilters.declarationType"
                    :active-sort-key="sortKey"
                    :all-label="t('common.all')"
                    :filter-options="declarationTypeColumnFilterOptions"
                    filter-type="select"
                    :label="t('taxReport.card.declarationType')"
                    sort-key="declarationType"
                    :sort-direction="sortDirection"
                    @sort="setColumnSort"
                  />
                </th>
                <th class="px-3 py-2 text-left">
                  <TableColumnHeader
                    v-model:filter-value="columnFilters.status"
                    :active-sort-key="sortKey"
                    :all-label="t('common.all')"
                    :filter-options="statusColumnFilterOptions"
                    filter-type="select"
                    :label="t('taxReport.card.status')"
                    sort-key="status"
                    :sort-direction="sortDirection"
                    @sort="setColumnSort"
                  />
                </th>
                <th class="px-3 py-2 text-right">
                  <TableColumnHeader
                    v-model:filter-value="columnFilters.totalTax"
                    align="right"
                    :active-sort-key="sortKey"
                    :filter-placeholder="t('common.search')"
                    :label="t('taxReport.card.totalTax')"
                    sort-key="totalTax"
                    :sort-direction="sortDirection"
                    @sort="setColumnSort"
                  />
                </th>
                <th class="px-3 py-2 text-left">
                  <TableColumnHeader
                    v-model:filter-value="columnFilters.productionVolume"
                    :active-sort-key="sortKey"
                    :filter-placeholder="t('common.search')"
                    :label="t('taxReport.card.productionVolume')"
                    sort-key="productionVolume"
                    :sort-direction="sortDirection"
                    @sort="setColumnSort"
                  />
                </th>
                <th class="px-3 py-2 text-left">
                  <TableColumnHeader
                    v-model:filter-value="columnFilters.reportFiles"
                    :active-sort-key="sortKey"
                    :filter-placeholder="t('common.search')"
                    :label="t('taxReport.card.reportFiles') || t('taxReport.card.xmlFiles')"
                    sort-key="reportFiles"
                    :sort-direction="sortDirection"
                    @sort="setColumnSort"
                  />
                </th>
                <th class="px-3 py-2 text-left">
                  <TableColumnHeader
                    v-model:filter-value="columnFilters.attachments"
                    :active-sort-key="sortKey"
                    :filter-placeholder="t('common.search')"
                    :label="t('taxReport.card.attachments')"
                    sort-key="attachments"
                    :sort-direction="sortDirection"
                    @sort="setColumnSort"
                  />
                </th>
                <th class="px-3 py-2 text-left">{{ t('common.actions') }}</th>
              </tr>
            </thead>
            <tbody class="divide-y divide-gray-100">
              <tr v-for="row in visibleReportRows" :key="row.id" class="align-top" :class="row.status === 'voided' ? 'bg-gray-50 text-gray-500' : ''">
                <td class="px-3 py-3 text-gray-700">{{ taxTypeLabel(row.tax_type) }}</td>
                <td class="px-3 py-3 text-gray-700">
                  <button class="text-left text-blue-600 hover:underline" type="button" @click="openEdit(row)">
                    {{ formatPeriod(row) }}
                  </button>
                </td>
                <td class="px-3 py-3 text-gray-700">{{ declarationTypeLabel(row.declaration_type, row.amendment_no) }}</td>
                <td class="px-3 py-3 text-gray-700">{{ statusLabel(row.status) }}</td>
                <td class="px-3 py-3 text-right font-medium text-gray-900">{{ formatCurrency(displayTotalTax(row)) }}</td>
                <td class="wrap-cell px-3 py-3 text-gray-700">
                  <div v-if="row.volume_breakdown.length" class="space-y-1">
                    <div v-for="item in visibleBreakdownItems(row)" :key="item.key">
                      {{ breakdownLabel(item) }}
                    </div>
                    <div v-if="hasOverflowBreakdown(row)">...</div>
                  </div>
                  <span v-else class="text-gray-400">—</span>
                </td>
                <td class="wrap-cell px-3 py-3">
                  <div v-if="row.report_files.length" class="space-y-1 text-blue-600">
                    <button
                      v-for="file in row.report_files"
                      :key="`${row.id}-${file.fileType}-${file.fileName}`"
                      class="block text-left hover:underline"
                      type="button"
                      @click="downloadXmlForRowFile(row, file)"
                    >
                      {{ file.fileName }}
                    </button>
                  </div>
                  <span v-else class="text-gray-400">—</span>
                </td>
                <td class="wrap-cell px-3 py-3">
                  <div v-if="row.attachment_files.length" class="space-y-1 text-blue-600">
                    <div v-for="file in row.attachment_files" :key="file">{{ file }}</div>
                  </div>
                  <span v-else class="text-gray-400">—</span>
                </td>
                <td class="px-3 py-3">
                  <div class="flex flex-wrap items-center gap-2">
                    <button
                      class="rounded border px-3 py-1.5 text-xs hover:bg-gray-100 disabled:opacity-50"
                      type="button"
                      :disabled="deletingReportId === row.id || !canRemoveReport(row)"
                      @click="openRemoveReport(row)"
                    >
                      {{ removeReportLabel(row) }}
                    </button>
                    <button
                      v-if="canCreateAmendedFromRow(row)"
                      class="rounded bg-blue-600 px-3 py-1.5 text-xs text-white hover:bg-blue-700 disabled:opacity-50"
                      type="button"
                      :disabled="deletingReportId === row.id"
                      @click="openCreateAmendedFromRow(row)"
                    >
                      {{ t('taxReport.actions.createAmended') }}
                    </button>
                  </div>
                </td>
              </tr>
              <tr v-if="!loading && visibleReportRows.length === 0">
                <td colspan="9" class="px-3 py-8 text-center text-gray-500">{{ t('common.noData') }}</td>
              </tr>
            </tbody>
          </table>
        </section>

        <div v-if="showCreatePrompt" class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4">
          <div class="max-h-[92vh] w-full max-w-5xl overflow-hidden rounded-xl border bg-white shadow-lg">
            <header class="border-b px-4 py-3">
              <h3 class="font-semibold">{{ t('taxReport.createPrompt.title') }}</h3>
            </header>
            <section class="max-h-[72vh] space-y-4 overflow-y-auto p-4">
              <p class="text-sm text-gray-500">{{ t('taxReport.createPrompt.subtitle') }}</p>
              <div v-if="promptForm.declaration_type === 'amended'" class="grid grid-cols-3 gap-2 text-xs">
                <div
                  class="rounded border px-3 py-2"
                  :class="createPromptStep === 'details' ? 'border-blue-200 bg-blue-50 text-blue-800' : 'border-gray-200 bg-gray-50 text-gray-500'"
                >
                  {{ t('taxReport.createPrompt.steps.details') }}
                </div>
                <div
                  class="rounded border px-3 py-2"
                  :class="createPromptStep === 'correction' ? 'border-blue-200 bg-blue-50 text-blue-800' : 'border-gray-200 bg-gray-50 text-gray-500'"
                >
                  {{ t('taxReport.createPrompt.steps.correction') }}
                </div>
                <div class="rounded border border-gray-200 bg-gray-50 px-3 py-2 text-gray-500">
                  {{ t('taxReport.createPrompt.steps.generate') }}
                </div>
              </div>
              <div v-if="createPromptStep === 'details'" class="grid grid-cols-1 gap-4 md:grid-cols-3">
                <div>
                  <label class="mb-1 block text-sm text-gray-600">{{ t('taxReport.form.taxType') }}</label>
                  <select v-model="promptForm.tax_type" class="h-[40px] w-full rounded border bg-white px-3">
                    <option v-for="type in taxTypeOptions" :key="type" :value="type">{{ taxTypeLabel(type) }}</option>
                  </select>
                </div>
                <div>
                  <label class="mb-1 block text-sm text-gray-600">{{ t('taxReport.form.taxYear') }}</label>
                  <input
                    v-model.number="promptForm.tax_year"
                    type="number"
                    min="2000"
                    class="h-[40px] w-full rounded border px-3"
                  />
                </div>
                <div v-if="promptForm.tax_type === 'monthly'">
                  <label class="mb-1 block text-sm text-gray-600">{{ t('taxReport.form.taxMonth') }}</label>
                  <select v-model.number="promptForm.tax_month" class="h-[40px] w-full rounded border bg-white px-3">
                    <option v-for="month in monthOptions" :key="month" :value="month">{{ month }}</option>
                  </select>
                </div>
                <div>
                  <label class="mb-1 block text-sm text-gray-600">{{ t('taxReport.form.declarationType') }}</label>
                  <select v-model="promptForm.declaration_type" class="h-[40px] w-full rounded border bg-white px-3">
                    <option v-for="type in declarationTypeOptions" :key="type" :value="type">{{ declarationTypeLabel(type) }}</option>
                  </select>
                </div>
                <div v-if="promptForm.declaration_type === 'amended'" class="md:col-span-3">
                  <label class="mb-1 block text-sm text-gray-600">{{ t('taxReport.form.originalReport') }}</label>
                  <select v-model="promptForm.original_report_id" class="h-[40px] w-full rounded border bg-white px-3">
                    <option value="">{{ t('taxReport.createPrompt.selectOriginal') }}</option>
                    <option v-for="report in amendmentSourceOptions" :key="report.id" :value="report.id">
                      {{ originalReportOptionLabel(report) }}
                    </option>
                  </select>
                </div>
                <div v-if="promptForm.declaration_type === 'amended'" class="md:col-span-3">
                  <label class="mb-1 block text-sm text-gray-600">{{ t('taxReport.form.amendmentReasonCode') }}</label>
                  <select v-model="promptForm.amendment_reason_code" class="h-[40px] w-full rounded border bg-white px-3">
                    <option value="">{{ t('taxReport.createPrompt.selectAmendmentReason') }}</option>
                    <option v-for="reason in amendmentReasonOptions" :key="reason" :value="reason">
                      {{ amendmentReasonLabel(reason) }}
                    </option>
                  </select>
                </div>
                <div v-if="promptForm.declaration_type === 'late' || promptForm.declaration_type === 'amended'" class="md:col-span-3">
                  <label class="mb-1 block text-sm text-gray-600">{{ t('taxReport.form.declarationReason') }}</label>
                  <textarea
                    v-model="promptForm.declaration_reason"
                    rows="3"
                    class="w-full rounded border px-3 py-2"
                  />
                </div>
              </div>
              <div v-else class="space-y-3">
                <div class="rounded border border-gray-200 bg-gray-50 p-3 text-sm">
                  <div class="font-medium text-gray-900">{{ originalReportOptionLabel(selectedPromptComparisonReport) }}</div>
                  <div class="mt-1 text-xs text-gray-500">
                    {{ t('taxReport.form.amendmentReasonCode') }}: {{ amendmentReasonLabel(promptForm.amendment_reason_code) }}
                  </div>
                </div>

                <section class="space-y-3 rounded-lg border border-amber-200 bg-amber-50/40 p-3">
                  <header class="flex flex-col gap-2 md:flex-row md:items-center md:justify-between">
                    <div>
                      <h4 class="text-sm font-semibold text-gray-900">{{ t('taxReportEditor.corrections.title') }}</h4>
                      <p class="text-xs text-gray-600">{{ t('taxReportEditor.corrections.subtitle') }}</p>
                    </div>
                    <div class="flex flex-wrap items-center gap-2">
                      <button
                        type="button"
                        class="rounded border border-gray-300 bg-white px-3 py-1.5 text-xs hover:bg-gray-50 disabled:opacity-50"
                        :disabled="promptCorrectionLoading"
                        @click="loadPromptTaxCorrections"
                      >
                        {{ t('taxReportEditor.corrections.refresh') }}
                      </button>
                      <button
                        type="button"
                        class="rounded bg-amber-600 px-3 py-1.5 text-xs text-white hover:bg-amber-700 disabled:opacity-50"
                        :disabled="promptCorrectionLoading || promptCorrectionBatchOptions.length === 0"
                        @click="openPromptCorrectionForm"
                      >
                        {{ t('taxReportEditor.corrections.create') }}
                      </button>
                    </div>
                  </header>

                  <div v-if="promptCorrectionForm.open" class="space-y-3 rounded border border-amber-200 bg-white p-3">
                    <div class="grid grid-cols-1 gap-3 md:grid-cols-3">
                      <div>
                        <label class="mb-1 block text-xs text-gray-600">{{ t('taxReportEditor.corrections.batch') }}</label>
                        <select v-model="promptCorrectionForm.batch_id" class="h-[38px] w-full rounded border bg-white px-3 text-sm" @change="resetPromptCorrectionPreview">
                          <option value="">{{ t('common.select') }}</option>
                          <option v-for="batch in promptCorrectionBatchOptions" :key="batch.batch_id" :value="batch.batch_id">
                            {{ correctionBatchLabel(batch) }}
                          </option>
                        </select>
                      </div>
                      <div>
                        <label class="mb-1 block text-xs text-gray-600">{{ t('taxReportEditor.corrections.newCategory') }}</label>
                        <select v-model="promptCorrectionForm.new_beer_category_id" class="h-[38px] w-full rounded border bg-white px-3 text-sm" @change="resetPromptCorrectionPreview">
                          <option value="">{{ t('taxReportEditor.corrections.noChange') }}</option>
                          <option v-for="category in promptBeerCategoryOptions" :key="category.value" :value="category.value">
                            {{ category.label }}
                          </option>
                        </select>
                      </div>
                      <div class="grid grid-cols-2 gap-2">
                        <div>
                          <label class="mb-1 block text-xs text-gray-600">{{ t('taxReportEditor.corrections.newActualAbv') }}</label>
                          <input v-model="promptCorrectionForm.new_actual_abv" type="number" step="0.1" min="0" class="h-[38px] w-full rounded border px-3 text-sm" @input="resetPromptCorrectionPreview" />
                        </div>
                        <div>
                          <label class="mb-1 block text-xs text-gray-600">{{ t('taxReportEditor.corrections.newTargetAbv') }}</label>
                          <input v-model="promptCorrectionForm.new_target_abv" type="number" step="0.1" min="0" class="h-[38px] w-full rounded border px-3 text-sm" @input="resetPromptCorrectionPreview" />
                        </div>
                      </div>
                    </div>
                    <div v-if="selectedPromptCorrectionBatch" class="grid grid-cols-1 gap-2 text-xs text-gray-600 md:grid-cols-3">
                      <div>{{ t('taxReportEditor.corrections.currentCategory') }}: {{ selectedPromptCorrectionBatch.beer_category_name || '—' }}</div>
                      <div>{{ t('taxReportEditor.corrections.currentActualAbv') }}: {{ formatAbv(selectedPromptCorrectionBatch.actual_abv) }}</div>
                      <div>{{ t('taxReportEditor.corrections.currentTargetAbv') }}: {{ formatAbv(selectedPromptCorrectionBatch.target_abv) }}</div>
                    </div>
                    <div>
                      <label class="mb-1 block text-xs text-gray-600">{{ t('taxReportEditor.corrections.reason') }}</label>
                      <textarea v-model.trim="promptCorrectionForm.reason" rows="2" class="w-full rounded border px-3 py-2 text-sm" />
                    </div>
                    <div v-if="promptCorrectionPreview" class="grid grid-cols-1 gap-2 rounded bg-gray-50 p-3 text-xs md:grid-cols-4">
                      <div>
                        <div class="text-gray-500">{{ t('taxReportEditor.corrections.affectedMovements') }}</div>
                        <div class="font-medium">{{ promptCorrectionPreview.affected_movement_count }}</div>
                      </div>
                      <div>
                        <div class="text-gray-500">{{ t('taxReportEditor.corrections.affectedVolume') }}</div>
                        <div class="font-medium">{{ formatVolume(promptCorrectionPreview.affected_volume_l) }}</div>
                      </div>
                      <div>
                        <div class="text-gray-500">{{ t('taxReportEditor.corrections.deltaTax') }}</div>
                        <div class="font-medium">{{ formatSignedCurrency(promptCorrectionPreview.delta_tax_amount) }}</div>
                      </div>
                      <div>
                        <div class="text-gray-500">{{ t('taxReportEditor.corrections.correctedTax') }}</div>
                        <div class="font-medium">{{ formatCurrency(promptCorrectionPreview.corrected_tax_amount) }}</div>
                      </div>
                    </div>
                    <footer class="flex flex-wrap justify-end gap-2">
                      <button type="button" class="rounded border px-3 py-1.5 text-xs hover:bg-gray-50" @click="closePromptCorrectionForm">
                        {{ t('common.cancel') }}
                      </button>
                      <button type="button" class="rounded border px-3 py-1.5 text-xs hover:bg-gray-50 disabled:opacity-50" :disabled="promptCorrectionSaving" @click="previewPromptBatchCorrection">
                        {{ t('taxReportEditor.corrections.preview') }}
                      </button>
                      <button type="button" class="rounded bg-blue-600 px-3 py-1.5 text-xs text-white hover:bg-blue-700 disabled:opacity-50" :disabled="promptCorrectionSaving" @click="savePromptBatchCorrection">
                        {{ t('taxReportEditor.corrections.saveDraft') }}
                      </button>
                    </footer>
                  </div>

                  <div class="overflow-x-auto rounded border bg-white">
                    <table class="min-w-full text-xs">
                      <thead class="bg-gray-50 text-gray-500">
                        <tr>
                          <th class="px-3 py-2 text-left">{{ t('taxReportEditor.corrections.batch') }}</th>
                          <th class="px-3 py-2 text-left">{{ t('taxReportEditor.corrections.status') }}</th>
                          <th class="px-3 py-2 text-left">{{ t('taxReportEditor.corrections.categoryChange') }}</th>
                          <th class="px-3 py-2 text-left">{{ t('taxReportEditor.corrections.abvChange') }}</th>
                          <th class="px-3 py-2 text-left">{{ t('taxReportEditor.corrections.reason') }}</th>
                          <th class="px-3 py-2 text-right">{{ t('common.actions') }}</th>
                        </tr>
                      </thead>
                      <tbody class="divide-y divide-gray-100">
                        <tr v-for="correction in promptTaxCorrections" :key="correction.id">
                          <td class="px-3 py-2">{{ correction.batch_code || correction.batch_id }}</td>
                          <td class="px-3 py-2">{{ correctionStatusLabel(correction.status) }}</td>
                          <td class="px-3 py-2">
                            {{ correction.old_beer_category_name || correction.old_beer_category_id || '—' }}
                            <span class="text-gray-400">→</span>
                            {{ correction.new_beer_category_name || correction.new_beer_category_id || t('taxReportEditor.corrections.noChange') }}
                          </td>
                          <td class="px-3 py-2">{{ formatCorrectionAbvChange(correction) }}</td>
                          <td class="max-w-xs px-3 py-2 text-gray-600">{{ correction.reason }}</td>
                          <td class="px-3 py-2 text-right">
                            <button
                              v-if="correction.status === 'draft'"
                              type="button"
                              class="mr-2 rounded border px-2 py-1 hover:bg-gray-50 disabled:opacity-50"
                              :disabled="promptCorrectionSaving"
                              @click="approvePromptBatchCorrection(correction.id)"
                            >
                              {{ t('taxReportEditor.corrections.approve') }}
                            </button>
                            <button
                              v-if="correction.status === 'draft' || correction.status === 'approved'"
                              type="button"
                              class="rounded border px-2 py-1 hover:bg-gray-50 disabled:opacity-50"
                              :disabled="promptCorrectionSaving"
                              @click="voidPromptBatchCorrection(correction.id)"
                            >
                              {{ t('taxReportEditor.corrections.void') }}
                            </button>
                          </td>
                        </tr>
                        <tr v-if="!promptCorrectionLoading && promptTaxCorrections.length === 0">
                          <td colspan="6" class="px-3 py-4 text-center text-gray-400">{{ t('taxReportEditor.corrections.empty') }}</td>
                        </tr>
                        <tr v-if="promptCorrectionLoading">
                          <td colspan="6" class="px-3 py-4 text-center text-gray-400">{{ t('common.loading') }}</td>
                        </tr>
                      </tbody>
                    </table>
                  </div>
                </section>
              </div>
            </section>
            <footer class="flex items-center justify-end gap-2 border-t px-4 py-3">
              <button class="rounded border px-3 py-2 hover:bg-gray-50" @click="closeCreatePrompt">
                {{ t('common.cancel') }}
              </button>
              <button
                v-if="createPromptStep === 'correction'"
                class="rounded border px-3 py-2 hover:bg-gray-50"
                type="button"
                @click="createPromptStep = 'details'"
              >
                {{ t('taxReport.createPrompt.back') }}
              </button>
              <button class="rounded bg-blue-600 px-3 py-2 text-white hover:bg-blue-700 disabled:opacity-50" :disabled="promptCorrectionSaving" @click="continueCreatePrompt">
                {{ createPromptPrimaryLabel }}
              </button>
            </footer>
          </div>
        </div>

        <div v-if="voidPrompt.open && voidPrompt.report" class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4">
          <div class="w-full max-w-lg rounded-xl border bg-white shadow-lg">
            <header class="border-b px-4 py-3">
              <h3 class="font-semibold">{{ t('taxReport.voidPrompt.title') }}</h3>
            </header>
            <section class="space-y-3 p-4">
              <p class="text-sm text-gray-600">
                {{ t('taxReport.voidPrompt.message', { period: formatPeriod(voidPrompt.report) }) }}
              </p>
              <label class="block text-sm text-gray-700">
                {{ t('taxReport.voidPrompt.reason') }}<span class="text-red-600">*</span>
                <textarea v-model.trim="voidPrompt.reason" rows="3" class="mt-1 w-full rounded border px-3 py-2" />
              </label>
            </section>
            <footer class="flex items-center justify-end gap-2 border-t px-4 py-3">
              <button class="rounded border px-3 py-2 hover:bg-gray-50" type="button" @click="closeVoidPrompt">
                {{ t('common.cancel') }}
              </button>
              <button class="rounded bg-red-600 px-3 py-2 text-white hover:bg-red-700 disabled:opacity-50" type="button" :disabled="deletingReportId === voidPrompt.report.id" @click="voidConfirmedReport">
                {{ t('taxReport.actions.void') }}
              </button>
            </footer>
          </div>
        </div>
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
  </AdminLayout>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRouter } from 'vue-router'
import { toast } from 'vue3-toastify'
import 'vue3-toastify/dist/index.css'
import ConfirmActionDialog from '@/components/common/ConfirmActionDialog.vue'
import AdminLayout from '@/components/layout/AdminLayout.vue'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import TableColumnHeader from '@/components/common/TableColumnHeader.vue'
import { useConfirmDialog } from '@/composables/useConfirmDialog'
import { useColumnTableControls, type ColumnSortDirection } from '@/composables/useColumnTableControls'
import { formatAbvPercent } from '@/lib/abvFormat'
import { japaneseTaxYearMonthOptions } from '@/lib/fiscalMonths'
import { formatYen } from '@/lib/moneyFormat'
import { formatTotalVolumeFromLiters } from '@/lib/volumeFormat'
import { supabase } from '@/lib/supabase'
import { getCurrentTenantContext } from '@/modules/tenant/services/tenantContext'
import {
  createEmptyTaxReportProfile,
  fetchTaxReportProfileForTenant,
  type TaxReportProfile,
} from '@/lib/taxReportProfile'
import {
  calculateTaxTotalAmount,
  buildXmlPayload,
  downloadStoredTaxReportFile,
  disposeItemsFromBreakdown,
  fetchPriorFiscalYearStandardTaxAmount,
  inferStoredFileType,
  isDisasterDeductionItem,
  isDisposeFilename,
  normalizeReport,
  resolveTaxEvent,
  summaryItemsFromBreakdown,
  type TaxReportAmendmentReasonCode,
  type JsonMap,
  type TaxDeclarationType,
  type TaxReportStoredFile,
  type TaxReportRow,
  type TaxVolumeItem,
} from '@/lib/taxReport'

const TABLE = 'tax_reports'
const TAX_REPORT_REDIRECT_ERROR_TOAST_KEY = 'beeradmin.taxReport.redirectErrorToast'
const REPORT_SELECT = 'id, tax_type, tax_year, tax_month, status, declaration_type, declaration_reason, amendment_reason_code, allow_voided_comparison, original_report_id, previous_report_id, amendment_no, previous_confirmed_payable_tax_amount, previous_confirmed_refund_tax_amount, correction_delta_tax_amount, total_tax_amount, volume_breakdown, comparison_breakdown, report_files, attachment_files, voided_at, voided_by, void_reason, void_source, created_at, updated_at'
const STATUS_OPTIONS = ['draft', 'stale', 'submitted', 'approved', 'voided'] as const
const TAX_TYPE_OPTIONS = ['monthly'] as const
const DECLARATION_TYPE_OPTIONS: TaxDeclarationType[] = ['on_time', 'late', 'amended']
const AMENDMENT_REASON_OPTIONS: TaxReportAmendmentReasonCode[] = [
  'batch_added_deleted',
  'movement_rollback',
  'movement_added',
  'tax_info_correction',
  'other',
]
type CreatePromptStep = 'details' | 'correction'
type TaxBatchCorrectionStatus = 'draft' | 'approved' | 'used' | 'void'

interface CorrectionBatchOption {
  batch_id: string
  batch_code: string | null
  batch_label: string | null
  affected_movement_count: number
  beer_category_id: string | null
  beer_category_name: string | null
  actual_abv: number | null
  target_abv: number | null
}

interface TaxBatchCorrectionRow {
  id: string
  comparison_report_id: string
  used_report_id: string | null
  batch_id: string
  batch_code: string | null
  batch_label: string | null
  old_beer_category_id: string | null
  old_beer_category_name: string | null
  new_beer_category_id: string | null
  new_beer_category_name: string | null
  old_actual_abv: number | null
  new_actual_abv: number | null
  old_target_abv: number | null
  new_target_abv: number | null
  reason: string
  status: TaxBatchCorrectionStatus
}

interface TaxBatchCorrectionPreview {
  affected_movement_count: number
  affected_volume_l: number
  previous_tax_amount: number
  corrected_tax_amount: number
  delta_tax_amount: number
}

interface BeerCategoryOption {
  value: string
  label: string
}
type ReportTableSortKey =
  | 'taxType'
  | 'period'
  | 'declarationType'
  | 'status'
  | 'totalTax'
  | 'productionVolume'
  | 'reportFiles'
  | 'attachments'

const { t, tm, locale } = useI18n()
const router = useRouter()
const { confirmDialog, requestConfirmation, cancelConfirmation, acceptConfirmation } = useConfirmDialog()

const pageTitle = computed(() => t('taxReport.title'))
const rows = ref<TaxReportRow[]>([])
const amendmentSourceRows = ref<TaxReportRow[]>([])
const loading = ref(false)
const deletingReportId = ref('')
const showVoidedReports = ref(false)
const showCreatePrompt = ref(false)
const createPromptStep = ref<CreatePromptStep>('details')
const tenantId = ref<string | null>(null)
const tenantName = ref('')
const tenantProfile = ref<TaxReportProfile>(createEmptyTaxReportProfile())

const filters = reactive({ taxType: '', taxYear: '', taxMonth: '', declarationType: '', status: '' })
const promptForm = reactive({
  tax_type: 'monthly',
  tax_year: new Date().getFullYear(),
  tax_month: new Date().getMonth() + 1,
  declaration_type: 'on_time' as TaxDeclarationType,
  declaration_reason: '',
  amendment_reason_code: '' as TaxReportAmendmentReasonCode | '',
  original_report_id: '',
})
const promptCorrectionLoading = ref(false)
const promptCorrectionSaving = ref(false)
const promptTaxCorrections = ref<TaxBatchCorrectionRow[]>([])
const promptCorrectionBatchOptions = ref<CorrectionBatchOption[]>([])
const promptCorrectionPreview = ref<TaxBatchCorrectionPreview | null>(null)
const promptBeerCategoryOptions = ref<BeerCategoryOption[]>([])
const promptCorrectionForm = reactive({
  open: false,
  batch_id: '',
  new_beer_category_id: '',
  new_actual_abv: '',
  new_target_abv: '',
  reason: '',
})
const voidPrompt = reactive({
  open: false,
  report: null as TaxReportRow | null,
  reason: '',
})

const statusOptions = STATUS_OPTIONS
const taxTypeOptions = TAX_TYPE_OPTIONS
const declarationTypeOptions = DECLARATION_TYPE_OPTIONS
const amendmentReasonOptions = AMENDMENT_REASON_OPTIONS
const {
  sortKey,
  sortDirection,
  columnFilters,
  sortedRows: visibleReportRows,
  hasColumnFilters,
  setSort,
  clearColumnFilters,
} = useColumnTableControls<TaxReportRow, ReportTableSortKey>(
  rows,
  [
    { key: 'taxType', sortValue: (row) => taxTypeLabel(row.tax_type), filterValue: (row) => row.tax_type, filterType: 'select' },
    { key: 'period', sortValue: (row) => row.tax_year * 100 + (row.tax_month ?? 0), filterValue: (row) => formatPeriod(row), filterType: 'text' },
    { key: 'declarationType', sortValue: (row) => declarationTypeSortValue(row), filterValue: (row) => row.declaration_type, filterType: 'select' },
    { key: 'status', sortValue: (row) => statusLabel(row.status), filterValue: (row) => row.status, filterType: 'select' },
    { key: 'totalTax', sortValue: (row) => displayTotalTax(row), filterValue: (row) => formatCurrency(displayTotalTax(row)), filterType: 'text' },
    { key: 'productionVolume', sortValue: (row) => reportVolumeText(row), filterType: 'text' },
    { key: 'reportFiles', sortValue: (row) => reportFileText(row), filterType: 'text' },
    { key: 'attachments', sortValue: (row) => row.attachment_files.join(' '), filterType: 'text' },
  ],
  'period',
  'desc',
)

const taxTypeColumnFilterOptions = computed(() =>
  taxTypeOptions.map((type) => ({ value: type, label: taxTypeLabel(type) })),
)

const statusColumnFilterOptions = computed(() =>
  statusOptions.map((status) => ({ value: status, label: statusLabel(status) })),
)

const declarationTypeColumnFilterOptions = computed(() =>
  declarationTypeOptions.map((type) => ({ value: type, label: declarationTypeLabel(type) })),
)

const amendmentSourceOptions = computed(() =>
  amendmentSourceRows.value
    .filter((row) =>
      row.tax_type === promptForm.tax_type &&
      row.tax_year === promptForm.tax_year &&
      row.tax_month === promptForm.tax_month &&
      (row.status === 'submitted' || row.status === 'approved' || (showVoidedReports.value && row.status === 'voided')) &&
      (row.declaration_type === 'on_time' || row.declaration_type === 'late' || row.declaration_type === 'amended') &&
      !hasActiveConfirmedChildReport(row, amendmentSourceRows.value),
    )
    .sort((a, b) => declarationTypeSortValue(b).localeCompare(declarationTypeSortValue(a))),
)
const selectedPromptComparisonReport = computed(() =>
  amendmentSourceRows.value.find((row) => row.id === promptForm.original_report_id) ??
  rows.value.find((row) => row.id === promptForm.original_report_id) ??
  null,
)
const promptRequiresTaxCorrection = computed(() =>
  promptForm.declaration_type === 'amended' &&
  promptForm.amendment_reason_code === 'tax_info_correction',
)
const promptApprovedTaxCorrections = computed(() =>
  promptTaxCorrections.value.filter((correction) =>
    correction.status === 'approved' &&
    correction.comparison_report_id === promptForm.original_report_id,
  ),
)
const selectedPromptCorrectionBatch = computed(() =>
  promptCorrectionBatchOptions.value.find((batch) => batch.batch_id === promptCorrectionForm.batch_id) ?? null,
)
const createPromptPrimaryLabel = computed(() =>
  createPromptStep.value === 'details' && promptRequiresTaxCorrection.value
    ? t('taxReport.createPrompt.next')
    : t('taxReport.createPrompt.confirm'),
)

const yearOptions = computed(() => {
  const current = new Date().getFullYear()
  const years = new Set<number>()
  for (let i = current - 3; i <= current + 1; i += 1) years.add(i)
  rows.value.forEach((row) => years.add(row.tax_year))
  return Array.from(years).sort((a, b) => b - a)
})

const monthOptions = computed(() => japaneseTaxYearMonthOptions())
function statusLabel(status: string) {
  const map = tm('taxReport.statusMap')
  if (!map || typeof map !== 'object') return status
  const label = (map as Record<string, unknown>)[status]
  return typeof label === 'string' ? label : status
}

function taxTypeLabel(taxType: string) {
  const map = tm('taxReport.taxTypeMap')
  if (!map || typeof map !== 'object') return taxType
  const label = (map as Record<string, unknown>)[taxType]
  return typeof label === 'string' ? label : taxType
}

function declarationTypeLabel(type: string, amendmentNo?: number | null) {
  const map = tm('taxReport.declarationTypeMap')
  const label = map && typeof map === 'object'
    ? (map as Record<string, unknown>)[type]
    : null
  const text = typeof label === 'string' ? label : type
  if (type === 'amended' && Number.isFinite(amendmentNo)) return `${text} #${amendmentNo}`
  return text
}

function amendmentReasonLabel(reasonCode: string | null | undefined) {
  if (!reasonCode) return ''
  const map = tm('taxReport.amendmentReasonMap')
  if (!map || typeof map !== 'object') return reasonCode
  const label = (map as Record<string, unknown>)[reasonCode]
  return typeof label === 'string' ? label : reasonCode
}

function declarationTypeSortValue(row: Pick<TaxReportRow, 'declaration_type' | 'amendment_no'>) {
  const rank = row.declaration_type === 'amended'
    ? 200 + (row.amendment_no ?? 0)
    : row.declaration_type === 'late'
      ? 100
      : 0
  return String(rank).padStart(4, '0')
}

function originalReportOptionLabel(row: TaxReportRow | null) {
  if (!row) return '—'
  return `${formatPeriod(row)} · ${declarationTypeLabel(row.declaration_type, row.amendment_no)} · ${statusLabel(row.status)} · ${formatCurrency(displayTotalTax(row))}`
}

function movementTypeLabel(value: string) {
  const map = tm('taxReport.movementTypeMap')
  if (!map || typeof map !== 'object') return value
  const label = (map as Record<string, unknown>)[value]
  return typeof label === 'string' ? label : value
}

function taxEventLabel(value: string | null | undefined) {
  if (!value) return ''
  const map = tm('taxReport.taxEventMap')
  if (!map || typeof map !== 'object') return value
  const label = (map as Record<string, unknown>)[value]
  return typeof label === 'string' ? label : value
}

function formatPeriod(row: TaxReportRow) {
  if (row.tax_type === 'yearly') return `${row.tax_year} / —`
  return `${row.tax_year} / ${row.tax_month || '—'}`
}

function formatCurrency(value: number | null | undefined) {
  return formatYen(value, locale.value)
}

function formatSignedCurrency(value: number | null | undefined) {
  if (!Number.isFinite(value)) return formatCurrency(0)
  const amount = Number(value)
  const prefix = amount > 0 ? '+' : ''
  return `${prefix}${formatCurrency(amount)}`
}

function formatVolume(value: number | null | undefined) {
  return formatTotalVolumeFromLiters(value, locale.value)
}

function formatAbv(value: number | null | undefined) {
  return formatAbvPercent(value, locale.value, t('taxReport.abvUnknown'))
}

function correctionStatusLabel(status: string) {
  const map = tm('taxReportEditor.corrections.statusMap')
  if (!map || typeof map !== 'object') return status
  const label = (map as Record<string, unknown>)[status]
  return typeof label === 'string' ? label : status
}

function correctionBatchLabel(batch: CorrectionBatchOption) {
  const name = [batch.batch_code, batch.batch_label].filter(Boolean).join(' · ')
  return `${name || batch.batch_id} (${batch.affected_movement_count})`
}

function formatCorrectionAbvChange(correction: TaxBatchCorrectionRow) {
  const actualChanged = correction.new_actual_abv != null
  const targetChanged = correction.new_target_abv != null
  const actual = `${t('taxReportEditor.corrections.actualAbvShort')}: ${formatAbv(correction.old_actual_abv)} → ${
    actualChanged ? formatAbv(correction.new_actual_abv) : t('taxReportEditor.corrections.noChange')
  }`
  const target = `${t('taxReportEditor.corrections.targetAbvShort')}: ${formatAbv(correction.old_target_abv)} → ${
    targetChanged ? formatAbv(correction.new_target_abv) : t('taxReportEditor.corrections.noChange')
  }`
  return `${actual} / ${target}`
}

function nullableNumberInput(value: unknown) {
  if (value == null) return null
  const trimmed = String(value).trim()
  if (!trimmed) return null
  const parsed = Number(trimmed)
  return Number.isFinite(parsed) ? parsed : null
}

function breakdownLabel(item: TaxVolumeItem) {
  const actualTaxEvent = resolveTaxEvent(item.move_type, item.tax_event)
  const movementLabel = taxEventLabel(actualTaxEvent) || movementTypeLabel(item.move_type)
  return `${movementLabel} · ${item.categoryName} (${formatAbv(item.abv)}): ${formatVolume(item.volume_l)}`
}

function reportVolumeText(row: Pick<TaxReportRow, 'volume_breakdown'>) {
  return row.volume_breakdown.map((item) => breakdownLabel(item)).join(' ')
}

function reportFileText(row: Pick<TaxReportRow, 'report_files'>) {
  return row.report_files.map((file) => file.fileName).join(' ')
}

function setColumnSort(key: string, direction?: ColumnSortDirection) {
  setSort(key as ReportTableSortKey, direction)
}

function visibleBreakdownItems(row: Pick<TaxReportRow, 'volume_breakdown'>) {
  return row.volume_breakdown.slice(0, 3)
}

function hasOverflowBreakdown(row: Pick<TaxReportRow, 'volume_breakdown'>) {
  return row.volume_breakdown.length > 3
}

function displayTotalTax(row: TaxReportRow) {
  if (row.volume_breakdown.length > 0) {
    return calculateTaxTotalAmount(row.volume_breakdown)
  }
  return row.total_tax_amount
}

function canRemoveReport(row: TaxReportRow) {
  return row.status === 'draft' || row.status === 'stale' || row.status === 'submitted' || row.status === 'approved'
}

function canCreateAmendedFromRow(row: TaxReportRow) {
  return (
    (
      row.status === 'submitted' ||
      row.status === 'approved' ||
      (showVoidedReports.value && row.status === 'voided')
    ) &&
    !hasActiveConfirmedChildReport(row)
  )
}

function hasActiveConfirmedChildReport(row: Pick<TaxReportRow, 'id'>, sourceRows = rows.value) {
  return sourceRows.some((candidate) =>
    candidate.previous_report_id === row.id &&
    (candidate.status === 'submitted' || candidate.status === 'approved'),
  )
}

function removeReportLabel(row: TaxReportRow) {
  if (row.status === 'submitted' || row.status === 'approved') return t('taxReport.actions.void')
  return t('common.delete')
}

function downloadBlob(filename: string, blob: Blob) {
  const url = URL.createObjectURL(blob)
  const anchor = document.createElement('a')
  anchor.href = url
  anchor.download = filename
  document.body.appendChild(anchor)
  anchor.click()
  anchor.remove()
  URL.revokeObjectURL(url)
}

function downloadTextFile(filename: string, content: string, mime = 'application/xml') {
  downloadBlob(filename, new Blob([content], { type: mime }))
}

function showQueuedRedirectErrorToast() {
  try {
    const message = window.sessionStorage.getItem(TAX_REPORT_REDIRECT_ERROR_TOAST_KEY)
    if (!message) return
    window.sessionStorage.removeItem(TAX_REPORT_REDIRECT_ERROR_TOAST_KEY)
    toast.error(message)
  } catch (err) {
    console.warn('Failed to read tax report redirect toast', err)
  }
}

async function ensureTenant() {
  if (tenantId.value) return tenantId.value
  const ctx = await getCurrentTenantContext()
  if (!ctx.tenantId) throw new Error('Tenant not resolved in session')
  tenantId.value = ctx.tenantId
  return ctx.tenantId
}

async function loadTenantTaxReportProfile() {
  const tenant = await ensureTenant()
  const loaded = await fetchTaxReportProfileForTenant(supabase, tenant)
  tenantName.value = loaded.tenantName
  tenantProfile.value = loaded.profile
}

async function fetchReports() {
  try {
    loading.value = true
    const tenant = await ensureTenant()
    let query = supabase
      .from(TABLE)
      .select(REPORT_SELECT)
      .eq('tenant_id', tenant)
      .order('tax_year', { ascending: false })
      .order('tax_month', { ascending: false })
      .order('declaration_type', { ascending: true })
      .order('amendment_no', { ascending: true })

    if (filters.taxType) query = query.eq('tax_type', filters.taxType)
    if (filters.taxYear) query = query.eq('tax_year', Number(filters.taxYear))
    if (filters.taxMonth) query = query.eq('tax_month', Number(filters.taxMonth))
    if (filters.declarationType) query = query.eq('declaration_type', filters.declarationType)
    if (filters.status) query = query.eq('status', filters.status)
    if (!filters.status && !showVoidedReports.value) query = query.neq('status', 'voided')

    const { data, error } = await query
    if (error) throw error

    rows.value = (data ?? []).map((row) => normalizeReport(row as JsonMap))
  } catch (err) {
    console.error(err)
    toast.error(err instanceof Error ? err.message : String(err))
  } finally {
    loading.value = false
  }
}

async function fetchAmendmentSourceRows() {
  try {
    const tenant = await ensureTenant()
    const { data, error } = await supabase
      .from(TABLE)
      .select(REPORT_SELECT)
      .eq('tenant_id', tenant)
      .eq('tax_type', promptForm.tax_type)
      .eq('tax_year', promptForm.tax_year)
      .eq('tax_month', promptForm.tax_month)
      .in('status', showVoidedReports.value ? ['submitted', 'approved', 'voided'] : ['submitted', 'approved'])
      .order('declaration_type', { ascending: true })
      .order('amendment_no', { ascending: true })
    if (error) throw error
    amendmentSourceRows.value = (data ?? []).map((row) => normalizeReport(row as JsonMap))
  } catch (err) {
    console.error(err)
    amendmentSourceRows.value = []
    toast.error(err instanceof Error ? err.message : String(err))
  }
}

function normalizeCorrectionBatchOption(row: JsonMap): CorrectionBatchOption {
  return {
    batch_id: String(row.batch_id ?? ''),
    batch_code: row.batch_code != null ? String(row.batch_code) : null,
    batch_label: row.batch_label != null ? String(row.batch_label) : null,
    affected_movement_count: Number(row.affected_movement_count ?? 0),
    beer_category_id: row.beer_category_id != null ? String(row.beer_category_id) : null,
    beer_category_name: row.beer_category_name != null ? String(row.beer_category_name) : null,
    actual_abv: Number.isFinite(Number(row.actual_abv)) ? Number(row.actual_abv) : null,
    target_abv: Number.isFinite(Number(row.target_abv)) ? Number(row.target_abv) : null,
  }
}

function normalizeTaxBatchCorrection(row: JsonMap): TaxBatchCorrectionRow {
  return {
    id: String(row.id ?? ''),
    comparison_report_id: String(row.comparison_report_id ?? ''),
    used_report_id: row.used_report_id != null ? String(row.used_report_id) : null,
    batch_id: String(row.batch_id ?? ''),
    batch_code: row.batch_code != null ? String(row.batch_code) : null,
    batch_label: row.batch_label != null ? String(row.batch_label) : null,
    old_beer_category_id: row.old_beer_category_id != null ? String(row.old_beer_category_id) : null,
    old_beer_category_name: row.old_beer_category_name != null ? String(row.old_beer_category_name) : null,
    new_beer_category_id: row.new_beer_category_id != null ? String(row.new_beer_category_id) : null,
    new_beer_category_name: row.new_beer_category_name != null ? String(row.new_beer_category_name) : null,
    old_actual_abv: Number.isFinite(Number(row.old_actual_abv)) ? Number(row.old_actual_abv) : null,
    new_actual_abv: Number.isFinite(Number(row.new_actual_abv)) ? Number(row.new_actual_abv) : null,
    old_target_abv: Number.isFinite(Number(row.old_target_abv)) ? Number(row.old_target_abv) : null,
    new_target_abv: Number.isFinite(Number(row.new_target_abv)) ? Number(row.new_target_abv) : null,
    reason: String(row.reason ?? ''),
    status: ['draft', 'approved', 'used', 'void'].includes(String(row.status))
      ? (String(row.status) as TaxBatchCorrectionStatus)
      : 'draft',
  }
}

function normalizeCorrectionPreview(row: JsonMap): TaxBatchCorrectionPreview {
  return {
    affected_movement_count: Number(row.affected_movement_count ?? 0),
    affected_volume_l: Number(row.affected_volume_l ?? 0),
    previous_tax_amount: Number(row.previous_tax_amount ?? 0),
    corrected_tax_amount: Number(row.corrected_tax_amount ?? 0),
    delta_tax_amount: Number(row.delta_tax_amount ?? 0),
  }
}

async function loadPromptBeerCategoryOptions() {
  if (promptBeerCategoryOptions.value.length > 0) return
  try {
    const { data, error } = await supabase
      .from('v_alcohol_type_options')
      .select('def_id, def_key, key, label, spec')
      .order('value', { ascending: true })
    if (error) throw error
    promptBeerCategoryOptions.value = (data ?? []).map((row: JsonMap) => ({
      value: String(row.def_id ?? ''),
      label: String(row.label ?? (row.spec as JsonMap | null)?.name ?? row.def_key ?? row.key ?? row.def_id ?? ''),
    })).filter((row: BeerCategoryOption) => row.value)
  } catch (err) {
    console.error(err)
    promptBeerCategoryOptions.value = []
  }
}

async function loadPromptTaxCorrections() {
  if (!promptForm.original_report_id) {
    promptTaxCorrections.value = []
    promptCorrectionBatchOptions.value = []
    return
  }

  try {
    promptCorrectionLoading.value = true
    const { data, error } = await supabase.rpc('tax_batch_correction_list_for_report', {
      p_tax_report_id: promptForm.original_report_id,
    })
    if (error) throw error
    const payload = data && typeof data === 'object' ? data as JsonMap : {}
    promptCorrectionBatchOptions.value = Array.isArray(payload.batch_options)
      ? payload.batch_options.map((row) => normalizeCorrectionBatchOption(row as JsonMap)).filter((row) => row.batch_id)
      : []
    promptTaxCorrections.value = Array.isArray(payload.corrections)
      ? payload.corrections.map((row) => normalizeTaxBatchCorrection(row as JsonMap)).filter((row) => row.id)
      : []
  } catch (err) {
    console.error(err)
    toast.error(err instanceof Error ? err.message : String(err))
  } finally {
    promptCorrectionLoading.value = false
  }
}

function resetPromptCorrectionState() {
  promptTaxCorrections.value = []
  promptCorrectionBatchOptions.value = []
  promptCorrectionPreview.value = null
  promptCorrectionForm.open = false
  promptCorrectionForm.batch_id = ''
  promptCorrectionForm.new_beer_category_id = ''
  promptCorrectionForm.new_actual_abv = ''
  promptCorrectionForm.new_target_abv = ''
  promptCorrectionForm.reason = ''
}

function openPromptCorrectionForm() {
  promptCorrectionForm.open = true
  promptCorrectionForm.batch_id = ''
  promptCorrectionForm.new_beer_category_id = ''
  promptCorrectionForm.new_actual_abv = ''
  promptCorrectionForm.new_target_abv = ''
  promptCorrectionForm.reason = ''
  promptCorrectionPreview.value = null
}

function closePromptCorrectionForm() {
  promptCorrectionForm.open = false
  promptCorrectionPreview.value = null
}

function resetPromptCorrectionPreview() {
  promptCorrectionPreview.value = null
}

function promptCorrectionPayload() {
  return {
    comparison_report_id: promptForm.original_report_id,
    batch_id: promptCorrectionForm.batch_id,
    new_beer_category_id: promptCorrectionForm.new_beer_category_id || null,
    new_actual_abv: nullableNumberInput(promptCorrectionForm.new_actual_abv),
    new_target_abv: nullableNumberInput(promptCorrectionForm.new_target_abv),
    allow_voided_comparison: selectedPromptComparisonReport.value?.status === 'voided',
    reason: promptCorrectionForm.reason.trim(),
  }
}

async function previewPromptBatchCorrection() {
  if (!promptCorrectionForm.batch_id) {
    toast.info(t('taxReportEditor.corrections.batchRequired'))
    return
  }
  try {
    promptCorrectionSaving.value = true
    const { data, error } = await supabase.rpc('tax_batch_correction_preview', {
      p_doc: promptCorrectionPayload(),
    })
    if (error) throw error
    promptCorrectionPreview.value = normalizeCorrectionPreview((data ?? {}) as JsonMap)
  } catch (err) {
    console.error(err)
    toast.error(err instanceof Error ? err.message : String(err))
  } finally {
    promptCorrectionSaving.value = false
  }
}

async function savePromptBatchCorrection() {
  if (!promptCorrectionForm.batch_id) {
    toast.info(t('taxReportEditor.corrections.batchRequired'))
    return
  }
  if (!promptCorrectionForm.reason.trim()) {
    toast.info(t('taxReportEditor.corrections.reasonRequired'))
    return
  }

  try {
    promptCorrectionSaving.value = true
    const { data, error } = await supabase.rpc('tax_batch_correction_save', {
      p_doc: promptCorrectionPayload(),
    })
    if (error) throw error
    const payload = data && typeof data === 'object' ? data as JsonMap : {}
    if (payload.preview && typeof payload.preview === 'object') {
      promptCorrectionPreview.value = normalizeCorrectionPreview(payload.preview as JsonMap)
    }
    toast.success(t('taxReportEditor.corrections.saved'))
    closePromptCorrectionForm()
    await loadPromptTaxCorrections()
  } catch (err) {
    console.error(err)
    toast.error(err instanceof Error ? err.message : String(err))
  } finally {
    promptCorrectionSaving.value = false
  }
}

async function approvePromptBatchCorrection(correctionId: string) {
  try {
    promptCorrectionSaving.value = true
    const { error } = await supabase.rpc('tax_batch_correction_approve', {
      p_correction_id: correctionId,
    })
    if (error) throw error
    toast.success(t('taxReportEditor.corrections.approved'))
    await loadPromptTaxCorrections()
  } catch (err) {
    console.error(err)
    toast.error(err instanceof Error ? err.message : String(err))
  } finally {
    promptCorrectionSaving.value = false
  }
}

async function voidPromptBatchCorrection(correctionId: string) {
  try {
    promptCorrectionSaving.value = true
    const { error } = await supabase.rpc('tax_batch_correction_void', {
      p_correction_id: correctionId,
    })
    if (error) throw error
    toast.success(t('taxReportEditor.corrections.voided'))
    await loadPromptTaxCorrections()
  } catch (err) {
    console.error(err)
    toast.error(err instanceof Error ? err.message : String(err))
  } finally {
    promptCorrectionSaving.value = false
  }
}

function openCreate() {
  promptForm.tax_type = filters.taxType || 'monthly'
  promptForm.tax_year = filters.taxYear ? Number(filters.taxYear) : new Date().getFullYear()
  promptForm.tax_month = filters.taxMonth ? Number(filters.taxMonth) : new Date().getMonth() + 1
  promptForm.declaration_type = (filters.declarationType as TaxDeclarationType) || 'on_time'
  promptForm.declaration_reason = ''
  promptForm.amendment_reason_code = ''
  promptForm.original_report_id = ''
  createPromptStep.value = 'details'
  resetPromptCorrectionState()
  showCreatePrompt.value = true
  void fetchAmendmentSourceRows()
  void loadPromptBeerCategoryOptions()
}

function openCreateAmendedFromRow(row: TaxReportRow) {
  promptForm.tax_type = row.tax_type
  promptForm.tax_year = row.tax_year
  promptForm.tax_month = row.tax_month
  promptForm.declaration_type = 'amended'
  promptForm.declaration_reason = ''
  promptForm.amendment_reason_code = ''
  promptForm.original_report_id = row.id
  createPromptStep.value = 'details'
  resetPromptCorrectionState()
  showCreatePrompt.value = true
  void fetchAmendmentSourceRows()
  void loadPromptBeerCategoryOptions()
}

function closeCreatePrompt() {
  showCreatePrompt.value = false
  createPromptStep.value = 'details'
  resetPromptCorrectionState()
}

function originalReportIdForComparison(row: TaxReportRow | null) {
  if (!row) return ''
  return row.original_report_id || row.id
}

function reportRowFromGenerateResponse(data: unknown) {
  const response = data && typeof data === 'object' ? (data as JsonMap) : {}
  const report = response.report
  if (!report || typeof report !== 'object') {
    throw new Error('tax_report_generate did not return a report row')
  }
  return normalizeReport(report as JsonMap)
}

async function findExistingPromptDraftAmendedReport() {
  const source = selectedPromptComparisonReport.value
  if (!source) return null
  const tenant = await ensureTenant()
  const { data, error } = await supabase
    .from(TABLE)
    .select(REPORT_SELECT)
    .eq('tenant_id', tenant)
    .eq('tax_type', promptForm.tax_type)
    .eq('tax_year', promptForm.tax_year)
    .eq('tax_month', promptForm.tax_month)
    .eq('declaration_type', 'amended')
    .eq('previous_report_id', source.id)
    .in('status', ['draft', 'stale'])
    .order('amendment_no', { ascending: false })
    .order('updated_at', { ascending: false })
    .limit(1)
    .maybeSingle()
  if (error) throw error
  return data ? normalizeReport(data as JsonMap) : null
}

async function createAmendedReportFromPromptCorrections() {
  const source = selectedPromptComparisonReport.value
  if (!source) {
    toast.info(t('taxReport.errors.originalReportRequired'))
    return
  }
  if (promptApprovedTaxCorrections.value.length === 0) {
    toast.info(t('taxReportEditor.corrections.approveBeforeAmendment'))
    return
  }

  try {
    promptCorrectionSaving.value = true
    const existingDraft = await findExistingPromptDraftAmendedReport()
    const { data, error } = await supabase.rpc('tax_report_generate', {
      p_doc: {
        report_id: existingDraft?.id ?? null,
        tax_type: promptForm.tax_type,
        tax_year: promptForm.tax_year,
        tax_month: promptForm.tax_month,
        status: 'draft',
        declaration_type: 'amended',
        declaration_reason: promptForm.declaration_reason.trim() || null,
        amendment_reason_code: promptForm.amendment_reason_code,
        allow_voided_comparison: source.status === 'voided',
        original_report_id: originalReportIdForComparison(source),
        previous_report_id: source.id,
        amendment_no: existingDraft?.amendment_no ?? null,
      },
    })
    if (error) throw error
    const saved = reportRowFromGenerateResponse(data)
    toast.success(
      existingDraft
        ? t('taxReportEditor.corrections.amendedReportUpdated')
        : t('taxReportEditor.corrections.amendedReportCreated'),
    )
    closeCreatePrompt()
    await router.push({ name: 'TaxReportEdit', params: { id: saved.id } })
  } catch (err) {
    console.error(err)
    toast.error(err instanceof Error ? err.message : String(err))
  } finally {
    promptCorrectionSaving.value = false
  }
}

async function validateCreatePromptBase() {
  if (!promptForm.tax_year) {
    toast.info(t('taxReport.errors.taxYearRequired'))
    return false
  }
  if (promptForm.tax_type === 'monthly' && !promptForm.tax_month) {
    toast.info(t('taxReport.errors.taxMonthRequired'))
    return false
  }
  if ((promptForm.declaration_type === 'late' || promptForm.declaration_type === 'amended') && !promptForm.declaration_reason.trim()) {
    toast.info(t('taxReport.errors.declarationReasonRequired'))
    return false
  }
  if (promptForm.declaration_type === 'amended' && !promptForm.original_report_id) {
    toast.info(t('taxReport.errors.originalReportRequired'))
    return false
  }
  if (promptForm.declaration_type === 'amended' && !promptForm.amendment_reason_code) {
    toast.info(t('taxReport.errors.amendmentReasonRequired'))
    return false
  }
  if (promptForm.declaration_type !== 'amended') {
    const lockedBase = rows.value.find((row) =>
      row.tax_type === promptForm.tax_type &&
      row.tax_year === promptForm.tax_year &&
      row.tax_month === promptForm.tax_month &&
      (row.declaration_type === 'on_time' || row.declaration_type === 'late') &&
      (row.status === 'submitted' || row.status === 'approved'),
    )
    if (lockedBase) {
      toast.info(t('taxReport.errors.baseDeclarationLocked'))
      return false
    }
  }
  if (promptForm.declaration_type === 'amended') {
    await fetchAmendmentSourceRows()
    const selectedSource = amendmentSourceRows.value.find((row) => row.id === promptForm.original_report_id)
    if (selectedSource && hasActiveConfirmedChildReport(selectedSource, amendmentSourceRows.value)) {
      toast.info(t('taxReport.errors.amendmentSourceNotLatest'))
      return false
    }
  }
  return true
}

async function continueCreatePrompt() {
  const valid = await validateCreatePromptBase()
  if (!valid) return
  if (promptRequiresTaxCorrection.value && createPromptStep.value === 'details') {
    createPromptStep.value = 'correction'
    await loadPromptBeerCategoryOptions()
    await loadPromptTaxCorrections()
    return
  }
  await startCreateFromPrompt()
}

async function startCreateFromPrompt() {
  const valid = await validateCreatePromptBase()
  if (!valid) return
  if (promptRequiresTaxCorrection.value) {
    await loadPromptTaxCorrections()
    await createAmendedReportFromPromptCorrections()
    return
  }
  showCreatePrompt.value = false
  const selectedComparison =
    amendmentSourceRows.value.find((row) => row.id === promptForm.original_report_id) ??
    rows.value.find((row) => row.id === promptForm.original_report_id)
  await router.push({
    name: 'TaxReportCreate',
    query: {
      taxType: promptForm.tax_type,
      taxYear: String(promptForm.tax_year),
      taxMonth: promptForm.tax_type === 'monthly' ? String(promptForm.tax_month) : undefined,
      declarationType: promptForm.declaration_type,
      declarationReason: promptForm.declaration_reason.trim() || undefined,
      originalReportId: promptForm.declaration_type === 'amended' ? originalReportIdForComparison(selectedComparison ?? null) : undefined,
      previousReportId: promptForm.declaration_type === 'amended' ? promptForm.original_report_id : undefined,
      amendmentReasonCode: promptForm.declaration_type === 'amended' ? promptForm.amendment_reason_code : undefined,
      allowVoidedComparison: promptForm.declaration_type === 'amended' && selectedComparison?.status === 'voided' ? 'true' : undefined,
    },
  })
}

async function openEdit(row: TaxReportRow) {
  await router.push({ name: 'TaxReportEdit', params: { id: row.id } })
}

async function openRemoveReport(row: TaxReportRow) {
  if (!canRemoveReport(row)) {
    toast.info(t('taxReport.deleteDraftOnly'))
    return
  }
  if (row.status === 'submitted' || row.status === 'approved') {
    voidPrompt.open = true
    voidPrompt.report = row
    voidPrompt.reason = ''
    return
  }
  const confirmed = await requestConfirmation({
    title: t('common.delete'),
    message: t('taxReport.deleteConfirm', { period: formatPeriod(row) }),
    confirmLabel: t('common.delete'),
    tone: 'danger',
  })
  if (!confirmed) return

  try {
    deletingReportId.value = row.id
    await ensureTenant()
    const { error } = await supabase.rpc('tax_report_delete_draft', {
      p_tax_report_id: row.id,
    })
    if (error) throw error
    toast.success(t('taxReport.deleted'))
    await fetchReports()
  } catch (err) {
    console.error(err)
    toast.error(t('taxReport.deleteFailed', { message: err instanceof Error ? err.message : String(err) }))
  } finally {
    deletingReportId.value = ''
  }
}

function closeVoidPrompt() {
  voidPrompt.open = false
  voidPrompt.report = null
  voidPrompt.reason = ''
}

async function voidConfirmedReport() {
  if (!voidPrompt.report) return
  if (!voidPrompt.reason.trim()) {
    toast.info(t('taxReport.voidPrompt.reasonRequired'))
    return
  }

  try {
    deletingReportId.value = voidPrompt.report.id
    await ensureTenant()
    const { error } = await supabase.rpc('tax_report_void', {
      p_tax_report_id: voidPrompt.report.id,
      p_reason: voidPrompt.reason.trim(),
    })
    if (error) throw error
    toast.success(t('taxReport.voided'))
    closeVoidPrompt()
    await fetchReports()
  } catch (err) {
    console.error(err)
    toast.error(t('taxReport.voidFailed', { message: err instanceof Error ? err.message : String(err) }))
  } finally {
    deletingReportId.value = ''
  }
}

async function downloadXmlForRowFile(row: TaxReportRow, file: TaxReportStoredFile) {
  if (file.storageBucket && file.storagePath) {
    try {
      const blob = await downloadStoredTaxReportFile({ supabase, file })
      downloadBlob(file.fileName, blob)
      return
    } catch (err) {
      console.error(err)
      toast.error(err instanceof Error ? err.message : String(err))
      return
    }
  }

  const dispose =
    file.fileType === 'tax_report_dispose_xml' ||
    (file.fileType === 'legacy' && isDisposeFilename(file.fileName, row))
  const fileType = inferStoredFileType(file.fileName)
  if (fileType === 'taxable_removal_excel') {
    toast.info(t('taxReport.fileUnavailable'))
    return
  }

  const breakdown = dispose
    ? disposeItemsFromBreakdown(row.volume_breakdown)
    : [
        ...summaryItemsFromBreakdown(row.volume_breakdown),
        ...disposeItemsFromBreakdown(row.volume_breakdown).filter(isDisasterDeductionItem),
      ]
  if (!breakdown.length) {
    toast.info(t('taxReport.emptyBreakdown'))
    return
  }

  try {
    const tenant = await ensureTenant()
    const priorFiscalYearStandardTaxAmount = dispose
      ? 0
      : await fetchPriorFiscalYearStandardTaxAmount({
          supabase,
          tenantId: tenant,
          taxYear: row.tax_year,
          taxMonth: row.tax_month,
          excludeReportId: row.id,
        })
    const xml = buildXmlPayload({
      taxType: row.tax_type,
      taxYear: row.tax_year,
      taxMonth: row.tax_month,
      declarationType: row.declaration_type,
      declarationReason: row.declaration_reason,
      previousConfirmedPayableTaxAmount: row.previous_confirmed_payable_tax_amount,
      previousConfirmedRefundTaxAmount: row.previous_confirmed_refund_tax_amount,
      breakdown,
      profile: tenantProfile.value,
      tenantId: tenant,
      tenantName: tenantName.value,
      priorFiscalYearStandardTaxAmount,
      includeLia130: !dispose,
    })
    downloadTextFile(file.fileName, await xml)
  } catch (err) {
    toast.error(err instanceof Error ? err.message : String(err))
    console.error(err)
  }
}

onMounted(async () => {
  showQueuedRedirectErrorToast()
  try {
    await ensureTenant()
    await loadTenantTaxReportProfile()
    await fetchReports()
  } catch (err) {
    console.error(err)
    toast.error(err instanceof Error ? err.message : String(err))
  }
})

watch(
  () => ({ ...filters, showVoided: showVoidedReports.value }),
  async () => {
    await fetchReports()
  },
  { deep: true },
)

watch(
  () => filters.taxType,
  (value) => {
    if (value === 'yearly') filters.taxMonth = ''
  },
)

watch(
  () => [showCreatePrompt.value, promptForm.tax_type, promptForm.tax_year, promptForm.tax_month, showVoidedReports.value],
  () => {
    if (!showCreatePrompt.value) return
    void fetchAmendmentSourceRows()
  },
)
</script>

<style scoped>
th,
td {
  white-space: nowrap;
}

.wrap-cell {
  min-width: 14rem;
  white-space: normal;
}
</style>
