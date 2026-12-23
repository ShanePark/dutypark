<script setup lang="ts">
import { onMounted, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import { useAuthStore } from '@/stores/auth'
import AppLayout from '@/components/layout/AppLayout.vue'
import { usePushNotification } from '@/composables/usePushNotification'
import { useContentFilterStore } from '@/stores/contentFilter'
import { useMyCalendarStore } from '@/stores/myCalendar'

const authStore = useAuthStore()
const contentFilterStore = useContentFilterStore()
const myCalendarStore = useMyCalendarStore()
const route = useRoute()
const pushNotification = usePushNotification()
const hasAttemptedPush = ref(false)

const preparePushServiceWorker = async () => {
  await pushNotification.prepareServiceWorker()
}

const tryAutoSubscribe = async () => {
  if (hasAttemptedPush.value) return
  hasAttemptedPush.value = true

  pushNotification.checkSupport()
  if (!pushNotification.isSupported.value) return

  await pushNotification.checkEnabled()
  if (!pushNotification.isEnabled.value) return

  await pushNotification.subscribe()
}

onMounted(async () => {
  void contentFilterStore.load()
  await authStore.initialize()
  await preparePushServiceWorker()
  if (authStore.isLoggedIn) {
    await tryAutoSubscribe()
  }
})

watch(
  () => authStore.isLoggedIn,
  async (isLoggedIn) => {
    if (!isLoggedIn) {
      hasAttemptedPush.value = false
      return
    }
    await preparePushServiceWorker()
    await tryAutoSubscribe()
  }
)

watch(
  () => [authStore.isInitialized, route.path],
  () => {
    // The first route has no name until it is resolved.
    if (!authStore.isInitialized || !route.name) return
    // The dashboard starts the preload after its own requests, and the own calendar loads itself.
    const isMyCalendar = route.name === 'duty' && Number(route.params.id) === authStore.user?.id
    if (route.name !== 'dashboard' && !isMyCalendar) void myCalendarStore.prefetch()
  },
  { immediate: true, flush: 'post' },
)
</script>

<template>
  <AppLayout>
    <RouterView />
  </AppLayout>
</template>
