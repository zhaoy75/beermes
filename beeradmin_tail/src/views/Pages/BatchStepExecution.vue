<template>
  <AdminLayout>
    <PageBreadcrumb :pageTitle="pageTitle" />

    <div class="space-y-5">
      <section class="rounded-lg border border-gray-200 bg-white shadow">
        <header class="flex flex-col gap-2 border-b px-4 py-3 md:flex-row md:items-start md:justify-between">
          <div>
            <h2 class="text-base font-semibold text-gray-900">{{ pageTitle }}</h2>
            <p class="text-xs text-gray-500">{{ pageSubtitle }}</p>
          </div>
          <div class="flex flex-wrap gap-2">
            <button class="rounded border border-gray-300 px-3 py-1.5 text-sm hover:bg-gray-100" type="button" @click="goBack">
              {{ t('batch.edit.backToBatch') }}
            </button>
            <button
              class="rounded bg-brand-500 px-3 py-1.5 text-sm text-white hover:bg-brand-600 disabled:cursor-not-allowed disabled:opacity-60"
              type="button"
              :disabled="!step || loadingPage || stepSaveState.saving"
              @click="saveStepInputs"
            >
              {{ stepSaveState.saving ? t('common.loading') : t('batch.edit.stepSaveInputs') }}
            </button>
          </div>
        </header>

        <div v-if="loadingPage" class="p-5 text-sm text-gray-500">
          {{ t('common.loading') }}
        </div>
        <div v-else-if="pageError" class="p-5 text-sm text-red-600">
          {{ pageError }}
        </div>
        <template v-else-if="step && batch">
          <div v-if="stepSaveState.error" class="border-b border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700">
            {{ stepSaveState.error }}
          </div>
          <div v-else-if="stepSaveState.success" class="border-b border-emerald-200 bg-emerald-50 px-4 py-3 text-sm text-emerald-700">
            {{ stepSaveState.success }}
          </div>

          <div class="grid grid-cols-1 gap-2.5 p-3 md:grid-cols-2 xl:grid-cols-6">
            <div class="rounded-lg border border-gray-200 px-3 py-2">
              <div class="text-[11px] uppercase tracking-wide text-gray-500">{{ t('batch.edit.batchCode') }}</div>
              <div class="mt-0.5 text-sm font-medium text-gray-800">{{ batch.batch_code || '—' }}</div>
            </div>
            <div class="rounded-lg border border-gray-200 px-3 py-2">
              <div class="text-[11px] uppercase tracking-wide text-gray-500">{{ t('batch.edit.productName') }}</div>
              <div class="mt-0.5 text-sm font-medium text-gray-800">{{ batch.product_name || '—' }}</div>
            </div>
            <div class="rounded-lg border border-gray-200 px-3 py-2 md:col-span-2 xl:col-span-2">
              <div class="text-[11px] uppercase tracking-wide text-gray-500">{{ t('batch.edit.releasedRecipeTitle') }}</div>
              <div class="mt-0.5 flex flex-wrap items-center gap-1.5 text-sm">
                <template v-if="hasReleasedRecipe">
                  <button
                    v-if="canOpenReleasedRecipe"
                    type="button"
                    class="text-left font-medium text-blue-700 underline-offset-2 hover:underline"
                    @click="openReleasedRecipe"
                  >
                    {{ releasedRecipeLinkText }}
                  </button>
                  <span v-else class="font-medium text-gray-800">{{ releasedRecipeLinkText }}</span>
                  <span v-if="releasedRecipeVersionSummaryText !== '—'" class="text-gray-500">
                    {{ releasedRecipeVersionSummaryText }}
                  </span>
                </template>
                <span v-else class="text-gray-500">{{ t('batch.edit.releasedRecipeEmpty') }}</span>
              </div>
            </div>
            <div class="rounded-lg border border-gray-200 px-3 py-2">
              <div class="text-[11px] uppercase tracking-wide text-gray-500">{{ t('batch.edit.stepName') }}</div>
              <div class="mt-0.5 text-sm font-medium text-gray-800">{{ `${step.step_no}. ${step.step_name}` }}</div>
            </div>
            <div class="rounded-lg border border-gray-200 px-3 py-2">
              <div class="text-[11px] uppercase tracking-wide text-gray-500">{{ t('batch.edit.stepCode') }}</div>
              <div class="mt-0.5 text-sm font-medium text-gray-800">{{ step.step_code }}</div>
            </div>
            <div class="rounded-lg border border-gray-200 px-3 py-2 md:col-span-2 xl:col-span-2">
              <div class="text-[11px] uppercase tracking-wide text-gray-500">{{ t('batch.edit.stepHierarchy') }}</div>
              <div class="mt-0.5 text-sm text-gray-700">{{ selectedStepHierarchyText }}</div>
            </div>
            <div class="rounded-lg border border-gray-200 px-3 py-2">
              <div class="text-[11px] uppercase tracking-wide text-gray-500">{{ t('batch.edit.stepTemplate') }}</div>
              <div class="mt-0.5 text-sm text-gray-700">{{ step.step_template_code || '—' }}</div>
            </div>
            <div class="rounded-lg border border-gray-200 px-3 py-2">
              <div class="text-[11px] uppercase tracking-wide text-gray-500">{{ t('batch.edit.stepType') }}</div>
              <div class="mt-0.5 text-sm text-gray-700">{{ selectedStepTypeText }}</div>
            </div>
            <div class="rounded-lg border border-gray-200 px-3 py-2 md:col-span-2 xl:col-span-3">
              <div class="text-[11px] uppercase tracking-wide text-gray-500">{{ t('batch.edit.stepInstructions') }}</div>
              <div class="mt-0.5 whitespace-pre-wrap text-sm leading-5 text-gray-700">{{ selectedStepInstructionsText }}</div>
            </div>
          </div>
        </template>
      </section>

      <template v-if="step && batch">
        <section class="rounded-lg border border-gray-200 bg-white shadow">
          <div class="border-b px-4 py-2.5">
            <h3 class="text-sm font-semibold text-gray-900">{{ t('batch.edit.stepExecutionControlTitle') }}</h3>
          </div>
          <div class="grid grid-cols-1 gap-3 p-3 xl:grid-cols-[minmax(0,1.3fr)_minmax(0,0.7fr)]">
            <div class="grid grid-cols-1 gap-3 md:grid-cols-2 xl:grid-cols-4">
              <div>
                <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepStatus') }}</label>
                <select v-model="stepForm.status" class="h-[36px] w-full rounded border px-2.5 text-sm">
                  <option v-for="option in stepStatusOptions" :key="option.value" :value="option.value">
                    {{ option.label }}
                  </option>
                </select>
              </div>
              <div>
                <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepStartedAt') }}</label>
                <AppDateTimePicker v-model="stepForm.started_at" mode="datetime" class="h-[36px] w-full rounded border px-2.5 text-sm" />
              </div>
              <div>
                <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepEndedAt') }}</label>
                <AppDateTimePicker v-model="stepForm.ended_at" mode="datetime" class="h-[36px] w-full rounded border px-2.5 text-sm" />
              </div>
              <div v-if="showMaterialSourceSiteSelector">
                <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.materialSourceSite') }}</label>
                <select v-model="stepForm.backflush_source_site_id" class="h-[36px] w-full rounded border bg-white px-2.5 text-sm disabled:bg-gray-100 disabled:text-gray-500" :disabled="materialSourceSiteLocked">
                  <option value="">{{ t('batch.edit.materialSourceSitePlaceholder') }}</option>
                  <option v-for="site in backflushSiteOptions" :key="site.value" :value="site.value">
                    {{ site.label }}
                  </option>
                </select>
              </div>
              <div>
                <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepDuration') }}</label>
                <div class="flex h-[36px] items-center rounded border bg-gray-50 px-2.5 text-sm text-gray-700">
                  {{ formatDurationSeconds(step.planned_duration_sec) }}
                </div>
              </div>
              <div class="md:col-span-2 xl:col-span-4">
                <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.notes') }}</label>
                <textarea v-model.trim="stepForm.notes" rows="2" class="w-full rounded border px-2.5 py-2 text-sm" />
              </div>
            </div>

            <div class="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-1">
              <div class="rounded-lg border border-gray-200 bg-gray-50 px-3 py-3">
                <div class="text-[11px] uppercase tracking-wide text-gray-500">{{ t('batch.edit.stepCurrentStatusSummary') }}</div>
                <div class="mt-1 text-sm font-semibold text-gray-900">{{ currentStepStatusSummaryLabel }}</div>
              </div>
              <div class="rounded-lg border border-gray-200 bg-gray-50 px-3 py-3">
                <div class="text-[11px] uppercase tracking-wide text-gray-500">{{ t('batch.edit.stepLatestTimestampSummary') }}</div>
                <div class="mt-1 text-sm font-semibold text-gray-900">{{ latestExecutionTimestampSummaryLabel }}</div>
              </div>
            </div>
          </div>
        </section>

        <section class="rounded-lg border border-gray-200 bg-white shadow">
          <div class="flex flex-col gap-3 border-b px-4 py-3 md:flex-row md:items-start md:justify-between">
            <div>
              <h3 class="text-sm font-semibold text-gray-900">{{ `${t('batch.edit.stepPlannedMaterialsTitle')} / ${t('batch.edit.stepActualMaterialsTitle')}` }}</h3>
            </div>
            <div class="flex flex-wrap gap-2">
              <button
                v-for="tab in materialWorkspaceTabs"
                :key="tab.value"
                class="inline-flex items-center gap-2 rounded-full border px-3 py-1.5 text-xs font-medium transition"
                :class="materialWorkspaceTab === tab.value ? 'border-brand-500 bg-brand-50 text-brand-700' : 'border-gray-300 text-gray-600 hover:bg-gray-100'"
                type="button"
                @click="materialWorkspaceTab = tab.value"
              >
                <span>{{ tab.label }}</span>
                <span class="rounded-full bg-white/80 px-1.5 py-0.5 text-[11px] text-gray-500">{{ tab.count }}</span>
              </button>
            </div>
          </div>
          <div v-if="actualMaterialsState.error" class="border-b border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700">
            {{ actualMaterialsState.error }}
          </div>
          <div v-else-if="actualMaterialsState.success" class="border-b border-emerald-200 bg-emerald-50 px-4 py-3 text-sm text-emerald-700">
            {{ actualMaterialsState.success }}
          </div>

          <template v-if="materialWorkspaceTab === 'inputs'">
            <div class="flex flex-wrap justify-end gap-2 border-b px-4 py-3">
              <div class="flex flex-wrap gap-2">
                <button class="rounded border border-gray-300 px-3 py-2 text-sm hover:bg-gray-100 disabled:cursor-not-allowed disabled:opacity-60" type="button" :disabled="!materialActualsEditable" @click="addActualMaterialRow">
                  {{ t('batch.edit.stepAddActualMaterial') }}
                </button>
                <button
                  class="rounded border border-emerald-300 bg-emerald-50 px-3 py-2 text-sm font-medium text-emerald-700 hover:bg-emerald-100 disabled:cursor-not-allowed disabled:opacity-60"
                  type="button"
                  :disabled="!materialActualsEditable || actualMaterialsState.saving || actualMaterialsDirty || postableActualMaterialIds.length === 0"
                  :title="actualMaterialsDirty ? t('batch.edit.stepSaveMaterialsBeforeConfirm') : undefined"
                  @click="postMaterialConsumption"
                >
                  {{ t('batch.edit.stepConfirmMaterialUse') }} ({{ postableActualMaterialIds.length }})
                </button>
                <button
                  class="rounded bg-brand-500 px-3 py-2 text-sm text-white hover:bg-brand-600 disabled:cursor-not-allowed disabled:opacity-60"
                  type="button"
                  :disabled="!materialActualsEditable || actualMaterialsState.saving"
                  @click="saveActualMaterials"
                >
                  {{ actualMaterialsState.saving ? t('common.loading') : t('common.save') }}
                </button>
              </div>
            </div>
            <div v-if="materialExecutionRows.length === 0" class="p-4 text-sm text-gray-500">{{ t('common.noData') }}</div>
            <div v-else class="overflow-x-auto">
              <table class="min-w-full divide-y divide-gray-200 text-sm">
                <thead class="bg-gray-50 text-xs uppercase text-gray-600">
                  <tr>
                    <th class="px-3 py-2 text-left">{{ t('recipe.edit.materialTypeFilter') }}</th>
                    <th class="px-3 py-2 text-right">{{ t('recipe.materials.qty') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('recipe.materials.uomCode') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('recipe.itemEditor.consumptionMode') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepMaterial') }}</th>
                    <th class="px-3 py-2 text-right">{{ t('batch.edit.stepActualQty') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepStockSource') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepDetailToggle') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('common.delete') }}</th>
                  </tr>
                </thead>
                <tbody class="divide-y divide-gray-100">
                  <template v-for="(displayRow, index) in materialExecutionRows" :key="displayRow.row.local_key">
                    <tr>
                      <td class="px-3 py-2 text-gray-700">
                        <div>{{ displayRow.planTypeLabel }}</div>
                        <div v-if="displayRow.planRoleLabel" class="text-xs text-gray-500">{{ displayRow.planRoleLabel }}</div>
                      </td>
                      <td class="px-3 py-2 text-right text-gray-700">{{ displayRow.planQtyLabel }}</td>
                      <td class="px-3 py-2 text-gray-700">{{ displayRow.planUomLabel }}</td>
                      <td class="px-3 py-2 text-gray-700">{{ displayRow.planConsumptionModeLabel }}</td>
                      <td class="px-3 py-2">
                        <div class="flex min-w-[220px] gap-2">
                          <select v-model="displayRow.row.material_id" class="h-[36px] min-w-0 flex-1 rounded border px-2" :disabled="!materialActualsEditable || isActualMaterialClaimed(displayRow.row)" @change="handleActualMaterialChange(index)">
                            <option value="">{{ t('common.select') }}</option>
                            <option v-for="option in materialOptionsForActualRow(displayRow.row)" :key="option.id" :value="option.id">{{ option.label }}</option>
                          </select>
                          <button
                            class="shrink-0 rounded border border-gray-300 px-2 py-1 text-xs hover:bg-gray-100"
                            type="button"
                            :disabled="!materialActualsEditable || isActualMaterialClaimed(displayRow.row)"
                            @click="openActualMaterialPicker(displayRow.row)"
                          >
                            {{ displayRow.row.material_id ? t('materialPicker.changeMaterial') : t('materialPicker.selectMaterial') }}
                          </button>
                        </div>
                      </td>
                      <td class="px-3 py-2">
                        <input v-model.trim="displayRow.row.actual_qty" type="number" step="any" min="0" class="h-[36px] w-full rounded border px-2 text-right" :disabled="!materialActualsEditable || isActualMaterialClaimed(displayRow.row) || displayRow.row.consumption_outcome === 'no_use'" />
                        <div class="mt-1 text-[11px]" :class="displayRow.row.inventory_reversal_movement_id ? 'text-gray-600' : isActualMaterialClaimed(displayRow.row) ? 'text-emerald-700' : 'text-amber-700'">
                          {{ displayRow.row.inventory_reversal_movement_id ? t('batch.edit.stepMaterialReversed') : isActualMaterialClaimed(displayRow.row) ? t('batch.edit.stepMaterialPosted') : t('batch.edit.stepMaterialUnposted') }}
                        </div>
                      </td>
                      <td class="px-3 py-2">
                        <button class="rounded border border-gray-300 px-2 py-1 text-xs hover:bg-gray-100 disabled:opacity-50" type="button" :disabled="!materialActualsEditable || isActualMaterialClaimed(displayRow.row) || displayRow.row.consumption_outcome === 'no_use'" @click="openMaterialSourcePicker(displayRow.row)">
                          {{ t('batch.edit.stepSelectStockSource') }}
                        </button>
                        <div v-if="displayRow.row.lot_id" class="mt-1 max-w-[210px] truncate text-[11px] text-gray-500" :title="actualMaterialSourceSummary(displayRow.row)">{{ actualMaterialSourceSummary(displayRow.row) }}</div>
                      </td>
                      <td class="px-3 py-2">
                        <button class="rounded border border-gray-300 px-2 py-1 text-xs hover:bg-gray-100" type="button" @click="toggleActualMaterialDetails(displayRow.row.local_key)">
                          {{ isActualMaterialDetailsOpen(displayRow.row.local_key) ? t('batch.edit.stepHideDetails') : t('batch.edit.stepShowDetails') }}
                        </button>
                      </td>
                      <td class="px-3 py-2">
                        <button class="rounded border border-gray-300 px-2 py-1 text-xs hover:bg-gray-100 disabled:opacity-50" type="button" :disabled="!materialActualsEditable || isActualMaterialClaimed(displayRow.row)" @click="removeActualMaterialRow(index)">
                          {{ t('common.delete') }}
                        </button>
                      </td>
                    </tr>
                    <tr v-if="isActualMaterialDetailsOpen(displayRow.row.local_key)" class="bg-gray-50/70">
                      <td colspan="9" class="px-3 py-3">
                        <div class="grid grid-cols-1 gap-3 md:grid-cols-5">
                          <div>
                            <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepConsumptionOutcome') }}</label>
                            <select v-model="displayRow.row.consumption_outcome" class="h-[36px] w-full rounded border px-2 text-sm" :disabled="!materialActualsEditable || isActualMaterialClaimed(displayRow.row)" @change="handleConsumptionOutcomeChange(displayRow.row)">
                              <option value="used">{{ t('batch.edit.stepConsumptionUsed') }}</option>
                              <option value="no_use">{{ t('batch.edit.stepConsumptionNoUse') }}</option>
                            </select>
                          </div>
                          <div v-if="displayRow.row.consumption_outcome === 'no_use'" class="md:col-span-2">
                            <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepNoUseReason') }}</label>
                            <input v-model.trim="displayRow.row.no_use_reason" type="text" class="h-[36px] w-full rounded border px-2 text-sm" :disabled="!materialActualsEditable || isActualMaterialClaimed(displayRow.row)" />
                          </div>
                          <div>
                            <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepAllocation') }}</label>
                            <select v-model="displayRow.row.allocation_id" class="h-[36px] w-full rounded border px-2 text-sm" @change="handleActualAllocationChange(displayRow.row)">
                              <option value="">{{ t('batch.edit.stepAllocationNone') }}</option>
                              <option v-for="option in allocationOptionsForActualRow(displayRow.row)" :key="option.id" :value="option.id">{{ option.label }}</option>
                            </select>
                          </div>
                          <div>
                            <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepLot') }}</label>
                            <select v-model="displayRow.row.lot_id" class="h-[36px] w-full rounded border px-2 text-sm" @change="handleActualLotChange(displayRow.row)">
                              <option value="">{{ t('common.select') }}</option>
                              <option v-for="option in lotOptionsForActualRow(displayRow.row)" :key="option.id" :value="option.id">{{ option.label }}</option>
                            </select>
                          </div>
                          <div>
                            <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepConsumedAt') }}</label>
                            <AppDateTimePicker v-model="displayRow.row.consumed_at" mode="datetime" class="h-[36px] w-full rounded border px-2 text-sm" />
                          </div>
                          <div>
                            <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepSourceEquipment') }}</label>
                            <select v-model="displayRow.row.source_equipment_id" class="h-[36px] w-full rounded border px-2 text-sm" @change="clearMismatchedActualAllocation(displayRow.row)">
                              <option value="">{{ t('batch.edit.stepSourceSiteStock') }}</option>
                              <option v-for="option in sourceEquipmentOptionsForActualRow(displayRow.row)" :key="option.id" :value="option.id">{{ option.label }}</option>
                            </select>
                          </div>
                          <div v-if="hasEquipmentAssignmentsForResults">
                            <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepEquipment') }}</label>
                            <select v-model="displayRow.row.equipment_assignment_id" class="h-[36px] w-full rounded border px-2 text-sm">
                              <option value="">{{ t('common.select') }}</option>
                              <option v-for="option in equipmentAssignmentResultOptions" :key="option.id" :value="option.id">{{ option.label }}</option>
                            </select>
                          </div>
                          <div>
                            <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.notes') }}</label>
                            <input v-model.trim="displayRow.row.note" type="text" class="h-[36px] w-full rounded border px-2 text-sm" />
                          </div>
                        </div>
                        <div v-if="displayRow.actionItems.length > 0" class="mt-3 rounded-lg border border-gray-200 bg-white p-3">
                          <div class="mb-2 text-xs font-semibold text-gray-700">{{ t('batch.edit.stepMaterialActionTitle') }}</div>
                          <dl class="grid grid-cols-1 gap-2 md:grid-cols-2 xl:grid-cols-3">
                            <div v-for="item in displayRow.actionItems" :key="`${displayRow.row.local_key}-${item.label}`">
                              <dt class="text-[11px] uppercase tracking-wide text-gray-500">{{ item.label }}</dt>
                              <dd class="mt-0.5 text-sm text-gray-800">{{ item.value }}</dd>
                            </div>
                          </dl>
                          <div v-if="displayRow.requiresConfirmation" class="mt-3 grid grid-cols-1 gap-3 border-t border-gray-100 pt-3 md:grid-cols-4">
                            <label class="flex items-center gap-2 text-sm text-gray-700">
                              <input v-model="displayRow.row.action_confirmed" type="checkbox" class="rounded border-gray-300" />
                              <span>{{ t('batch.edit.stepMaterialActionConfirmed') }}</span>
                            </label>
                            <div>
                              <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepMaterialActionConfirmedAt') }}</label>
                              <AppDateTimePicker v-model="displayRow.row.action_confirmed_at" mode="datetime" class="h-[36px] w-full rounded border px-2 text-sm" />
                            </div>
                            <div>
                              <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepMaterialActionConfirmedBy') }}</label>
                              <input v-model.trim="displayRow.row.action_confirmed_by" type="text" class="h-[36px] w-full rounded border px-2 text-sm" />
                            </div>
                            <div>
                              <label class="mb-1 block text-xs font-medium text-gray-600">
                                {{ t('batch.edit.stepMaterialActionReason') }}
                                <span v-if="displayRow.requiresReason" class="text-red-600">*</span>
                              </label>
                              <input v-model.trim="displayRow.row.action_reason" type="text" class="h-[36px] w-full rounded border px-2 text-sm" />
                            </div>
                            <div class="md:col-span-4">
                              <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepMaterialActionNote') }}</label>
                              <input v-model.trim="displayRow.row.action_note" type="text" class="h-[36px] w-full rounded border px-2 text-sm" />
                            </div>
                          </div>
                        </div>
                      </td>
                    </tr>
                  </template>
                </tbody>
              </table>
            </div>
          </template>

          <template v-else>
            <div class="flex flex-wrap justify-end gap-2 border-b px-4 py-3">
              <div class="flex flex-wrap gap-2">
                <button class="rounded border border-gray-300 px-3 py-2 text-sm hover:bg-gray-100" type="button" @click="addOutputMaterialRow">
                  {{ t('recipe.itemEditor.addOutputMaterial') }}
                </button>
                <button
                  class="rounded bg-brand-500 px-3 py-2 text-sm text-white hover:bg-brand-600 disabled:cursor-not-allowed disabled:opacity-60"
                  type="button"
                  :disabled="inventoryOutputState.saving"
                  @click="postIntermediateOutputs"
                >
                  {{ inventoryOutputState.saving ? t('common.loading') : t('batch.edit.stepPostIntermediateOutputs') }}
                </button>
              </div>
            </div>
            <div v-if="inventoryOutputState.error" class="border-b border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700">
              {{ inventoryOutputState.error }}
            </div>
            <div v-else-if="inventoryOutputState.success" class="border-b border-emerald-200 bg-emerald-50 px-4 py-3 text-sm text-emerald-700">
              {{ inventoryOutputState.success }}
            </div>
            <div v-if="outputMaterialForms.length === 0" class="p-4 text-sm text-gray-500">{{ t('recipe.itemEditor.noOutputMaterials') }}</div>
            <div v-else class="overflow-x-auto">
              <table class="min-w-full divide-y divide-gray-200 text-sm">
                <thead class="bg-gray-50 text-xs uppercase text-gray-600">
                  <tr>
                    <th class="px-3 py-2 text-left">{{ t('recipe.itemEditor.outputMaterialType') }}</th>
                    <th class="px-3 py-2 text-right">{{ t('recipe.materials.qty') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('recipe.materials.uomCode') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('recipe.edit.outputType') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepOutputDestination') }}</th>
                    <th class="px-3 py-2 text-right">{{ t('batch.edit.stepActualQty') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('common.delete') }}</th>
                  </tr>
                </thead>
                <tbody class="divide-y divide-gray-100">
                  <tr v-for="(row, index) in outputMaterialForms" :key="row.local_key" class="whitespace-nowrap align-middle">
                    <td class="px-3 py-2 text-gray-700">
                      <div class="flex min-w-[320px] items-center gap-2">
                        <div class="min-w-0 flex-1">
                          <span class="font-medium text-gray-900">{{ outputMaterialLabel(row) }}</span>
                          <span v-if="outputMaterialMeta(row)" class="ml-2 text-xs text-gray-500">{{ outputMaterialMeta(row) }}</span>
                        </div>
                        <button
                          class="shrink-0 rounded border border-gray-300 px-2 py-1 text-xs hover:bg-gray-100"
                          type="button"
                          @click="openOutputMaterialPicker(row)"
                        >
                          {{ row.material_id ? t('materialPicker.changeMaterial') : t('materialPicker.selectMaterial') }}
                        </button>
                      </div>
                    </td>
                    <td class="px-3 py-2 text-right text-gray-700">{{ formatDynamicValue(row.planned_qty) }}</td>
                    <td class="px-3 py-2 text-gray-700">
                      <template v-if="row.planned_output_index !== null">
                        {{ outputUomLabel(row) }}
                      </template>
                      <template v-else>
                        <input v-model.trim="row.uom_code" type="text" class="h-[36px] w-full rounded border px-2" />
                      </template>
                    </td>
                    <td class="px-3 py-2 text-gray-700">
                      <template v-if="row.planned_output_index !== null">
                        {{ outputTypeLabel(row.output_type) }}
                      </template>
                      <template v-else>
                        <select v-model="row.output_type" class="h-[36px] w-full rounded border px-2">
                          <option value="">{{ t('common.select') }}</option>
                          <option v-for="option in outputTypeOptions" :key="option.value" :value="option.value">
                            {{ option.label }}
                          </option>
                        </select>
                      </template>
                    </td>
                    <td class="px-3 py-2">
                      <div class="flex min-w-[620px] items-center gap-2">
                        <select v-model="row.storage_target_kind" class="h-[36px] w-40 rounded border px-2 text-sm" :disabled="row.storage_target_locked" @change="handleOutputStorageTargetChange(row)">
                          <option value="site">{{ t('recipe.edit.outputStorageSite') }}</option>
                          <option value="equipment">{{ t('recipe.edit.outputStorageEquipment') }}</option>
                        </select>
                        <select v-model="row.dest_site_id" class="h-[36px] min-w-0 flex-1 rounded border px-2 text-sm" @change="handleOutputDestinationSiteChange(row)">
                          <option value="">{{ t('batch.edit.stepOutputDefaultSite') }}</option>
                          <option v-for="option in backflushSiteOptions" :key="option.value" :value="option.value">
                            {{ option.label }}
                          </option>
                        </select>
                        <select v-model="row.dest_equipment_id" class="h-[36px] min-w-0 flex-1 rounded border px-2 text-sm" :disabled="row.storage_target_kind !== 'equipment'">
                          <option value="">{{ row.storage_target_kind === 'equipment' ? t('common.select') : t('batch.edit.stepOutputNoEquipment') }}</option>
                          <option v-for="option in outputDestinationEquipmentOptions(row)" :key="option.id" :value="option.id">
                            {{ option.label }}
                          </option>
                        </select>
                      </div>
                    </td>
                    <td class="px-3 py-2">
                      <input v-model.trim="row.actual_qty" type="number" step="any" min="0" class="h-[36px] w-full rounded border px-2 text-right" />
                    </td>
                    <td class="px-3 py-2">
                      <button class="rounded border border-gray-300 px-2 py-1 text-xs hover:bg-gray-100" type="button" @click="removeOutputMaterialRow(index)">
                        {{ t('common.delete') }}
                      </button>
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          </template>
        </section>

        <section class="rounded-lg border border-gray-200 bg-white shadow">
          <div class="flex flex-col gap-3 border-b px-4 py-3 md:flex-row md:items-center md:justify-between">
            <div>
              <h3 class="text-sm font-semibold text-gray-900">{{ t('batch.edit.stepEquipmentTitle') }}</h3>
            </div>
            <div class="flex flex-wrap gap-2">
              <button
                v-if="unlinkedEquipmentReservations.length > 0"
                class="rounded border border-blue-300 bg-blue-50 px-3 py-2 text-sm font-medium text-blue-700 hover:bg-blue-100"
                type="button"
                @click="useAllReservedEquipment"
              >
                {{ t('batch.edit.stepUseAllReservedEquipment') }} ({{ unlinkedEquipmentReservations.length }})
              </button>
              <button class="rounded border border-gray-300 px-3 py-2 text-sm hover:bg-gray-100" type="button" @click="addEquipmentAssignmentRow">
                {{ t('batch.edit.stepAddOtherEquipment') }}
              </button>
              <button
                class="rounded bg-brand-500 px-3 py-2 text-sm text-white hover:bg-brand-600 disabled:cursor-not-allowed disabled:opacity-60"
                type="button"
                :disabled="equipmentState.saving"
                @click="saveEquipmentAssignments"
              >
                {{ equipmentState.saving ? t('common.loading') : t('common.save') }}
              </button>
            </div>
          </div>
          <div v-if="equipmentState.error" class="border-b border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700">
            {{ equipmentState.error }}
          </div>
          <div v-else-if="equipmentState.success" class="border-b border-emerald-200 bg-emerald-50 px-4 py-3 text-sm text-emerald-700">
            {{ equipmentState.success }}
          </div>
          <div class="grid grid-cols-1 gap-3 p-3 xl:grid-cols-[minmax(0,0.9fr)_minmax(0,1.1fr)]">
            <div class="space-y-3">
              <section class="rounded-lg border border-gray-200">
                <div class="border-b bg-gray-50 px-3 py-2">
                  <h4 class="text-sm font-medium text-gray-900">{{ t('batch.edit.stepEquipmentReservedTitle') }}</h4>
                </div>
                <div v-if="equipmentReservations.length === 0" class="px-3 py-4 text-sm text-gray-500">{{ t('common.noData') }}</div>
                <div v-else class="divide-y divide-gray-100">
                  <article v-for="reservation in equipmentReservations" :key="reservation.id" class="space-y-2 px-3 py-3">
                    <div class="flex items-start justify-between gap-3">
                      <div class="min-w-0">
                        <div class="text-sm font-medium text-gray-900">{{ equipmentLabel(reservation.equipment_id) }}</div>
                        <div class="mt-1 flex flex-wrap gap-1.5">
                          <span class="rounded-full bg-blue-50 px-2 py-0.5 text-xs font-medium text-blue-700">
                            {{ reservationStatusLabel(reservation.status) }}
                          </span>
                          <span class="rounded-full bg-gray-100 px-2 py-0.5 text-xs font-medium text-gray-700">
                            {{ reservationTypeLabel(reservation.reservation_type) }}
                          </span>
                          <span
                            v-if="linkedEquipmentAssignmentByReservationId.has(reservation.id)"
                            class="rounded-full bg-emerald-50 px-2 py-0.5 text-xs font-medium text-emerald-700"
                          >
                            {{ t('batch.edit.stepEquipmentReservedLinked') }}
                          </span>
                        </div>
                      </div>
                      <button
                        class="rounded border border-gray-300 px-2 py-1 text-xs hover:bg-gray-100 disabled:cursor-not-allowed disabled:opacity-60"
                        type="button"
                        :disabled="linkedEquipmentAssignmentByReservationId.has(reservation.id)"
                        @click="useReservedEquipment(reservation.id)"
                      >
                        {{ t('batch.edit.stepUseReservedEquipment') }}
                      </button>
                    </div>
                    <div class="text-xs text-gray-500">{{ formatDateTimeRangeLabel(reservation.start_at, reservation.end_at) }}</div>
                    <div v-if="reservation.note" class="text-xs text-gray-500">{{ reservation.note }}</div>
                  </article>
                </div>
              </section>
            </div>

            <section class="rounded-lg border border-gray-200">
              <div class="border-b bg-gray-50 px-3 py-2">
                <h4 class="text-sm font-medium text-gray-900">{{ t('batch.edit.stepEquipmentActualTitle') }}</h4>
              </div>
              <div v-if="equipmentAssignmentForms.length === 0" class="px-4 py-6 text-sm text-gray-500">
                {{ t('batch.edit.stepEquipmentEmptyHint') }}
              </div>
              <div v-else class="space-y-2 p-2">
                <article
                  v-for="(row, index) in equipmentAssignmentForms"
                  :key="row.local_key"
                  class="rounded-lg border p-2"
                  :class="equipmentAssignmentCardClass(row)"
                >
                  <div class="flex flex-col gap-2 border-b border-gray-100 pb-2 md:flex-row md:items-start md:justify-between">
                    <div class="min-w-0">
                      <div class="text-sm font-semibold text-gray-900">{{ equipmentAssignmentHeading(row, index) }}</div>
                      <div class="mt-1 flex flex-wrap gap-1.5">
                        <span class="rounded-full px-2 py-0.5 text-xs font-medium" :class="equipmentAssignmentStatusBadgeClass(row.status)">
                          {{ equipmentAssignmentStatusLabel(row.status) }}
                        </span>
                        <span
                          v-if="row.reservation_id"
                          class="rounded-full bg-blue-50 px-2 py-0.5 text-xs font-medium text-blue-700"
                        >
                          {{ t('batch.edit.stepEquipmentReservationLinkedBadge') }}
                        </span>
                        <span
                          v-if="equipmentAssignmentHasReservationMismatch(row)"
                          class="rounded-full bg-amber-50 px-2 py-0.5 text-xs font-medium text-amber-700"
                        >
                          {{ t('batch.edit.stepEquipmentReservationMismatch') }}
                        </span>
                        <span
                          v-else-if="equipmentAssignmentHasRequirementMismatch(row)"
                          class="rounded-full bg-amber-50 px-2 py-0.5 text-xs font-medium text-amber-700"
                        >
                          {{ t('batch.edit.stepEquipmentRequirementMismatch') }}
                        </span>
                      </div>
                      <p v-if="row.reservation_id && equipmentReservationById.get(row.reservation_id)" class="mt-1 text-xs text-gray-500">
                        {{ formatDateTimeRangeLabel(
                          equipmentReservationById.get(row.reservation_id)?.start_at ?? '',
                          equipmentReservationById.get(row.reservation_id)?.end_at ?? '',
                        ) }}
                      </p>
                    </div>
                    <button class="rounded border border-gray-300 px-2 py-1 text-xs hover:bg-gray-100" type="button" @click="removeEquipmentAssignmentRow(index)">
                      {{ t('common.delete') }}
                    </button>
                  </div>

                  <div class="mt-2 grid grid-cols-1 gap-2 md:grid-cols-2 xl:grid-cols-6">
                    <div>
                      <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepEquipment') }}</label>
                      <select v-model="row.equipment_id" class="h-8 w-full rounded border px-2 text-sm" @change="handleEquipmentSelectionChange(row)">
                        <option value="">{{ t('common.select') }}</option>
                        <option v-for="option in equipmentOptionsForAssignmentRow(row)" :key="option.id" :value="option.id">
                          {{ option.label }}
                        </option>
                      </select>
                    </div>
                    <div>
                      <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepAssignmentStatus') }}</label>
                      <select v-model="row.status" class="h-8 w-full rounded border px-2 text-sm" @change="handleEquipmentStatusChange(row)">
                        <option v-for="option in assignmentStatusOptions" :key="option.value" :value="option.value">
                          {{ option.label }}
                        </option>
                      </select>
                    </div>
                    <div>
                      <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepEquipmentReservation') }}</label>
                      <select v-model="row.reservation_id" class="h-8 w-full rounded border px-2 text-sm" @change="handleEquipmentReservationChange(row)">
                        <option value="">{{ t('common.select') }}</option>
                        <option v-for="option in equipmentReservationOptions" :key="option.id" :value="option.id">
                          {{ option.label }}
                        </option>
                      </select>
                    </div>
                    <div>
                      <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepAssignedAt') }}</label>
                      <AppDateTimePicker v-model="row.assigned_at" mode="datetime" class="h-8 w-full rounded border px-2 text-sm" />
                    </div>
                    <div>
                      <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepReleasedAt') }}</label>
                      <AppDateTimePicker v-model="row.released_at" mode="datetime" class="h-8 w-full rounded border px-2 text-sm" />
                    </div>
                    <div>
                      <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepAssignmentNote') }}</label>
                      <input v-model.trim="row.note" type="text" maxlength="120" class="h-8 w-full rounded border px-2 text-sm" />
                    </div>
                  </div>

                  <div class="mt-2 flex flex-wrap gap-1.5">
                    <button class="rounded border border-emerald-300 px-2 py-1 text-xs font-medium text-emerald-700 hover:bg-emerald-50" type="button" @click="applyEquipmentAssignmentAction(row, 'start')">
                      {{ t('batch.edit.stepStartUse') }}
                    </button>
                    <button class="rounded border border-gray-300 px-2 py-1 text-xs font-medium text-gray-700 hover:bg-gray-100" type="button" @click="applyEquipmentAssignmentAction(row, 'release')">
                      {{ t('batch.edit.stepReleaseEquipment') }}
                    </button>
                    <button class="rounded border border-blue-300 px-2 py-1 text-xs font-medium text-blue-700 hover:bg-blue-50" type="button" @click="applyEquipmentAssignmentAction(row, 'complete')">
                      {{ t('batch.edit.stepCompleteEquipment') }}
                    </button>
                    <button class="rounded border border-rose-300 px-2 py-1 text-xs font-medium text-rose-700 hover:bg-rose-50" type="button" @click="applyEquipmentAssignmentAction(row, 'cancel')">
                      {{ t('batch.edit.stepCancelEquipment') }}
                    </button>
                  </div>
                </article>
              </div>
            </section>
          </div>
        </section>

        <section class="rounded-lg border border-gray-200 bg-white shadow">
          <div class="flex flex-col gap-3 border-b px-4 py-3 md:flex-row md:items-start md:justify-between">
            <div>
              <h3 class="text-sm font-semibold text-gray-900">{{ t('batch.edit.stepExecutionDetailsTitle') }}</h3>
            </div>
            <div class="flex flex-wrap gap-2">
              <button
                v-for="tab in secondaryWorkspaceTabs"
                :key="tab.value"
                class="inline-flex items-center gap-2 rounded-full border px-3 py-1.5 text-xs font-medium transition"
                :class="secondaryWorkspaceTab === tab.value ? 'border-brand-500 bg-brand-50 text-brand-700' : 'border-gray-300 text-gray-600 hover:bg-gray-100'"
                type="button"
                @click="secondaryWorkspaceTab = tab.value"
              >
                <span>{{ tab.label }}</span>
                <span class="rounded-full bg-white/80 px-1.5 py-0.5 text-[11px] text-gray-500">{{ tab.count }}</span>
              </button>
            </div>
          </div>

          <div
            v-if="secondaryWorkspaceTab === 'trace' || secondaryWorkspaceTab === 'logs' || secondaryWorkspaceTab === 'deviations'"
            class="flex flex-wrap justify-end gap-2 border-b px-4 py-3"
          >
            <div class="flex flex-wrap gap-2">
              <template v-if="secondaryWorkspaceTab === 'trace'">
                <select
                  v-if="traceTemplates.length > 1"
                  class="h-[36px] rounded border px-2 text-sm"
                  @change="handleAddTraceTemplateChange"
                >
                  <option value="">{{ t('batch.edit.stepAddTraceRow') }}</option>
                  <option v-for="template in traceTemplates" :key="template.template_code" :value="template.template_code">
                    {{ template.template_name || template.template_code }}
                  </option>
                </select>
                <button
                  v-else
                  class="rounded border border-gray-300 px-3 py-2 text-sm hover:bg-gray-100 disabled:cursor-not-allowed disabled:opacity-60"
                  type="button"
                  :disabled="traceTemplates.length === 0"
                  @click="addTraceCaptureRow()"
                >
                  {{ t('batch.edit.stepAddTraceRow') }}
                </button>
              </template>
              <template v-else-if="secondaryWorkspaceTab === 'logs'">
                <button class="rounded border border-gray-300 px-3 py-2 text-sm hover:bg-gray-100" type="button" @click="addExecutionLogRow">
                  {{ t('batch.edit.stepAddLog') }}
                </button>
                <button
                  class="rounded bg-brand-500 px-3 py-2 text-sm text-white hover:bg-brand-600 disabled:cursor-not-allowed disabled:opacity-60"
                  type="button"
                  :disabled="logState.saving"
                  @click="saveExecutionLogs"
                >
                  {{ logState.saving ? t('common.loading') : t('common.save') }}
                </button>
              </template>
              <template v-else-if="secondaryWorkspaceTab === 'deviations'">
                <button class="rounded border border-gray-300 px-3 py-2 text-sm hover:bg-gray-100" type="button" @click="addDeviationRow">
                  {{ t('batch.edit.stepAddDeviation') }}
                </button>
                <button
                  class="rounded bg-brand-500 px-3 py-2 text-sm text-white hover:bg-brand-600 disabled:cursor-not-allowed disabled:opacity-60"
                  type="button"
                  :disabled="deviationState.saving"
                  @click="saveDeviations"
                >
                  {{ deviationState.saving ? t('common.loading') : t('common.save') }}
                </button>
              </template>
            </div>
          </div>

          <div v-if="secondaryWorkspaceTab === 'logs' && logState.error" class="border-b border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700">
            {{ logState.error }}
          </div>
          <div v-else-if="secondaryWorkspaceTab === 'logs' && logState.success" class="border-b border-emerald-200 bg-emerald-50 px-4 py-3 text-sm text-emerald-700">
            {{ logState.success }}
          </div>
          <div v-if="secondaryWorkspaceTab === 'deviations' && deviationState.error" class="border-b border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700">
            {{ deviationState.error }}
          </div>
          <div v-else-if="secondaryWorkspaceTab === 'deviations' && deviationState.success" class="border-b border-emerald-200 bg-emerald-50 px-4 py-3 text-sm text-emerald-700">
            {{ deviationState.success }}
          </div>

          <div v-if="secondaryWorkspaceTab === 'parameters'">
            <div v-if="parameterForms.length === 0" class="p-4 text-sm text-gray-500">{{ t('common.noData') }}</div>
            <div v-else class="overflow-x-auto">
              <table class="min-w-full divide-y divide-gray-200 text-sm">
                <thead class="bg-gray-50 text-xs uppercase text-gray-600">
                  <tr>
                    <th class="px-3 py-2 text-left">{{ t('recipe.parameters.parameterCode') }}</th>
                    <th class="px-3 py-2 text-right">{{ t('recipe.parameters.target') }}</th>
                    <th class="px-3 py-2 text-right">{{ t('recipe.parameters.min') }}</th>
                    <th class="px-3 py-2 text-right">{{ t('recipe.parameters.max') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('recipe.parameters.uomCode') }}</th>
                    <th v-if="hasEquipmentAssignmentsForResults" class="px-3 py-2 text-left">{{ t('batch.edit.stepEquipment') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepActualValue') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepComment') }}</th>
                  </tr>
                </thead>
                <tbody class="divide-y divide-gray-100">
                  <tr v-for="row in parameterForms" :key="row.local_key">
                    <td class="px-3 py-2 text-gray-700">{{ row.parameter_code || row.parameter_name || '—' }}</td>
                    <td class="px-3 py-2 text-right text-gray-700">{{ formatDynamicValue(row.target) }}</td>
                    <td class="px-3 py-2 text-right text-gray-700">{{ formatDynamicValue(row.min) }}</td>
                    <td class="px-3 py-2 text-right text-gray-700">{{ formatDynamicValue(row.max) }}</td>
                    <td class="px-3 py-2 text-gray-700">{{ row.uom_code || '—' }}</td>
                    <td v-if="hasEquipmentAssignmentsForResults" class="px-3 py-2">
                      <select v-model="row.equipment_assignment_id" class="h-[36px] w-full rounded border px-2">
                        <option value="">{{ t('common.select') }}</option>
                        <option v-for="option in equipmentAssignmentResultOptions" :key="option.id" :value="option.id">
                          {{ option.label }}
                        </option>
                      </select>
                    </td>
                    <td class="px-3 py-2">
                      <input v-model.trim="row.actual_value" type="text" class="h-[36px] w-full rounded border px-2" />
                    </td>
                    <td class="px-3 py-2">
                      <input v-model.trim="row.comment" type="text" class="h-[36px] w-full rounded border px-2" />
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          </div>

          <div v-else-if="secondaryWorkspaceTab === 'qa'">
            <div v-if="qualityCheckForms.length === 0" class="p-4 text-sm text-gray-500">{{ t('common.noData') }}</div>
            <div v-else class="overflow-x-auto">
              <table class="min-w-full divide-y divide-gray-200 text-sm">
                <thead class="bg-gray-50 text-xs uppercase text-gray-600">
                  <tr>
                    <th class="px-3 py-2 text-left">{{ t('recipe.qa.checkCode') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepHaccp') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepCriticalLimit') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('recipe.qa.frequency') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('recipe.qa.required') }}</th>
                    <th v-if="hasEquipmentAssignmentsForResults" class="px-3 py-2 text-left">{{ t('batch.edit.stepEquipment') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepResultStatus') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepResultValue') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepCheckedAt') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepCheckedBy') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepResultNote') }}</th>
                  </tr>
                </thead>
                <tbody class="divide-y divide-gray-100">
                  <tr v-for="row in qualityCheckForms" :key="row.local_key">
                    <td class="px-3 py-2 text-gray-700">{{ row.check_code || row.check_name || '—' }}</td>
                    <td class="px-3 py-2 text-gray-700">
                      <div v-if="row.haccp" class="flex flex-wrap items-center gap-1.5">
                        <span class="rounded-full bg-amber-100 px-2 py-0.5 text-xs font-medium text-amber-800">
                          {{ t('batch.edit.stepHaccpBadge') }}
                        </span>
                        <span v-if="row.haccp_ccp_id" class="text-xs text-gray-600">{{ row.haccp_ccp_id }}</span>
                      </div>
                      <span v-else>—</span>
                    </td>
                    <td class="px-3 py-2 text-gray-700">{{ haccpCriticalLimitText(row) }}</td>
                    <td class="px-3 py-2 text-gray-700">{{ row.frequency || '—' }}</td>
                    <td class="px-3 py-2 text-gray-700">{{ row.required ? t('common.yes') : t('common.no') }}</td>
                    <td v-if="hasEquipmentAssignmentsForResults" class="px-3 py-2">
                      <select v-model="row.equipment_assignment_id" class="h-[36px] w-full rounded border px-2">
                        <option value="">{{ t('common.select') }}</option>
                        <option v-for="option in equipmentAssignmentResultOptions" :key="option.id" :value="option.id">
                          {{ option.label }}
                        </option>
                      </select>
                    </td>
                    <td class="px-3 py-2">
                      <select v-model="row.result_status" class="h-[36px] w-full rounded border px-2">
                        <option value="">{{ t('common.select') }}</option>
                        <option v-for="option in qualityResultStatusOptions" :key="option.value" :value="option.value">
                          {{ option.label }}
                        </option>
                      </select>
                    </td>
                    <td class="px-3 py-2">
                      <input v-model.trim="row.result_value" type="text" class="h-[36px] w-full rounded border px-2" />
                    </td>
                    <td class="px-3 py-2">
                      <AppDateTimePicker v-model="row.checked_at" mode="datetime" class="h-[36px] w-full rounded border px-2" />
                    </td>
                    <td class="px-3 py-2">
                      <input v-model.trim="row.checked_by" type="text" class="h-[36px] w-full rounded border px-2" />
                    </td>
                    <td class="px-3 py-2">
                      <input v-model.trim="row.result_note" type="text" class="h-[36px] w-full rounded border px-2" />
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          </div>

          <div v-else-if="secondaryWorkspaceTab === 'trace'">
            <div v-if="traceTemplates.length === 0" class="p-4 text-sm text-gray-500">{{ t('batch.edit.stepTraceNoTemplates') }}</div>
            <div v-else-if="traceCaptureForms.length === 0" class="p-4 text-sm text-gray-500">{{ t('common.noData') }}</div>
            <div v-else class="space-y-3 p-3">
              <article v-for="group in tableTraceGroups" :key="group.template.template_code" class="rounded-lg border border-gray-200 bg-white">
                <div class="flex flex-col gap-2 border-b bg-gray-50 px-3 py-2 md:flex-row md:items-center md:justify-between">
                  <div>
                    <h4 class="text-sm font-medium text-gray-900">
                      {{ group.template.template_name || group.template.template_code }}
                    </h4>
                    <p class="mt-0.5 text-xs text-gray-500">{{ group.template.template_code }}</p>
                  </div>
                </div>
                <div class="overflow-x-auto">
                  <table class="min-w-max divide-y divide-gray-200 text-sm">
                    <thead class="bg-gray-50 text-xs uppercase text-gray-600">
                      <tr>
                        <th
                          v-for="field in group.template.fields"
                          :key="field.field_code"
                          class="whitespace-nowrap px-1.5 py-1.5 text-left"
                        >
                          {{ field.label || field.field_code }}
                          <span v-if="field.uom_code" class="font-normal text-gray-400">({{ field.uom_code }})</span>
                          <span v-if="field.required" class="text-red-600">*</span>
                        </th>
                        <th class="whitespace-nowrap px-1.5 py-1.5 text-left">{{ t('common.delete') }}</th>
                      </tr>
                    </thead>
                    <tbody class="divide-y divide-gray-100">
                      <tr v-for="{ row, index } in group.rows" :key="row.local_key">
                        <td
                          v-for="field in group.template.fields"
                          :key="`${row.local_key}-${field.field_code}`"
                          class="px-1.5 py-1.5 align-top"
                        >
                          <select
                            v-if="isSelectTraceField(field)"
                            v-model="row.fields[field.field_code]"
                            class="h-[30px] rounded border px-1.5 text-sm"
                            :class="tableTraceFieldInputClass(field)"
                          >
                            <option value="">{{ t('common.select') }}</option>
                            <option v-for="option in field.options" :key="option.value" :value="option.value">
                              {{ option.label }}
                            </option>
                          </select>
                          <select v-else-if="isBooleanTraceField(field)" v-model="row.fields[field.field_code]" class="h-[30px] rounded border px-1.5 text-sm" :class="tableTraceFieldInputClass(field)">
                            <option value="">{{ t('common.select') }}</option>
                            <option :value="true">{{ t('common.yes') }}</option>
                            <option :value="false">{{ t('common.no') }}</option>
                          </select>
                          <AppDateTimePicker
                            v-else-if="isDateTimeTraceField(field)"
                            v-model="row.fields[field.field_code]"
                            mode="datetime"
                            :class="['h-[30px] rounded border px-1.5 text-sm', tableTraceFieldInputClass(field)]"
                          />
                          <input
                            v-else
                            v-model.trim="row.fields[field.field_code]"
                            :type="isNumericTraceField(field) ? 'number' : isDateTraceField(field) ? 'date' : isTimeTraceField(field) ? 'time' : 'text'"
                            :min="isNumericTraceField(field) ? field.min ?? undefined : undefined"
                            :max="isNumericTraceField(field) ? field.max ?? undefined : undefined"
                            :step="isNumericTraceField(field) ? traceNumberStep(field) : undefined"
                            class="h-[30px] rounded border px-1.5 text-sm"
                            :class="tableTraceFieldInputClass(field)"
                          />
                        </td>
                        <td class="whitespace-nowrap px-1.5 py-1.5 align-top">
                          <button class="rounded border border-gray-300 px-2 py-1 text-xs hover:bg-gray-100" type="button" @click="removeTraceCaptureRow(index)">
                            {{ t('common.delete') }}
                          </button>
                        </td>
                      </tr>
                    </tbody>
                  </table>
                </div>
              </article>

              <article v-for="{ row, index } in genericTraceCaptureRows" :key="row.local_key" class="rounded-lg border border-gray-200 bg-white">
                <div class="flex flex-col gap-2 border-b bg-gray-50 px-3 py-2 md:flex-row md:items-center md:justify-between">
                  <div>
                    <h4 class="text-sm font-medium text-gray-900">{{ row.template_name || row.template_code || t('batch.edit.stepTraceTitle') }}</h4>
                    <p v-if="row.template_code" class="mt-0.5 text-xs text-gray-500">{{ row.template_code }}</p>
                  </div>
                  <button class="rounded border border-gray-300 px-2 py-1 text-xs hover:bg-gray-100" type="button" @click="removeTraceCaptureRow(index)">
                    {{ t('common.delete') }}
                  </button>
                </div>
                <div class="grid grid-cols-1 gap-3 p-3 md:grid-cols-2 xl:grid-cols-4">
                  <div>
                    <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepTraceCapturedAt') }}</label>
                    <AppDateTimePicker v-model="row.captured_at" mode="datetime" class="h-[36px] w-full rounded border px-2 text-sm" />
                  </div>
                  <div>
                    <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepTraceCapturedBy') }}</label>
                    <input v-model.trim="row.captured_by" type="text" class="h-[36px] w-full rounded border px-2 text-sm" />
                  </div>
                  <template v-for="field in (traceTemplateByCode.get(row.template_code)?.fields ?? [])" :key="`${row.local_key}-${field.field_code}`">
                    <div>
                      <label class="mb-1 block text-xs font-medium text-gray-600">
                        {{ field.label || field.field_code }}
                        <span v-if="field.uom_code" class="font-normal text-gray-400">({{ field.uom_code }})</span>
                        <span v-if="field.required" class="text-red-600">*</span>
                      </label>
                      <select v-if="isSelectTraceField(field)" v-model="row.fields[field.field_code]" class="h-[36px] w-full rounded border px-2 text-sm">
                        <option value="">{{ t('common.select') }}</option>
                        <option v-for="option in field.options" :key="option.value" :value="option.value">
                          {{ option.label }}
                        </option>
                      </select>
                      <select v-else-if="isBooleanTraceField(field)" v-model="row.fields[field.field_code]" class="h-[36px] w-full rounded border px-2 text-sm">
                        <option value="">{{ t('common.select') }}</option>
                        <option :value="true">{{ t('common.yes') }}</option>
                        <option :value="false">{{ t('common.no') }}</option>
                      </select>
                      <AppDateTimePicker
                        v-else-if="isDateTimeTraceField(field)"
                        v-model="row.fields[field.field_code]"
                        mode="datetime"
                        class="h-[36px] w-full rounded border px-2 text-sm"
                      />
                      <input
                        v-else
                        v-model.trim="row.fields[field.field_code]"
                        :type="isNumericTraceField(field) ? 'number' : isDateTraceField(field) ? 'date' : isTimeTraceField(field) ? 'time' : 'text'"
                        :min="isNumericTraceField(field) ? field.min ?? undefined : undefined"
                        :max="isNumericTraceField(field) ? field.max ?? undefined : undefined"
                        :step="isNumericTraceField(field) ? traceNumberStep(field) : undefined"
                        class="h-[36px] w-full rounded border px-2 text-sm"
                      />
                    </div>
                  </template>
                  <div class="md:col-span-2 xl:col-span-4">
                    <label class="mb-1 block text-xs font-medium text-gray-600">{{ t('batch.edit.stepTraceNote') }}</label>
                    <input v-model.trim="row.note" type="text" class="h-[36px] w-full rounded border px-2 text-sm" />
                  </div>
                </div>
              </article>
            </div>
          </div>

          <div v-else-if="secondaryWorkspaceTab === 'logs'">
            <div v-if="executionLogForms.length === 0" class="p-4 text-sm text-gray-500">{{ t('common.noData') }}</div>
            <div v-else class="overflow-x-auto">
              <table class="min-w-full divide-y divide-gray-200 text-sm">
                <thead class="bg-gray-50 text-xs uppercase text-gray-600">
                  <tr>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepEventType') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepEventAt') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepComment') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('common.delete') }}</th>
                  </tr>
                </thead>
                <tbody class="divide-y divide-gray-100">
                  <tr v-for="(row, index) in executionLogForms" :key="row.local_key">
                    <td class="px-3 py-2">
                      <select v-model="row.event_type" class="h-[36px] w-full rounded border px-2">
                        <option value="">{{ t('common.select') }}</option>
                        <option v-for="option in executionEventOptions" :key="option.value" :value="option.value">
                          {{ option.label }}
                        </option>
                      </select>
                    </td>
                    <td class="px-3 py-2">
                      <AppDateTimePicker v-model="row.event_at" mode="datetime" class="h-[36px] w-full rounded border px-2" />
                    </td>
                    <td class="px-3 py-2">
                      <input v-model.trim="row.comment" type="text" class="h-[36px] w-full rounded border px-2" />
                    </td>
                    <td class="px-3 py-2">
                      <button class="rounded border border-gray-300 px-2 py-1 text-xs hover:bg-gray-100" type="button" @click="removeExecutionLogRow(index)">
                        {{ t('common.delete') }}
                      </button>
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          </div>

          <div v-else>
            <div v-if="deviationForms.length === 0" class="p-4 text-sm text-gray-500">{{ t('common.noData') }}</div>
            <div v-else class="overflow-x-auto">
              <table class="min-w-full divide-y divide-gray-200 text-sm">
                <thead class="bg-gray-50 text-xs uppercase text-gray-600">
                  <tr>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepDeviationCode') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepDeviationSummary') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepDeviationSeverity') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepDeviationStatus') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepOpenedAt') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepClosedAt') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('batch.edit.stepComment') }}</th>
                    <th class="px-3 py-2 text-left">{{ t('common.delete') }}</th>
                  </tr>
                </thead>
                <tbody class="divide-y divide-gray-100">
                  <tr v-for="(row, index) in deviationForms" :key="row.local_key">
                    <td class="px-3 py-2">
                      <input v-model.trim="row.deviation_code" type="text" class="h-[36px] w-full rounded border px-2" />
                    </td>
                    <td class="px-3 py-2">
                      <input v-model.trim="row.summary" type="text" class="h-[36px] w-full rounded border px-2" />
                    </td>
                    <td class="px-3 py-2">
                      <select v-model="row.severity" class="h-[36px] w-full rounded border px-2">
                        <option v-for="option in deviationSeverityOptions" :key="option.value" :value="option.value">
                          {{ option.label }}
                        </option>
                      </select>
                    </td>
                    <td class="px-3 py-2">
                      <select v-model="row.status" class="h-[36px] w-full rounded border px-2">
                        <option v-for="option in deviationStatusOptions" :key="option.value" :value="option.value">
                          {{ option.label }}
                        </option>
                      </select>
                    </td>
                    <td class="px-3 py-2">
                      <AppDateTimePicker v-model="row.opened_at" mode="datetime" class="h-[36px] w-full rounded border px-2" />
                    </td>
                    <td class="px-3 py-2">
                      <AppDateTimePicker v-model="row.closed_at" mode="datetime" class="h-[36px] w-full rounded border px-2" />
                    </td>
                    <td class="px-3 py-2">
                      <input v-model.trim="row.note" type="text" class="h-[36px] w-full rounded border px-2" />
                    </td>
                    <td class="px-3 py-2">
                      <button class="rounded border border-gray-300 px-2 py-1 text-xs hover:bg-gray-100" type="button" @click="removeDeviationRow(index)">
                        {{ t('common.delete') }}
                      </button>
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          </div>
        </section>
      </template>
    </div>

    <div v-if="materialSourcePicker.open" class="fixed inset-0 z-[100000] flex items-end justify-center bg-black/40 sm:items-center" @click.self="closeMaterialSourcePicker">
      <section class="max-h-screen w-full overflow-y-auto bg-white sm:max-h-[88vh] sm:max-w-5xl sm:rounded-lg" role="dialog" aria-modal="true">
        <header class="flex items-center justify-between border-b border-gray-200 px-4 py-3">
          <div><h2 class="font-semibold text-gray-900">{{ t('batch.edit.stepStockSourcePickerTitle') }}</h2><p class="text-xs text-gray-500">{{ t('batch.edit.stepStockSourcePickerHint') }}</p></div>
          <button class="h-8 rounded border border-gray-300 px-3 text-sm" type="button" @click="closeMaterialSourcePicker">{{ t('common.close') }}</button>
        </header>
        <div class="space-y-3 p-4">
          <div class="grid grid-cols-1 gap-2 md:grid-cols-[1fr_auto_auto]">
            <input v-model.trim="materialSourcePicker.keyword" class="h-9 rounded border border-gray-300 px-3 text-sm" type="search" :placeholder="t('batch.edit.stepStockSourceSearch')" @keyup.enter="loadMaterialSourceCandidates" />
            <select v-model="materialSourcePicker.sourceKind" class="h-9 rounded border border-gray-300 bg-white px-2 text-sm" @change="loadMaterialSourceCandidates">
              <option value="">{{ t('batch.edit.stepStockSourceAll') }}</option>
              <option value="site">{{ t('batch.edit.stepSourceSiteStock') }}</option>
              <option value="equipment">{{ t('batch.edit.stepStockSourceEquipment') }}</option>
              <option value="allocated">{{ t('batch.edit.stepStockSourceAllocated') }}</option>
            </select>
            <button class="h-9 rounded border border-gray-300 px-3 text-sm" type="button" :disabled="materialSourcePicker.loading" @click="loadMaterialSourceCandidates">{{ t('common.refresh') }}</button>
          </div>
          <p v-if="materialSourcePicker.error" class="border-l-4 border-red-500 bg-red-50 px-3 py-2 text-sm text-red-700">{{ materialSourcePicker.error }}</p>
          <div class="overflow-x-auto border-y border-gray-200">
            <table class="min-w-[850px] w-full text-sm">
              <thead class="bg-gray-50 text-xs font-semibold text-gray-600"><tr><th class="px-3 py-2 text-left">{{ t('batch.edit.stepStockSourceKind') }}</th><th class="px-3 py-2 text-left">{{ t('batch.edit.stepMaterial') }}</th><th class="px-3 py-2 text-left">{{ t('batch.edit.stepLot') }}</th><th class="px-3 py-2 text-left">{{ t('batch.edit.stepStockSourceLocation') }}</th><th class="px-3 py-2 text-right">{{ t('batch.edit.stepStockSourceAvailable') }}</th><th class="px-3 py-2 text-right">{{ t('common.actions') }}</th></tr></thead>
              <tbody class="divide-y divide-gray-100">
                <tr v-if="materialSourcePicker.loading"><td colspan="6" class="px-3 py-8 text-center text-gray-500">{{ t('common.loading') }}</td></tr>
                <tr v-else-if="materialSourcePicker.rows.length === 0"><td colspan="6" class="px-3 py-8 text-center text-gray-500">{{ t('common.noData') }}</td></tr>
                <tr v-for="candidate in materialSourcePicker.rows" v-else :key="candidate.candidate_key" class="hover:bg-gray-50">
                  <td class="px-3 py-2"><span class="rounded bg-gray-100 px-2 py-1 text-xs">{{ materialSourceKindLabel(candidate.candidate_kind) }}</span><div v-if="candidate.allocation_code" class="mt-1 font-mono text-[11px] text-gray-500">{{ candidate.allocation_code }}</div></td>
                  <td class="px-3 py-2"><div class="font-medium">{{ candidate.material_name || candidate.material_code }}</div><div class="text-xs text-gray-500">{{ candidate.material_code }}</div></td>
                  <td class="px-3 py-2 font-mono text-xs">{{ candidate.lot_no }}</td>
                  <td class="px-3 py-2">{{ [candidate.site_name, candidate.equipment_code].filter(Boolean).join(' / ') }}</td>
                  <td class="px-3 py-2 text-right font-medium">{{ formatNumber(candidate.max_selectable_qty) }} {{ candidate.uom_code }}</td>
                  <td class="px-3 py-2 text-right"><button class="rounded bg-brand-500 px-3 py-1.5 text-xs text-white" type="button" @click="selectMaterialSourceCandidate(candidate)">{{ t('common.select') }}</button></td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>
      </section>
    </div>

    <MaterialPickerDialog
      :open="materialPickerState.open"
      mode="material"
      :title="t('materialPicker.title')"
      :selected-material-id="materialPickerState.selectedMaterialId"
      :selected-material-type-id="materialPickerState.selectedMaterialTypeId"
      :allowed-material-type-ids="materialPickerState.allowedMaterialTypeIds"
      :allow-create-material="materialPickerState.allowCreateMaterial"
      :allow-create-material-type="materialPickerState.allowCreateMaterialType"
      @close="closeMaterialPicker"
      @select="handleMaterialPickerSelect"
    />
  </AdminLayout>
