<script setup lang="ts">
import { ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { Loader2 } from '@lucide/vue'
import { teamApi } from '@/api/team'
import { useAuthStore } from '@/stores/auth'
import { useNotificationStore } from '@/stores/notification'
import { useSwal } from '@/composables/useSwal'
import { resolveApiErrorMessage } from '@/utils/resolveApiError'
import type { NotificationDto } from '@/types'

type Decision = 'accept' | 'reject'

const props = defineProps<{
  notification: NotificationDto
}>()

const emit = defineEmits<{
  resolved: [notificationId: string]
}>()

const { t } = useI18n()
const authStore = useAuthStore()
const notificationStore = useNotificationStore()
const { toastSuccess, showError } = useSwal()

const pending = ref<Decision | null>(null)

async function decide(decision: Decision) {
  if (pending.value) return
  pending.value = decision
  const id = props.notification.id
  try {
    if (decision === 'accept') {
      await teamApi.acceptInvitation(id)
      try {
        await authStore.checkAuth()
      } catch (error) {
        console.error('Failed to refresh member team after joining:', error)
      }
      notificationStore.triggerTeamRefresh()
      toastSuccess(t('team.invite.joined'))
    } else {
      await teamApi.rejectInvitation(id)
      toastSuccess(t('team.invite.rejected'))
    }
    emit('resolved', id)
    await notificationStore.removeResolvedNotification(id)
  } catch (error) {
    console.error(`Failed to ${decision} team invitation:`, error)
    showError(resolveApiErrorMessage(error, { fallbackKey: 'team.invite.failed' }, t))
  } finally {
    pending.value = null
  }
}
</script>

<template>
  <div class="mt-2 space-y-2">
    <p class="text-xs font-normal text-dp-text-muted whitespace-normal break-words break-keep">
      {{ t('team.invite.disclosure') }}
    </p>
    <div class="flex gap-2">
      <button
        type="button"
        class="inline-flex min-h-9 max-sm:min-h-10 max-sm:flex-1 items-center justify-center gap-1.5 rounded-lg bg-dp-accent px-3 text-sm font-semibold text-dp-text-on-dark transition-colors hover:bg-dp-accent-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring disabled:cursor-not-allowed disabled:opacity-50 cursor-pointer"
        :disabled="pending !== null"
        @click.stop="decide('accept')"
      >
        <Loader2 v-if="pending === 'accept'" class="h-4 w-4 animate-spin" />
        {{ t('team.invite.accept') }}
      </button>
      <button
        type="button"
        class="inline-flex min-h-9 max-sm:min-h-10 max-sm:flex-1 items-center justify-center gap-1.5 rounded-lg bg-dp-bg-tertiary px-3 text-sm font-medium text-dp-text-secondary hover-interactive focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring disabled:cursor-not-allowed disabled:opacity-50 cursor-pointer"
        :disabled="pending !== null"
        @click.stop="decide('reject')"
      >
        <Loader2 v-if="pending === 'reject'" class="h-4 w-4 animate-spin" />
        {{ t('team.invite.reject') }}
      </button>
    </div>
  </div>
</template>
