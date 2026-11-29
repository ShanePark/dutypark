<script setup lang="ts">
import { computed } from 'vue'
import type { NotificationDto } from '@/types'
import ProfileAvatar from '@/components/common/ProfileAvatar.vue'
import { getNotificationActor } from '@/utils/notificationFormatter'
import { getNotificationSystemIcon } from '@/notifications/systemIcon'

const props = defineProps<{
  notification: NotificationDto
  size: 'sm' | 'md'
}>()

const systemIcon = computed(() => getNotificationSystemIcon(props.notification.type))

// Matches ProfileAvatar's sm/md boxes so rows keep the same layout.
const circleSizeClass = computed(() => (props.size === 'sm' ? 'w-6 h-6 sm:w-8 sm:h-8' : 'w-9 h-9'))
const iconSizeClass = computed(() => (props.size === 'sm' ? 'w-3.5 h-3.5 sm:w-4 sm:h-4' : 'w-5 h-5'))

const avatarProps = computed(() => {
  const actor = getNotificationActor(props.notification)
  return {
    memberId: props.notification.actorId,
    name: actor?.name ?? '',
    hasProfilePhoto: actor?.hasProfilePhoto ?? false,
    profilePhotoVersion: actor?.profilePhotoVersion ?? 0,
  }
})
</script>

<template>
  <!-- The row text already says what happened, so the icon is decorative. -->
  <div
    v-if="systemIcon"
    aria-hidden="true"
    :class="['flex items-center justify-center flex-shrink-0 rounded-full', circleSizeClass, systemIcon.tintClass]"
  >
    <component :is="systemIcon.icon" :class="iconSizeClass" />
  </div>
  <ProfileAvatar v-else v-bind="avatarProps" :size="size" />
</template>
