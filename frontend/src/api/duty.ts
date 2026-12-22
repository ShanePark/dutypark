import apiClient from './client'
import type {
  DutyCalendarDay,
  OtherDutyResponse,
  TeamDto,
  HolidayDto,
  DutyBatchResult,
  TeamDay,
  MyDutyPatternDto,
  DutyPatternUpdateDto,
} from '@/types'

export const dutyApi = {
  getDuties: async (
    memberId: number,
    year: number,
    month: number
  ): Promise<DutyCalendarDay[]> => {
    const response = await apiClient.get<DutyCalendarDay[]>('/duty', {
      params: { memberId, year, month },
    })
    return response.data
  },

  getOtherDuties: async (
    memberIds: number[],
    year: number,
    month: number
  ): Promise<OtherDutyResponse[]> => {
    const response = await apiClient.get<OtherDutyResponse[]>('/duty/others', {
      params: {
        memberIds: memberIds.join(','),
        year,
        month,
      },
    })
    return response.data
  },

  updateDuty: async (
    memberId: number,
    year: number,
    month: number,
    day: number,
    dutyTypeId: number | null
  ): Promise<boolean> => {
    const response = await apiClient.put<boolean>('/duty/change', {
      memberId,
      year,
      month,
      day,
      dutyTypeId,
    })
    return response.data
  },

  getMyPattern: async (): Promise<MyDutyPatternDto> => {
    const response = await apiClient.get<MyDutyPatternDto>('/duty/pattern/me')
    return response.data
  },

  updateMyPattern: async (dto: DutyPatternUpdateDto): Promise<MyDutyPatternDto> => {
    const response = await apiClient.put<MyDutyPatternDto>('/duty/pattern/me', dto)
    return response.data
  },

  deleteMyPattern: async (): Promise<void> => {
    await apiClient.delete('/duty/pattern/me')
  },

  getTeam: async (teamId: number): Promise<TeamDto> => {
    const response = await apiClient.get<TeamDto>(`/teams/${teamId}`)
    return response.data
  },

  /** The 42 days of the calendar view: the month plus the adjacent days that fill the grid. */
  getCalendar: async (year: number, month: number): Promise<TeamDay[]> => {
    const response = await apiClient.get<TeamDay[]>('/calendar', {
      params: { year, month },
    })
    return response.data
  },

  canManage: async (memberId: number): Promise<boolean> => {
    const response = await apiClient.get<boolean>(`/members/${memberId}/canManage`)
    return response.data
  },

  /** One list per day, in the same order as getCalendar. */
  getHolidays: async (year: number, month: number): Promise<HolidayDto[][]> => {
    const response = await apiClient.get<HolidayDto[][]>('/holidays', {
      params: { year, month },
    })
    return response.data
  },

  uploadDutyBatch: async (
    memberId: number,
    year: number,
    month: number,
    file: File
  ): Promise<DutyBatchResult> => {
    const formData = new FormData()
    formData.append('memberId', memberId.toString())
    formData.append('year', year.toString())
    formData.append('month', month.toString())
    formData.append('file', file)

    const response = await apiClient.post<DutyBatchResult>('/duty_batch', formData, {
      headers: {
        'Content-Type': 'multipart/form-data',
      },
    })
    return response.data
  },
}
