import apiClient from './client'
import type { PolicyDto } from './policy'
import type { SupportedLocale } from '@/i18n/localeUtils'

export interface AiScheduleParsingConsentDto {
  consented: boolean
  previouslyConsentedToCurrentPolicy: boolean
  currentPolicyVersion: string
  consentVersion: string | null
  needsRenewal: boolean
  consentedAt: string | null
  revokedAt: string | null
  policy: PolicyDto & { policyType: 'AI_SCHEDULE_PARSING' }
}

export const aiScheduleParsingConsentApi = {
  async getCurrent(locale: SupportedLocale): Promise<AiScheduleParsingConsentDto> {
    const response = await apiClient.get<AiScheduleParsingConsentDto>('/consents/ai-schedule-parsing', {
      params: { locale },
    })
    return response.data
  },

  async grant(policyVersion: string, locale: SupportedLocale): Promise<AiScheduleParsingConsentDto> {
    const response = await apiClient.put<AiScheduleParsingConsentDto>(
      '/consents/ai-schedule-parsing',
      { consented: true, policyVersion },
      { params: { locale } },
    )
    return response.data
  },

  async revoke(locale: SupportedLocale): Promise<AiScheduleParsingConsentDto> {
    const response = await apiClient.put<AiScheduleParsingConsentDto>(
      '/consents/ai-schedule-parsing',
      { consented: false },
      { params: { locale } },
    )
    return response.data
  },
}
