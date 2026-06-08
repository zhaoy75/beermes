<!-- eslint-disable vue/multi-word-component-names, vue/block-lang -->
<template>
  <AdminLayout>
    <PageBreadcrumb :pageTitle="currentPageTitle" />
    <div
      class="rounded-2xl border border-gray-200 bg-white dark:border-gray-800 dark:bg-white/[0.03]"
    >
      <div class="custom-calendar">
        <FullCalendar ref="calendarRef" class="min-h-screen" :options="calendarOptions" />
      </div>

      <!-- Modal -->
      <Modal v-if="isOpen" @close="closeModal = false">
        <template #body>
          <div
            class="no-scrollbar relative w-full max-w-[700px] overflow-y-auto rounded-3xl bg-white p-4 dark:bg-gray-900 lg:p-11"
          >
            <h5
              class="mb-2 font-semibold text-gray-800 modal-title text-theme-xl dark:text-white/90 lg:text-2xl"
            >
              {{ selectedEvent ? $t('calendar.editTitle') : $t('calendar.newTitle') }}
            </h5>
            <p class="text-sm text-gray-500 dark:text-gray-400">{{ $t('calendar.subtitle') }}</p>

            <div class="mt-8">
              <div>
                <label class="mb-1.5 block text-sm font-medium text-gray-700 dark:text-gray-400">{{ $t('calendar.fields.title') }}</label>
                <input
                  v-model="eventTitle"
                  type="text"
                  class="dark:bg-dark-900 h-11 w-full rounded-lg border border-gray-300 bg-transparent px-4 py-2.5 text-sm text-gray-800 shadow-theme-xs placeholder:text-gray-400 focus:border-brand-300 focus:outline-hidden focus:ring-3 focus:ring-brand-500/10 dark:border-gray-700 dark:bg-gray-900 dark:text-white/90 dark:placeholder:text-white/30 dark:focus:border-brand-800"
                />
              </div>

              <div class="mt-6">
                <label class="block mb-4 text-sm font-medium text-gray-700 dark:text-gray-400">{{ $t('calendar.fields.color') }}</label>
                <div class="flex flex-wrap items-center gap-4 sm:gap-5">
                  <div v-for="(value, key) in calendarsEvents" :key="key" class="n-chk">
                    <div :class="`form-check form-check-${value} form-check-inline`">
                      <label
                        class="flex items-center text-sm text-gray-700 form-check-label dark:text-gray-400"
                        :for="`modal${key}`"
                      >
                        <span class="relative">
                          <input
                            type="radio"
                            :name="'event-level'"
                            :value="key"
                            :id="`modal${key}`"
                            v-model="eventLevel"
                            class="sr-only form-check-input"
                          />
                          <span
                            class="flex items-center justify-center w-5 h-5 mr-2 border border-gray-300 rounded-full box dark:border-gray-700"
                          >
                            <span class="w-2 h-2 bg-white rounded-full dark:bg-transparent"></span>
                          </span>
                        </span>
                        {{ $t('calendar.colors.' + key) }}
                      </label>
                    </div>
                  </div>
                </div>
              </div>

              <div class="mt-6">
                <label class="mb-1.5 block text-sm font-medium text-gray-700 dark:text-gray-400">{{ $t('calendar.fields.start') }}</label>
                <AppDateTimePicker
                  v-model="eventStartDate"
                  class="dark:bg-dark-900 h-11 w-full appearance-none rounded-lg border border-gray-300 bg-transparent bg-none px-4 py-2.5 pl-4 pr-11 text-sm text-gray-800 shadow-theme-xs placeholder:text-gray-400 focus:border-brand-300 focus:outline-hidden focus:ring-3 focus:ring-brand-500/10 dark:border-gray-700 dark:bg-gray-900 dark:text-white/90 dark:placeholder:text-white/30 dark:focus:border-brand-800"
                />
              </div>

              <div class="mt-6">
                <label class="mb-1.5 block text-sm font-medium text-gray-700 dark:text-gray-400">{{ $t('calendar.fields.end') }}</label>
                <AppDateTimePicker
                  v-model="eventEndDate"
                  class="dark:bg-dark-900 h-11 w-full appearance-none rounded-lg border border-gray-300 bg-transparent bg-none px-4 py-2.5 pl-4 pr-11 text-sm text-gray-800 shadow-theme-xs placeholder:text-gray-400 focus:border-brand-300 focus:outline-hidden focus:ring-3 focus:ring-brand-500/10 dark:border-gray-700 dark:bg-gray-900 dark:text-white/90 dark:placeholder:text-white/30 dark:focus:border-brand-800"
                />
              </div>
            </div>

            <div class="flex items-center gap-3 mt-6 modal-footer sm:justify-end">
              <button
                @click="closeModal"
                class="flex w-full justify-center rounded-lg border border-gray-300 bg-white px-4 py-2.5 text-sm font-medium text-gray-700 hover:bg-gray-50 dark:border-gray-700 dark:bg-gray-800 dark:text-gray-400 dark:hover:bg-white/[0.03] sm:w-auto"
              >
                Close
              </button>

              <button
                @click="handleAddOrUpdateEvent"
                class="btn btn-success btn-update-event flex w-full justify-center rounded-lg bg-brand-500 px-4 py-2.5 text-sm font-medium text-white hover:bg-brand-600 sm:w-auto"
              >
                {{ selectedEvent ? 'Update Changes' : 'Add Event' }}
              </button>
              <button
                v-if="selectedEvent"
                @click="handleDeleteEvent"
                class="flex w-full justify-center rounded-lg border border-error-500 bg-error-500 px-4 py-2.5 text-sm font-medium text-white hover:bg-error-600 sm:w-auto"
              >
                Delete Event
              </button>
            </div>
          </div>
        </template>
      </Modal>
      <!-- <Teleport to="body">
        <div v-if="isOpen" class="modal-backdrop" @click="closeModal"></div>
        <div v-if="isOpen" class="modal">
          <div >
            <h5
              class="mb-2 font-semibold text-gray-800 modal-title text-theme-xl dark:text-white/90 lg:text-2xl"
            >
              {{ selectedEvent ? 'Edit Event' : 'Add Event' }}
            </h5>
            <p class="text-sm text-gray-500 dark:text-gray-400">
              Plan your next big moment: schedule or edit an event to stay on track
            </p>

            <div class="mt-8">
              <div>
                <label class="mb-1.5 block text-sm font-medium text-gray-700 dark:text-gray-400">
                  Event Title
                </label>
                <input
                  v-model="eventTitle"
                  type="text"
                  class="dark:bg-dark-900 h-11 w-full rounded-lg border border-gray-300 bg-transparent px-4 py-2.5 text-sm text-gray-800 shadow-theme-xs placeholder:text-gray-400 focus:border-brand-300 focus:outline-hidden focus:ring-3 focus:ring-brand-500/10 dark:border-gray-700 dark:bg-gray-900 dark:text-white/90 dark:placeholder:text-white/30 dark:focus:border-brand-800"
                />
              </div>

              <div class="mt-6">
                <label class="block mb-4 text-sm font-medium text-gray-700 dark:text-gray-400">
                  Event Color
                </label>
                <div class="flex flex-wrap items-center gap-4 sm:gap-5">
                  <div v-for="(value, key) in calendarsEvents" :key="key" class="n-chk">
                    <div :class="`form-check form-check-${value} form-check-inline`">
                      <label
                        class="flex items-center text-sm text-gray-700 form-check-label dark:text-gray-400"
                        :for="`modal${key}`"
                      >
                        <span class="relative">
                          <input
                            type="radio"
                            :name="'event-level'"
                            :value="key"
                            :id="`modal${key}`"
                            v-model="eventLevel"
                            class="sr-only form-check-input"
                          />
                          <span
                            class="flex items-center justify-center w-5 h-5 mr-2 border border-gray-300 rounded-full box dark:border-gray-700"
                          >
                            <span class="w-2 h-2 bg-white rounded-full dark:bg-transparent"></span>
                          </span>
                        </span>
                        {{ key }}
                      </label>
                    </div>
                  </div>
                </div>
              </div>

              <div class="mt-6">
                <label class="mb-1.5 block text-sm font-medium text-gray-700 dark:text-gray-400">
                  Enter Start Date
                </label>
                <AppDateTimePicker
                  v-model="eventStartDate"
                  class="dark:bg-dark-900 h-11 w-full appearance-none rounded-lg border border-gray-300 bg-transparent bg-none px-4 py-2.5 pl-4 pr-11 text-sm text-gray-800 shadow-theme-xs placeholder:text-gray-400 focus:border-brand-300 focus:outline-hidden focus:ring-3 focus:ring-brand-500/10 dark:border-gray-700 dark:bg-gray-900 dark:text-white/90 dark:placeholder:text-white/30 dark:focus:border-brand-800"
                />
              </div>

              <div class="mt-6">
                <label class="mb-1.5 block text-sm font-medium text-gray-700 dark:text-gray-400">
                  Enter End Date
                </label>
                <AppDateTimePicker
                  v-model="eventEndDate"
                  class="dark:bg-dark-900 h-11 w-full appearance-none rounded-lg border border-gray-300 bg-transparent bg-none px-4 py-2.5 pl-4 pr-11 text-sm text-gray-800 shadow-theme-xs placeholder:text-gray-400 focus:border-brand-300 focus:outline-hidden focus:ring-3 focus:ring-brand-500/10 dark:border-gray-700 dark:bg-gray-900 dark:text-white/90 dark:placeholder:text-white/30 dark:focus:border-brand-800"
                />
              </div>
            </div>

            <div class="flex items-center gap-3 mt-6 modal-footer sm:justify-end">
              <button
                @click="closeModal"
                class="flex w-full justify-center rounded-lg border border-gray-300 bg-white px-4 py-2.5 text-sm font-medium text-gray-700 hover:bg-gray-50 dark:border-gray-700 dark:bg-gray-800 dark:text-gray-400 dark:hover:bg-white/[0.03] sm:w-auto"
              >
                {{ $t('common.close') }}
              </button>
              <button
                @click="handleAddOrUpdateEvent"
                class="btn btn-success btn-update-event flex w-full justify-center rounded-lg bg-brand-500 px-4 py-2.5 text-sm font-medium text-white hover:bg-brand-600 sm:w-auto"
              >
                {{ selectedEvent ? $t('calendar.actions.update') : $t('calendar.actions.add') }}
              </button>
            </div>
          </div>
        </div>
      </Teleport> -->
    </div>
  </AdminLayout>
