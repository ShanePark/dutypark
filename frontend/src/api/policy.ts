import apiClient from './client'
import type { SupportedLocale } from '@/i18n/localeUtils'

export interface PolicyDto {
  policyType: 'TERMS' | 'PRIVACY' | 'AI_SCHEDULE_PARSING'
  version: string
  content: string
  effectiveDate: string
}

export interface CurrentPoliciesDto {
  terms: PolicyDto | null
  privacy: PolicyDto | null
}

export const policyApi = {
  getCurrentPolicies: async (locale: SupportedLocale): Promise<CurrentPoliciesDto> => {
    const response = await apiClient.get<CurrentPoliciesDto>('/policies/current', {
      params: { locale },
    })
    return response.data
  },

  getPolicy: async (type: 'TERMS' | 'PRIVACY', locale: SupportedLocale): Promise<PolicyDto> => {
    const response = await apiClient.get<PolicyDto>(`/policies/${type.toLowerCase()}`, {
      params: { locale },
    })
    return response.data
  }
}