</template>

<script setup lang="ts">
/* eslint-disable @typescript-eslint/no-explicit-any */
import { computed, reactive, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRoute, useRouter } from 'vue-router'
import AppDateTimePicker from '@/components/common/AppDateTimePicker.vue'
import MaterialPickerDialog from '@/components/common/MaterialPickerDialog.vue'
import AdminLayout from '@/components/layout/AdminLayout.vue'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import { formatJstDateTimeInput, parseJstDateTimeInputToIso } from '@/lib/jstDateTime'
import { checkLotChronology, lotChronologyViolationMessage } from '@/lib/lotChronology'
import { formatProcessPath } from '@/lib/recipeProcessTree'
import { createRequestKey } from '@/lib/requestKey'
import { formatRpcErrorMessage, toRpcUserError } from '@/lib/rpcErrors'
import { supabase } from '@/lib/supabase'
import { getCurrentTenantContext } from '@/modules/tenant/services/tenantContext'
import { toast } from 'vue3-toastify'
import 'vue3-toastify/dist/index.css'

type BatchHeaderRow = {
  id: string
  tenant_id: string
  batch_code: string
  product_name: string | null
  mes_recipe_id: string | null
  recipe_version_id: string | null
  released_reference_json: Record<string, any>
  recipe_json: Record<string, any>
  manufacturing_site_id: string | null
  status: string
  archived_at: string | null
  meta: Record<string, any>
  row_version: number
}

