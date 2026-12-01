import { describe, expect, it } from 'vitest'
import { shouldRetryAttachmentUpload } from './fileUploaderRetry'

describe('shouldRetryAttachmentUpload', () => {
  it.each([0, 408, 429, 500, 502, 503, 504])('retries status %i, which a retry can resolve', (status) => {
    expect(shouldRetryAttachmentUpload({ status })).toBe(true)
  })

  it.each([400, 401, 403, 404, 409, 413, 415, 422])('does not retry definitive client error %i', (status) => {
    expect(shouldRetryAttachmentUpload({ status })).toBe(false)
  })
})