</template>

<!-- eslint-disable-next-line vue/block-lang -->
<script setup>
import AdminLayout from '@/components/layout/AdminLayout.vue'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import AppDateTimePicker from '@/components/common/AppDateTimePicker.vue'

import { useI18n } from 'vue-i18n'
const { t, locale } = useI18n()
const currentPageTitle = computed(() => t('calendar.title'))
import { ref, reactive, onMounted, computed, watch } from 'vue'
import { useRouter } from 'vue-router'
import FullCalendar from '@fullcalendar/vue3'
import dayGridPlugin from '@fullcalendar/daygrid'
import timeGridPlugin from '@fullcalendar/timegrid'
import interactionPlugin from '@fullcalendar/interaction'
import Modal from '@/components/profile/Modal.vue'
import { supabase } from '@/lib/supabase'
import { getCurrentTenantContext } from '@/modules/tenant/services/tenantContext'

const calendarRef = ref(null)
const router = useRouter()
const isOpen = ref(false)
const selectedEvent = ref(null)
const eventTitle = ref('')
const ACTIVE_BATCH_STATUSES = ['planned', 'in_progress']
const STATUS_COLOR_MAP = {
  planned: 'Primary',
  in_progress: 'Success',
  completed: 'Warning',
  cancelled: 'Danger',
}

