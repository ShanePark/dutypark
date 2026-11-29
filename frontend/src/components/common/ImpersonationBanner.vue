<script setup lang="ts">
import { ref, computed, onMounted, onUnmounted } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { useAuthStore } from '@/stores/auth'
import { useSwal } from '@/composables/useSwal'
import { ArrowLeftCircle, AlertTriangle, Loader2, Clock } from '@lucide/vue'
import { buildLoginPath } from '@/utils/redirect'

const authStore = useAuthStore()
const route = useRoute()
const router = useRouter()
const { t } = useI18n()
const { confirmAction, showError, showInfo } = useSwal()

const restoring = ref(false)
const now = ref(Date.now())
let timerInterval: ReturnType<typeof setInterval> | null = null

const remainingSeconds = computed(() => {
  if (!authStore.impersonationExpiresAt) return null
  const remaining = Math.max(0, Math.floor((authStore.impersonationExpiresAt - now.value) / 1000))
  return remaining
})

const remainingTimeText = computed(() => {
  if (remainingSeconds.value === null) return null
  const minutes = Math.floor(remainingSeconds.value / 60)
  const seconds = remainingSeconds.value % 60
  return `${minutes}:${seconds.toString().padStart(2, '0')}`
})

const isExpiringSoon = computed(() => {
  return remainingSeconds.value !== null && remainingSeconds.value <= 60
})

onMounted(() => {
  timerInterval = setInterval(() => {
    now.value = Date.now()
    if (remainingSeconds.value !== null && remainingSeconds.value <= 0 && !restoring.value) {
      handleAutoRestore()
    }
  }, 1000)
})

onUnmounted(() => {
  if (timerInterval) {
    clearInterval(timerInterval)
    timerInterval = null
  }
})

async function handleAutoRestore() {
  if (restoring.value) return
  restoring.value = true

  // Stop the timer to prevent repeated calls
  if (timerInterval) {
    clearInterval(timerInterval)
    timerInterval = null
  }

  try {
    await authStore.restore()
    showInfo(t('impersonation.messages.sessionExpiredRestore'))
    window.location.replace('/')
  } catch (error) {
    console.error('Failed to auto-restore account:', error)
    // Clear auth state and redirect to login on failure
    authStore.clearAuth()
    showError(t('impersonation.messages.sessionExpiredLogin'))
    window.location.replace(buildLoginPath(route.fullPath))
  }
}

async function handleRestore() {
  const confirmed = await confirmAction({
    title: 'impersonation.messages.restoreConfirmTitle',
    confirmLabel: 'impersonation.messages.restoreConfirmAction',
  })

  if (!confirmed) return

  restoring.value = true
  try {
    await authStore.restore()
    window.location.replace(router.resolve('/').href)
  } catch (error) {
    console.error('Failed to restore account:', error)
    showError(t('impersonation.messages.restoreFailed'))
  } finally {
    restoring.value = false
  }
}
</script>

<template>
  <div
    class="impersonation-banner flex items-center justify-between px-4 py-2 sm:py-1.5 fixed top-0 left-0 right-0 z-50"
  >
    <div class="flex items-center gap-2 min-w-0">
      <AlertTriangle class="w-4 h-4 flex-shrink-0 text-dp-warning" />
      <span class="text-xs sm:text-sm text-dp-warning truncate">
        <!-- The name sits inside the sentence: a leading space in its own span is stripped by the template compiler. -->
        <i18n-t keypath="impersonation.banner.activeAsFull" tag="span" class="hidden sm:inline" scope="global">
          <template #name><span class="font-semibold">{{ authStore.user?.name }}</span></template>
        </i18n-t>
        <i18n-t keypath="impersonation.banner.activeAsShort" tag="span" class="sm:hidden" scope="global">
          <template #name><span class="font-semibold">{{ authStore.user?.name }}</span></template>
        </i18n-t>
      </span>
      <span
        v-if="remainingTimeText"
        class="flex items-center gap-1 text-xs font-mono px-2 py-0.5 rounded impersonation-timer"
        :class="{ 'impersonation-timer-urgent': isExpiringSoon }"
      >
        <Clock class="w-3 h-3" />
        <span>{{ remainingTimeText }}</span>
      </span>
    </div>
    <button
      @click="handleRestore"
      :disabled="restoring"
      class="flex items-center gap-1.5 px-3 py-1.5 text-xs sm:text-sm font-medium rounded-lg transition-all duration-150 flex-shrink-0 cursor-pointer impersonation-restore-btn"
    >
      <Loader2 v-if="restoring" class="w-3.5 h-3.5 animate-spin" />
      <ArrowLeftCircle v-else class="w-3.5 h-3.5" />
      <span class="hidden sm:inline">{{ t('impersonation.banner.restore') }}</span>
      <span class="sm:hidden">{{ t('impersonation.banner.restoreShort') }}</span>
    </button>
  </div>
</template>

<style scoped>
.impersonation-banner {
  background: linear-gradient(
    135deg,
    color-mix(in srgb, var(--dp-warning-bg) 92%, var(--dp-bg-card)),
    color-mix(in srgb, var(--dp-warning) 30%, var(--dp-bg-card))
  );
  border-bottom: 1px solid var(--dp-warning);
}

.impersonation-restore-btn {
  background-color: color-mix(in srgb, var(--dp-warning) 18%, transparent);
  color: color-mix(in srgb, var(--dp-warning-hover) 86%, var(--dp-text-primary));
  border: 1px solid color-mix(in srgb, var(--dp-warning) 40%, transparent);
}

.impersonation-restore-btn:hover:not(:disabled) {
  background-color: color-mix(in srgb, var(--dp-warning) 26%, transparent);
  border-color: color-mix(in srgb, var(--dp-warning) 55%, transparent);
}

.impersonation-restore-btn:disabled {
  opacity: 0.6;
  cursor: not-allowed;
}

.impersonation-timer {
  background-color: color-mix(in srgb, var(--dp-warning) 14%, transparent);
  color: color-mix(in srgb, var(--dp-warning-hover) 86%, var(--dp-text-primary));
}

.impersonation-timer-urgent {
  background-color: color-mix(in srgb, var(--dp-danger) 16%, transparent);
  color: var(--dp-danger-hover);
  animation: pulse-urgent 1s ease-in-out infinite;
}

@keyframes pulse-urgent {
  0%, 100% {
    opacity: 1;
  }
  50% {
    opacity: 0.6;
  }
}
</style>