type BatchExecutionStepRow = {
  id: string
  step_no: number
  step_code: string
  step_name: string
  step_template_code: string | null
  planned_duration_sec: number | null
  status: string
  planned_params: Record<string, any>
  actual_params: Record<string, any>
  quality_checks_json: any[]
  snapshot_json: Record<string, any>
  started_at: string | null
  ended_at: string | null
  notes: string | null
  row_version: number
}

type BatchMaterialPlanRow = {
  id: string
  material_role: string | null
  material_type_id: string | null
  planned_qty: number
  uom_id: string
  requirement_json: Record<string, any>
  snapshot_json: Record<string, any>
}

type UomOption = {
  id: string
  code: string
  name: string | null
}

type MaterialOption = {
  id: string
  code: string
  name: string
  base_uom_id: string | null
  material_type_id: string | null
  label: string
}

type LotOption = {
  id: string
  lot_no: string
  material_id: string | null
  uom_id: string | null
  label: string
}

type SiteOption = {
  value: string
  label: string
}

type PersistActualMaterialsOptions = {
  clearState?: boolean
  setSavingState?: boolean
  showSuccess?: boolean
  reloadCollections?: boolean
}

type EquipmentOption = {
  id: string
  code: string
  name: string
  label: string
  equipment_type_id: string | null
  site_id: string | null
  equipment_status: string | null
}

type EquipmentTypeOption = {
  id: string
  code: string
  name: string
  label: string
}

type EquipmentRequirementRow = {
  local_key: string
  equipment_type_code: string
  equipment_template_code: string
  quantity: number
  notes: string
  type_id: string | null
}

type EquipmentReservationRow = {
  id: string
  site_id: string
  equipment_id: string
  reservation_type: string
  status: string
  start_at: string
  end_at: string
  note: string
  meta_json: Record<string, any>
  batch_step_id: string | null
  batch_step_ids: string[]
}

type StepFormState = {
  status: string
  started_at: string
  ended_at: string
  backflush_source_site_id: string
  notes: string
}

type ParameterFormRow = {
  local_key: string
  parameter_code: string
  parameter_name: string
  target: unknown
  min: unknown
  max: unknown
  uom_code: string
  equipment_assignment_id: string
  actual_value: string
  comment: string
}

type QualityCheckFormRow = {
  local_key: string
  check_code: string
  check_name: string
  sampling_point: string
  frequency: string
  required: boolean
  haccp: boolean
  haccp_config: Record<string, any> | null
  haccp_ccp_id: string
  critical_limit_min: unknown
  critical_limit_max: unknown
  acceptance_criteria: Record<string, any> | null
  result_status: string
  result_value: string
  result_note: string
  checked_at: string
  checked_by: string
  equipment_assignment_id: string
}

type ActualMaterialFormRow = {
  local_key: string
  id: string | null
  planned_plan_id: string
  material_id: string
  lot_id: string
  actual_qty: string
  uom_id: string
  consumed_at: string
  source_site_id: string
  source_equipment_id: string
  allocation_id: string
  equipment_assignment_id: string
  note: string
  consumption_outcome: 'used' | 'no_use'
  no_use_reason: string
  inventory_issue_movement_id: string
  inventory_posted_at: string
  inventory_reversal_movement_id: string
  action_confirmed: boolean
  action_confirmed_at: string
  action_confirmed_by: string
  action_reason: string
  action_note: string
  snapshot_json: Record<string, any>
}

type EquipmentMaterialAllocationOption = {
  id: string
  allocation_code: string
  source_lot_id: string
  source_site_id: string
  source_equipment_id: string
  material_id: string
  uom_id: string
  remaining_qty: number
  target_material_plan_id: string
  label: string
}

type MaterialSourceCandidate = {
  candidate_key: string
  candidate_kind: 'site_stock' | 'equipment_unallocated' | 'equipment_allocation'
  lot_id: string
  lot_no: string
  material_id: string
  material_code: string
  material_name: string
  site_id: string
  site_name: string
  equipment_id: string | null
  equipment_code: string | null
  uom_id: string
  uom_code: string
  allocation_id: string | null
  allocation_code: string | null
  max_selectable_qty: number
  suggested_qty: number | null
}

type OutputMaterialFormRow = {
  local_key: string
  planned_output_index: number | null
  material_type_id: string
  material_id: string
  output_material_type: string
  output_name: string
  output_type: string
  planned_qty: unknown
  uom_id: string
  uom_code: string
  storage_target_kind: 'site' | 'equipment'
  storage_target_locked: boolean
  actual_qty: string
  dest_site_id: string
  dest_equipment_id: string
}

type MaterialPickerSelection = {
  material_type_id: string
  material_type_code: string
  material_type_name: string
  material_id?: string
  material_code?: string
  material_name?: string
  base_uom_id?: string | null
  base_uom_code?: string | null
}

type MaterialPickerState = {
  open: boolean
  targetKind: 'actual' | 'output' | ''
  targetRowKey: string
  selectedMaterialTypeId: string
  selectedMaterialId: string
  allowedMaterialTypeIds: string[]
  allowCreateMaterialType: boolean
  allowCreateMaterial: boolean
}

type MaterialExecutionDisplayRow = {
  row: ActualMaterialFormRow
  planTypeLabel: string
  planRoleLabel: string
  planQtyLabel: string
  planUomLabel: string
  planConsumptionModeLabel: string
  actionItems: Array<{ label: string, value: string }>
  requiresConfirmation: boolean
  requiresReason: boolean
}

type TraceFieldTemplate = {
  field_code: string
  label: string
  data_type: string
  uom_code: string
  required: boolean
  min: number | null
  max: number | null
  precision: number | null
  options: Array<{ value: string, label: string }>
}

type TraceTemplate = {
  template_code: string
  template_name: string
  repeat_mode: string
  required_for_completion: boolean
  fields: TraceFieldTemplate[]
}

type TraceCaptureFormRow = {
  local_key: string
  template_code: string
  template_name: string
  captured_at: string
  captured_by: string
  fields: Record<string, any>
  note: string
}

type EquipmentAssignmentFormRow = {
  local_key: string
  id: string | null
  equipment_id: string
  reservation_id: string
  assignment_role: string
  status: string
  assigned_at: string
  released_at: string
  note: string
  snapshot_json: Record<string, any>
}

type ExecutionLogFormRow = {
  local_key: string
  id: string | null
  event_type: string
  event_at: string
  comment: string
  event_data: Record<string, any>
}

type DeviationFormRow = {
  local_key: string
  id: string | null
  deviation_code: string
  summary: string
  severity: string
  status: string
  opened_at: string
  closed_at: string
  note: string
  detail_json: Record<string, any>
}

type SectionState = {
  saving: boolean
  error: string
  success: string
}

type MaterialWorkspaceTab = 'inputs' | 'outputs'
type SecondaryWorkspaceTab = 'parameters' | 'qa' | 'trace' | 'logs' | 'deviations'

const route = useRoute()
const router = useRouter()
const { t, locale } = useI18n()
const mesClient = () => supabase.schema('mes')

const batchId = computed(() => String(route.params.batchId ?? '').trim())
const stepId = computed(() => String(route.params.stepId ?? '').trim())
const pageTitle = computed(() => t('batch.edit.stepDetailTitle'))

const batch = ref<BatchHeaderRow | null>(null)
const step = ref<BatchExecutionStepRow | null>(null)
const loadingPage = ref(false)
const pageError = ref('')
const currentUserId = ref<string | null>(null)
const currentUserLabel = ref('')
const currentTenantId = ref<string | null>(null)

const stepForm = reactive<StepFormState>({
  status: 'open',
  started_at: '',
  ended_at: '',
  backflush_source_site_id: '',
  notes: '',
})
const materialWorkspaceTab = ref<MaterialWorkspaceTab>('inputs')
const secondaryWorkspaceTab = ref<SecondaryWorkspaceTab>('parameters')
const expandedActualMaterialRowKeys = ref<string[]>([])

const plannedMaterials = ref<BatchMaterialPlanRow[]>([])
const recipeFallbackMaterialTypeIds = ref<Set<string>>(new Set())
const parameterForms = ref<ParameterFormRow[]>([])
const qualityCheckForms = ref<QualityCheckFormRow[]>([])
const traceCaptureForms = ref<TraceCaptureFormRow[]>([])
const actualMaterialForms = ref<ActualMaterialFormRow[]>([])
const actualMaterialBaseline = ref('')
const outputMaterialForms = ref<OutputMaterialFormRow[]>([])
const equipmentAssignmentForms = ref<EquipmentAssignmentFormRow[]>([])
const executionLogForms = ref<ExecutionLogFormRow[]>([])
const deviationForms = ref<DeviationFormRow[]>([])
const materialSourceSiteLocked = computed(() => actualMaterialForms.value.some((row) => Boolean(safeText(row.source_site_id))))
const loadedExecutionLogIds = ref<string[]>([])
const loadedDeviationIds = ref<string[]>([])

const uomOptions = ref<UomOption[]>([])
const materialOptions = ref<MaterialOption[]>([])
const lotOptions = ref<LotOption[]>([])
const backflushSiteOptions = ref<SiteOption[]>([])
const equipmentOptions = ref<EquipmentOption[]>([])
const tankEquipmentIds = ref<Set<string>>(new Set())
const equipmentTypeOptions = ref<EquipmentTypeOption[]>([])
const equipmentReservations = ref<EquipmentReservationRow[]>([])
const equipmentMaterialAllocations = ref<EquipmentMaterialAllocationOption[]>([])

const stepSaveState = reactive<SectionState>({ saving: false, error: '', success: '' })
const actualMaterialsState = reactive<SectionState>({ saving: false, error: '', success: '' })
const equipmentState = reactive<SectionState>({ saving: false, error: '', success: '' })
const inventoryOutputState = reactive<SectionState>({ saving: false, error: '', success: '' })
const logState = reactive<SectionState>({ saving: false, error: '', success: '' })
const deviationState = reactive<SectionState>({ saving: false, error: '', success: '' })
const materialPickerState = reactive<MaterialPickerState>({
  open: false,
  targetKind: '',
  targetRowKey: '',
  selectedMaterialTypeId: '',
  selectedMaterialId: '',
  allowedMaterialTypeIds: [],
  allowCreateMaterialType: false,
  allowCreateMaterial: false,
})
const materialSourcePicker = reactive<{
  open: boolean
  loading: boolean
  error: string
  keyword: string
  sourceKind: '' | 'site' | 'equipment' | 'allocated'
  targetRowKey: string
  rows: MaterialSourceCandidate[]
}>({ open: false, loading: false, error: '', keyword: '', sourceKind: '', targetRowKey: '', rows: [] })

const pageSubtitle = computed(() => {
  if (!step.value) return t('batch.edit.stepDetailSubtitle')
  return `${step.value.step_no}. ${step.value.step_name}`
})

const releasedRecipeReference = computed(() => asRecord(batch.value?.released_reference_json))
const hasReleasedRecipe = computed(() => Boolean(releasedRecipeLinkText.value && releasedRecipeLinkText.value !== '—'))
const canOpenReleasedRecipe = computed(() => Boolean(batch.value?.mes_recipe_id && batch.value?.recipe_version_id))

const releasedRecipeLinkText = computed(() => {
  const recipeName = safeText(releasedRecipeReference.value?.recipe_name) || safeText(batch.value?.product_name)
  const recipeCode = safeText(releasedRecipeReference.value?.recipe_code)
  if (recipeName && recipeCode) return `${recipeName} (${recipeCode})`
  return recipeName || recipeCode || '—'
})

