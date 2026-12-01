import { attachmentValidation } from '@/api/attachment'
import { resolveApiCodeMessage } from '@/utils/resolveApiError'

type FileUploaderTranslate = (key: string, params?: Record<string, unknown>) => string

type FileUploaderErrorBody = {
  code?: unknown
  errorCode?: unknown
  details?: unknown
  errorDetails?: unknown
}

type FileUploaderErrorResponse = {
  status?: number
  body?: FileUploaderErrorBody
}

// @uppy/xhr-upload passes the raw XMLHttpRequest to `upload-error`, which has no `body`.
type FileUploaderXhrResponse = {
  status?: number
  response?: unknown
}

function readXhrBody(response: unknown): FileUploaderErrorBody | undefined {
  // Read `response` rather than `responseText`, which throws when responseType is 'json'.
  if (typeof response === 'string') {
    try {
      const parsed: unknown = JSON.parse(response)
      return parsed !== null && typeof parsed === 'object' ? parsed as FileUploaderErrorBody : undefined
    } catch {
      return undefined
    }
  }
  return response !== null && typeof response === 'object' ? response as FileUploaderErrorBody : undefined
}

function toErrorResponse(
  response: FileUploaderErrorResponse | FileUploaderXhrResponse | null | undefined,
): FileUploaderErrorResponse | undefined {
  if (!response) return undefined
  if ('body' in response) return response
  if ('response' in response) return { status: response.status, body: readXhrBody(response.response) }
  return { status: response.status }
}

export function resolveFileUploaderErrorMessage(
  fileName: string | undefined,
  rawResponse: FileUploaderErrorResponse | FileUploaderXhrResponse | null | undefined,
  t: FileUploaderTranslate,
): string {
  const response = toErrorResponse(rawResponse)

  if (response?.status === 413) {
    return attachmentValidation.tooLargeMessage(fileName)
  }

  if (response?.status === 400 && response.body?.code === 'attachment.extension.blocked') {
    return attachmentValidation.blockedExtensionMessage(fileName)
  }

  return resolveApiCodeMessage(
    response?.body,
    { fallbackKey: 'fileUploader.uploadFailed' },
    t,
  )
}
