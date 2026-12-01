import { describe, expect, it, vi } from 'vitest'

vi.mock('@/i18n', () => ({
  translateGlobal: (key: string, params?: Record<string, unknown>) =>
    params ? `${key} ${JSON.stringify(params)}` : key,
}))

const { attachmentValidation, validateFile } = await import('./attachment')

function fileOfSize(size: number, name = 'scan.pdf'): File {
  return { name, size, type: 'application/pdf' } as File
}

describe('attachment upload limit', () => {
  // The proxy accepts request bodies up to 10 MiB; the file limit keeps 64 KiB for the multipart envelope.
  const limitBytes = 10 * 1024 * 1024 - 64 * 1024

  it('matches the server limit and advertises 10MB', () => {
    expect(attachmentValidation.maxFileSizeBytes).toBe(limitBytes)
    expect(attachmentValidation.maxFileSizeLabel).toBe('10MB')
  })

  it('accepts a file at the limit', () => {
    expect(validateFile(fileOfSize(limitBytes))).toEqual({ valid: true })
  })

  it('rejects a file over the limit with the 10MB message', () => {
    expect(validateFile(fileOfSize(limitBytes + 1))).toEqual({
      valid: false,
      message: 'attachmentValidation.tooLargeFile {"filename":"scan.pdf","size":"10MB"}',
    })
  })
})