const releasedRecipeVersionSummaryText = computed(() => {
  const versionNo = releasedRecipeReference.value?.version_no
  const versionLabel = safeText(releasedRecipeReference.value?.version_label)
  const parts: string[] = []
  if (versionNo != null && versionNo !== '') parts.push(`v${versionNo}`)
  if (versionLabel) parts.push(versionLabel)
  return parts.length ? parts.join(' / ') : '—'
})

const selectedStepTypeText = computed(() =>
  safeText(step.value?.snapshot_json?.step_type)
  || safeText(step.value?.planned_params?.step_type)
  || '—',
)

const selectedStepInstructionsText = computed(() =>
  safeText(step.value?.snapshot_json?.instructions)
  || safeText(step.value?.planned_params?.instructions)
  || '—',
)

const selectedStepHierarchyText = computed(() =>
  formatProcessPath(asRecord(step.value?.planned_params?.hierarchy) ?? asRecord(step.value?.snapshot_json?.hierarchy)) || '—',
)

const hasBackflushPlannedMaterials = computed(() =>
  plannedMaterials.value.some((row) => plannedMaterialConsumptionMode(row) === 'backflush'),
)

const showMaterialSourceSiteSelector = computed(() =>
  plannedMaterials.value.length > 0 || actualMaterialForms.value.some((row) => !isActualMaterialRowEmpty(row)),
)

const stepStatusOptions = computed(() => [
  { value: 'open', label: t('batch.edit.stepStatusOptions.open') },
  { value: 'ready', label: t('batch.edit.stepStatusOptions.ready') },
  { value: 'in_progress', label: t('batch.edit.stepStatusOptions.inProgress') },
  { value: 'hold', label: t('batch.edit.stepStatusOptions.hold') },
  { value: 'completed', label: t('batch.edit.stepStatusOptions.completed') },
  { value: 'skipped', label: t('batch.edit.stepStatusOptions.skipped') },
  { value: 'cancelled', label: t('batch.edit.stepStatusOptions.cancelled') },
])

const executionEventOptions = computed(() => [
  'create',
  'release',
  'start',
  'pause',
  'resume',
  'complete',
  'parameter_capture',
  'qa_record',
  'material_issue',
  'equipment_assign',
  'deviation',
  'comment',
].map((value) => ({
  value,
  label: executionEventLabel(value),
})))

const deviationSeverityOptions = computed(() => [
  { value: 'minor', label: t('batch.edit.deviationSeverityOptions.minor') },
  { value: 'major', label: t('batch.edit.deviationSeverityOptions.major') },
  { value: 'critical', label: t('batch.edit.deviationSeverityOptions.critical') },
])

const deviationStatusOptions = computed(() => [
  { value: 'open', label: t('batch.edit.deviationStatusOptions.open') },
  { value: 'approved', label: t('batch.edit.deviationStatusOptions.approved') },
  { value: 'rejected', label: t('batch.edit.deviationStatusOptions.rejected') },
  { value: 'closed', label: t('batch.edit.deviationStatusOptions.closed') },
])

const qualityResultStatusOptions = computed(() => [
  { value: 'pending', label: t('batch.edit.stepResultStatusOptions.pending') },
  { value: 'pass', label: t('batch.edit.stepResultStatusOptions.pass') },
  { value: 'fail', label: t('batch.edit.stepResultStatusOptions.fail') },
  { value: 'not_applicable', label: t('batch.edit.stepResultStatusOptions.notApplicable') },
])

const outputTypeOptions = computed(() => [
  { value: 'primary', label: t('recipe.itemEditor.outputTypePrimary') },
  { value: 'intermediate', label: t('recipe.itemEditor.outputTypeIntermediate') },
  { value: 'co_product', label: t('recipe.itemEditor.outputTypeCoProduct') },
  { value: 'waste', label: t('recipe.itemEditor.outputTypeWaste') },
])

const assignmentStatusOptions = computed(() => [
  { value: 'assigned', label: t('equipmentSchedule.assignmentStatuses.assigned') },
  { value: 'in_use', label: t('equipmentSchedule.assignmentStatuses.in_use') },
  { value: 'done', label: t('equipmentSchedule.assignmentStatuses.done') },
  { value: 'cancelled', label: t('equipmentSchedule.assignmentStatuses.cancelled') },
])

const equipmentOptionById = computed(() => {
  const map = new Map<string, EquipmentOption>()
  equipmentOptions.value.forEach((row) => {
    map.set(row.id, row)
  })
  return map
})

const materialOptionById = computed(() => {
  const map = new Map<string, MaterialOption>()
  materialOptions.value.forEach((row) => {
    map.set(row.id, row)
  })
  return map
})

const uomOptionById = computed(() => {
  const map = new Map<string, UomOption>()
  uomOptions.value.forEach((row) => {
    map.set(row.id, row)
  })
  return map
})

const equipmentTypeByCode = computed(() => {
  const map = new Map<string, EquipmentTypeOption>()
  equipmentTypeOptions.value.forEach((row) => {
    map.set(row.code, row)
  })
  return map
})

const equipmentReservationById = computed(() => {
  const map = new Map<string, EquipmentReservationRow>()
  equipmentReservations.value.forEach((row) => {
    map.set(row.id, row)
  })
  return map
})

const traceTemplates = computed<TraceTemplate[]>(() => step.value ? buildTraceTemplates(step.value) : [])

const traceTemplateByCode = computed(() => {
  const map = new Map<string, TraceTemplate>()
  traceTemplates.value.forEach((row) => {
    map.set(row.template_code, row)
  })
  return map
})

const LEGACY_MATERIAL_ACTION_TRACE_CODE = 'MATERIAL_ACTION_CONFIRMATION'

const tableTraceTemplateCodes = new Set([
  'DAILY_PROCESS_OBSERVATION',
])

const tableTraceGroups = computed(() =>
  [...tableTraceTemplateCodes]
    .map((templateCode) => {
      const template = traceTemplateByCode.value.get(templateCode)
      if (!template) return null
      const rows = indexedTraceCaptureRows().filter(({ row }) => row.template_code === templateCode)
      if (rows.length === 0) return null
      return { template, rows }
    })
    .filter((group): group is { template: TraceTemplate, rows: Array<{ row: TraceCaptureFormRow, index: number }> } => group !== null),
)

const genericTraceCaptureRows = computed(() =>
  indexedTraceCaptureRows().filter(({ row }) => !tableTraceTemplateCodes.has(row.template_code)),
)

const linkedEquipmentAssignmentByReservationId = computed(() => {
  const map = new Map<string, EquipmentAssignmentFormRow>()
  equipmentAssignmentForms.value.forEach((row) => {
    if (!row.reservation_id) return
    map.set(row.reservation_id, row)
  })
  return map
})

const unlinkedEquipmentReservations = computed(() =>
  equipmentReservations.value.filter((reservation) =>
    !linkedEquipmentAssignmentByReservationId.value.has(reservation.id)
    && !['completed', 'cancelled'].includes(safeText(reservation.status)),
  ),
)

const stepEquipmentRequirements = computed<EquipmentRequirementRow[]>(() => {
  const rows = asArray(step.value?.snapshot_json?.equipment_requirements)
  return rows.map((value: any, index: number) => {
    const row = asRecord(value) ?? {}
    const equipmentTypeCode = safeText(row.equipment_type_code)
    const equipmentType = equipmentTypeByCode.value.get(equipmentTypeCode)
    const quantity = Math.max(1, Math.trunc(Number(row.quantity ?? 1) || 1))
    return {
      local_key: `equipment-requirement-${index}`,
      equipment_type_code: equipmentTypeCode,
      equipment_template_code: safeText(row.equipment_template_code),
      quantity,
      notes: safeText(row.notes),
      type_id: equipmentType?.id ?? null,
    }
  })
})

const requiredEquipmentCount = computed(() =>
  stepEquipmentRequirements.value.reduce((sum, row) => sum + Math.max(1, row.quantity || 1), 0),
)

const preferredEquipmentTypeIds = computed(() =>
  new Set(stepEquipmentRequirements.value.map((row) => row.type_id).filter((value): value is string => Boolean(value))),
)

const preferredEquipmentSiteIds = computed(() => {
  const values = new Set<string>()
  const preferredSiteId = resolveProduceSiteId(batch.value)
  if (preferredSiteId) values.add(preferredSiteId)
  equipmentReservations.value.forEach((row) => {
    if (row.site_id) values.add(row.site_id)
  })
  return values
})

const reservedEquipmentIdSet = computed(() => new Set(equipmentReservations.value.map((row) => row.equipment_id)))

const equipmentReservationOptions = computed(() =>
  equipmentReservations.value.map((row) => ({
    id: row.id,
    label: `${equipmentLabel(row.equipment_id)} / ${formatDateTimeRangeLabel(row.start_at, row.end_at)}`,
  })),
)

const equipmentAssignmentResultOptions = computed(() =>
  equipmentAssignmentForms.value
    .filter((row) => row.id && row.equipment_id && safeText(row.status) !== 'cancelled')
    .map((row) => ({
      id: row.id as string,
      equipmentId: row.equipment_id,
      label: `${equipmentLabel(row.equipment_id)} / ${equipmentAssignmentStatusLabel(row.status)}`,
    })),
)

const hasEquipmentAssignmentsForResults = computed(() => equipmentAssignmentResultOptions.value.length > 0)

const plannedMaterialMap = computed(() => {
  const map = new Map<string, BatchMaterialPlanRow>()
  plannedMaterials.value.forEach((row) => {
    map.set(row.id, row)
  })
  return map
})

const materialActualsEditable = computed(() => Boolean(
  step.value
  && batch.value
  && !['completed', 'skipped', 'cancelled'].includes(step.value.status)
  && batch.value.status !== 'finished'
  && !batch.value.archived_at,
))

const postableActualMaterialIds = computed(() => actualMaterialForms.value
  .filter((row) => {
    if (!materialActualsEditable.value) return false
    if (!row.id || isActualMaterialClaimed(row) || (parseNumber(row.actual_qty) ?? 0) <= 0) return false
    const planned = row.planned_plan_id ? plannedMaterialMap.value.get(row.planned_plan_id) : null
    return !planned || plannedMaterialConsumptionMode(planned) !== 'backflush'
  })
  .map((row) => row.id as string))
const materialConsumptionRequestKey = ref('')
const actualMaterialsDirty = computed(() => actualMaterialDraftFingerprint(actualMaterialForms.value) !== actualMaterialBaseline.value)

const plannedMaterialTypeIds = computed(() => {
  const ids = new Set(recipeFallbackMaterialTypeIds.value)
  plannedMaterials.value.forEach((row) => {
    if (row.material_type_id) ids.add(row.material_type_id)
  })
  return ids
})

const materialExecutionRows = computed<MaterialExecutionDisplayRow[]>(() =>
  actualMaterialForms.value.map((row) => {
    const planned = row.planned_plan_id ? plannedMaterialMap.value.get(row.planned_plan_id) ?? null : null
    const execution = planned ? plannedMaterialExecution(planned) : null
    return {
      row,
      planTypeLabel: planned ? plannedMaterialTypeLabel(planned) : '—',
      planRoleLabel: planned ? (planned.material_role || safeText(planned.requirement_json?.material_role) || '') : '',
      planQtyLabel: planned ? formatNumber(planned.planned_qty) : '—',
      planUomLabel: planned ? uomLabel(planned.uom_id) : '—',
      planConsumptionModeLabel: planned ? consumptionModeLabel(plannedMaterialConsumptionMode(planned)) : '—',
      actionItems: planned ? materialActionDisplayItems(planned) : [],
      requiresConfirmation: Boolean(execution?.operator_confirmation_required),
      requiresReason: Boolean(execution?.requires_reason),
    }
  }),
)

const materialWorkspaceTabs = computed(() => [
  { value: 'inputs' as MaterialWorkspaceTab, label: t('batch.edit.stepMaterialInputsTab'), count: materialExecutionRows.value.length },
  { value: 'outputs' as MaterialWorkspaceTab, label: t('batch.edit.stepMaterialOutputsTab'), count: outputMaterialForms.value.length },
])

const secondaryWorkspaceTabs = computed(() => [
  { value: 'parameters' as SecondaryWorkspaceTab, label: t('batch.edit.stepParametersTitle'), count: parameterForms.value.length },
  { value: 'qa' as SecondaryWorkspaceTab, label: t('batch.edit.stepQualityChecksTitle'), count: qualityCheckForms.value.length },
  { value: 'trace' as SecondaryWorkspaceTab, label: t('batch.edit.stepTraceTitle'), count: traceCaptureForms.value.length },
  { value: 'logs' as SecondaryWorkspaceTab, label: t('batch.edit.stepExecutionLogsTitle'), count: executionLogForms.value.length },
  { value: 'deviations' as SecondaryWorkspaceTab, label: t('batch.edit.stepDeviationsTitle'), count: deviationForms.value.length },
])

const currentStepStatusSummaryLabel = computed(() => {
  const normalized = safeText(stepForm.status) || safeText(step.value?.status) || 'open'
  return stepStatusOptions.value.find((option) => option.value === normalized)?.label ?? humanizeToken(normalized)
})

const latestExecutionTimestampSummaryLabel = computed(() => {
  if (stepForm.ended_at) return formatDateTimeLabel(stepForm.ended_at)
  if (stepForm.started_at) return formatDateTimeLabel(stepForm.started_at)
  return '—'
})

const durationUnits = computed(() => ({
  hour: t('batch.edit.timeUnits.hour'),
  minute: t('batch.edit.timeUnits.minute'),
  second: t('batch.edit.timeUnits.second'),
}))

let localRowSeed = 0

function nextLocalKey(prefix: string) {
  localRowSeed += 1
  return `${prefix}-${localRowSeed}`
}

function goBack() {
  if (!batchId.value) return
  void router.push({
    name: 'batchEdit',
    params: { batchId: batchId.value },
  })
}

async function openReleasedRecipe() {
  if (!batch.value?.mes_recipe_id || !batch.value?.recipe_version_id) return
  await router.push({
    path: `/recipeEdit/${batch.value.mes_recipe_id}/${batch.value.recipe_version_id}`,
  })
}

async function ensureCurrentUser() {
  if ((currentUserId.value || currentUserLabel.value) && currentTenantId.value) return
  const ctx = await getCurrentTenantContext()
  currentUserId.value = ctx.userId
  currentUserLabel.value = safeText(ctx.email) || safeText(ctx.displayName)
  currentTenantId.value = ctx.tenantId
}

async function loadPage() {
  if (!batchId.value || !stepId.value) {
    batch.value = null
    step.value = null
    pageError.value = t('batch.edit.stepDetailNotFound')
    return
  }

  loadingPage.value = true
  pageError.value = ''
  clearAllStates()
  resetCollections()

  try {
    await ensureCurrentUser()
    const mes = mesClient()
    const [batchResult, stepResult, uomResult, materialResult, equipmentResult, tankResult, equipmentTypeResult, lotResult, siteResult] = await Promise.all([
      supabase.rpc('batch_get_detail', { p_batch_id: batchId.value }),
      mes
        .from('batch_step')
        .select('id, step_no, step_code, step_name, step_template_code, planned_duration_sec, status, planned_params, actual_params, quality_checks_json, snapshot_json, started_at, ended_at, notes, row_version')
        .eq('batch_id', batchId.value)
        .eq('id', stepId.value)
        .maybeSingle(),
      supabase
        .from('mst_uom')
        .select('id, code, name')
        .order('code'),
      mes
        .from('mst_material')
        .select('id, material_code, material_name, material_type_id, base_uom_id, status')
        .eq('status', 'active')
        .order('material_code'),
      supabase
        .from('mst_equipment')
        .select('id, equipment_code, name_i18n, equipment_type_id, site_id, equipment_status, is_active')
        .eq('is_active', true)
        .order('equipment_code'),
      supabase
        .from('mst_equipment_tank')
        .select('equipment_id'),
      supabase
        .from('type_def')
        .select('type_id, code, name, name_i18n, sort_order')
        .eq('domain', 'equipment_type')
        .order('sort_order', { ascending: true }),
      supabase
        .from('lot')
        .select('id, lot_no, material_id, uom_id, status')
        .eq('status', 'active')
        .order('lot_no'),
      supabase
        .from('mst_sites')
        .select('id, name')
        .eq('tenant_id', currentTenantId.value)
        .eq('active', true)
        .order('name', { ascending: true }),
    ])

    if (batchResult.error) throw toRpcUserError(batchResult.error)
    if (stepResult.error) throw stepResult.error
    if (uomResult.error) throw uomResult.error
    if (materialResult.error) throw materialResult.error
    if (equipmentResult.error) throw equipmentResult.error
    if (tankResult.error) throw tankResult.error
    if (equipmentTypeResult.error) throw equipmentTypeResult.error
    if (lotResult.error) throw lotResult.error
    if (siteResult.error) throw siteResult.error

    const detail = asRecord(batchResult.data)
    const batchHeader = asRecord(detail?.batch)
    if (!batchHeader) {
      batch.value = null
      step.value = null
      pageError.value = t('batch.edit.notFound')
      return
    }

    batch.value = {
      id: String(batchHeader.id ?? ''),
      tenant_id: String(batchHeader.tenant_id ?? ''),
      batch_code: String(batchHeader.batch_code ?? ''),
      product_name: safeNullableText(batchHeader.product_name),
      mes_recipe_id: safeNullableText(batchHeader.mes_recipe_id),
      recipe_version_id: safeNullableText(batchHeader.recipe_version_id),
      released_reference_json: asRecord(batchHeader.released_reference_json) ?? {},
      recipe_json: asRecord(batchHeader.recipe_json) ?? {},
      manufacturing_site_id: safeNullableText(batchHeader.manufacturing_site_id),
      status: safeText(batchHeader.status),
      archived_at: safeNullableText(batchHeader.archived_at),
      meta: asRecord(batchHeader.meta) ?? {},
      row_version: Number(batchHeader.row_version ?? 0),
    }

    if (!stepResult.data) {
      step.value = null
      pageError.value = t('batch.edit.stepDetailNotFound')
      return
    }

    uomOptions.value = (uomResult.data ?? []).map((row: any) => ({
      id: String(row.id ?? ''),
      code: String(row.code ?? ''),
      name: row.name ?? null,
    }))

    materialOptions.value = (materialResult.data ?? []).map((row: any) => ({
      id: String(row.id ?? ''),
      code: String(row.material_code ?? ''),
      name: String(row.material_name ?? row.material_code ?? ''),
      material_type_id: safeNullableText(row.material_type_id),
      base_uom_id: row.base_uom_id ?? null,
      label: [safeText(row.material_code), safeText(row.material_name)].filter(Boolean).join(' - ') || String(row.id ?? ''),
    }))

    equipmentOptions.value = (equipmentResult.data ?? []).map((row: any) => {
      const code = String(row.equipment_code ?? row.id ?? '')
      const name = resolveNameI18n(row.name_i18n ?? null)
      return {
        id: String(row.id ?? ''),
        code,
        name,
        label: name ? `${code} - ${name}` : code,
        equipment_type_id: safeNullableText(row.equipment_type_id),
        site_id: safeNullableText(row.site_id),
        equipment_status: safeNullableText(row.equipment_status),
      }
    })
    tankEquipmentIds.value = new Set((tankResult.data ?? []).map((row: any) => safeText(row.equipment_id)).filter(Boolean))

    equipmentTypeOptions.value = (equipmentTypeResult.data ?? []).map((row: any) => {
      const name = resolveNameI18n(row.name_i18n ?? null) || safeText(row.name) || safeText(row.code)
      const code = safeText(row.code)
      return {
        id: String(row.type_id ?? ''),
        code,
        name,
        label: code && name && code !== name ? `${code} - ${name}` : (name || code),
      }
    })

    lotOptions.value = (lotResult.data ?? []).map((row: any) => ({
      id: String(row.id ?? ''),
      lot_no: String(row.lot_no ?? row.id ?? ''),
      material_id: safeNullableText(row.material_id),
      uom_id: safeNullableText(row.uom_id),
      label: String(row.lot_no ?? row.id ?? ''),
    }))

    backflushSiteOptions.value = (siteResult.data ?? [])
      .map((row: any) => ({
        value: String(row.id ?? ''),
        label: String(row.name ?? row.id ?? ''),
      }))
      .filter((row) => row.value)

    step.value = {
      id: String(stepResult.data.id ?? ''),
      step_no: Number(stepResult.data.step_no ?? 0),
      step_code: String(stepResult.data.step_code ?? ''),
      step_name: String(stepResult.data.step_name ?? ''),
      step_template_code: safeNullableText(stepResult.data.step_template_code),
      planned_duration_sec: stepResult.data.planned_duration_sec != null ? Number(stepResult.data.planned_duration_sec) : null,
      status: String(stepResult.data.status ?? 'open'),
      planned_params: asRecord(stepResult.data.planned_params) ?? {},
      actual_params: asRecord(stepResult.data.actual_params) ?? {},
      quality_checks_json: asArray(stepResult.data.quality_checks_json),
      snapshot_json: asRecord(stepResult.data.snapshot_json) ?? {},
      started_at: safeNullableText(stepResult.data.started_at),
      ended_at: safeNullableText(stepResult.data.ended_at),
      notes: safeNullableText(stepResult.data.notes),
      row_version: Number(stepResult.data.row_version ?? 0),
    }

    initializeStepForms()
    await loadStepCollections(step.value.id)
  } catch (err) {
    console.error(err)
    batch.value = null
    step.value = null
    pageError.value = formatRpcErrorMessage(err, {
      fallbackKey: 'batch.edit.stepDetailLoadFailed',
    })
    toast.error(pageError.value)
  } finally {
    loadingPage.value = false
  }
}

function initializeStepForms() {
  if (!step.value) return
  stepForm.status = safeText(step.value.status) || 'open'
  stepForm.started_at = toDateTimeInputValue(step.value.started_at)
  stepForm.ended_at = toDateTimeInputValue(step.value.ended_at)
  stepForm.backflush_source_site_id = ''
  stepForm.notes = step.value.notes ?? ''

  parameterForms.value = buildParameterForms(step.value)
  qualityCheckForms.value = buildQualityCheckForms(step.value)
  traceCaptureForms.value = buildTraceCaptureForms(step.value)
  outputMaterialForms.value = buildOutputMaterialForms(step.value)
}

