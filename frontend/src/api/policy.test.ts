import { beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('./client', () => ({
  default: { get: vi.fn() },
}))

import apiClient from './client'
import { policyApi } from './policy'

describe('policy API', () => {
  beforeEach(() => vi.clearAllMocks())

  it('requests the current policies in the given locale', async () => {
    const data = { terms: null, privacy: null }
    vi.mocked(apiClient.get).mockResolvedValue({ data })

    await expect(policyApi.getCurrentPolicies('en')).resolves.toBe(data)
    expect(apiClient.get).toHaveBeenCalledWith('/policies/current', {
      params: { locale: 'en' },
    })
  })

  it('requests a single policy in the given locale', async () => {
    const data = {
      policyType: 'PRIVACY' as const,
      version: '2026-08-13',
      content: '# Privacy',
      effectiveDate: '2026-08-13',
    }
    vi.mocked(apiClient.get).mockResolvedValue({ data })

    await expect(policyApi.getPolicy('PRIVACY', 'ko')).resolves.toBe(data)
    expect(apiClient.get).toHaveBeenCalledWith('/policies/privacy', {
      params: { locale: 'ko' },
    })
  })
})
