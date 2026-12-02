<script setup lang="ts">
import { Crown } from '@lucide/vue'
import ProfileAvatar from '@/components/common/ProfileAvatar.vue'
import type { TodoParticipant } from '@/components/todo/TodoAssigneeEditor.vue'

defineProps<{
  participant: TodoParticipant
}>()
</script>

<!-- Decorative: the row names the participant and announces the author with screen-reader text. -->
<template>
  <span class="relative inline-flex shrink-0" aria-hidden="true">
    <ProfileAvatar
      :member-id="participant.id"
      :name="participant.name"
      :has-profile-photo="participant.hasProfilePhoto"
      :profile-photo-version="participant.profilePhotoVersion"
      size="md"
    />
    <span
      v-if="participant.isAuthor"
      class="todo-author-crown absolute -right-1 -top-1 grid h-4 w-4 place-items-center rounded-full"
    >
      <Crown class="h-2.5 w-2.5" fill="currentColor" :stroke-width="2.5" />
    </span>
  </span>
</template>

<style scoped>
/* The ring takes the surface behind the avatar so the badge reads as cut out of it; a list on
   another surface sets --todo-author-crown-ring. */
.todo-author-crown {
  color: var(--dp-text-on-dark);
  background-color: var(--dp-warning);
  box-shadow: 0 0 0 2px var(--todo-author-crown-ring, var(--dp-bg-card));
}
</style>