async function loadStepCollections(currentStepId: string) {
  const mes = mesClient()
  const currentBatchId = batch.value?.id ?? ''
  const [plannedResult, fallbackPlanResult, actualResult, equipmentResult, reservationResult, logResult, deviationResult, allocationResult] = await Promise.all([
    mes
      .from('batch_material_plan')
      .select('id, material_role, material_type_id, planned_qty, uom_id, requirement_json, snapshot_json')
      .eq('batch_step_id', currentStepId)
      .order('created_at', { ascending: true }),
    currentBatchId
      ? mes
          .from('batch_material_plan')
          .select('material_type_id')
          .eq('batch_id', currentBatchId)
          .is('batch_step_id', null)
      : Promise.resolve({ data: [], error: null }),
    mes
      .from('batch_material_actual')
      .select('id, material_id, lot_id, actual_qty, uom_id, consumed_at, snapshot_json, note, batch_material_plan_id, consumption_outcome, no_use_reason, inventory_issue_movement_id, inventory_posted_at, inventory_reversal_movement_id')
      .eq('batch_step_id', currentStepId)
      .order('consumed_at', { ascending: true }),
    mes
      .from('batch_equipment_assignment')
      .select('id, equipment_id, reservation_id, assignment_role, status, assigned_at, released_at, note, snapshot_json')
      .eq('batch_step_id', currentStepId)
      .order('assigned_at', { ascending: true }),
    currentBatchId
      ? mes
          .from('equipment_reservation')
          .select('id, site_id, equipment_id, reservation_type, batch_step_id, start_at, end_at, status, note, meta_json')
          .eq('batch_id', currentBatchId)
          .order('start_at', { ascending: true })
      : Promise.resolve({ data: [], error: null }),
    mes
      .from('batch_execution_log')
      .select('id, event_type, event_at, comment, event_data')
      .eq('batch_step_id', currentStepId)
      .order('event_at', { ascending: true }),
    mes
      .from('batch_deviation')
      .select('id, batch_step_id, deviation_code, summary, severity, status, opened_at, closed_at, detail_json')
      .eq('batch_step_id', currentStepId)
      .order('opened_at', { ascending: false }),
    supabase.rpc('equipment_material_allocation_get', {
      p_filter: {
        target_batch_id: currentBatchId,
        target_batch_step_id: currentStepId,
        status: 'active',
      },
    }),
  ])

  if (plannedResult.error) throw plannedResult.error
  if (fallbackPlanResult.error) throw fallbackPlanResult.error
  if (actualResult.error) throw actualResult.error
  if (equipmentResult.error) throw equipmentResult.error
  if (reservationResult.error) throw reservationResult.error
  if (logResult.error) throw logResult.error
  if (deviationResult.error) throw deviationResult.error
  if (allocationResult.error) throw toRpcUserError(allocationResult.error)

  plannedMaterials.value = (plannedResult.data ?? []).map((row: any) => ({
    id: String(row.id ?? ''),
    material_role: safeNullableText(row.material_role),
    material_type_id: safeNullableText(row.material_type_id),
    planned_qty: Number(row.planned_qty ?? 0),
    uom_id: String(row.uom_id ?? ''),
    requirement_json: asRecord(row.requirement_json) ?? {},
    snapshot_json: asRecord(row.snapshot_json) ?? {},
  }))
  recipeFallbackMaterialTypeIds.value = new Set(
    (fallbackPlanResult.data ?? [])
      .map((row: any) => safeNullableText(row.material_type_id))
      .filter((value): value is string => Boolean(value)),
  )

  actualMaterialForms.value = (actualResult.data ?? []).map((row: any) => {
    const snapshot = asRecord(row.snapshot_json) ?? {}
    const confirmation = asRecord(snapshot.material_action_confirmation) ?? {}
    return {
      local_key: nextLocalKey('actual-material'),
      id: String(row.id ?? ''),
      planned_plan_id: safeText(row.batch_material_plan_id) || safeText(snapshot.plan_id),
      material_id: safeText(row.material_id),
      lot_id: safeText(row.lot_id),
      actual_qty: row.actual_qty != null ? String(row.actual_qty) : '',
      uom_id: safeText(row.uom_id),
      consumed_at: toDateTimeInputValue(row.consumed_at),
      source_site_id: safeText(snapshot.source_site_id),
      source_equipment_id: safeText(snapshot.source_equipment_id),
      allocation_id: safeText(snapshot.allocation_id),
      equipment_assignment_id: safeText(snapshot.equipment_assignment_id),
      note: safeText(row.note),
      consumption_outcome: safeText(row.consumption_outcome) === 'no_use' ? 'no_use' : 'used',
      no_use_reason: safeText(row.no_use_reason),
      inventory_issue_movement_id: safeText(row.inventory_issue_movement_id),
      inventory_posted_at: safeText(row.inventory_posted_at),
      inventory_reversal_movement_id: safeText(row.inventory_reversal_movement_id),
      action_confirmed: Boolean(confirmation.confirmed),
      action_confirmed_at: toDateTimeInputValue(confirmation.confirmed_at),
      action_confirmed_by: safeText(confirmation.confirmed_by),
      action_reason: safeText(confirmation.reason),
      action_note: safeText(confirmation.note),
      snapshot_json: snapshot,
    }
  })
  synchronizeActualMaterialRows()
  actualMaterialBaseline.value = actualMaterialDraftFingerprint(actualMaterialForms.value)

  equipmentMaterialAllocations.value = asArray(asRecord(allocationResult.data)?.rows)
    .map((value) => {
      const allocation = asRecord(value) ?? {}
      const remainingQty = Number(allocation.remaining_qty ?? 0)
      const code = safeText(allocation.allocation_code)
      const uomCode = safeText(allocation.uom_code)
      return {
        id: safeText(allocation.id),
        allocation_code: code,
        source_lot_id: safeText(allocation.source_lot_id),
        source_site_id: safeText(allocation.source_site_id),
        source_equipment_id: safeText(allocation.source_equipment_id),
        material_id: safeText(allocation.material_id),
        uom_id: safeText(allocation.uom_id),
        remaining_qty: Number.isFinite(remainingQty) ? remainingQty : 0,
        target_material_plan_id: safeText(allocation.target_material_plan_id),
        label: `${code} / ${safeText(allocation.source_equipment_code)} / ${safeText(allocation.source_lot_no)} / ${formatNumber(remainingQty)} ${uomCode}`,
      }
    })
    .filter((allocation) => allocation.id && allocation.remaining_qty > 0)

  equipmentAssignmentForms.value = (equipmentResult.data ?? []).map((row: any) => ({
    local_key: nextLocalKey('equipment'),
    id: String(row.id ?? ''),
    equipment_id: safeText(row.equipment_id),
    reservation_id: safeText(row.reservation_id),
    assignment_role: safeText(row.assignment_role),
    status: safeText(row.status) || 'assigned',
    assigned_at: toDateTimeInputValue(row.assigned_at),
    released_at: toDateTimeInputValue(row.released_at),
    note: safeText(row.note),
    snapshot_json: asRecord(row.snapshot_json) ?? {},
  }))
  equipmentReservations.value = (reservationResult.data ?? [])
    .map((row: any) => {
      const meta = asRecord(row.meta_json) ?? {}
      const selectedStepIds = asArray(meta.batch_step_ids).map((value) => safeText(value)).filter(Boolean)
      return {
        id: String(row.id ?? ''),
        site_id: String(row.site_id ?? ''),
        equipment_id: String(row.equipment_id ?? ''),
        reservation_type: safeText(row.reservation_type) || 'batch',
        batch_step_id: safeNullableText(row.batch_step_id),
        batch_step_ids: selectedStepIds,
        status: safeText(row.status) || 'reserved',
        start_at: safeText(row.start_at),
        end_at: safeText(row.end_at),
        note: safeText(row.note),
        meta_json: meta,
      }
    })
    .filter((row) => row.batch_step_ids.length > 0
      ? row.batch_step_ids.includes(currentStepId)
      : row.batch_step_id === null || row.batch_step_id === currentStepId)

  executionLogForms.value = (logResult.data ?? []).map((row: any) => ({
    local_key: nextLocalKey('log'),
    id: String(row.id ?? ''),
    event_type: safeText(row.event_type),
    event_at: toDateTimeInputValue(row.event_at),
    comment: safeText(row.comment),
    event_data: asRecord(row.event_data) ?? {},
  }))
  loadedExecutionLogIds.value = executionLogForms.value
    .map((row) => row.id)
    .filter((value): value is string => Boolean(value))

  deviationForms.value = (deviationResult.data ?? []).map((row: any) => ({
    local_key: nextLocalKey('deviation'),
    id: String(row.id ?? ''),
    deviation_code: safeText(row.deviation_code),
    summary: safeText(row.summary),
    severity: safeText(row.severity) || 'minor',
    status: safeText(row.status) || 'open',
    opened_at: toDateTimeInputValue(row.opened_at),
    closed_at: toDateTimeInputValue(row.closed_at),
    note: safeText(asRecord(row.detail_json)?.note),
    detail_json: asRecord(row.detail_json) ?? {},
  }))
  loadedDeviationIds.value = deviationForms.value
    .map((row) => row.id)
    .filter((value): value is string => Boolean(value))
  const savedSourceSiteIds = new Set(
    actualMaterialForms.value
      .map((row) => safeText(row.source_site_id))
      .filter(Boolean),
  )
  stepForm.backflush_source_site_id = savedSourceSiteIds.size === 1
    ? [...savedSourceSiteIds][0]
    : resolveBackflushSourceSiteId() || ''
}

async function saveStepInputs() {
  if (!step.value) return
  clearSectionState(stepSaveState)

  const previousStatus = safeText(step.value.status)
  const targetStatus = safeText(stepForm.status) || 'open'
  const startedAt = toIsoDateTime(stepForm.started_at)
  const endedAtInput = toIsoDateTime(stepForm.ended_at)
  const endedAt = isStepCompletionStatus(targetStatus) ? (endedAtInput ?? new Date().toISOString()) : endedAtInput
  const shouldCompleteWithBackflush = targetStatus === 'completed' && hasBackflushPlannedMaterials.value
  const backflushSourceSiteId = shouldCompleteWithBackflush
    ? (safeNullableText(stepForm.backflush_source_site_id) ?? resolveBackflushSourceSiteId())
    : null
  if (startedAt && endedAt && new Date(startedAt).getTime() > new Date(endedAt).getTime()) {
    stepSaveState.error = t('batch.edit.stepTimeRangeError')
    return
  }
  if (shouldCompleteWithBackflush && !backflushSourceSiteId) {
    stepSaveState.error = t('batch.edit.backflushSourceSiteRequired')
    return
  }

  stepSaveState.saving = true
  let currentStepSaved = false
  let usedBackflushCompletion = false
  try {
    await ensureCurrentUser()
    const actualParams = buildActualParamsPayload(step.value, targetStatus)
    const qualityChecks = buildQualityChecksPayload()
    const shouldReadyNextStep = shouldMoveNextStepToReady(previousStatus, targetStatus)

    if (shouldCompleteWithBackflush) {
      usedBackflushCompletion = true
      clearSectionState(actualMaterialsState)
      await persistActualMaterials({
        clearState: false,
        setSavingState: false,
        showSuccess: false,
        reloadCollections: true,
      })
      await assertActualMaterialLotChronology(actualMaterialForms.value, endedAt)

      const { error } = await supabase.rpc('batch_step_complete_backflush_release', {
        p_batch_step_id: step.value.id,
        p_patch: {
          status: 'completed',
          started_at: startedAt,
          ended_at: endedAt,
          source_site_id: backflushSourceSiteId,
          notes: nullableText(stepForm.notes),
          actual_params: actualParams,
          quality_checks_json: qualityChecks,
          auto_ready_next_step: shouldReadyNextStep,
          expected_row_version: step.value.row_version,
          expected_batch_row_version: batch.value?.row_version,
        },
      })
      if (error) throw toRpcUserError(error, { fallbackKey: 'batch.edit.stepSaveFailed' })

      await loadPage()
      stepSaveState.success = t('batch.edit.stepSavedWithBackflush')
      return
    }

    const { data, error } = await supabase.rpc('batch_step_save_execution', {
      p_batch_step_id: step.value.id,
      p_patch: {
        status: targetStatus,
        started_at: startedAt,
        ended_at: endedAt,
        notes: nullableText(stepForm.notes),
        actual_params: actualParams,
        quality_checks_json: qualityChecks,
        auto_ready_next_step: shouldReadyNextStep,
        expected_row_version: step.value.row_version,
      },
    })
    if (error) throw toRpcUserError(error, { fallbackKey: 'batch.edit.stepSaveFailed' })
    const saveResult = asRecord(data)
    currentStepSaved = true

    step.value = {
      ...step.value,
      status: targetStatus,
      started_at: startedAt,
      ended_at: endedAt,
      notes: nullableText(stepForm.notes),
      actual_params: actualParams,
      quality_checks_json: qualityChecks,
      row_version: Number(saveResult?.row_version ?? step.value.row_version),
    }
    stepForm.status = targetStatus
    stepForm.ended_at = toDateTimeInputValue(endedAt)

    await loadPage()
    stepSaveState.success = t('common.saved')
  } catch (err) {
    console.error(err)
    const message = extractErrorMessage(err) || t('common.unknown')
    stepSaveState.error = usedBackflushCompletion
      ? `${t('batch.edit.stepSaveFailed')} (${message})`
      : currentStepSaved
      ? t('batch.edit.stepTransitionFailed', { message })
      : `${t('batch.edit.stepSaveFailed')} (${message})`
    toast.error(stepSaveState.error)
  } finally {
    stepSaveState.saving = false
  }
}

function addActualMaterialRow() {
  actualMaterialForms.value.push(createActualMaterialRow())
}

function removeActualMaterialRow(index: number) {
  const row = actualMaterialForms.value[index]
  if (row?.planned_plan_id) {
    actualMaterialForms.value.splice(index, 1, createActualMaterialRow({
      plannedPlanId: row.planned_plan_id,
      uomId: plannedMaterialMap.value.get(row.planned_plan_id)?.uom_id ?? '',
    }))
    return
  }
  actualMaterialForms.value.splice(index, 1)
}

function handleActualMaterialChange(index: number) {
  const row = actualMaterialForms.value[index]
  const material = materialOptions.value.find((option) => option.id === row.material_id)
  if (!material) {
    if (row.planned_plan_id) {
      row.uom_id = plannedMaterialMap.value.get(row.planned_plan_id)?.uom_id ?? ''
    }
    return
  }
  if (material.base_uom_id) row.uom_id = material.base_uom_id
  if (row.lot_id) {
    const lot = lotOptions.value.find((option) => option.id === row.lot_id)
    if (lot && lot.material_id && lot.material_id !== row.material_id) row.lot_id = ''
  }
}

function handleActualLotChange(row: ActualMaterialFormRow) {
  if (row.allocation_id) {
    const allocation = equipmentMaterialAllocations.value.find((option) => option.id === row.allocation_id)
    if (!allocation || allocation.source_lot_id !== row.lot_id) row.allocation_id = ''
  }
  if (!row.lot_id) {
    const material = materialOptions.value.find((option) => option.id === row.material_id)
    if (material?.base_uom_id) row.uom_id = material.base_uom_id
    else if (row.planned_plan_id) row.uom_id = plannedMaterialMap.value.get(row.planned_plan_id)?.uom_id ?? row.uom_id
    return
  }

  const lot = lotOptions.value.find((option) => option.id === row.lot_id)
  if (!lot) return
  if (lot.material_id) row.material_id = lot.material_id
  if (lot.uom_id) row.uom_id = lot.uom_id
}

function openActualMaterialPicker(row: ActualMaterialFormRow) {
  materialPickerState.targetKind = 'actual'
  materialPickerState.targetRowKey = row.local_key
  materialPickerState.selectedMaterialId = row.material_id
  materialPickerState.selectedMaterialTypeId = actualMaterialTypeId(row)
  materialPickerState.allowedMaterialTypeIds = allowedMaterialTypeIdsForActualRow(row)
  materialPickerState.allowCreateMaterialType = false
  materialPickerState.allowCreateMaterial = true
  materialPickerState.open = true
}

function handleOutputDestinationSiteChange(row: OutputMaterialFormRow) {
  if (!row.dest_equipment_id) return
  const equipment = equipmentOptionById.value.get(row.dest_equipment_id)
  if (equipment?.site_id && equipment.site_id !== row.dest_site_id) {
    row.dest_equipment_id = ''
  }
}

function handleOutputStorageTargetChange(row: OutputMaterialFormRow) {
  if (row.storage_target_kind === 'site') row.dest_equipment_id = ''
}

function openOutputMaterialPicker(row: OutputMaterialFormRow) {
  materialPickerState.targetKind = 'output'
  materialPickerState.targetRowKey = row.local_key
  materialPickerState.selectedMaterialId = row.material_id
  materialPickerState.selectedMaterialTypeId = outputMaterialTypeId(row)
  materialPickerState.allowedMaterialTypeIds = []
  materialPickerState.allowCreateMaterialType = true
  materialPickerState.allowCreateMaterial = true
  materialPickerState.open = true
}

function closeMaterialPicker() {
  materialPickerState.open = false
  materialPickerState.targetKind = ''
  materialPickerState.targetRowKey = ''
  materialPickerState.selectedMaterialId = ''
  materialPickerState.selectedMaterialTypeId = ''
  materialPickerState.allowedMaterialTypeIds = []
  materialPickerState.allowCreateMaterialType = false
  materialPickerState.allowCreateMaterial = false
}

function handleMaterialPickerSelect(selection: MaterialPickerSelection) {
  if (materialPickerState.targetKind === 'actual') {
    applyMaterialPickerSelectionToActualRow(selection)
    closeMaterialPicker()
    return
  }

  const row = outputMaterialForms.value.find((candidate) => candidate.local_key === materialPickerState.targetRowKey)
  if (!row) {
    closeMaterialPicker()
    return
  }

  row.material_type_id = selection.material_type_id
  row.material_id = selection.material_id ?? ''
  row.output_material_type = selection.material_code || selection.material_type_code || row.output_material_type
  row.output_name = selection.material_name || selection.material_type_name || row.output_name
  if (selection.base_uom_id) row.uom_id = selection.base_uom_id
  if (selection.base_uom_code) row.uom_code = selection.base_uom_code
  else if (selection.base_uom_id) row.uom_code = uomCodeForId(selection.base_uom_id)

  closeMaterialPicker()
}

function applyMaterialPickerSelectionToActualRow(selection: MaterialPickerSelection) {
  const row = actualMaterialForms.value.find((candidate) => candidate.local_key === materialPickerState.targetRowKey)
  if (!row || !selection.material_id) return
  row.material_id = selection.material_id
  if (selection.base_uom_id) row.uom_id = selection.base_uom_id
  if (row.lot_id) {
    const lot = lotOptions.value.find((option) => option.id === row.lot_id)
    if (lot?.material_id && lot.material_id !== row.material_id) row.lot_id = ''
  }
}

function actualMaterialTypeId(row: ActualMaterialFormRow) {
  if (row.material_id) return materialOptionById.value.get(row.material_id)?.material_type_id ?? ''
  if (row.planned_plan_id) return plannedMaterialMap.value.get(row.planned_plan_id)?.material_type_id ?? ''
  return ''
}

function allowedMaterialTypeIdsForActualRow(row: ActualMaterialFormRow) {
  if (row.planned_plan_id) {
    const plannedTypeId = plannedMaterialMap.value.get(row.planned_plan_id)?.material_type_id
    return plannedTypeId ? [plannedTypeId] : []
  }
  return Array.from(plannedMaterialTypeIds.value)
}

function outputMaterialTypeId(row: OutputMaterialFormRow) {
  if (row.material_type_id) return row.material_type_id
  if (row.material_id) return materialOptionById.value.get(row.material_id)?.material_type_id ?? ''
  return ''
}

function outputMaterialLabel(row: OutputMaterialFormRow) {
  if (row.material_id) {
    const material = materialOptionById.value.get(row.material_id)
    if (material) return material.label
  }
  return [row.output_material_type, row.output_name].filter(Boolean).join(' - ') || '—'
}

function outputMaterialMeta(row: OutputMaterialFormRow) {
  const parts = [
    row.material_id ? row.output_material_type : '',
    outputUomLabel(row) !== '—' ? outputUomLabel(row) : '',
  ].filter(Boolean)
  return parts.join(' / ')
}

function outputUomLabel(row: OutputMaterialFormRow) {
  if (row.uom_id) return uomLabel(row.uom_id)
  return row.uom_code || '—'
}

function outputDestinationEquipmentOptions(row: OutputMaterialFormRow) {
  const siteId = safeText(row.dest_site_id) || resolveProduceSiteId(batch.value)
  return equipmentOptions.value
    .filter((option) =>
      tankEquipmentIds.value.has(option.id)
      && (!siteId || option.site_id === siteId)
      && ['available', 'in_use'].includes(option.equipment_status ?? ''),
    )
    .sort((left, right) => left.label.localeCompare(right.label))
}

function selectedBackflushSourceSiteId(rows: ActualMaterialFormRow[] = actualMaterialForms.value.filter((row) => !isActualMaterialRowEmpty(row))) {
  const savedSiteIds = new Set(rows.map((row) => safeText(row.source_site_id)).filter(Boolean))
  if (savedSiteIds.size === 1) return [...savedSiteIds][0]
  if (savedSiteIds.size > 1) return null

  const selectedSiteId = safeNullableText(stepForm.backflush_source_site_id) ?? resolveBackflushSourceSiteId()
  if (selectedSiteId) return selectedSiteId

  const equipmentSiteIds = new Set<string>()
  rows.forEach((row) => {
    const equipmentId = safeText(row.source_equipment_id)
    if (!equipmentId) return
    const siteId = equipmentOptionById.value.get(equipmentId)?.site_id
    if (siteId) equipmentSiteIds.add(siteId)
  })
  return equipmentSiteIds.size === 1 ? [...equipmentSiteIds][0] : null
}

function sourceEquipmentOptionsForActualRow(row: ActualMaterialFormRow) {
  const sourceSiteId = selectedBackflushSourceSiteId()
    ?? equipmentOptionById.value.get(safeText(row.source_equipment_id))?.site_id
  return equipmentOptions.value
    .filter((option) =>
      ['available', 'in_use'].includes(option.equipment_status ?? '')
      && (!sourceSiteId || option.site_id === sourceSiteId),
    )
    .sort((left, right) => left.label.localeCompare(right.label))
}

function allocationOptionsForActualRow(row: ActualMaterialFormRow) {
  return equipmentMaterialAllocations.value
    .filter((allocation) =>
      allocation.id === row.allocation_id
      || !allocation.target_material_plan_id
      || allocation.target_material_plan_id === row.planned_plan_id,
    )
    .sort((left, right) => left.label.localeCompare(right.label))
}

function handleActualAllocationChange(row: ActualMaterialFormRow) {
  const allocation = equipmentMaterialAllocations.value.find((option) => option.id === row.allocation_id)
  if (!allocation) return
  row.lot_id = allocation.source_lot_id
  row.source_equipment_id = allocation.source_equipment_id
  row.uom_id = allocation.uom_id
  if (allocation.material_id) row.material_id = allocation.material_id
  if (!row.actual_qty) row.actual_qty = String(allocation.remaining_qty)
  row.source_site_id = allocation.source_site_id
  stepForm.backflush_source_site_id = allocation.source_site_id
}

function clearMismatchedActualAllocation(row: ActualMaterialFormRow) {
  if (!row.allocation_id) return
  const allocation = equipmentMaterialAllocations.value.find((option) => option.id === row.allocation_id)
  if (!allocation || allocation.source_equipment_id !== row.source_equipment_id) row.allocation_id = ''
}

async function openMaterialSourcePicker(row: ActualMaterialFormRow) {
  materialSourcePicker.open = true
  materialSourcePicker.targetRowKey = row.local_key
  materialSourcePicker.keyword = ''
  materialSourcePicker.sourceKind = ''
  materialSourcePicker.error = ''
  materialSourcePicker.rows = []
  await loadMaterialSourceCandidates()
}

function closeMaterialSourcePicker() {
  if (materialSourcePicker.loading) return
  materialSourcePicker.open = false
  materialSourcePicker.targetRowKey = ''
  materialSourcePicker.rows = []
  materialSourcePicker.error = ''
}

async function loadMaterialSourceCandidates() {
  if (!step.value) return
  const row = actualMaterialForms.value.find((candidate) => candidate.local_key === materialSourcePicker.targetRowKey)
  if (!row) return
  const planned = row.planned_plan_id ? plannedMaterialMap.value.get(row.planned_plan_id) ?? null : null
  const filter: Record<string, unknown> = {
    material_plan_id: row.planned_plan_id || null,
    material_id: row.material_id || (planned ? plannedMaterialId(planned) : null),
    material_type_id: planned?.material_type_id || null,
    uom_id: row.uom_id || planned?.uom_id || null,
    site_id: selectedBackflushSourceSiteId() || null,
    source_kind: materialSourcePicker.sourceKind || null,
    keyword: materialSourcePicker.keyword || null,
    limit: 500,
  }

  materialSourcePicker.loading = true
  materialSourcePicker.error = ''
  try {
    const { data, error } = await supabase.rpc('batch_step_material_source_get', {
      p_batch_step_id: step.value.id,
      p_filter: filter,
    })
    if (error) throw toRpcUserError(error)
    const payload = asRecord(data) ?? {}
    materialSourcePicker.rows = asArray(payload.rows).map((value) => {
      const candidate = asRecord(value) ?? {}
      return {
        candidate_key: safeText(candidate.candidate_key),
        candidate_kind: safeText(candidate.candidate_kind) as MaterialSourceCandidate['candidate_kind'],
        lot_id: safeText(candidate.lot_id),
        lot_no: safeText(candidate.lot_no),
        material_id: safeText(candidate.material_id),
        material_code: safeText(candidate.material_code),
        material_name: safeText(candidate.material_name),
        site_id: safeText(candidate.site_id),
        site_name: safeText(candidate.site_name),
        equipment_id: safeNullableText(candidate.equipment_id),
        equipment_code: safeNullableText(candidate.equipment_code),
        uom_id: safeText(candidate.uom_id),
        uom_code: safeText(candidate.uom_code),
        allocation_id: safeNullableText(candidate.allocation_id),
        allocation_code: safeNullableText(candidate.allocation_code),
        max_selectable_qty: Number(candidate.max_selectable_qty ?? 0),
        suggested_qty: candidate.suggested_qty == null ? null : Number(candidate.suggested_qty),
      }
    }).filter((candidate) => candidate.candidate_key && candidate.max_selectable_qty > 0)
  } catch (err) {
    materialSourcePicker.error = formatRpcErrorMessage(err, { fallbackKey: 'batch.edit.stepStockSourceLoadFailed' })
  } finally {
    materialSourcePicker.loading = false
  }
}

function selectMaterialSourceCandidate(candidate: MaterialSourceCandidate) {
  const row = actualMaterialForms.value.find((value) => value.local_key === materialSourcePicker.targetRowKey)
  if (!row) return
  const previousUomId = row.uom_id
  row.material_id = candidate.material_id
  row.lot_id = candidate.lot_id
  row.uom_id = candidate.uom_id
  row.source_site_id = candidate.site_id
  row.source_equipment_id = candidate.equipment_id ?? ''
  row.allocation_id = candidate.allocation_id ?? ''
  stepForm.backflush_source_site_id = candidate.site_id
  if (previousUomId !== candidate.uom_id
    || (parseNumber(row.actual_qty) ?? 0) <= 0
    || (parseNumber(row.actual_qty) ?? 0) > candidate.max_selectable_qty) {
    const requested = candidate.suggested_qty != null && Number.isFinite(candidate.suggested_qty)
      ? candidate.suggested_qty
      : candidate.max_selectable_qty
    row.actual_qty = String(Math.min(requested, candidate.max_selectable_qty))
  }
  closeMaterialSourcePicker()
}

function materialSourceKindLabel(kind: MaterialSourceCandidate['candidate_kind']) {
  if (kind === 'site_stock') return t('batch.edit.stepSourceSiteStock')
  if (kind === 'equipment_allocation') return t('batch.edit.stepStockSourceAllocated')
  return t('batch.edit.stepStockSourceEquipment')
}

function actualMaterialSourceSummary(row: ActualMaterialFormRow) {
  const lot = lotOptions.value.find((option) => option.id === row.lot_id)
  const equipment = equipmentOptionById.value.get(row.source_equipment_id)
  const allocation = equipmentMaterialAllocations.value.find((option) => option.id === row.allocation_id)
  return [lot?.lot_no, equipment?.label || t('batch.edit.stepSourceSiteStock'), allocation?.allocation_code].filter(Boolean).join(' / ')
}

async function assertActualMaterialInventoryAvailability(rows: ActualMaterialFormRow[], sourceSiteId: string | null) {
  for (const row of rows) {
    const planned = row.planned_plan_id ? plannedMaterialMap.value.get(row.planned_plan_id) ?? null : null
    const requiredQty = parseNumber(row.actual_qty) ?? 0
    const expectedUomId = nullableText(row.uom_id) ?? planned?.uom_id ?? null
    const availableQty = await fetchAvailableInventoryQty(row, planned, expectedUomId, sourceSiteId)
    if (availableQty < requiredQty) {
      throw new Error(t('batch.edit.stepInventoryCheckShort', {
        available: formatNumber(availableQty),
        required: formatNumber(requiredQty),
        uom: expectedUomId ? uomLabel(expectedUomId) : '',
      }))
    }
  }
}