const DEFAULT_BATCH_COLOR = 'Primary'

const eventStartDate = ref('')
const eventEndDate = ref('')
const eventLevel = ref(DEFAULT_BATCH_COLOR)
const events = ref([])

const tenantId = ref(null)
const loadingBatches = ref(false)

const calendarsEvents = reactive({ Danger: 'danger', Success: 'success', Primary: 'primary', Warning: 'warning' })

async function ensureTenant() {
  if (tenantId.value) return tenantId.value
  const ctx = await getCurrentTenantContext()
  if (!ctx.tenantId) throw new Error('Tenant not resolved for calendar view')
  tenantId.value = ctx.tenantId
  return ctx.tenantId
}

function extractIsoDate(value) {
  if (!value) return null
  if (typeof value === 'string') {
    return value.length >= 10 ? value.slice(0, 10) : null
  }
  if (value instanceof Date && !Number.isNaN(value.valueOf())) {
    return value.toISOString().slice(0, 10)
  }
  return null
}

function addDaysToIsoDate(dateStr, days) {
  if (!dateStr) return null
  const parts = dateStr.split('-').map((part) => Number.parseInt(part, 10))
  if (parts.length !== 3 || parts.some((n) => Number.isNaN(n))) return null
  const utcDate = new Date(Date.UTC(parts[0], parts[1] - 1, parts[2]))
  utcDate.setUTCDate(utcDate.getUTCDate() + days)
  const year = utcDate.getUTCFullYear()
  const month = String(utcDate.getUTCMonth() + 1).padStart(2, '0')
  const day = String(utcDate.getUTCDate()).padStart(2, '0')
  return `${year}-${month}-${day}`
}

function mapBatchToEvent(batch) {
  const startDate = extractIsoDate(batch.planned_start)
  if (!startDate) return null
  const endDate = addDaysToIsoDate(startDate, 7)
  const status = batch.status || ''
  const calendarKey = STATUS_COLOR_MAP[status] || DEFAULT_BATCH_COLOR
  return {
    id: `batch-${batch.id}`,
    title: status ? `${batch.batch_code} (${status})` : batch.batch_code,
    start: startDate,
    end: endDate ?? startDate,
    allDay: true,
    extendedProps: {
      calendar: calendarKey,
      source: 'batch',
      status,
      batchId: batch.id,
    },
  }
}

