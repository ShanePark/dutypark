<script setup lang="ts">
import { ref, onMounted, computed, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { Bell, Trash2, CheckCheck } from '@lucide/vue'
import PageHeader from '@/components/common/PageHeader.vue'
import dayjs from 'dayjs'
import relativeTime from 'dayjs/plugin/relativeTime'
import 'dayjs/locale/ko'
import { notificationApi } from '@/api/notification'
import { useNotificationStore } from '@/stores/notification'
import { useNotificationNavigation } from '@/composables/useNotificationNavigation'
import { useSwal } from '@/composables/useSwal'
import type { NotificationDto, Page } from '@/types'
import NotificationAvatar from '@/components/common/NotificationAvatar.vue'
import LoadingState from '@/components/common/LoadingState.vue'
import ErrorState from '@/components/common/ErrorState.vue'
import TeamInviteActions from '@/components/team/TeamInviteActions.vue'
import { formatDisplayDateTime } from '@/utils/date'
import { formatNotificationMessage } from '@/utils/notificationFormatter'
import { parseNotificationTimestamp } from '@/utils/notificationTime'

dayjs.extend(relativeTime)

const notificationStore = useNotificationStore()
const { navigateToNotification } = useNotificationNavigation()
const { toastSuccess, toastError, confirmAction } = useSwal()
const route = useRoute()
const router = useRouter()
const { locale, t } = useI18n()

const notifications = ref<NotificationDto[]>([])
const isLoading = ref(false)
const loadFailed = ref(false)
const currentPage = ref(0)
const totalPages = ref(0)
const pageSize = 20

const hasMorePages = computed(() => currentPage.value < totalPages.value - 1)
const canMarkAllAsRead = computed(() =>
  notificationStore.unreadCount > 0 || notifications.value.some(n => !n.isRead),
)
// Deleting read notifications keeps pending team invitations, which exist only as their notification.
function isDeletedWithRead(notification: NotificationDto) {
  return notification.isRead && notification.type !== 'TEAM_INVITE_RECEIVED'
}
const canDeleteRead = computed(() => notifications.value.some(isDeletedWithRead))
const dayjsLocale = computed(() => {
  if (locale.value.startsWith('en')) return 'en'
  return 'ko'
})

const getPushId = () => {
  const pushId = route.query.pushId
  if (Array.isArray(pushId)) {
    return pushId[0] ?? null
  }
  return typeof pushId === 'string' ? pushId : null
}

const clearPushQuery = async () => {
  if (!route.query.pushId) return
  const nextQuery = { ...route.query }
  delete nextQuery.pushId
  await router.replace({ query: nextQuery })
}

const handlePushRedirect = async (): Promise<boolean> => {
  const pushId = getPushId()
  if (!pushId) return false

  try {
    const notification = await notificationApi.markAsRead(pushId)
    notificationStore.fetchUnreadCount()
    const existing = notifications.value.find(item => item.id === notification.id)
    if (existing) {
      existing.isRead = true
    }
    await clearPushQuery()

    const navigated = await navigateToNotification(notification, {
      onScheduleError: () => {
        toastError(t('notifications.messages.scheduleLoadFailed'))
      }
    })
    return navigated
  } catch (error) {
    console.error('Failed to handle push notification:', error)
    toastError(t('notifications.messages.pushOpenFailed'))
    await clearPushQuery()
    return false
  }
}

async function loadNotifications(page: number = 0) {
  isLoading.value = true
  loadFailed.value = false
  try {
    const response: Page<NotificationDto> = await notificationApi.getNotifications(page, pageSize)
    if (page === 0) {
      notifications.value = response.content
    } else {
      notifications.value = [...notifications.value, ...response.content]
    }
    currentPage.value = response.number
    totalPages.value = response.totalPages
  } catch (error) {
    console.error('Failed to load notifications:', error)
    if (notifications.value.length === 0) {
      loadFailed.value = true
    } else {
      toastError(t('notifications.messages.loadFailed'))
    }
  } finally {
    isLoading.value = false
  }
}

async function loadMore() {
  if (hasMorePages.value && !isLoading.value) {
    await loadNotifications(currentPage.value + 1)
  }
}

function formatTimeAgo(dateString: string): string {
  return dayjs(parseNotificationTimestamp(dateString)).locale(dayjsLocale.value).fromNow()
}

function formatDate(dateString: string): string {
  return formatDisplayDateTime(parseNotificationTimestamp(dateString), dayjsLocale.value)
}

function getNotificationMessage(notification: NotificationDto): string {
  return formatNotificationMessage(notification, t)
}

async function handleNotificationClick(notification: NotificationDto) {
  if (!notification.isRead) {
    try {
      await notificationApi.markAsRead(notification.id)
      notification.isRead = true
      notificationStore.fetchUnreadCount()
    } catch {
      // Continue with navigation
    }
  }

  await navigateToNotification(notification, {
    onScheduleError: () => {
      toastError(t('notifications.messages.scheduleLoadFailed'))
    }
  })
}

async function handleDeleteNotification(notification: NotificationDto, event: Event) {
  event.stopPropagation()

  const confirmed = await confirmAction({
    title: 'notifications.list.deleteConfirmTitle',
    message: 'notifications.list.deleteConfirmMessage',
    params: { message: getNotificationMessage(notification) },
    confirmLabel: 'common.actions.delete',
    destructive: true,
  })
  if (!confirmed) return

  try {
    await notificationApi.deleteNotification(notification.id)
    notifications.value = notifications.value.filter(n => n.id !== notification.id)
    toastSuccess(t('notifications.messages.deleteSuccess'))
    notificationStore.fetchUnreadCount()
  } catch {
    toastError(t('notifications.messages.deleteFailed'))
  }
}

function handleInvitationResolved(id: string) {
  notifications.value = notifications.value.filter(n => n.id !== id)
}

async function handleDeleteAllRead() {
  if (!canDeleteRead.value) return
  const readNotifications = notifications.value.filter(isDeletedWithRead)

  const confirmed = await confirmAction({
    title: 'notifications.list.deleteAllReadTitle',
    message: 'notifications.list.deleteAllReadConfirm',
    params: { count: readNotifications.length },
    confirmLabel: 'common.actions.delete',
    destructive: true,
  })
  if (!confirmed) return

  try {
    const result = await notificationApi.deleteAllRead()
    notifications.value = notifications.value.filter(n => !isDeletedWithRead(n))
    toastSuccess(t('notifications.messages.deleteAllReadSuccess', { count: result.count }))
  } catch {
    toastError(t('notifications.messages.deleteFailed'))
  }
}

async function handleMarkAllAsRead() {
  if (!canMarkAllAsRead.value) return

  try {
    await notificationApi.markAllAsRead()
    notifications.value.forEach(n => (n.isRead = true))
    notificationStore.fetchUnreadCount()
    toastSuccess(t('notifications.messages.markAllAsReadSuccess'))
  } catch {
    toastError(t('notifications.messages.markAllAsReadFailed'))
  }
}

onMounted(async () => {
  const navigated = await handlePushRedirect()
  if (!navigated) {
    loadNotifications()
  }
})

watch(
  () => route.query.pushId,
  async (pushId, previousPushId) => {
    if (!pushId || pushId === previousPushId) return
    const navigated = await handlePushRedirect()
    if (!navigated && notifications.value.length === 0) {
      loadNotifications()
    }
  }
)
</script>

<template>
  <div class="notification-list-view max-w-2xl mx-auto px-4 py-6">
    <PageHeader :title="t('header.menu.notifications')" :icon="Bell" show-back back-fallback="/more">
      <button
        type="button"
        class="notification-action-btn m-hidden cursor-pointer flex items-center gap-1.5 text-xs sm:text-sm px-2.5 sm:px-3 py-2 rounded-lg transition-all duration-150 min-h-[44px]"
        :disabled="!canMarkAllAsRead"
        @click="handleMarkAllAsRead"
      >
        <CheckCheck class="w-4 h-4" />
        <span class="sm:hidden">{{ t('notifications.list.markAllAsReadShort') }}</span>
        <span class="hidden sm:inline">{{ t('notifications.list.markAllAsRead') }}</span>
      </button>
      <button
        type="button"
        class="notification-delete-btn m-hidden cursor-pointer flex items-center gap-1.5 text-xs sm:text-sm px-2.5 sm:px-3 py-2 rounded-lg transition-all duration-150 min-h-[44px]"
        :disabled="!canDeleteRead"
        @click="handleDeleteAllRead"
      >
        <Trash2 class="w-4 h-4" />
        <span class="sm:hidden">{{ t('notifications.list.deleteReadShort') }}</span>
        <span class="hidden sm:inline">{{ t('notifications.list.deleteRead') }}</span>
      </button>
    </PageHeader>

    <p class="notification-retention-notice m-hidden text-xs mb-4">
      {{ t('notifications.list.retentionNotice') }}
    </p>

    <div class="notification-phone-actions m-only">
      <p class="notification-retention-notice notification-phone-actions__notice">
        {{ t('notifications.list.retentionNotice') }}
      </p>
      <button
        type="button"
        class="notification-action-btn notification-phone-actions__btn"
        :disabled="!canMarkAllAsRead"
        @click="handleMarkAllAsRead"
      >
        {{ t('notifications.list.markAllAsReadShort') }}
      </button>
      <button
        type="button"
        class="notification-delete-btn notification-phone-actions__btn"
        :disabled="!canDeleteRead"
        @click="handleDeleteAllRead"
      >
        {{ t('notifications.list.deleteReadShort') }}
      </button>
    </div>

    <div class="notification-list-container card">
      <LoadingState v-if="isLoading && notifications.length === 0" size="section" />

      <ErrorState
        v-else-if="loadFailed"
        size="section"
        :message="t('notifications.messages.loadFailed')"
        @retry="loadNotifications()"
      />

      <div v-else-if="notifications.length === 0" class="p-12 text-center">
        <Bell class="w-12 h-12 mx-auto mb-4 notification-empty-icon" />
        <p class="notification-empty-text text-sm">{{ t('notifications.common.empty') }}</p>
      </div>

      <template v-else>
        <div
          v-for="notification in notifications"
          :key="notification.id"
          class="notification-list-item w-full flex items-start gap-3 px-4 py-4 text-left transition-all duration-150"
          :class="{ 'notification-unread': !notification.isRead }"
        >
          <div class="notification-avatar-wrap relative flex-shrink-0">
            <NotificationAvatar
              :notification="notification"
              size="md"
            />
            <span
              v-if="!notification.isRead"
              class="notification-unread-dot absolute -top-0.5 -right-0.5 w-3 h-3 max-sm:w-2.5 max-sm:h-2.5 rounded-full"
            />
          </div>
          <div class="flex-1 min-w-0">
            <!-- Its ::after stretches over the whole row, so the row stays clickable while the
                 delete and invitation buttons remain siblings instead of nested buttons. -->
            <button
              type="button"
              class="notification-item-button cursor-pointer block w-full text-left"
              @click="handleNotificationClick(notification)"
            >
              <span class="notification-list-item-title pr-9 text-sm font-medium"
                :class="notification.type === 'SCHEDULE_UPDATED' ? 'block whitespace-normal break-words break-keep' : 'line-clamp-2 max-sm:line-clamp-3 max-sm:break-words max-sm:break-keep'">
                <template v-if="notification.type === 'SCHEDULE_UPDATED'">
                  <span
                    v-for="(line, index) in getNotificationMessage(notification).split('\n')"
                    :key="index"
                    class="block"
                    :class="index > 0 ? 'mt-1 font-normal text-dp-text-secondary' : ''"
                  >{{ line }}</span>
                </template>
                <template v-else>{{ getNotificationMessage(notification) }}</template>
              </span>
              <span class="flex min-w-0 items-center justify-between gap-2 mt-1.5">
                <span class="notification-list-item-time min-w-0 truncate text-xs">
                  {{ formatTimeAgo(notification.createdAt) }}
                </span>
                <span class="notification-list-item-date flex-shrink-0 whitespace-nowrap text-right text-xs tabular-nums">
                  {{ formatDate(notification.createdAt) }}
                </span>
              </span>
            </button>
            <button
              type="button"
              class="notification-delete-icon-btn absolute top-4 right-4 z-10 cursor-pointer p-1.5 rounded-full transition-all duration-150"
              @click="handleDeleteNotification(notification, $event)"
              :aria-label="t('common.actions.delete')"
            >
              <Trash2 class="w-4 h-4" />
            </button>
            <TeamInviteActions
              v-if="notification.type === 'TEAM_INVITE_RECEIVED'"
              class="relative z-10"
              :notification="notification"
              @resolved="handleInvitationResolved"
            />
          </div>
        </div>

        <div v-if="hasMorePages" class="p-4 text-center border-t notification-list-footer">
          <button
            type="button"
            class="notification-load-more-btn cursor-pointer px-6 py-2.5 rounded-lg text-sm font-medium transition-all duration-150 min-h-[44px]"
            :disabled="isLoading"
            @click="loadMore"
          >
            {{ isLoading ? t('notifications.common.loading') : t('notifications.list.loadMore') }}
          </button>
        </div>
      </template>
    </div>
  </div>
</template>

<style scoped>
.notification-retention-notice {
  color: var(--dp-text-muted);
}

.notification-action-btn {
  color: var(--dp-text-secondary);
  background-color: var(--dp-bg-tertiary);
}

.notification-action-btn:hover:not(:disabled) {
  color: var(--dp-text-primary);
  background-color: var(--dp-bg-hover);
}

.notification-delete-btn {
  color: var(--dp-text-muted);
  background-color: var(--dp-bg-tertiary);
}

.notification-delete-btn:hover:not(:disabled) {
  color: var(--dp-danger-hover);
  background-color: var(--dp-danger-bg);
}

.notification-action-btn:disabled,
.notification-delete-btn:disabled {
  opacity: 0.5;
  cursor: not-allowed;
}

@media (max-width: 639px) {
  .notification-phone-actions {
    display: flex;
    align-items: center;
    gap: 0.5rem;
    margin-bottom: 0.75rem;
  }

  .notification-phone-actions__notice {
    flex: 1 1 auto;
    min-width: 0;
    margin: 0;
    font-size: 0.75rem;
    line-height: 1.35;
  }

  .notification-phone-actions__btn {
    flex: none;
    min-height: 44px;
    padding: 0 0.75rem;
    border-radius: 0.5rem;
    font-size: 0.75rem;
    font-weight: 500;
    white-space: nowrap;
    cursor: pointer;
  }
}

.notification-list-container {
  overflow: hidden;
}

.notification-empty-icon {
  color: var(--dp-text-muted);
  opacity: 0.5;
}

.notification-empty-text {
  color: var(--dp-text-muted);
}

.notification-list-item {
  position: relative;
  border-bottom: 1px solid var(--dp-border-primary);
}

.notification-list-item:last-child {
  border-bottom: none;
}

.notification-list-item:hover {
  background-color: var(--dp-bg-hover);
}

.notification-unread {
  background-color: color-mix(in srgb, var(--dp-accent-bg) 45%, var(--dp-bg-card));
  box-shadow: inset 4px 0 0 var(--dp-accent);
}

.notification-unread:hover {
  background-color: color-mix(in srgb, var(--dp-accent-bg-hover) 48%, var(--dp-bg-hover));
}

.notification-unread .notification-list-item-title {
  color: var(--dp-text-primary);
  font-weight: 700;
}

.notification-list-item-title {
  color: var(--dp-text-secondary);
}

.notification-list-item-time,
.notification-list-item-date {
  color: var(--dp-text-secondary);
}

.notification-unread-dot {
  background-color: var(--dp-accent);
  border: 2px solid var(--dp-bg-card);
}

.notification-delete-icon-btn {
  color: var(--dp-text-muted);
  opacity: 0;
}

.notification-list-item:hover .notification-delete-icon-btn,
.notification-delete-icon-btn:focus-visible {
  opacity: 1;
}

@media (hover: none), (pointer: coarse) {
  .notification-delete-icon-btn {
    opacity: 1;
    width: 44px;
    height: 44px;
    top: 4px;
    right: 8px;
    display: grid;
    place-items: center;
  }

  .notification-list-item-title {
    min-height: 26px;
    padding-right: 40px;
  }
}

.notification-item-button::after {
  content: '';
  position: absolute;
  inset: 0;
}

.notification-item-button:focus-visible {
  outline: none;
}

.notification-item-button:focus-visible::after {
  outline: 2px solid var(--dp-accent);
  outline-offset: -2px;
}

.notification-delete-icon-btn:hover {
  color: var(--dp-danger-hover);
  background-color: var(--dp-danger-bg);
}

.notification-list-footer {
  border-color: var(--dp-border-primary);
}

.notification-load-more-btn {
  color: var(--dp-text-secondary);
  background-color: var(--dp-bg-tertiary);
}

.notification-load-more-btn:hover:not(:disabled) {
  color: var(--dp-text-primary);
  background-color: var(--dp-bg-hover);
}

.notification-load-more-btn:disabled {
  opacity: 0.5;
  cursor: not-allowed;
}
</style>
