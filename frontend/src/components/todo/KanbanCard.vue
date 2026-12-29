<script setup lang="ts">
import { computed } from 'vue'
import { Paperclip, CalendarCheck } from '@lucide/vue'
import MemberTagChips from '@/components/common/MemberTagChips.vue'
import { toDisplayTagMember } from '@/utils/tagMembers'
import { formatDisplayDate } from '@/utils/date'
import type { Todo } from '@/types'

interface Props {
  todo: Todo
  currentMemberId?: number | null
}

const props = withDefaults(defineProps<Props>(), {
  currentMemberId: null,
})

const emit = defineEmits<{
  (e: 'click'): void
}>()

const formattedDueDate = computed(() => {
  if (!props.todo.dueDate) return null
  return formatDisplayDate(props.todo.dueDate)
})

const assigneeIds = computed(() => new Set((props.todo.assignees ?? []).map((assignee) => assignee.id)))

// On a to-do tagged to me, the author leads with the author styling.
const authorMembers = computed(() => {
  if (!props.todo.isTagged) return []

  if (props.todo.taggedByMember?.name) {
    const ownerId = props.todo.taggedByMember.id
    return [{
      ...toDisplayTagMember(props.todo.taggedByMember, `kanban-owner-${ownerId ?? props.todo.id}`),
      isOwner: true,
      isAssignee: ownerId != null && assigneeIds.value.has(ownerId),
    }]
  }

  if (!props.todo.owner) {
    return []
  }

  return [{
    key: `kanban-owner-${props.todo.id}`,
    id: null,
    name: props.todo.owner,
    hasProfilePhoto: false,
    profilePhotoVersion: 0,
    isOwner: true,
  }]
})

// The author, then the assignees, then the remaining tags. An assignee appears once, with the
// check badge; my own chip shows only in the detail view.
const visibleTags = computed(() => {
  const authorId = authorMembers.value[0]?.id ?? null
  const isShown = (id: number | null | undefined) =>
    id != null && (id === props.currentMemberId || id === authorId)
  const assignees = (props.todo.assignees ?? [])
    .filter((assignee) => assignee.name && !isShown(assignee.id))
    .map((assignee, index) => ({
      ...toDisplayTagMember(assignee, `kanban-tag-${assignee.id ?? `${props.todo.id}-assignee-${index}`}`),
      isAssignee: true,
    }))
  const tags = props.todo.tags
    .filter((tag) => tag.name && (tag.id == null || (!assigneeIds.value.has(tag.id) && !isShown(tag.id))))
    .map((tag, index) => toDisplayTagMember(tag, `kanban-tag-${tag.id ?? `${props.todo.id}-${index}`}`))
  return [...authorMembers.value, ...assignees, ...tags]
})
</script>

<template>
  <div
    class="kanban-card"
    role="button"
    tabindex="0"
    :aria-label="todo.title"
    @keydown.enter.space.prevent="emit('click')"
    @click="emit('click')"
  >
    <div class="kanban-card-header">
      <h4 class="kanban-card-title">{{ todo.title }}</h4>
      <Paperclip
        v-if="todo.hasAttachments"
        class="kanban-card-attachment-icon"
      />
    </div>
    <p
      v-if="todo.content"
      class="kanban-card-content"
    >
      {{ todo.content }}
    </p>
    <div v-if="visibleTags.length > 0" class="kanban-card-tags">
      <MemberTagChips
        :members="visibleTags"
        density="compact"
        align="end"
        :max-visible="2"
      />
    </div>
    <div
      v-if="formattedDueDate"
      class="kanban-card-due-date"
      :class="{ 'kanban-card-due-date--overdue': todo.isOverdue }"
    >
      <CalendarCheck class="kanban-card-due-date-icon" />
      <span>{{ formattedDueDate }}</span>
    </div>
  </div>
</template>

<style scoped>
.kanban-card {
  padding: 0.875rem;
  border-radius: 0.875rem;
  background-color: var(--dp-bg-card);
  border: 1px solid var(--dp-border-primary);
  box-shadow: var(--dp-shadow-sm);
  cursor: pointer;
  transition:
    border-color 0.15s ease,
    box-shadow 0.15s ease,
    transform 0.15s ease;
  user-select: none;
}

.kanban-card:focus-visible {
  outline: 2px solid var(--dp-accent);
  outline-offset: -2px;
}

.kanban-card:hover {
  border-color: var(--dp-accent-border);
  transform: translateY(-2px);
  box-shadow: var(--dp-shadow-md);
}

.kanban-card-header {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 0.5rem;
}

.kanban-card-title {
  font-size: 0.875rem;
  font-weight: 600;
  color: var(--dp-text-primary);
  line-height: 1.4;
  word-break: break-word;
  flex: 1;
  min-width: 0;
}

.kanban-card-attachment-icon {
  flex-shrink: 0;
  width: 1rem;
  height: 1rem;
  color: var(--dp-text-muted);
}

.kanban-card-content {
  margin-top: 0.375rem;
  font-size: 0.75rem;
  color: var(--dp-text-secondary);
  line-height: 1.4;
  display: -webkit-box;
  -webkit-line-clamp: 2;
  -webkit-box-orient: vertical;
  overflow: hidden;
  word-break: break-word;
}

.kanban-card-tags {
  margin-top: 0.5rem;
}

.kanban-card-due-date {
  display: flex;
  align-items: center;
  gap: 0.25rem;
  margin-top: 0.5rem;
  padding: 0.25rem 0.625rem;
  border-radius: 9999px;
  background-color: var(--dp-bg-tertiary);
  font-size: 0.75rem;
  color: var(--dp-text-secondary);
  width: fit-content;
}

.kanban-card-due-date--overdue {
  background-color: var(--dp-danger-bg);
  color: var(--dp-danger);
}

.kanban-card-due-date-icon {
  width: 0.75rem;
  height: 0.75rem;
  flex-shrink: 0;
}
</style>