async function fetchAvailableInventoryQty(
  row: ActualMaterialFormRow,
  planned: BatchMaterialPlanRow | null,
  expectedUomId: string | null,
  sourceSiteId: string | null,
) {
  const materialId = nullableText(row.material_id) ?? (planned ? plannedMaterialId(planned) : null)
  const filter: Record<string, unknown> = { include_zero: false }
  if (row.lot_id) filter.lot_id = row.lot_id
  else if (materialId) filter.material_id = materialId
  else if (planned?.material_type_id) filter.material_type_id = planned.material_type_id

  if (sourceSiteId) filter.site_id = sourceSiteId
  const sourceEquipmentId = nullableText(row.source_equipment_id)
  if (sourceEquipmentId) filter.equipment_id = sourceEquipmentId

  const { data, error } = await supabase.rpc('inventory_lot_balance_search', {
    p_filter: filter,
  })
  if (error) throw toRpcUserError(error)

  return asArray(asRecord(data)?.rows).reduce((sum, value: any) => {
    const balance = asRecord(value) ?? {}
    if (sourceEquipmentId) {
      if (safeText(balance.equipment_id) !== sourceEquipmentId) return sum
    } else if (safeText(balance.equipment_id)) {
      return sum
    }
    if (expectedUomId && safeText(balance.uom_id) !== expectedUomId) return sum
    const qty = Number(balance.qty)
    return Number.isFinite(qty) ? sum + qty : sum
  }, 0)
}

async function saveActualMaterials() {
  actualMaterialsState.saving = true
  try {
    await persistActualMaterials()
  } catch {
    // The helper already populates section-level validation / save errors.
  } finally {
    actualMaterialsState.saving = false
  }
}

function isActualMaterialClaimed(row: ActualMaterialFormRow) {
  return Boolean(row.inventory_issue_movement_id)
}

function actualMaterialDraftFingerprint(rows: ActualMaterialFormRow[]) {
  return JSON.stringify(rows.map((row) => ({
    id: row.id,
    planned_plan_id: row.planned_plan_id,
    material_id: row.material_id,
    lot_id: row.lot_id,
    actual_qty: row.actual_qty,
    uom_id: row.uom_id,
    consumed_at: row.consumed_at,
    source_site_id: row.source_site_id,
    source_equipment_id: row.source_equipment_id,
    allocation_id: row.allocation_id,
    equipment_assignment_id: row.equipment_assignment_id,
    note: row.note,
    consumption_outcome: row.consumption_outcome,
    no_use_reason: row.no_use_reason,
    action_confirmed: row.action_confirmed,
    action_confirmed_at: row.action_confirmed_at,
    action_confirmed_by: row.action_confirmed_by,
    action_reason: row.action_reason,
    action_note: row.action_note,
  })))
}

function handleConsumptionOutcomeChange(row: ActualMaterialFormRow) {
  if (row.consumption_outcome === 'no_use') {
    row.actual_qty = '0'
    row.lot_id = ''
    row.source_equipment_id = ''
    row.allocation_id = ''
    return
  }
  row.no_use_reason = ''
  if ((parseNumber(row.actual_qty) ?? 0) <= 0 && row.planned_plan_id) {
    const planned = plannedMaterialMap.value.get(row.planned_plan_id)
    if (planned) row.actual_qty = quantityInputValue(planned.planned_qty)
  }
}

async function postMaterialConsumption() {
  if (!step.value || !batch.value || postableActualMaterialIds.value.length === 0) return
  actualMaterialsState.saving = true
  clearSectionState(actualMaterialsState)
  try {
    const actualIds = [...postableActualMaterialIds.value]
    const { data: previewData, error: previewError } = await supabase.rpc(
      'batch_step_material_consumption_preview',
      { p_batch_step_id: step.value.id, p_doc: { actual_ids: actualIds } },
    )
    if (previewError) throw toRpcUserError(previewError)
    const preview = asRecord(previewData)
    if (!preview) throw new Error(t('batch.edit.stepMaterialConsumptionPreviewFailed'))
    const allocations = asArray(preview.allocations)
    if (!window.confirm(t('batch.edit.stepConfirmMaterialUsePrompt', {
      actuals: actualIds.length,
      lots: new Set(allocations.map((value) => safeText(asRecord(value)?.lot_id)).filter(Boolean)).size,
    }))) return
    materialConsumptionRequestKey.value ||= createRequestKey()
    const { error } = await supabase.rpc('batch_step_material_consumption_post', {
      p_batch_step_id: step.value.id,
      p_doc: {
        actual_ids: actualIds,
        expected_batch_row_version: Number(preview.batch_row_version ?? batch.value.row_version),
        expected_step_row_version: Number(preview.step_row_version ?? step.value.row_version),
        preview_hash: safeText(preview.preview_hash),
        request_key: materialConsumptionRequestKey.value,
        consumed_at: new Date().toISOString(),
      },
    })
    if (error) throw toRpcUserError(error)
    materialConsumptionRequestKey.value = ''
    await loadPage()
    actualMaterialsState.success = t('batch.edit.stepMaterialConsumptionPosted')
  } catch (error) {
    actualMaterialsState.error = buildSectionSaveErrorMessage(error)
    toast.error(actualMaterialsState.error)
  } finally {
    actualMaterialsState.saving = false
  }
}

async function persistActualMaterials(options: PersistActualMaterialsOptions = {}) {
  if (!step.value || !batch.value) return
  const {
    clearState = true,
    setSavingState = false,
    showSuccess = true,
    reloadCollections = true,
  } = options

  if (clearState) clearSectionState(actualMaterialsState)
  if (setSavingState) actualMaterialsState.saving = true

  try {
    const rows = actualMaterialForms.value.filter((row) => !isActualMaterialRowEmpty(row))
    const sourceSiteId = selectedBackflushSourceSiteId(rows)
    validateActualMaterialRows(rows)
    if (rows.some((row) => (parseNumber(row.actual_qty) ?? 0) > 0) && !sourceSiteId) {
      throw new Error(t('batch.edit.materialSourceSiteRequired'))
    }
    await assertActualMaterialLotChronology(rows)
    await assertActualMaterialInventoryAvailability(rows, sourceSiteId)
    await ensureCurrentUser()

    const payloadRows = rows.map((row) => {
      const material = materialOptions.value.find((option) => option.id === row.material_id)
      const lot = lotOptions.value.find((option) => option.id === row.lot_id)
      const planned = row.planned_plan_id ? plannedMaterialMap.value.get(row.planned_plan_id) ?? null : null
      return {
        id: nullableText(row.id),
        material_id: nullableText(row.material_id),
        lot_id: nullableText(row.lot_id),
        actual_qty: parseNumber(row.actual_qty) ?? 0,
        uom_id: row.uom_id,
        consumed_at: toIsoDateTime(row.consumed_at) ?? new Date().toISOString(),
        source_site_id: safeNullableText(row.source_site_id) ?? sourceSiteId,
        source_equipment_id: nullableText(row.source_equipment_id),
        allocation_id: nullableText(row.allocation_id),
        planned_plan_id: nullableText(row.planned_plan_id),
        consumption_outcome: row.consumption_outcome,
        no_use_reason: row.consumption_outcome === 'no_use' ? nullableText(row.no_use_reason) : null,
        snapshot_json: {
          ...(row.snapshot_json ?? {}),
          plan_id: row.planned_plan_id || null,
          planned_material_type: planned ? plannedMaterialTypeLabel(planned) : null,
          requirement_code: planned ? plannedMaterialRequirementCode(planned) : null,
          material_action_execution: planned ? plannedMaterialExecution(planned) : null,
          material_code: material?.code ?? null,
          material_name: material?.name ?? null,
          lot_no: lot?.lot_no ?? null,
          source_site_id: safeNullableText(row.source_site_id) ?? sourceSiteId,
          source_equipment_id: nullableText(row.source_equipment_id),
          allocation_id: nullableText(row.allocation_id),
          equipment_assignment_id: nullableText(row.equipment_assignment_id),
          equipment_id: equipmentIdForAssignment(row.equipment_assignment_id),
          material_action_confirmation: buildMaterialActionConfirmationPayload(row),
        },
        note: nullableText(row.note),
      }
    })

    const { data, error } = await supabase.rpc('batch_step_save_material_actuals', {
      p_batch_step_id: step.value.id,
      p_rows: {
        expected_row_version: step.value.row_version,
        rows: payloadRows,
      },
    })
    if (error) throw toRpcUserError(error, { fallbackKey: 'batch.edit.stepSectionSaveFailed' })
    const saveResult = asRecord(data)
    step.value.row_version = Number(saveResult?.row_version ?? step.value.row_version)

    if (reloadCollections) {
      await loadStepCollections(step.value.id)
    }
    if (showSuccess) {
      actualMaterialsState.success = t('common.saved')
    }
  } catch (err) {
    actualMaterialsState.error = buildSectionSaveErrorMessage(err)
    throw err
  } finally {
    if (setSavingState) actualMaterialsState.saving = false
  }
}

function addEquipmentAssignmentRow() {
  const assignedAt = formatJstDateTimeInput(new Date())
  equipmentAssignmentForms.value.push(createEquipmentAssignmentRow({
    assignmentRole: defaultEquipmentAssignmentRole(),
    status: 'assigned',
    assignedAt,
    releasedAt: defaultEquipmentAssignmentEnd(assignedAt),
  }))
}

function removeEquipmentAssignmentRow(index: number) {
  equipmentAssignmentForms.value.splice(index, 1)
}

function useReservedEquipment(reservationId: string) {
  const reservation = equipmentReservationById.value.get(reservationId)
  if (!reservation) return
  const linkedRow = linkedEquipmentAssignmentByReservationId.value.get(reservationId)
  if (linkedRow) {
    handleEquipmentReservationChange(linkedRow)
    return
  }

  const assignedAt = formatJstDateTimeInput(reservation.start_at) || formatJstDateTimeInput(new Date())
  equipmentAssignmentForms.value.push(createEquipmentAssignmentRow({
    equipmentId: reservation.equipment_id,
    reservationId: reservation.id,
    assignmentRole: safeText(reservation.meta_json?.assignment_role) || defaultEquipmentAssignmentRole(),
    status: 'assigned',
    assignedAt,
    releasedAt: defaultEquipmentAssignmentEnd(assignedAt),
    note: reservation.note,
  }))
}

function useAllReservedEquipment() {
  for (const reservation of unlinkedEquipmentReservations.value) {
    useReservedEquipment(reservation.id)
  }
}

function handleEquipmentSelectionChange(row: EquipmentAssignmentFormRow) {
  if (!row.equipment_id) return
  if (!row.assignment_role) row.assignment_role = defaultEquipmentAssignmentRole()
}

function handleEquipmentReservationChange(row: EquipmentAssignmentFormRow) {
  if (!row.reservation_id) return
  const reservation = equipmentReservationById.value.get(row.reservation_id)
  if (!reservation) return
  row.equipment_id = reservation.equipment_id
  if (!row.assignment_role) {
    row.assignment_role = safeText(reservation.meta_json?.assignment_role) || defaultEquipmentAssignmentRole()
  }
  if (!row.assigned_at) {
    row.assigned_at = formatJstDateTimeInput(reservation.start_at) || formatJstDateTimeInput(new Date())
  }
  if (!row.released_at) row.released_at = defaultEquipmentAssignmentEnd(row.assigned_at)
  if (!row.note && reservation.note) row.note = reservation.note
}

function handleEquipmentStatusChange(row: EquipmentAssignmentFormRow) {
  const normalized = safeText(row.status) || 'assigned'
  const nowValue = toDateTimeInputValue(new Date().toISOString())
  if (normalized === 'in_use') {
    if (!row.assigned_at) row.assigned_at = nowValue
    row.released_at = ''
    return
  }
  if ((normalized === 'done' || normalized === 'cancelled') && !row.released_at) {
    row.released_at = nowValue
  }
}

function applyEquipmentAssignmentAction(row: EquipmentAssignmentFormRow, action: 'start' | 'release' | 'complete' | 'cancel') {
  const nowValue = toDateTimeInputValue(new Date().toISOString())
  if (action === 'start') {
    row.status = 'in_use'
    if (!row.assigned_at) row.assigned_at = nowValue
    row.released_at = ''
    return
  }
  if (action === 'release') {
    row.status = 'assigned'
    if (!row.assigned_at) row.assigned_at = nowValue
    row.released_at = nowValue
    return
  }
  if (action === 'complete') {
    row.status = 'done'
    if (!row.assigned_at) row.assigned_at = nowValue
    row.released_at = nowValue
    return
  }
  row.status = 'cancelled'
  if (!row.assigned_at) row.assigned_at = nowValue
  row.released_at = nowValue
}

async function saveEquipmentAssignments() {
  if (!step.value || !batch.value) return
  clearSectionState(equipmentState)

  const rows = equipmentAssignmentForms.value.filter((row) => !isEquipmentAssignmentRowEmpty(row))
  try {
    validateEquipmentAssignmentRows(rows)
  } catch (err) {
    equipmentState.error = buildSectionSaveErrorMessage(err)
    return
  }

  equipmentState.saving = true
  try {
    await ensureCurrentUser()
    const payloadRows = rows.map((row) => buildEquipmentAssignmentSaveRow(row))
    const { data, error } = await supabase.rpc('batch_step_save_equipment_assignments', {
      p_batch_step_id: step.value.id,
      p_rows: {
        expected_row_version: step.value.row_version,
        rows: payloadRows,
      },
    })
    if (error) throw toRpcUserError(error, { fallbackKey: 'batch.edit.stepSectionSaveFailed' })
    const saveResult = asRecord(data)
    step.value.row_version = Number(saveResult?.row_version ?? step.value.row_version)

    await loadStepCollections(step.value.id)
    equipmentState.success = t('common.saved')
  } catch (err) {
    console.error(err)
    equipmentState.error = `${t('batch.edit.stepSectionSaveFailed')} (${extractErrorMessage(err) || t('common.unknown')})`
    toast.error(equipmentState.error)
  } finally {
    equipmentState.saving = false
  }
}

function addExecutionLogRow() {
  executionLogForms.value.push({
    local_key: nextLocalKey('log'),
    id: null,
    event_type: 'comment',
    event_at: toDateTimeInputValue(new Date().toISOString()),
    comment: '',
    event_data: {},
  })
}

function removeExecutionLogRow(index: number) {
  executionLogForms.value.splice(index, 1)
}

async function postIntermediateOutputs() {
  if (!step.value) return
  clearSectionState(inventoryOutputState)
  const outputRows = outputMaterialForms.value
    .filter((row) => row.output_type === 'intermediate' && parseNumber(row.actual_qty) != null && Number(parseNumber(row.actual_qty)) > 0)
  if (outputRows.some((row) => row.storage_target_kind === 'equipment' && !row.dest_equipment_id)) {
    inventoryOutputState.error = t('batch.edit.stepOutputTankRequired')
    return
  }
  const rows = outputRows
    .map((row) => ({
      planned_output_index: row.planned_output_index,
      material_type_id: row.material_type_id || null,
      material_id: row.material_id || null,
      output_material_type: row.output_material_type || null,
      output_name: row.output_name || null,
      output_type: row.output_type || null,
      uom_id: row.uom_id || null,
      uom_code: row.uom_code || null,
      actual_qty: parseNumber(row.actual_qty),
      storage_target_kind: row.storage_target_kind,
      dest_site_id: nullableText(row.dest_site_id),
      dest_equipment_id: nullableText(row.dest_equipment_id),
    }))

  if (rows.length === 0) {
    inventoryOutputState.error = t('batch.edit.stepNoIntermediateOutputs')
    return
  }

  try {
    inventoryOutputState.saving = true
    const { data, error } = await supabase.rpc('batch_step_post_inventory_outputs', {
      p_batch_step_id: step.value.id,
      p_rows: rows,
    })
    if (error) throw toRpcUserError(error, { fallbackKey: 'batch.edit.stepPostIntermediateOutputsFailed' })
    const payload = asRecord(data) ?? {}
    inventoryOutputState.success = payload.reused_existing_movement
      ? t('batch.edit.stepIntermediateOutputsAlreadyPosted')
      : t('batch.edit.stepIntermediateOutputsPosted')
  } catch (err) {
    console.error(err)
    inventoryOutputState.error = `${t('batch.edit.stepPostIntermediateOutputsFailed')} (${extractErrorMessage(err) || t('common.unknown')})`
  } finally {
    inventoryOutputState.saving = false
  }
}

async function saveExecutionLogs() {
  if (!step.value || !batch.value) return
  clearSectionState(logState)

  const rows = executionLogForms.value.filter((row) => !isExecutionLogRowEmpty(row))
  for (const row of rows) {
    if (!row.event_type) {
      logState.error = t('errors.required', { field: t('batch.edit.stepEventType') })
      return
    }
    if (!row.event_at) {
      logState.error = t('errors.required', { field: t('batch.edit.stepEventAt') })
      return
    }
  }

  logState.saving = true
  try {
      const payloadRows = rows.map((row) => ({
        id: row.id,
        event_type: row.event_type,
        event_at: toIsoDateTime(row.event_at) ?? new Date().toISOString(),
        event_data: row.event_data ?? {},
        comment: nullableText(row.comment),
      }))
    const { data, error } = await supabase.rpc('batch_step_save_execution_logs', {
      p_batch_step_id: step.value.id,
      p_doc: {
        expected_row_version: step.value.row_version,
        rows: payloadRows,
      },
    })
    if (error) throw toRpcUserError(error, { fallbackKey: 'batch.edit.stepSectionSaveFailed' })
    const saveResult = asRecord(data)
    step.value.row_version = Number(saveResult?.row_version ?? step.value.row_version)

    await loadStepCollections(step.value.id)
    logState.success = t('common.saved')
  } catch (err) {
    console.error(err)
    logState.error = `${t('batch.edit.stepSectionSaveFailed')} (${extractErrorMessage(err) || t('common.unknown')})`
  } finally {
    logState.saving = false
  }
}

function addDeviationRow() {
  deviationForms.value.push({
    local_key: nextLocalKey('deviation'),
    id: null,
    deviation_code: '',
    summary: '',
    severity: 'minor',
    status: 'open',
    opened_at: toDateTimeInputValue(new Date().toISOString()),
    closed_at: '',
    note: '',
    detail_json: {},
  })
}

function removeDeviationRow(index: number) {
  deviationForms.value.splice(index, 1)
}

function addTraceCaptureRow(templateCode?: string) {
  const template = templateCode
    ? traceTemplateByCode.value.get(templateCode) ?? traceTemplates.value[0]
    : traceTemplates.value[0]
  if (!template) return
  traceCaptureForms.value.push(createTraceCaptureRow(template))
}

function handleAddTraceTemplateChange(event: Event) {
  const select = event.target as HTMLSelectElement | null
  const templateCode = safeText(select?.value)
  if (!templateCode) return
  addTraceCaptureRow(templateCode)
  if (select) select.value = ''
}

function removeTraceCaptureRow(index: number) {
  traceCaptureForms.value.splice(index, 1)
}

function indexedTraceCaptureRows() {
  return traceCaptureForms.value.map((row, index) => ({ row, index }))
}

async function saveDeviations() {
  if (!step.value || !batch.value) return
  clearSectionState(deviationState)

  const rows = deviationForms.value.filter((row) => !isDeviationRowEmpty(row))
  for (const row of rows) {
    if (!row.summary) {
      deviationState.error = t('errors.required', { field: t('batch.edit.stepDeviationSummary') })
      return
    }
    if (!row.opened_at) {
      deviationState.error = t('errors.required', { field: t('batch.edit.stepOpenedAt') })
      return
    }
    if (row.opened_at && row.closed_at && new Date(row.opened_at).getTime() > new Date(row.closed_at).getTime()) {
      deviationState.error = t('batch.edit.stepTimeRangeError')
      return
    }
  }

  deviationState.saving = true
  try {
      const payloadRows = rows.map((row) => ({
        id: row.id,
        deviation_code: nullableText(row.deviation_code),
        summary: row.summary,
        severity: row.severity,
        status: row.status,
        detail_json: {
          ...(row.detail_json ?? {}),
          note: nullableText(row.note),
        },
        opened_at: toIsoDateTime(row.opened_at) ?? new Date().toISOString(),
        closed_at: toIsoDateTime(row.closed_at),
      }))
    const { data, error } = await supabase.rpc('batch_step_save_deviations', {
      p_batch_step_id: step.value.id,
      p_doc: {
        expected_row_version: step.value.row_version,
        rows: payloadRows,
      },
    })
    if (error) throw toRpcUserError(error, { fallbackKey: 'batch.edit.stepSectionSaveFailed' })
    const saveResult = asRecord(data)
    step.value.row_version = Number(saveResult?.row_version ?? step.value.row_version)

    await loadStepCollections(step.value.id)
    deviationState.success = t('common.saved')
  } catch (err) {
    console.error(err)
    deviationState.error = `${t('batch.edit.stepSectionSaveFailed')} (${extractErrorMessage(err) || t('common.unknown')})`
  } finally {
    deviationState.saving = false
  }
}

function buildParameterForms(stepRow: BatchExecutionStepRow) {
  const plannedRows = asArray(stepRow.planned_params?.parameters)
  const fallbackRows = plannedRows.length ? plannedRows : asArray(stepRow.snapshot_json?.parameters)
  const actualRows = asArray(stepRow.actual_params?.parameters)
  const actualMap = new Map<string, Record<string, any>>()
  actualRows.forEach((value: any, index: number) => {
    const row = asRecord(value) ?? {}
    const key = safeText(row.parameter_code) || safeText(row.parameter_name) || `actual-${index}`
    actualMap.set(key, row)
  })

  return fallbackRows.map((value: any, index: number) => {
    const row = asRecord(value) ?? {}
    const key = safeText(row.parameter_code) || safeText(row.parameter_name) || `planned-${index}`
    const actual = actualMap.get(key) ?? {}
    return {
      local_key: nextLocalKey('parameter'),
      parameter_code: safeText(row.parameter_code),
      parameter_name: safeText(row.parameter_name),
      target: row.target,
      min: row.min,
      max: row.max,
      uom_code: safeText(row.uom_code),
      equipment_assignment_id: safeText(actual.equipment_assignment_id),
      actual_value: safeText(actual.actual_value),
      comment: safeText(actual.comment),
    }
  })
}

function buildQualityCheckForms(stepRow: BatchExecutionStepRow) {
  const checks = asArray(stepRow.quality_checks_json)
  const fallback = checks.length ? checks : asArray(stepRow.snapshot_json?.quality_checks)
  return fallback.map((value: any) => {
    const row = asRecord(value) ?? {}
    const haccpConfig = asRecord(row.haccp)
    const haccpCcpId = safeText(row.haccp_ccp_id) || safeText(haccpConfig?.ccp_id)
    const haccpEnabled = row.haccp === true || haccpConfig !== null || haccpCcpId !== ''
    return {
      local_key: nextLocalKey('quality'),
      check_code: safeText(row.check_code),
      check_name: safeText(row.check_name),
      sampling_point: safeText(row.sampling_point),
      frequency: safeText(row.frequency),
      required: Boolean(row.required),
      haccp: haccpEnabled,
      haccp_config: haccpConfig,
      haccp_ccp_id: haccpCcpId,
      critical_limit_min: row.critical_limit_min ?? haccpConfig?.critical_limit_min ?? null,
      critical_limit_max: row.critical_limit_max ?? haccpConfig?.critical_limit_max ?? null,
      acceptance_criteria: asRecord(row.acceptance_criteria),
      result_status: safeText(row.result_status),
      result_value: safeText(row.result_value),
      result_note: safeText(row.result_note),
      checked_at: toDateTimeInputValue(row.checked_at),
      checked_by: safeText(row.checked_by) || currentUserLabel.value,
      equipment_assignment_id: safeText(row.equipment_assignment_id),
    }
  })
}

function buildTraceCaptureForms(stepRow: BatchExecutionStepRow) {
  const templates = buildTraceTemplates(stepRow)
  const actualRows = asArray(stepRow.actual_params?.data_capture)
    .filter((value) => safeText(asRecord(value)?.template_code) !== LEGACY_MATERIAL_ACTION_TRACE_CODE)
  if (actualRows.length > 0) {
    return actualRows.map((value: any) => {
      const row = asRecord(value) ?? {}
      const templateCode = safeText(row.template_code)
      const template = templates.find((candidate) => candidate.template_code === templateCode) ?? null
      const fields = asRecord(row.fields) ?? {}
      return createTraceCaptureRow(template ?? {
        template_code: templateCode,
        template_name: safeText(row.template_name),
        repeat_mode: '',
        required_for_completion: false,
        fields: Object.keys(fields).map((fieldCode) => ({
          field_code: fieldCode,
          label: fieldCode,
          data_type: 'text',
          uom_code: '',
          required: false,
          min: null,
          max: null,
          precision: null,
          options: [],
        })),
      }, {
        capturedAt: toDateTimeInputValue(row.captured_at),
        capturedBy: safeText(row.captured_by),
        fields,
        note: safeText(row.note),
      })
    })
  }

  return templates.map((template) => createTraceCaptureRow(template))
}

function buildTraceTemplates(stepRow: BatchExecutionStepRow): TraceTemplate[] {
  const rows = asArray(stepRow.snapshot_json?.data_capture_templates).length
    ? asArray(stepRow.snapshot_json?.data_capture_templates)
    : asArray(stepRow.planned_params?.data_capture_templates)

  return rows.map((value: any) => {
    const row = asRecord(value) ?? {}
    return {
      template_code: safeText(row.template_code),
      template_name: safeText(row.template_name),
      repeat_mode: safeText(row.repeat_mode),
      required_for_completion: Boolean(row.required_for_completion),
      fields: asArray(row.fields).map((fieldValue: any) => {
        const field = asRecord(fieldValue) ?? {}
        return {
          field_code: safeText(field.field_code),
          label: safeText(field.label) || safeText(field.field_code),
          data_type: safeText(field.data_type) || 'text',
          uom_code: safeText(field.uom_code),
          required: Boolean(field.required),
          min: parseNumber(field.min),
          max: parseNumber(field.max),
          precision: parseNumber(field.precision),
          options: normalizeTraceFieldOptions(field.allowed_values ?? field.options ?? field.enum ?? field.values),
        }
      }).filter((field) => field.field_code),
    }
  }).filter((row) => (
    row.template_code !== LEGACY_MATERIAL_ACTION_TRACE_CODE
    && (row.template_code || row.fields.length > 0)
  ))
}

