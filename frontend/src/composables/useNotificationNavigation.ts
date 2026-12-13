import { useRouter } from 'vue-router'
import { scheduleApi } from '@/api/schedule'
import { useAuthStore } from '@/stores/auth'
import type { NotificationDto, NotificationReferenceType } from '@/types'

export function useNotificationNavigation() {
  const router = useRouter()
  const authStore = useAuthStore()

  function getNavigationPath(notification: NotificationDto): string | null {
    const { referenceType, referenceId } = notification

    if (!referenceType) return null

    // SCHEDULE type is handled separately in navigateToNotification
    if (referenceType === 'SCHEDULE') return null

    const typeRoutes: Record<NotificationReferenceType, string | null> = {
      FRIEND_REQUEST: '/friends',
      SCHEDULE: null,
      TODO: '/todo',
      MEMBER: referenceId ? `/duty/${referenceId}` : null,
      INQUIRY: '/support?tab=history',
      REPORT: '/support?tab=reports',
      PROFILE: '/member',
      // Invitations are answered inline from the notification itself.
      TEAM: null,
    }

    return typeRoutes[referenceType] || null
  }

  async function navigateToNotification(
    notification: NotificationDto,
    options?: {
      onScheduleError?: (error: unknown) => void
      onSamePage?: () => void
    }
  ): Promise<boolean> {
    // Handle SCHEDULE type - fetch schedule info and navigate to own calendar with date params
    if (notification.referenceType === 'SCHEDULE' && notification.referenceId) {
      try {
        const scheduleInfo = await scheduleApi.getScheduleById(notification.referenceId)
        const date = new Date(scheduleInfo.startDateTime)
        const year = date.getFullYear()
        const month = date.getMonth() + 1
        const day = date.getDate()

        // Check if already on the duty calendar page
        const currentPath = router.currentRoute.value.path
        const isOnDutyPage = currentPath === `/duty/${authStore.user?.id}`
        const userId = authStore.user?.id

        if (isOnDutyPage) {
          // Already on duty page - dispatch custom event to navigate to date
          window.dispatchEvent(new CustomEvent('duty-go-to-date', {
            detail: { year, month, day }
          }))
        } else if (userId) {
          // Store pending highlight date and navigate
          sessionStorage.setItem('dutyHighlightDate', JSON.stringify({ year, month, day }))
          router.push(`/duty/${userId}`)
        }
        return true
      } catch (error) {
        console.error('Failed to fetch schedule info:', error)
        options?.onScheduleError?.(error)
        return false
      }
    }

    const path = getNavigationPath(notification)
    if (path) {
      // Check if already on the same page
      if (router.currentRoute.value.path === path) {
        options?.onSamePage?.()
      } else {
        router.push(path)
      }
      return true
    }

    return false
  }

  return {
    getNavigationPath,
    navigateToNotification,
  }
}
