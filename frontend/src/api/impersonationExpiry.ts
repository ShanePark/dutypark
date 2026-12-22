const STORAGE_KEY = 'dp-impersonation-expires'

export function loadImpersonationExpiresAt(): number | null {
  try {
    const cached = localStorage.getItem(STORAGE_KEY)
    return cached ? parseInt(cached, 10) : null
  } catch {
    return null
  }
}

export function saveImpersonationExpiresAt(expiresAt: number | null) {
  if (expiresAt === null) {
    localStorage.removeItem(STORAGE_KEY)
    return
  }
  localStorage.setItem(STORAGE_KEY, expiresAt.toString())
}

/** All windows share the session cookies, but only the one that switched has it in its own state. */
export function isImpersonatedInAnyWindow(): boolean {
  const expiresAt = loadImpersonationExpiresAt()
  return expiresAt !== null && Date.now() < expiresAt
}