function normalizeTraceFieldOptions(value: unknown): Array<{ value: string, label: string }> {
  return asArray(value).map((item: any) => {
    if (typeof item === 'string') return { value: item, label: item }
    const row = asRecord(item) ?? {}
    const optionValue = safeText(row.value) || safeText(row.code) || safeText(row.id)
    return {
      value: optionValue,
      label: safeText(row.label) || safeText(row.name) || optionValue,
    }
  }).filter((item) => item.value)
}

function createTraceCaptureRow(template: TraceTemplate, initial: {
  capturedAt?: string
  capturedBy?: string
  fields?: Record<string, any>
  note?: string
} = {}): TraceCaptureFormRow {
  const initialFields = initial.fields ?? {}
  const fields: Record<string, string | boolean> = {}
  template.fields.forEach((field) => {
    const existing = initialFields[field.field_code]
    fields[field.field_code] = isBooleanTraceField(field)
      ? normalizeTraceBooleanValue(existing)
      : safeTraceFieldValue(existing)
  })
  Object.keys(initialFields).forEach((fieldCode) => {
    if (fieldCode in fields) return
    fields[fieldCode] = safeTraceFieldValue(initialFields[fieldCode])
  })
  return {
    local_key: nextLocalKey('trace'),
    template_code: template.template_code,
    template_name: template.template_name,
    captured_at: initial.capturedAt ?? toDateTimeInputValue(new Date().toISOString()),
    captured_by: initial.capturedBy ?? currentUserLabel.value,
    fields,
    note: initial.note ?? '',
  }
}

function safeTraceFieldValue(value: unknown) {
  if (value === null || value === undefined) return ''
  if (typeof value === 'boolean') return value ? 'true' : 'false'
  if (typeof value === 'number') return Number.isFinite(value) ? String(value) : ''
  return safeText(value)
}

function normalizeTraceBooleanValue(value: unknown): boolean | '' {
  if (typeof value === 'boolean') return value
  const normalized = safeText(value).toLowerCase()
  if (normalized === 'true') return true
  if (normalized === 'false') return false
  return ''
}

function buildOutputMaterialForms(stepRow: BatchExecutionStepRow) {
  const plannedRows = asArray(stepRow.snapshot_json?.material_outputs)
  const actualRows = asArray(stepRow.actual_params?.material_outputs)
  const plannedOutputForms = plannedRows.map((value: any, index: number) => {
    const row = asRecord(value) ?? {}
    const actual = actualRows.find((candidate: any) => Number(asRecord(candidate)?.planned_output_index) === index)
      ?? actualRows[index]
      ?? {}
    const actualRecord = asRecord(actual) ?? {}
    const materialId = safeText(actualRecord.material_id) || safeText(row.material_id)
    const material = materialId ? materialOptionById.value.get(materialId) ?? null : null
    const uomCode = safeText(actualRecord.uom_code) || safeText(row.uom_code)
    const configuredStorageTarget = safeText(row.storage_target_kind) === 'equipment' ? 'equipment' : ''
    const storageTarget: 'site' | 'equipment' = safeText(actualRecord.storage_target_kind) === 'equipment'
      || configuredStorageTarget === 'equipment'
      || safeText(actualRecord.dest_equipment_id)
      || safeText(row.dest_equipment_id)
      ? 'equipment'
      : 'site'
    return {
      local_key: nextLocalKey('output-material'),
      planned_output_index: index,
      material_type_id: safeText(actualRecord.material_type_id) || safeText(row.material_type_id) || material?.material_type_id || '',
      material_id: materialId,
      output_material_type: safeText(actualRecord.output_material_type) || safeText(row.output_material_type) || material?.code || '',
      output_name: safeText(actualRecord.output_name) || safeText(row.output_name) || material?.name || '',
      output_type: safeText(actualRecord.output_type) || safeText(row.output_type),
      planned_qty: row.planned_qty ?? row.qty,
      uom_id: safeText(actualRecord.uom_id) || safeText(row.uom_id) || material?.base_uom_id || uomIdForCode(uomCode),
      uom_code: uomCode || uomCodeForId(material?.base_uom_id) || '',
      storage_target_kind: storageTarget,
      storage_target_locked: configuredStorageTarget === 'equipment',
      actual_qty: safeText(actualRecord.actual_qty),
      dest_site_id: safeText(actualRecord.dest_site_id) || safeText(row.dest_site_id) || resolveProduceSiteId(batch.value) || '',
      dest_equipment_id: safeText(actualRecord.dest_equipment_id) || safeText(row.dest_equipment_id),
    }
  })

  const extraForms = actualRows
    .filter((value: any) => {
      const row = asRecord(value) ?? {}
      return row.planned_output_index == null && (
        safeText(row.material_id)
        || safeText(row.material_type_id)
        || safeText(row.uom_id)
        || safeText(row.output_material_type)
        || safeText(row.output_name)
        || safeText(row.output_type)
        || safeText(row.uom_code)
        || safeText(row.actual_qty)
      )
    })
    .map((value: any) => {
      const row = asRecord(value) ?? {}
      return createOutputMaterialRow({
        materialTypeId: safeText(row.material_type_id),
        materialId: safeText(row.material_id),
        outputMaterialType: safeText(row.output_material_type),
        outputName: safeText(row.output_name),
        outputType: safeText(row.output_type),
        uomId: safeText(row.uom_id),
        uomCode: safeText(row.uom_code),
        storageTargetKind: safeText(row.storage_target_kind) === 'equipment' ? 'equipment' : 'site',
        actualQty: safeText(row.actual_qty),
        destSiteId: safeText(row.dest_site_id) || resolveProduceSiteId(batch.value) || '',
        destEquipmentId: safeText(row.dest_equipment_id),
      })
    })

  return [...plannedOutputForms, ...extraForms]
}

function createOutputMaterialRow(initial: {
  plannedOutputIndex?: number | null
  materialTypeId?: string
  materialId?: string
  outputMaterialType?: string
  outputName?: string
  outputType?: string
  plannedQty?: unknown
  uomId?: string
  uomCode?: string
  storageTargetKind?: 'site' | 'equipment'
  storageTargetLocked?: boolean
  actualQty?: string
  destSiteId?: string
  destEquipmentId?: string
} = {}): OutputMaterialFormRow {
  return {
    local_key: nextLocalKey('output-material'),
    planned_output_index: initial.plannedOutputIndex ?? null,
    material_type_id: initial.materialTypeId ?? '',
    material_id: initial.materialId ?? '',
    output_material_type: initial.outputMaterialType ?? '',
    output_name: initial.outputName ?? '',
    output_type: initial.outputType ?? '',
    planned_qty: initial.plannedQty ?? null,
    uom_id: initial.uomId ?? '',
    uom_code: initial.uomCode ?? '',
    storage_target_kind: initial.storageTargetKind === 'equipment' ? 'equipment' : 'site',
    storage_target_locked: initial.storageTargetLocked ?? false,
    actual_qty: initial.actualQty ?? '',
    dest_site_id: initial.destSiteId ?? resolveProduceSiteId(batch.value) ?? '',
    dest_equipment_id: initial.destEquipmentId ?? '',
  }
}

function addOutputMaterialRow() {
  outputMaterialForms.value.push(createOutputMaterialRow())
}

function removeOutputMaterialRow(index: number) {
  const row = outputMaterialForms.value[index]
  if (!row) return
  if (row.planned_output_index !== null) {
    outputMaterialForms.value.splice(index, 1, createOutputMaterialRow({
      plannedOutputIndex: row.planned_output_index,
      outputMaterialType: row.output_material_type,
      outputName: row.output_name,
      outputType: row.output_type,
      plannedQty: row.planned_qty,
      materialTypeId: row.material_type_id,
      materialId: row.material_id,
      uomId: row.uom_id,
      uomCode: row.uom_code,
      storageTargetKind: row.storage_target_kind,
      storageTargetLocked: row.storage_target_locked,
      destSiteId: row.dest_site_id,
      destEquipmentId: row.dest_equipment_id,
    }))
    return
  }
  outputMaterialForms.value.splice(index, 1)
}

function buildActualParamsPayload(stepRow: BatchExecutionStepRow, targetStatus: string) {
  validateTraceCaptureRows(targetStatus)
  const actualParamsBase = { ...(stepRow.actual_params ?? {}) }
  const preservedLegacyMaterialActionTraces = asArray(stepRow.actual_params?.data_capture)
    .filter((value) => safeText(asRecord(value)?.template_code) === LEGACY_MATERIAL_ACTION_TRACE_CODE)
  delete actualParamsBase.parameters
  delete actualParamsBase.material_outputs
  delete actualParamsBase.data_capture
  return {
    ...actualParamsBase,
    parameters: parameterForms.value.map((row) => ({
      parameter_code: row.parameter_code || null,
      parameter_name: row.parameter_name || null,
      uom_code: row.uom_code || null,
      equipment_assignment_id: nullableText(row.equipment_assignment_id),
      equipment_id: equipmentIdForAssignment(row.equipment_assignment_id),
      actual_value: nullableText(row.actual_value),
      comment: nullableText(row.comment),
    })),
    material_outputs: outputMaterialForms.value
      .filter((row) => row.material_id || row.output_material_type || row.output_name || row.actual_qty || row.output_type || row.uom_code)
      .map((row) => ({
        planned_output_index: row.planned_output_index,
        material_type_id: row.material_type_id || null,
        material_id: row.material_id || null,
        output_material_type: row.output_material_type || null,
        output_name: row.output_name || null,
        output_type: row.output_type || null,
        uom_id: row.uom_id || null,
        uom_code: row.uom_code || null,
        actual_qty: parseNumber(row.actual_qty),
        storage_target_kind: row.storage_target_kind,
        dest_site_id: nullableText(row.dest_site_id),
        dest_equipment_id: nullableText(row.dest_equipment_id),
      })),
    data_capture: [
      ...preservedLegacyMaterialActionTraces,
      ...traceCaptureForms.value
        .filter((row) => !isTraceCaptureRowEmpty(row))
        .map((row) => ({
          template_code: row.template_code || null,
          template_name: row.template_name || null,
          captured_at: toIsoDateTime(row.captured_at),
          captured_by: nullableText(row.captured_by),
          fields: buildTraceFieldsPayload(row),
          note: nullableText(row.note),
        })),
    ],
  }
}

function buildTraceFieldsPayload(row: TraceCaptureFormRow) {
  const template = traceTemplateByCode.value.get(row.template_code)
  const payload: Record<string, any> = {}
  const fieldCodes = new Set([
    ...Object.keys(row.fields),
    ...(template?.fields ?? []).map((field) => field.field_code),
  ])
  fieldCodes.forEach((fieldCode) => {
    const templateField = template?.fields.find((field) => field.field_code === fieldCode) ?? null
    payload[fieldCode] = parseTraceFieldValue(row.fields[fieldCode], templateField)
  })
  return payload
}

function parseTraceFieldValue(value: unknown, field: TraceFieldTemplate | null) {
  if (field && isBooleanTraceField(field)) {
    const normalized = normalizeTraceBooleanValue(value)
    return normalized === '' ? null : normalized
  }
  const text = safeText(value)
  if (!text) return null
  if (field && isNumericTraceField(field)) {
    const parsed = Number(text)
    return Number.isFinite(parsed) ? parsed : null
  }
  return text
}

function validateTraceCaptureRows(targetStatus: string) {
  if (targetStatus === 'completed') {
    for (const template of traceTemplates.value.filter((row) => row.required_for_completion)) {
      const hasCapture = traceCaptureForms.value.some((row) => (
        row.template_code === template.template_code && !isTraceCaptureRowEmpty(row)
      ))
      if (!hasCapture) {
        throw new Error(t('batch.edit.stepTraceRequiredForCompletion', { template: template.template_name || template.template_code }))
      }
    }
  }

  for (const row of traceCaptureForms.value) {
    if (isTraceCaptureRowEmpty(row)) continue
    if (!row.captured_at) {
      throw new Error(t('errors.required', { field: t('batch.edit.stepTraceCapturedAt') }))
    }
    const template = traceTemplateByCode.value.get(row.template_code)
    for (const field of template?.fields ?? []) {
      const value = row.fields[field.field_code]
      const isMissing = isBooleanTraceField(field)
        ? typeof value !== 'boolean'
        : !safeText(value)
      if (field.required && isMissing) {
        throw new Error(t('errors.required', { field: field.label || field.field_code }))
      }
      if (safeText(value) && isNumericTraceField(field)) {
        const numericValue = parseNumber(safeText(value))
        const fieldLabel = field.label || field.field_code
        if (numericValue == null) {
          throw new Error(t('batch.edit.stepTraceNumberInvalid', { field: fieldLabel }))
        }
        if (field.min != null && numericValue < field.min) {
          throw new Error(t('batch.edit.stepTraceNumberMin', { field: fieldLabel, min: field.min }))
        }
        if (field.max != null && numericValue > field.max) {
          throw new Error(t('batch.edit.stepTraceNumberMax', { field: fieldLabel, max: field.max }))
        }
        if (field.precision != null && decimalPlaces(safeText(value)) > field.precision) {
          throw new Error(t('batch.edit.stepTraceNumberPrecision', { field: fieldLabel, precision: field.precision }))
        }
      }
    }
  }
}

function buildQualityChecksPayload() {
  return qualityCheckForms.value.map((row) => ({
    check_code: row.check_code || null,
    check_name: row.check_name || null,
    sampling_point: nullableText(row.sampling_point),
    frequency: nullableText(row.frequency),
    required: Boolean(row.required),
    haccp: row.haccp_config ?? row.haccp,
    haccp_ccp_id: nullableText(row.haccp_ccp_id),
    critical_limit_min: row.critical_limit_min,
    critical_limit_max: row.critical_limit_max,
    acceptance_criteria: row.acceptance_criteria ?? {},
    result_status: nullableText(row.result_status),
    result_value: nullableText(row.result_value),
    result_note: nullableText(row.result_note),
    checked_at: toIsoDateTime(row.checked_at),
    checked_by: nullableText(row.checked_by),
    equipment_assignment_id: nullableText(row.equipment_assignment_id),
    equipment_id: equipmentIdForAssignment(row.equipment_assignment_id),
  }))
}

function createActualMaterialRow(initial: {
  plannedPlanId?: string
  uomId?: string
  materialId?: string
  actualQty?: string
  lotId?: string
  consumedAt?: string
  sourceSiteId?: string
  sourceEquipmentId?: string
  allocationId?: string
  equipmentAssignmentId?: string
  note?: string
  consumptionOutcome?: 'used' | 'no_use'
  noUseReason?: string
  inventoryIssueMovementId?: string
  inventoryPostedAt?: string
  inventoryReversalMovementId?: string
  actionConfirmed?: boolean
  actionConfirmedAt?: string
  actionConfirmedBy?: string
  actionReason?: string
  actionNote?: string
  id?: string | null
  snapshotJson?: Record<string, any>
} = {}): ActualMaterialFormRow {
  return {
    local_key: nextLocalKey('actual-material'),
    id: initial.id ?? null,
    planned_plan_id: initial.plannedPlanId ?? '',
    material_id: initial.materialId ?? '',
    lot_id: initial.lotId ?? '',
    actual_qty: initial.actualQty ?? '',
    uom_id: initial.uomId ?? '',
    consumed_at: initial.consumedAt ?? toDateTimeInputValue(new Date().toISOString()),
    source_site_id: initial.sourceSiteId ?? '',
    source_equipment_id: initial.sourceEquipmentId ?? '',
    allocation_id: initial.allocationId ?? '',
    equipment_assignment_id: initial.equipmentAssignmentId ?? '',
    note: initial.note ?? '',
    consumption_outcome: initial.consumptionOutcome ?? 'used',
    no_use_reason: initial.noUseReason ?? '',
    inventory_issue_movement_id: initial.inventoryIssueMovementId ?? '',
    inventory_posted_at: initial.inventoryPostedAt ?? '',
    inventory_reversal_movement_id: initial.inventoryReversalMovementId ?? '',
    action_confirmed: initial.actionConfirmed ?? false,
    action_confirmed_at: initial.actionConfirmedAt ?? '',
    action_confirmed_by: initial.actionConfirmedBy ?? currentUserLabel.value,
    action_reason: initial.actionReason ?? '',
    action_note: initial.actionNote ?? '',
    snapshot_json: initial.snapshotJson ?? {},
  }
}

function createEquipmentAssignmentRow(initial: {
  id?: string | null
  equipmentId?: string
  reservationId?: string
  assignmentRole?: string
  status?: string
  assignedAt?: string
  releasedAt?: string
  note?: string
  snapshotJson?: Record<string, any>
} = {}): EquipmentAssignmentFormRow {
  return {
    local_key: nextLocalKey('equipment'),
    id: initial.id ?? null,
    equipment_id: initial.equipmentId ?? '',
    reservation_id: initial.reservationId ?? '',
    assignment_role: initial.assignmentRole ?? '',
    status: initial.status ?? 'assigned',
    assigned_at: initial.assignedAt ?? '',
    released_at: initial.releasedAt ?? '',
    note: initial.note ?? '',
    snapshot_json: initial.snapshotJson ?? {},
  }
}

function defaultEquipmentAssignmentRole() {
  return equipmentAssignmentForms.value.length > 0 ? 'aux' : 'main'
}

function defaultEquipmentAssignmentEnd(assignedAt: string) {
  const assignedAtIso = parseJstDateTimeInputToIso(assignedAt)
  if (!assignedAtIso) return ''
  return formatJstDateTimeInput(new Date(new Date(assignedAtIso).getTime() + 24 * 60 * 60 * 1000))
}

function buildEquipmentAssignmentSaveRow(row: EquipmentAssignmentFormRow) {
  const equipment = equipmentOptionById.value.get(row.equipment_id)
  const reservation = row.reservation_id ? equipmentReservationById.value.get(row.reservation_id) ?? null : null
  return {
    id: row.id,
    equipment_id: row.equipment_id,
    reservation_id: nullableText(row.reservation_id),
    assignment_role: nullableText(row.assignment_role),
    status: safeText(row.status) || 'assigned',
    assigned_at: toIsoDateTime(row.assigned_at),
    released_at: toIsoDateTime(row.released_at),
    note: nullableText(row.note),
    snapshot_json: {
      ...(row.snapshot_json ?? {}),
      equipment_code: equipment?.code ?? null,
      equipment_name: equipment?.name ?? null,
      equipment_type_id: equipment?.equipment_type_id ?? null,
      reservation_status: reservation?.status ?? null,
      reservation_type: reservation?.reservation_type ?? null,
      reservation_start_at: reservation?.start_at ?? null,
      reservation_end_at: reservation?.end_at ?? null,
    },
  }
}

function equipmentIdForAssignment(assignmentId: string | null | undefined) {
  const id = safeText(assignmentId)
  if (!id) return null
  return equipmentAssignmentResultOptions.value.find((option) => option.id === id)?.equipmentId ?? null
}

function synchronizeActualMaterialRows() {
  const validPlannedIds = new Set(plannedMaterials.value.map((row) => row.id))
  const linkedByPlan = new Map<string, ActualMaterialFormRow[]>()
  const orphanRows: ActualMaterialFormRow[] = []

  actualMaterialForms.value.forEach((row) => {
    if (row.planned_plan_id && validPlannedIds.has(row.planned_plan_id)) {
      const bucket = linkedByPlan.get(row.planned_plan_id) ?? []
      bucket.push(row)
      linkedByPlan.set(row.planned_plan_id, bucket)
      return
    }
    orphanRows.push(row)
  })

  const synchronized: ActualMaterialFormRow[] = []
  const extraRows: ActualMaterialFormRow[] = []

  plannedMaterials.value.forEach((plannedRow) => {
    const linkedRows = linkedByPlan.get(plannedRow.id) ?? []
    const assignedRow = linkedRows.shift() ?? orphanRows.shift() ?? createActualMaterialRow({
      plannedPlanId: plannedRow.id,
      uomId: plannedRow.uom_id,
      materialId: plannedMaterialId(plannedRow),
      actualQty: quantityInputValue(plannedRow.planned_qty),
    })
    assignedRow.planned_plan_id = plannedRow.id
    if (!assignedRow.uom_id) assignedRow.uom_id = plannedRow.uom_id
    if (!assignedRow.material_id) assignedRow.material_id = plannedMaterialId(plannedRow)
    if (!assignedRow.actual_qty) assignedRow.actual_qty = quantityInputValue(plannedRow.planned_qty)
    synchronized.push(assignedRow)

    linkedRows.forEach((row) => {
      row.planned_plan_id = plannedRow.id
      if (!row.uom_id) row.uom_id = plannedRow.uom_id
      if (!row.material_id) row.material_id = plannedMaterialId(plannedRow)
      extraRows.push(row)
    })
  })

  actualMaterialForms.value = [...synchronized, ...orphanRows, ...extraRows]
}

function plannedMaterialId(row: BatchMaterialPlanRow) {
  return safeText(row.requirement_json?.material_id)
    || safeText(row.snapshot_json?.material_id)
    || ''
}

function quantityInputValue(value: unknown) {
  if (value === null || value === undefined || value === '') return ''
  if (typeof value === 'number') return Number.isFinite(value) ? String(value) : ''
  const text = safeText(value)
  if (!text) return ''
  const parsed = Number(text)
  return Number.isFinite(parsed) ? String(parsed) : text
}

function plannedMaterialConsumptionMode(row: BatchMaterialPlanRow) {
  return findNestedStringValueByKey(row.requirement_json, 'consumption_mode')
    || findNestedStringValueByKey(row.snapshot_json, 'consumption_mode')
    || 'estimate'
}

function plannedMaterialTypeLabel(row: BatchMaterialPlanRow) {
  return safeText(row.requirement_json?.material_type)
    || safeText(row.requirement_json?.material_type_code)
    || safeText(row.snapshot_json?.material_type)
    || safeText(row.snapshot_json?.material_type_code)
    || '—'
}

function plannedMaterialRequirementCode(row: BatchMaterialPlanRow) {
  return safeText(row.requirement_json?.requirement_code)
    || safeText(row.snapshot_json?.requirement_code)
    || ''
}

function plannedMaterialExecution(row: BatchMaterialPlanRow) {
  return asRecord(row.requirement_json?.execution)
    ?? asRecord(row.snapshot_json?.execution)
    ?? asRecord(row.snapshot_json?.material_action_execution)
}

function materialActionDisplayItems(row: BatchMaterialPlanRow) {
  const execution = plannedMaterialExecution(row)
  if (!execution) return []
  const timing = asRecord(execution.timing) ?? {}
  const condition = asRecord(execution.condition) ?? {}
  const items = [
    {
      label: t('recipe.itemEditor.materialActionType'),
      value: materialActionTypeLabel(safeText(execution.action_type)),
    },
    {
      label: t('recipe.itemEditor.materialTimingMode'),
      value: materialTimingText(timing),
    },
    {
      label: t('recipe.itemEditor.materialConditionType'),
      value: materialConditionText(condition),
    },
    {
      label: t('batch.edit.stepMaterialActionConfirmationRequired'),
      value: execution.operator_confirmation_required ? t('common.yes') : t('common.no'),
    },
    {
      label: t('batch.edit.stepMaterialActionReasonRequired'),
      value: execution.requires_reason ? t('common.yes') : t('common.no'),
    },
  ]
  return items.filter((item) => item.value && item.value !== '—')
}

function materialActionTypeLabel(value: string | null | undefined) {
  const normalized = safeText(value)
  if (!normalized) return '—'
  const key = `recipe.materialActionTypes.${normalized}`
  const translated = t(key)
  return translated === key ? humanizeToken(normalized) : translated
}

function materialTimingText(timing: Record<string, any>) {
  const mode = safeText(timing.mode)
  if (!mode) return '—'
  const key = `recipe.materialTimingModes.${mode}`
  const translated = t(key)
  const parts = [translated === key ? humanizeToken(mode) : translated]
  const offset = timing.offset_sec
  if (offset !== null && offset !== undefined && offset !== '') {
    parts.push(`${offset}s`)
  }
  const source = [safeText(timing.source_template_code), safeText(timing.source_field_code)].filter(Boolean).join('.')
  if (source) parts.push(source)
  return parts.join(' / ')
}

function materialConditionText(condition: Record<string, any>) {
  const type = safeText(condition.type)
  if (!type) return '—'
  const key = `recipe.materialConditionTypes.${type}`
  const translated = t(key)
  const parts = [translated === key ? humanizeToken(type) : translated]
  const expression = safeText(condition.expression) || safeText(condition.note)
  if (expression) parts.push(expression)
  return parts.join(' / ')
}

function actualMaterialRowRequiresReason(row: ActualMaterialFormRow) {
  const planned = row.planned_plan_id ? plannedMaterialMap.value.get(row.planned_plan_id) ?? null : null
  return Boolean(planned && plannedMaterialExecution(planned)?.requires_reason)
}

function buildMaterialActionConfirmationPayload(row: ActualMaterialFormRow) {
  return {
    confirmed: Boolean(row.action_confirmed),
    confirmed_at: row.action_confirmed ? (toIsoDateTime(row.action_confirmed_at) ?? new Date().toISOString()) : null,
    confirmed_by: row.action_confirmed ? (nullableText(row.action_confirmed_by) ?? nullableText(currentUserLabel.value)) : null,
    reason: nullableText(row.action_reason),
    note: nullableText(row.action_note),
  }
}

