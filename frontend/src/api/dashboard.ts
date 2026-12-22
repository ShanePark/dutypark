import apiClient from './client'
import type { DashboardMyDetail, DashboardFriendInfo } from '@/types'

export const dashboardApi = {
  getMyDashboard: async (): Promise<DashboardMyDetail> => {
    const response = await apiClient.get<DashboardMyDetail>('/dashboard/my')
    return response.data
  },

  getFriendsDashboard: async (): Promise<DashboardFriendInfo> => {
    const response = await apiClient.get<DashboardFriendInfo>('/dashboard/friends')
    return response.data
  },
}
