let fallbackSequence = 0

function uuidFromBytes(bytes: Uint8Array) {
  bytes[6] = (bytes[6] & 0x0f) | 0x40
  bytes[8] = (bytes[8] & 0x3f) | 0x80
  const hex = Array.from(bytes, (value) => value.toString(16).padStart(2, '0')).join('')
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`
}

export function createRequestKey() {
  const cryptoObject = globalThis.crypto as Crypto | undefined

  if (typeof cryptoObject?.randomUUID === 'function') {
    try {
      return cryptoObject.randomUUID()
    } catch {
      // Continue to browser-compatible fallbacks.
    }
  }

  if (typeof cryptoObject?.getRandomValues === 'function') {
    try {
      return uuidFromBytes(cryptoObject.getRandomValues(new Uint8Array(16)))
    } catch {
      // Continue to the non-cryptographic uniqueness fallback.
    }
  }

  fallbackSequence = (fallbackSequence + 1) % Number.MAX_SAFE_INTEGER
  return `request-${Date.now().toString(36)}-${fallbackSequence.toString(36)}-${Math.random().toString(36).slice(2, 12)}`
}