function consumptionModeLabel(value: string | null | undefined) {
  const normalized = safeText(value) || 'estimate'
  const key = `recipe.consumptionModes.${normalized}`
  const translated = t(key)
  return translated === key ? humanizeToken(normalized) : translated
}

function materialOptionsForActualRow(row: ActualMaterialFormRow) {
  const planned = row.planned_plan_id ? plannedMaterialMap.value.get(row.planned_plan_id) ?? null : null
  if (!planned?.material_type_id) {
    if (plannedMaterialTypeIds.value.size === 0) return materialOptions.value
    return materialOptions.value.filter((option) => plannedMaterialTypeIds.value.has(option.material_type_id ?? '') || option.id === row.material_id)
  }
  return materialOptions.value.filter((option) => option.material_type_id === planned.material_type_id || option.id === row.material_id)
}

function lotOptionsForActualRow(row: ActualMaterialFormRow) {
  if (row.material_id) {
    return lotOptions.value.filter((option) => option.material_id === row.material_id || option.id === row.lot_id)
  }

  const candidateMaterialIds = new Set(materialOptionsForActualRow(row).map((option) => option.id))
  if (candidateMaterialIds.size === 0) return lotOptions.value
  return lotOptions.value.filter((option) => !option.material_id || candidateMaterialIds.has(option.material_id) || option.id === row.lot_id)
}

function materialTypeIdForActualRow(row: ActualMaterialFormRow) {
  if (row.material_id) {
    return materialOptions.value.find((option) => option.id === row.material_id)?.material_type_id ?? null
  }
  if (row.lot_id) {
    const lot = lotOptions.value.find((option) => option.id === row.lot_id)
    if (!lot?.material_id) return null
    return materialOptions.value.find((option) => option.id === lot.material_id)?.material_type_id ?? null
  }
  return null
}

function outputTypeLabel(value: string | null | undefined) {
  const normalized = safeText(value)
  if (!normalized) return '—'
  return outputTypeOptions.value.find((option) => option.value === normalized)?.label ?? humanizeToken(normalized)
}

function isActualMaterialDetailsOpen(localKey: string) {
  return expandedActualMaterialRowKeys.value.includes(localKey)
}

function toggleActualMaterialDetails(localKey: string) {
  if (isActualMaterialDetailsOpen(localKey)) {
    expandedActualMaterialRowKeys.value = expandedActualMaterialRowKeys.value.filter((value) => value !== localKey)
    return
  }
  expandedActualMaterialRowKeys.value = [...expandedActualMaterialRowKeys.value, localKey]
}

function equipmentLabel(equipmentId: string | null | undefined) {
  if (!equipmentId) return '—'
  return equipmentOptionById.value.get(equipmentId)?.label ?? equipmentId
}

function equipmentMatchesRequirement(equipmentId: string, requirement: EquipmentRequirementRow) {
  const equipment = equipmentOptionById.value.get(equipmentId)
  if (!equipment) return false
  if (requirement.type_id) return equipment.equipment_type_id === requirement.type_id
  return true
}

function reservationStatusLabel(value: string | null | undefined) {
  const normalized = safeText(value) || 'reserved'
  const key = `equipmentSchedule.reservationStatuses.${normalized}`
  const translated = t(key)
  return translated === key ? humanizeToken(normalized) : translated
}

function reservationTypeLabel(value: string | null | undefined) {
  const normalized = safeText(value) || 'batch'
  const key = `equipmentSchedule.reservationTypes.${normalized}`
  const translated = t(key)
  return translated === key ? humanizeToken(normalized) : translated
}

function equipmentAssignmentStatusLabel(value: string | null | undefined) {
  const normalized = safeText(value) || 'assigned'
  const key = `equipmentSchedule.assignmentStatuses.${normalized}`
  const translated = t(key)
  return translated === key ? humanizeToken(normalized) : translated
}

function equipmentAssignmentStatusBadgeClass(value: string | null | undefined) {
  const normalized = safeText(value) || 'assigned'
  if (normalized === 'in_use') return 'bg-emerald-50 text-emerald-700'
  if (normalized === 'done') return 'bg-blue-50 text-blue-700'
  if (normalized === 'cancelled') return 'bg-rose-50 text-rose-700'
  return 'bg-gray-100 text-gray-700'
}

function equipmentAssignmentHeading(row: EquipmentAssignmentFormRow, index: number) {
  if (row.equipment_id) return equipmentLabel(row.equipment_id)
  return `${t('batch.edit.stepEquipmentTitle')} #${index + 1}`
}

function equipmentAssignmentHasReservationMismatch(row: EquipmentAssignmentFormRow) {
  if (safeText(row.status) === 'cancelled') return false
  if (!row.reservation_id || !row.equipment_id) return false
  const reservation = equipmentReservationById.value.get(row.reservation_id)
  if (!reservation) return false
  return reservation.equipment_id !== row.equipment_id
}

function equipmentAssignmentHasRequirementMismatch(row: EquipmentAssignmentFormRow) {
  if (safeText(row.status) === 'cancelled') return false
  if (!row.equipment_id || stepEquipmentRequirements.value.length === 0) return false
  return !stepEquipmentRequirements.value.some((requirement) => equipmentMatchesRequirement(row.equipment_id, requirement))
}

function equipmentAssignmentHasMismatch(row: EquipmentAssignmentFormRow) {
  return equipmentAssignmentHasReservationMismatch(row) || equipmentAssignmentHasRequirementMismatch(row)
}

function equipmentAssignmentCardClass(row: EquipmentAssignmentFormRow) {
  if (equipmentAssignmentHasMismatch(row)) return 'border-amber-300 bg-amber-50/40'
  if (safeText(row.status) === 'in_use' && !safeText(row.released_at)) return 'border-emerald-300 bg-emerald-50/40'
  return 'border-gray-200 bg-white'
}

function equipmentOptionRankingScore(option: EquipmentOption, row: EquipmentAssignmentFormRow) {
  let score = 0
  if (row.equipment_id === option.id) score += 1000
  const reservation = row.reservation_id ? equipmentReservationById.value.get(row.reservation_id) ?? null : null
  if (reservation?.equipment_id === option.id) score += 400
  else if (reservedEquipmentIdSet.value.has(option.id)) score += 250
  if (option.equipment_type_id && preferredEquipmentTypeIds.value.has(option.equipment_type_id)) score += 150
  if (option.site_id && preferredEquipmentSiteIds.value.has(option.site_id)) score += 50
  if (option.equipment_status === 'available') score += 25
  return score
}

function equipmentOptionsForAssignmentRow(row: EquipmentAssignmentFormRow) {
  return [...equipmentOptions.value].sort((left, right) => {
    const scoreDelta = equipmentOptionRankingScore(right, row) - equipmentOptionRankingScore(left, row)
    if (scoreDelta !== 0) return scoreDelta
    return left.label.localeCompare(right.label)
  })
}

function validateEquipmentAssignmentRows(rows: EquipmentAssignmentFormRow[]) {
  const effectiveRows = rows.filter((row) => safeText(row.status) !== 'cancelled')
  if (requiredEquipmentCount.value > 0 && effectiveRows.length < requiredEquipmentCount.value) {
    throw new Error(t('batch.edit.stepEquipmentRequiredAssignmentsError', { count: requiredEquipmentCount.value }))
  }

  const reservationIds = new Set<string>()
  for (const row of rows) {
    if (!row.equipment_id) {
      throw new Error(t('errors.required', { field: t('batch.edit.stepEquipment') }))
    }
    if (!row.assigned_at) {
      throw new Error(t('errors.required', { field: t('batch.edit.stepAssignedAt') }))
    }
    if (row.assigned_at && row.released_at && new Date(row.assigned_at).getTime() > new Date(row.released_at).getTime()) {
      throw new Error(t('batch.edit.stepTimeRangeError'))
    }
    if (row.reservation_id) {
      if (reservationIds.has(row.reservation_id)) {
        throw new Error(t('batch.edit.stepEquipmentDuplicateReservationError'))
      }
      reservationIds.add(row.reservation_id)
    }
  }

  for (let index = 0; index < rows.length; index += 1) {
    const current = rows[index]
    if (safeText(current.status) === 'cancelled') continue
    for (let compareIndex = index + 1; compareIndex < rows.length; compareIndex += 1) {
      const candidate = rows[compareIndex]
      if (current.equipment_id !== candidate.equipment_id) continue
      if (safeText(candidate.status) === 'cancelled') continue
      if (!equipmentAssignmentRowsOverlap(current, candidate)) continue
      throw new Error(t('batch.edit.stepEquipmentOverlapError', { equipment: equipmentLabel(current.equipment_id) }))
    }
  }
}

function equipmentAssignmentRowsOverlap(left: EquipmentAssignmentFormRow, right: EquipmentAssignmentFormRow) {
  const leftStart = new Date(left.assigned_at).getTime()
  const rightStart = new Date(right.assigned_at).getTime()
  const leftEnd = left.released_at ? new Date(left.released_at).getTime() : Number.POSITIVE_INFINITY
  const rightEnd = right.released_at ? new Date(right.released_at).getTime() : Number.POSITIVE_INFINITY
  if (Number.isNaN(leftStart) || Number.isNaN(rightStart)) return false
  return leftStart <= rightEnd && rightStart <= leftEnd
}

function clearAllStates() {
  clearSectionState(stepSaveState)
  clearSectionState(actualMaterialsState)
  clearSectionState(equipmentState)
  clearSectionState(inventoryOutputState)
  clearSectionState(logState)
  clearSectionState(deviationState)
}

function clearSectionState(state: SectionState) {
  state.error = ''
  state.success = ''
}

function validateActualMaterialRows(rows: ActualMaterialFormRow[]) {
  for (const row of rows) {
    if (!row.actual_qty || parseNumber(row.actual_qty) == null) {
      throw new Error(t('errors.required', { field: t('batch.edit.stepActualQty') }))
    }
    const actualQty = parseNumber(row.actual_qty) ?? 0
    if (actualQty < 0) {
      throw new Error(t('batch.edit.stepActualQtyNonNegativeRequired'))
    }
    if (actualQty === 0 && (
      row.consumption_outcome !== 'no_use'
      || !row.planned_plan_id
      || !safeText(row.no_use_reason)
    )) {
      throw new Error(t('batch.edit.stepNoUseReasonRequired'))
    }
    if (actualQty > 0 && row.consumption_outcome !== 'used') {
      throw new Error(t('batch.edit.stepConsumptionUsedRequired'))
    }
    if (!row.uom_id) {
      throw new Error(t('errors.required', { field: t('recipe.materials.uomCode') }))
    }
    if (!row.material_id && !row.lot_id) {
      throw new Error(t('batch.edit.stepMaterialOrLotRequired'))
    }
    if (row.allocation_id && (!row.lot_id || !row.source_equipment_id)) {
      throw new Error(t('batch.edit.stepAllocationSourceRequired'))
    }
    if (!row.planned_plan_id && plannedMaterialTypeIds.value.size > 0) {
      const materialTypeId = materialTypeIdForActualRow(row)
      if (!materialTypeId || !plannedMaterialTypeIds.value.has(materialTypeId)) {
        throw new Error(t('batch.edit.stepMaterialTypeNotAllowed'))
      }
    }
    if (actualMaterialRowRequiresReason(row) && row.action_confirmed && !row.action_reason) {
      throw new Error(t('errors.required', { field: t('batch.edit.stepMaterialActionReason') }))
    }
  }
}

async function assertActualMaterialLotChronology(rows: ActualMaterialFormRow[], fallbackMovementAt?: string | null) {
  const candidates = rows
    .map((row) => {
      if (!row.lot_id) return null
      const lot = lotOptions.value.find((option) => option.id === row.lot_id)
      const movementAt = fallbackMovementAt || toIsoDateTime(row.consumed_at)
      if (!movementAt) return null
      return {
        movementAt,
        lot: {
          lotId: row.lot_id,
          lotLabel: lot?.lot_no || lot?.label || row.lot_id,
        },
      }
    })
    .filter((candidate): candidate is { movementAt: string, lot: { lotId: string, lotLabel: string } } => candidate !== null)

  const groups = new Map<string, Array<{ lotId: string, lotLabel: string }>>()
  candidates.forEach((candidate) => {
    const lots = groups.get(candidate.movementAt) ?? []
    lots.push(candidate.lot)
    groups.set(candidate.movementAt, lots)
  })

  for (const [movementAt, lots] of groups) {
    const result = await checkLotChronology({
      supabase,
      movementAt,
      lots,
    })
    if (result.unavailableReason) {
      console.warn('Lot chronology early-warning check unavailable', result.unavailableReason)
      return
    }
    const violation = result.violations[0]
    if (violation) {
      throw new Error(lotChronologyViolationMessage(violation, locale.value))
    }
  }
}

function buildSectionSaveErrorMessage(error: unknown) {
  const message = extractErrorMessage(error) || t('common.unknown')
  return `${t('batch.edit.stepSectionSaveFailed')} (${message})`
}

function resetCollections() {
  plannedMaterials.value = []
  recipeFallbackMaterialTypeIds.value = new Set()
  parameterForms.value = []
  qualityCheckForms.value = []
  traceCaptureForms.value = []
  actualMaterialForms.value = []
  outputMaterialForms.value = []
  equipmentAssignmentForms.value = []
  equipmentReservations.value = []
  equipmentMaterialAllocations.value = []
  backflushSiteOptions.value = []
  executionLogForms.value = []
  deviationForms.value = []
  loadedExecutionLogIds.value = []
  loadedDeviationIds.value = []
  materialWorkspaceTab.value = 'inputs'
  secondaryWorkspaceTab.value = 'parameters'
  expandedActualMaterialRowKeys.value = []
}

function isActualMaterialRowEmpty(row: ActualMaterialFormRow) {
  return !row.material_id && !row.lot_id && !row.actual_qty && !row.uom_id && !row.note
}

function isTraceCaptureRowEmpty(row: TraceCaptureFormRow) {
  const hasFieldValue = Object.values(row.fields).some((value) => typeof value === 'boolean' || Boolean(safeText(value)))
  return !safeText(row.note) && !hasFieldValue
}

function isNumericTraceField(field: TraceFieldTemplate | null | undefined) {
  const type = safeText(field?.data_type).toLowerCase()
  return type === 'number' || type === 'integer' || type === 'decimal'
}

function traceNumberStep(field: TraceFieldTemplate) {
  if (field.precision == null) return 'any'
  return field.precision === 0 ? '1' : `1e-${field.precision}`
}

function decimalPlaces(value: string) {
  const match = value.trim().match(/^[+-]?(?:\d+(?:\.(\d*))?|\.(\d+))(?:e([+-]?\d+))?$/i)
  if (!match) return 0
  const fractionLength = (match[1] ?? match[2] ?? '').length
  const exponent = Number(match[3] ?? 0)
  return Math.max(0, fractionLength - exponent)
}

function isBooleanTraceField(field: TraceFieldTemplate | null | undefined) {
  const type = safeText(field?.data_type).toLowerCase()
  return type === 'boolean' || type === 'bool'
}

function isDateTraceField(field: TraceFieldTemplate | null | undefined) {
  const type = safeText(field?.data_type).toLowerCase()
  return type === 'date'
}

function isTimeTraceField(field: TraceFieldTemplate | null | undefined) {
  const type = safeText(field?.data_type).toLowerCase()
  return type === 'time'
}

function isDateTimeTraceField(field: TraceFieldTemplate | null | undefined) {
  const type = safeText(field?.data_type).toLowerCase()
  return type === 'timestamp' || type === 'datetime'
}

function isSelectTraceField(field: TraceFieldTemplate | null | undefined) {
  const type = safeText(field?.data_type).toLowerCase()
  return type === 'select' || type === 'enum' || Boolean(field?.options.length)
}

function tableTraceFieldInputClass(field: TraceFieldTemplate | null | undefined) {
  const code = safeText(field?.field_code)
  if (code === 'action_time') return 'w-[11rem]'
  if (code === 'requirement_code') return 'w-[12rem]'
  if (code === 'action_type') return 'w-[7rem]'
  if (code === 'confirmed_qty') return 'w-[6rem]'
  if (code === 'uom_code') return 'w-[5rem]'
  if (code === 'lot_code') return 'w-[8rem]'
  if (code === 'business_date') return 'w-[8.5rem]'
  if (code === 'observed_time') return 'w-[6.5rem]'
  if (['tank_temp', 'sample_temp', 'sg', 'extract', 'ph'].includes(code)) return 'w-[6rem]'
  if (code === 'sample') return 'w-[7rem]'
  if (code === 'operator_name') return 'w-[8rem]'
  if (code === 'memo') return 'w-[10rem]'
  if (isNumericTraceField(field)) return 'w-[6rem]'
  if (isDateTraceField(field)) return 'w-[8.5rem]'
  if (isTimeTraceField(field)) return 'w-[6.5rem]'
  return 'w-[8rem]'
}

function isEquipmentAssignmentRowEmpty(row: EquipmentAssignmentFormRow) {
  return !row.equipment_id && !row.reservation_id && !row.assignment_role && !row.assigned_at && !row.released_at && !row.note
}

function isExecutionLogRowEmpty(row: ExecutionLogFormRow) {
  return !row.event_type && !row.event_at && !row.comment
}

function isDeviationRowEmpty(row: DeviationFormRow) {
  return !row.deviation_code && !row.summary && !row.note
}

function toDateTimeInputValue(value: unknown) {
  const text = safeText(value)
  if (!text) return ''
  const date = new Date(text)
  if (Number.isNaN(date.getTime())) return ''
  const yyyy = date.getFullYear()
  const mm = String(date.getMonth() + 1).padStart(2, '0')
  const dd = String(date.getDate()).padStart(2, '0')
  const hh = String(date.getHours()).padStart(2, '0')
  const mi = String(date.getMinutes()).padStart(2, '0')
  return `${yyyy}-${mm}-${dd}T${hh}:${mi}`
}

function toIsoDateTime(value: string | null | undefined) {
  const text = safeText(value)
  if (!text) return null
  const date = new Date(text)
  if (Number.isNaN(date.getTime())) return null
  return date.toISOString()
}

function parseNumber(value: string | number | null | undefined) {
  if (typeof value === 'number') return Number.isFinite(value) ? value : null
  const text = safeText(value)
  if (!text) return null
  const parsed = Number(text)
  return Number.isFinite(parsed) ? parsed : null
}

function resolveNameI18n(value: unknown) {
  const record = asRecord(value)
  if (!record) return ''
  const lang = locale.value.toLowerCase().startsWith('ja') ? 'ja' : 'en'
  const primary = safeText(record[lang])
  if (primary) return primary
  const fallback = Object.values(record).find((item) => typeof item === 'string' && safeText(item))
  return typeof fallback === 'string' ? fallback : ''
}

function formatNumber(value: number | null | undefined) {
  if (value == null || Number.isNaN(Number(value))) return '—'
  return new Intl.NumberFormat(locale.value.startsWith('ja') ? 'ja-JP' : 'en-US', {
    maximumFractionDigits: 6,
  }).format(Number(value))
}

function formatDynamicValue(value: unknown) {
  if (value === null || value === undefined || value === '') return '—'
  if (typeof value === 'number') return formatNumber(value)
  if (typeof value === 'string') {
    const trimmed = value.trim()
    return trimmed || '—'
  }
  return String(value)
}

function haccpCriticalLimitText(row: QualityCheckFormRow) {
  if (!row.haccp) return '—'
  const minText = formatDynamicValue(row.critical_limit_min)
  const maxText = formatDynamicValue(row.critical_limit_max)
  if (minText !== '—' && maxText !== '—') return `${minText} - ${maxText}`
  if (minText !== '—') return `>= ${minText}`
  if (maxText !== '—') return `<= ${maxText}`
  return '—'
}

function formatDurationSeconds(value: number | null | undefined) {
  if (value == null || Number.isNaN(Number(value))) return '—'
  const total = Math.max(0, Math.trunc(Number(value)))
  const hours = Math.floor(total / 3600)
  const minutes = Math.floor((total % 3600) / 60)
  const seconds = total % 60
  if (hours > 0) return `${hours}${durationUnits.value.hour} ${minutes}${durationUnits.value.minute}`
  if (minutes > 0) return `${minutes}${durationUnits.value.minute} ${seconds}${durationUnits.value.second}`
  return `${seconds}${durationUnits.value.second}`
}

function formatDateTimeLabel(value: unknown) {
  const text = safeText(value)
  if (!text) return '—'
  const date = new Date(text)
  if (Number.isNaN(date.getTime())) return '—'
  return new Intl.DateTimeFormat(locale.value.startsWith('ja') ? 'ja-JP' : 'en-US', {
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
  }).format(date)
}

function formatDateTimeRangeLabel(startAt: unknown, endAt: unknown) {
  const startLabel = formatDateTimeLabel(startAt)
  const endLabel = formatDateTimeLabel(endAt)
  if (startLabel === '—' && endLabel === '—') return '—'
  if (endLabel === '—') return startLabel
  if (startLabel === '—') return endLabel
  return `${startLabel} - ${endLabel}`
}

function isStepCompletionStatus(status: string | null | undefined) {
  const normalized = safeText(status)
  return normalized === 'completed' || normalized === 'skipped' || normalized === 'cancelled'
}

function shouldMoveNextStepToReady(previousStatus: string | null | undefined, nextStatus: string | null | undefined) {
  return !isStepCompletionStatus(previousStatus) && isStepCompletionStatus(nextStatus)
}

function uomLabel(uomId: string | null | undefined) {
  if (!uomId) return '—'
  const match = uomOptionById.value.get(uomId)
  if (!match) return uomId
  return match.name || match.code || uomId
}

function uomCodeForId(uomId: string | null | undefined) {
  if (!uomId) return ''
  return uomOptionById.value.get(uomId)?.code ?? ''
}

function uomIdForCode(uomCode: string | null | undefined) {
  const normalized = safeText(uomCode)
  if (!normalized) return ''
  return uomOptions.value.find((row) => row.code === normalized)?.id ?? ''
}

function executionEventLabel(eventType: string | null | undefined) {
  const normalized = safeText(eventType)
  if (!normalized) return '—'

  const keyMap: Record<string, string> = {
    create: 'batch.edit.stepEventTypeOptions.create',
    release: 'batch.edit.stepEventTypeOptions.release',
    start: 'batch.edit.stepEventTypeOptions.start',
    pause: 'batch.edit.stepEventTypeOptions.pause',
    resume: 'batch.edit.stepEventTypeOptions.resume',
    complete: 'batch.edit.stepEventTypeOptions.complete',
    parameter_capture: 'batch.edit.stepEventTypeOptions.parameterCapture',
    qa_record: 'batch.edit.stepEventTypeOptions.qaRecord',
    material_issue: 'batch.edit.stepEventTypeOptions.materialIssue',
    equipment_assign: 'batch.edit.stepEventTypeOptions.equipmentAssign',
    deviation: 'batch.edit.stepEventTypeOptions.deviation',
    comment: 'batch.edit.stepEventTypeOptions.comment',
  }

  const messageKey = keyMap[normalized]
  return messageKey ? t(messageKey) : humanizeToken(normalized)
}

function humanizeToken(value: string | null | undefined) {
  const normalized = safeText(value)
  if (!normalized) return '—'
  return normalized
    .replace(/_/g, ' ')
    .replace(/\b\w/g, (char) => char.toUpperCase())
}

function asRecord(value: unknown) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null
  return value as Record<string, any>
}

function asArray(value: unknown) {
  return Array.isArray(value) ? value : []
}

function findNestedStringValueByKey(value: unknown, key: string): string {
  if (!value || typeof value !== 'object') return ''
  if (Array.isArray(value)) {
    for (const item of value) {
      const nested = findNestedStringValueByKey(item, key)
      if (nested) return nested
    }
    return ''
  }

  const record = value as Record<string, unknown>
  const direct = safeText(record[key])
  if (direct) return direct

  for (const nestedValue of Object.values(record)) {
    const nested = findNestedStringValueByKey(nestedValue, key)
    if (nested) return nested
  }
  return ''
}

function safeText(value: unknown) {
  if (typeof value !== 'string') return ''
  const trimmed = value.trim()
  return trimmed.length ? trimmed : ''
}

function safeNullableText(value: unknown) {
  const text = safeText(value)
  return text || null
}

function nullableText(value: unknown) {
  return safeText(value) || null
}

function extractErrorMessage(error: unknown) {
  if (error && typeof error === 'object' && 'message' in error) {
    const message = (error as { message?: unknown }).message
    if (typeof message === 'string') return message
  }
  if (typeof error === 'string') return error
  return ''
}

function resolveProduceSiteId(source: BatchHeaderRow | null | undefined) {
  if (!source) return null
  const meta = (source.meta && typeof source.meta === 'object' && !Array.isArray(source.meta))
    ? source.meta as Record<string, any>
    : {}
  const candidates = [
    source.manufacturing_site_id,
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

function resolveBackflushSourceSiteId() {
  const batchSiteId = resolveProduceSiteId(batch.value)
  if (batchSiteId) return batchSiteId

  const assignmentSiteIds = new Set<string>()
  equipmentAssignmentForms.value.forEach((row) => {
    if (safeText(row.status) === 'cancelled') return
    const siteId = row.equipment_id ? equipmentOptionById.value.get(row.equipment_id)?.site_id : null
    if (siteId) assignmentSiteIds.add(siteId)
  })
  if (assignmentSiteIds.size === 1) return [...assignmentSiteIds][0]

  const reservationSiteIds = new Set<string>()
  equipmentReservations.value.forEach((row) => {
    if (row.site_id) reservationSiteIds.add(row.site_id)
  })
  if (reservationSiteIds.size === 1) return [...reservationSiteIds][0]

  const combinedSiteIds = new Set<string>([
    ...assignmentSiteIds,
    ...reservationSiteIds,
  ])
  if (combinedSiteIds.size === 1) return [...combinedSiteIds][0]

  return null
}

watch([batchId, stepId], () => {
  void loadPage()
}, { immediate: true })
</script>
