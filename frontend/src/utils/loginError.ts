import { AxiosError } from 'axios'
import { extractApiError, resolveApiErrorMessage } from './resolveApiError'

type LoginErrorTranslate = (key: string, params?: Record<string, unknown>) => string

type ResolveLoginErrorOptions = {
  genericKey?: string
}

/** Distinguishes "the server never answered" from "the server rejected the login". */
function isUnreachable(error: unknown): boolean {
  return error instanceof AxiosError && !error.response
}

function httpStatus(error: unknown): number | null {
  if (error instanceof AxiosError && error.response) {
    return error.response.status
  }

  const apiError = extractApiError(error)
  return typeof apiError?.status === 'number' ? apiError.status : null
}

/** An unclassified response shows its status code, the only thing the user can report. */
export function resolveLoginErrorMessage(
  error: unknown,
  t: LoginErrorTranslate,
  options: ResolveLoginErrorOptions = {},
): string {
  if (isUnreachable(error)) {
    return String(t('auth.login.error.network'))
  }

  const status = httpStatus(error)
  if (status !== null && status >= 500) {
    return String(t('auth.login.error.server', { status }))
  }

  const fallbackMessage = status === null
    ? String(t(options.genericKey ?? 'auth.login.error.generic'))
    : String(t('auth.login.error.unknown', { status }))

  return resolveApiErrorMessage(error, { fallbackMessage }, t)
}
