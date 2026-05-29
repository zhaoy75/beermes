const JST_TIME_ZONE = 'Asia/Tokyo'
const JST_OFFSET_MINUTES = 9 * 60
const DATE_ONLY_RE = /^(\d{4})-(\d{2})-(\d{2})$/
const DATE_TIME_RE = /^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2}))?$/

type JstDateParts = {
  year: number
  month: number
  day: number
  hour: number
  minute: number
}

function pad2(value: number) {
  return String(value).padStart(2, '0')
}

function isValidDateParts(year: number, month: number, day: number) {
  if (!Number.isInteger(year) || !Number.isInteger(month) || !Number.isInteger(day)) return false
  if (month < 1 || month > 12 || day < 1 || day > 31) return false
  const date = new Date(Date.UTC(year, month - 1, day))
  return date.getUTCFullYear() === year
    && date.getUTCMonth() === month - 1
    && date.getUTCDate() === day
}

function parseJstInputParts(value: unknown): JstDateParts | null {
  const text = String(value ?? '').trim()
  if (!text) return null
  const match = text.match(DATE_TIME_RE)
  if (!match) return null
  const year = Number(match[1])
  const month = Number(match[2])
  const day = Number(match[3])
  const hour = match[4] == null ? 0 : Number(match[4])
  const minute = match[5] == null ? 0 : Number(match[5])
  if (!isValidDateParts(year, month, day)) return null
  if (!Number.isInteger(hour) || hour < 0 || hour > 23) return null
  if (!Number.isInteger(minute) || minute < 0 || minute > 59) return null
  return { year, month, day, hour, minute }
}

function dateFromJstParts(parts: JstDateParts) {
  return new Date(Date.UTC(
    parts.year,
    parts.month - 1,
    parts.day,
    parts.hour,
    parts.minute - JST_OFFSET_MINUTES,
  ))
}

function parseInstant(value: unknown) {
  if (value instanceof Date) return Number.isNaN(value.getTime()) ? null : value
  const text = String(value ?? '').trim()
  if (!text) return null
  const jstParts = parseJstInputParts(text)
  if (jstParts) return dateFromJstParts(jstParts)
  const parsed = new Date(text)
  return Number.isNaN(parsed.getTime()) ? null : parsed
}

function jstPartsFromInstant(value: unknown): JstDateParts | null {
  const date = parseInstant(value)
  if (!date) return null
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone: JST_TIME_ZONE,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(date)
  const lookup = new Map(parts.map((part) => [part.type, part.value]))
  const year = Number(lookup.get('year'))
  const month = Number(lookup.get('month'))
  const day = Number(lookup.get('day'))
  const hour = Number(lookup.get('hour'))
  const minute = Number(lookup.get('minute'))
  if (!isValidDateParts(year, month, day)) return null
  if (!Number.isInteger(hour) || !Number.isInteger(minute)) return null
  return { year, month, day, hour, minute }
}

function formatDateParts(parts: Pick<JstDateParts, 'year' | 'month' | 'day'>) {
  return `${parts.year}-${pad2(parts.month)}-${pad2(parts.day)}`
}

function nextDateOnly(value: unknown) {
  const parts = parseJstInputParts(value)
  if (!parts) return ''
  const date = new Date(Date.UTC(parts.year, parts.month - 1, parts.day))
  date.setUTCDate(date.getUTCDate() + 1)
  return `${date.getUTCFullYear()}-${pad2(date.getUTCMonth() + 1)}-${pad2(date.getUTCDate())}`
}

export function normalizeJstDateOnly(value: unknown) {
  const text = String(value ?? '').trim()
  const direct = text.match(DATE_ONLY_RE)
  if (direct) {
    const year = Number(direct[1])
    const month = Number(direct[2])
    const day = Number(direct[3])
    return isValidDateParts(year, month, day) ? `${direct[1]}-${direct[2]}-${direct[3]}` : ''
  }
  const parts = jstPartsFromInstant(value)
  return parts ? formatDateParts(parts) : ''
}

export function formatJstDate(value: unknown, fallback = '—') {
  return normalizeJstDateOnly(value) || fallback
}

export function formatJstDateTimeInput(value: unknown) {
  const parts = jstPartsFromInstant(value)
  if (!parts) return ''
  return `${formatDateParts(parts)}T${pad2(parts.hour)}:${pad2(parts.minute)}`
}

export function formatJstDateTime(value: unknown, fallback = '—') {
  const inputValue = formatJstDateTimeInput(value)
  return inputValue ? inputValue.replace('T', ' ') : fallback
}

export function jstNowDateTimeInput() {
  return formatJstDateTimeInput(new Date())
}

export function parseJstDateTimeInputToIso(value: unknown) {
  const parts = parseJstInputParts(value)
  if (!parts) return null
  return dateFromJstParts(parts).toISOString()
}

export function jstDateRangeToIsoBounds(dateFrom: unknown, dateTo: unknown) {
  const start = normalizeJstDateOnly(dateFrom)
  const endSource = normalizeJstDateOnly(dateTo)
  const endNext = endSource ? nextDateOnly(endSource) : ''
  return {
    startIso: start ? parseJstDateTimeInputToIso(start) : null,
    endExclusiveIso: endNext ? parseJstDateTimeInputToIso(endNext) : null,
  }
}