function applyBatchEvents(batchEvents) {
  const manualEvents = events.value.filter((event) => event?.extendedProps?.source !== 'batch')
  events.value = [...batchEvents, ...manualEvents]
}

async function loadBatchEvents() {
  try {
    loadingBatches.value = true
    const tenant = await ensureTenant()
    const query = supabase
      .from('mes_batches')
      .select('id, batch_code, status, planned_start')
      .eq('tenant_id', tenant)
      .not('planned_start', 'is', null)

    if (ACTIVE_BATCH_STATUSES.length > 0) {
      query.in('status', ACTIVE_BATCH_STATUSES)
    }

    const { data, error } = await query
    if (error) throw error

    const batchEvents = (data ?? [])
      .map((batch) => mapBatchToEvent(batch))
      .filter((event) => event !== null)

    applyBatchEvents(batchEvents)
  } catch (error) {
    console.error('Failed to load batch events', error)
  } finally {
    loadingBatches.value = false
  }
}

onMounted(() => {
  loadBatchEvents()
})

const openModal = () => {
  isOpen.value = true
}

const closeModal = () => {
  isOpen.value = false
  resetModalFields()
}

const resetModalFields = () => {
  eventTitle.value = ''
  eventStartDate.value = ''
  eventEndDate.value = ''
  eventLevel.value = DEFAULT_BATCH_COLOR
  selectedEvent.value = null
}

const handleDateSelect = (selectInfo) => {
  resetModalFields()
  eventStartDate.value = selectInfo.startStr
  eventEndDate.value = selectInfo.endStr || selectInfo.startStr
  eventLevel.value = DEFAULT_BATCH_COLOR
  openModal()
}

const handleEventClick = (clickInfo) => {
  const event = clickInfo.event
  if (event.extendedProps?.source === 'batch' && event.extendedProps?.batchId) {
    router.push(`/batches/${event.extendedProps.batchId}`)
    return
  }
  selectedEvent.value = event
  eventTitle.value = event.title
  eventStartDate.value = event.startStr || ''
  eventEndDate.value = event.endStr || event.startStr || ''
  eventLevel.value = event.extendedProps?.calendar || DEFAULT_BATCH_COLOR
  openModal()
}

const handleAddOrUpdateEvent = () => {
  const calendarKey = eventLevel.value || DEFAULT_BATCH_COLOR
  if (selectedEvent.value) {
    // Update existing event
    events.value = events.value.map((event) =>
      event.id === selectedEvent.value.id
        ? {
            ...event,
            title: eventTitle.value,
            start: eventStartDate.value,
            end: eventEndDate.value,
            extendedProps: {
              ...event.extendedProps,
              calendar: calendarKey,
            },
          }
        : event,
    )
  } else {
    // Add new event
    const newEvent = {
      id: `manual-${Date.now().toString()}`,
      title: eventTitle.value,
      start: eventStartDate.value,
      end: eventEndDate.value,
      allDay: true,
      extendedProps: { calendar: calendarKey, source: 'manual' },
    }
    events.value.push(newEvent)
  }
  closeModal()
}
const handleDeleteEvent = () => {
  if (selectedEvent.value) {
    events.value = events.value.filter((event) => event.id !== selectedEvent.value.id)
    closeModal()
  }
}

const renderEventContent = (eventInfo) => {
  const colorKey = (eventInfo.event.extendedProps?.calendar || DEFAULT_BATCH_COLOR).toLowerCase()
  const colorClass = `fc-bg-${colorKey}`
  return {
    html: `
      <div class="event-fc-color flex fc-event-main ${colorClass} p-1 rounded-sm">
        <div class="fc-daygrid-event-dot"></div>
        <div class="fc-event-time">${eventInfo.timeText}</div>
        <div class="fc-event-title">${eventInfo.event.title}</div>
      </div>
    `,
  }
}

const calendarOptions = reactive({
  plugins: [dayGridPlugin, timeGridPlugin, interactionPlugin],
  initialView: 'dayGridMonth',
  headerToolbar: {
    left: 'prev,next addEventButton',
    center: 'title',
    right: 'dayGridMonth,timeGridWeek,timeGridDay',
  },
  events: events,
  selectable: true,
  select: handleDateSelect,
  eventClick: handleEventClick,
  eventContent: renderEventContent,
  customButtons: {
    addEventButton: {
      text: t('calendar.actions.addShort'),
      click: openModal,
    },
  },
})

watch(locale, () => {
  // update dynamic button text on locale change
  calendarOptions.customButtons.addEventButton.text = t('calendar.actions.addShort')
})
</script>
