<script setup lang="ts">
import { computed, nextTick, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { CalendarDays, ChevronRight, KeyRound, Loader2, ShieldBan, ShieldCheck, X } from '@lucide/vue'
import type { AdminMemberDetail, AdminMemberRef } from '@/types/adminMembers'
import type { MemberStatus } from '@/types'
import { useEscapeKey } from '@/composables/useEscapeKey'
import { useBodyScrollLock } from '@/composables/useBodyScrollLock'
import ProfileAvatar from '@/components/common/ProfileAvatar.vue'
import MiddleEllipsis from '@/components/common/MiddleEllipsis.vue'
import LoadingState from '@/components/common/LoadingState.vue'
import ErrorState from '@/components/common/ErrorState.vue'
import { getVisibilityLabel } from '@/utils/visibility'
import { formatDisplayDateTime } from '@/utils/date'
import { MEMBER_STATUS_LABEL_KEYS, memberStatusToneClass } from './adminModerationLabels'
import {
  DELETION_JOB_STATUS_LABEL_KEYS,
  formatMemberActivity,
  memberActionAvailability,
  memberJoinedLabel,
  memberLoginMethodLabelKeys,
  memberReportsLocation,
} from './adminMemberPresentation'
import AdminMemberSessions from './AdminMemberSessions.vue'
import AdminMemberActionHistory from './AdminMemberActionHistory.vue'

const props = withDefaults(defineProps<{
  open: boolean
  /** The member being shown; known before the detail loads. */
  member: AdminMemberRef | null
  memberDetail: AdminMemberDetail | null
  loading?: boolean
  loadError?: string | null
  suspensionWorking?: boolean
  currentAdminId?: number | null
  /** Bumped by the parent after an action so sessions and history reload. */
  refreshKey?: number
}>(), {
  loading: false,
  loadError: null,
  suspensionWorking: false,
  currentAdminId: null,
  refreshKey: 0,
})

const emit = defineEmits<{
  close: []
  retry: []
  goToSchedule: [memberId: number]
  changePassword: [member: AdminMemberRef]
  suspend: [member: AdminMemberRef]
  unsuspend: [member: AdminMemberRef]
  openMember: [memberId: number]
  sessionsChanged: []
}>()

const { t, locale } = useI18n()
const closeButton = ref<HTMLButtonElement | null>(null)
let returnFocus: HTMLElement | null = null

const isOpen = computed(() => props.open)
useBodyScrollLock(isOpen)
useEscapeKey(isOpen, () => emit('close'))

watch(isOpen, async (open) => {
  if (open) {
    returnFocus = document.activeElement instanceof HTMLElement ? document.activeElement : null
    await nextTick()
    closeButton.value?.focus()
  } else {
    returnFocus?.focus?.()
    returnFocus = null
  }
})

const detail = computed(() => (props.memberDetail && props.memberDetail.id === props.member?.id ? props.memberDetail : null))
const displayName = computed(() => detail.value?.name ?? props.member?.name ?? t('admin.memberDetail.titleFallback'))
const memberStatus = computed<MemberStatus>(() => detail.value?.status ?? 'ACTIVE')
const availability = computed(() => (detail.value ? memberActionAvailability(detail.value, props.currentAdminId) : null))
const isSelf = computed(() => props.member !== null && props.member.id === props.currentAdminId)

const loginLabel = computed(() => (detail.value ? memberLoginMethodLabelKeys(detail.value).map(key => t(key)).join(', ') : ''))

const activityCounts = computed(() => {
  const value = detail.value
  if (!value) return []
  return [
    { key: 'schedules', label: t('admin.memberDetail.fields.schedules'), value: value.totalScheduleCount },
    { key: 'todos', label: t('admin.memberDetail.fields.todos'), value: value.totalTodoCount },
    { key: 'friends', label: t('admin.memberDetail.fields.friends'), value: value.friendCount },
    { key: 'family', label: t('admin.memberDetail.fields.family'), value: value.familyCount },
  ]
})

const showDeletion = computed(() => Boolean(detail.value?.deletionRequestedAt || detail.value?.deletionJob))

function absolute(value: string | null): string | undefined {
  return value ? formatDisplayDateTime(value, locale.value) : undefined
}

function toggleSuspension() {
  if (!props.member || props.suspensionWorking || !availability.value) return
  if (availability.value.showUnsuspend) {
    emit('unsuspend', props.member)
    return
  }
  if (availability.value.showSuspend && !availability.value.suspendBlockedKey) {
    emit('suspend', props.member)
  }
}

function changePassword() {
  if (props.member) emit('changePassword', props.member)
}

function goToSchedule() {
  if (props.member) emit('goToSchedule', props.member.id)
}
</script>

<template>
  <Teleport to="body">
    <Transition name="admin-drawer-fade">
      <div v-if="open" class="admin-drawer-scrim" aria-hidden="true" @click="emit('close')" />
    </Transition>
    <Transition name="admin-drawer-slide">
      <aside
        v-if="open"
        class="admin-drawer"
        role="dialog"
        aria-modal="true"
        aria-labelledby="admin-member-drawer-title"
      >
        <header class="admin-drawer-header">
          <div class="flex items-start gap-3 min-w-0">
            <ProfileAvatar
              v-if="member"
              :member-id="member.id"
              :name="displayName"
              :has-profile-photo="detail?.hasProfilePhoto ?? false"
              :profile-photo-version="detail?.profilePhotoVersion ?? 0"
              size="md"
            />
            <div class="min-w-0 flex-1">
              <h2 id="admin-member-drawer-title" class="text-lg font-bold leading-tight truncate text-dp-text-primary">{{ displayName }}</h2>
              <div class="mt-1 flex flex-wrap items-center gap-1.5 text-xs">
                <span v-if="member" class="text-dp-text-muted tabular-nums">{{ t('admin.memberDetail.fields.id') }} {{ member.id }}</span>
                <span
                  v-if="detail"
                  class="inline-flex items-center rounded-full px-2 py-0.5 font-bold"
                  :class="memberStatusToneClass(memberStatus)"
                >{{ t(MEMBER_STATUS_LABEL_KEYS[memberStatus]) }}</span>
                <span v-if="isSelf" class="admin-drawer-badge">{{ t('admin.memberDetail.badges.self') }}</span>
                <template v-if="detail">
                  <span v-if="detail.serviceAdmin" class="admin-drawer-badge">{{ t('admin.memberDetail.badges.serviceAdmin') }}</span>
                  <span v-if="detail.teamAdmin" class="admin-drawer-badge">{{ t('admin.memberDetail.badges.teamLead') }}</span>
                  <span v-if="detail.teamManager" class="admin-drawer-badge">{{ t('admin.memberDetail.badges.teamManager') }}</span>
                  <span v-if="detail.auxiliaryAccount" class="admin-drawer-badge">{{ t('admin.memberDetail.badges.auxiliaryAccount') }}</span>
                </template>
              </div>
            </div>
          </div>
          <button
            ref="closeButton"
            type="button"
            class="flex w-10 h-10 flex-shrink-0 items-center justify-center rounded-full cursor-pointer hover-close-btn focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
            :aria-label="t('admin.memberDetail.closeAria')"
            @click="emit('close')"
          >
            <X class="w-5 h-5 text-dp-text-primary" aria-hidden="true" />
          </button>
        </header>

        <div class="admin-drawer-body">
          <LoadingState v-if="loading && !detail" size="section" :label="t('admin.memberDetail.loadingMessage')" />
          <ErrorState
            v-else-if="loadError && !detail"
            size="section"
            :message="loadError"
            :retry-label="t('admin.memberDetail.retry')"
            @retry="emit('retry')"
          />
          <template v-else-if="detail">
            <dl class="admin-drawer-contact">
              <div>
                <dt>{{ t('admin.memberDetail.fields.email') }}</dt>
                <dd>
                  <MiddleEllipsis v-if="detail.email" :text="detail.email" :tail-length="12" />
                  <span v-else class="text-dp-text-muted">{{ t('admin.dashboard.values.noEmail') }}</span>
                </dd>
              </div>
              <div>
                <dt>{{ t('admin.memberDetail.fields.team') }}</dt>
                <dd :class="{ 'text-dp-text-muted': !detail.teamName }">{{ detail.teamName ?? t('admin.dashboard.values.noTeam') }}</dd>
              </div>
            </dl>

            <section class="admin-drawer-actions" :aria-label="t('admin.memberDetail.actions.label')">
              <div class="flex flex-wrap gap-2">
                <button type="button" class="admin-drawer-action hover-interactive focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring" @click="goToSchedule">
                  <CalendarDays class="w-4 h-4" aria-hidden="true" />
                  {{ t('admin.memberDetail.actions.viewSchedule') }}
                </button>
                <button
                  v-if="availability?.showChangePassword"
                  type="button"
                  class="admin-drawer-action hover-interactive focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
                  @click="changePassword"
                >
                  <KeyRound class="w-4 h-4" aria-hidden="true" />
                  {{ t('admin.memberDetail.actions.changePassword') }}
                </button>
              </div>
              <div v-if="availability && (availability.showSuspend || availability.showUnsuspend)" class="admin-drawer-danger-zone">
                <button
                  type="button"
                  class="admin-drawer-action focus-visible:outline-none focus-visible:ring-2"
                  :class="availability.showUnsuspend
                    ? 'admin-drawer-action--success focus-visible:ring-dp-accent-ring'
                    : 'admin-drawer-action--danger focus-visible:ring-dp-danger'"
                  :disabled="suspensionWorking || Boolean(!availability.showUnsuspend && availability.suspendBlockedKey)"
                  :aria-describedby="!availability.showUnsuspend && availability.suspendBlockedKey ? 'admin-suspend-blocked' : undefined"
                  @click="toggleSuspension"
                >
                  <Loader2 v-if="suspensionWorking" class="w-4 h-4 animate-spin" aria-hidden="true" />
                  <ShieldCheck v-else-if="availability.showUnsuspend" class="w-4 h-4" aria-hidden="true" />
                  <ShieldBan v-else class="w-4 h-4" aria-hidden="true" />
                  {{ suspensionWorking
                    ? t('admin.memberDetail.suspension.working')
                    : availability.showUnsuspend
                      ? t('admin.memberDetail.suspension.unsuspend')
                      : t('admin.memberDetail.suspension.suspend') }}
                </button>
                <p
                  v-if="!availability.showUnsuspend && availability.suspendBlockedKey"
                  id="admin-suspend-blocked"
                  class="mt-1.5 text-xs text-dp-text-muted"
                >{{ t(availability.suspendBlockedKey) }}</p>
              </div>
            </section>

            <section class="admin-drawer-section" aria-labelledby="admin-member-overview-title">
              <h3 id="admin-member-overview-title" class="admin-drawer-section-title mb-2">{{ t('admin.memberDetail.sections.overview') }}</h3>
              <dl class="admin-drawer-fields">
                <div>
                  <dt>{{ t('admin.memberDetail.fields.loginMethods') }}</dt>
                  <dd>{{ loginLabel }}</dd>
                </div>
                <div>
                  <dt>{{ t('admin.memberDetail.fields.joinedAt') }}</dt>
                  <dd>{{ memberJoinedLabel(detail, t, locale) }}</dd>
                </div>
                <div>
                  <dt>{{ t('admin.memberDetail.fields.lastLogin') }}</dt>
                  <dd :title="absolute(detail.lastLoginAt)" :class="{ 'text-dp-text-muted': !detail.lastLoginAt }">
                    {{ formatMemberActivity(detail.lastLoginAt, t, locale) }}
                  </dd>
                </div>
                <div>
                  <dt>{{ t('admin.memberDetail.fields.lastActive') }}</dt>
                  <dd :title="absolute(detail.lastActiveAt)" :class="{ 'text-dp-text-muted': !detail.lastActiveAt }">
                    {{ formatMemberActivity(detail.lastActiveAt, t, locale) }}
                  </dd>
                </div>
                <div>
                  <dt>{{ t('admin.memberDetail.fields.visibility') }}</dt>
                  <dd>{{ getVisibilityLabel(detail.calendarVisibility) }}</dd>
                </div>
              </dl>
            </section>

            <section v-if="showDeletion" class="admin-drawer-section" aria-labelledby="admin-member-deletion-title">
              <h3 id="admin-member-deletion-title" class="admin-drawer-section-title mb-2">{{ t('admin.memberDetail.sections.deletion') }}</h3>
              <dl class="admin-drawer-fields">
                <div v-if="detail.deletionRequestedAt">
                  <dt>{{ t('admin.memberDetail.fields.deletionRequestedAt') }}</dt>
                  <dd>{{ formatDisplayDateTime(detail.deletionRequestedAt, locale) }}</dd>
                </div>
                <div>
                  <dt>{{ t('admin.memberDetail.fields.deletionJob') }}</dt>
                  <dd v-if="detail.deletionJob" :class="{ 'text-dp-danger font-semibold': detail.deletionJob.status === 'FAILED' }">
                    {{ t(DELETION_JOB_STATUS_LABEL_KEYS[detail.deletionJob.status]) }}
                    <span class="font-normal text-dp-text-muted">· {{ t('admin.memberDetail.deletionJob.attempts', { count: detail.deletionJob.attemptCount }) }}</span>
                  </dd>
                  <dd v-else class="text-dp-text-muted">{{ t('admin.memberDetail.deletionJob.none') }}</dd>
                </div>
              </dl>
            </section>

            <section class="admin-drawer-section" aria-labelledby="admin-member-reports-title">
              <h3 id="admin-member-reports-title" class="admin-drawer-section-title mb-2">{{ t('admin.memberDetail.sections.reports') }}</h3>
              <RouterLink
                v-if="detail.reportsAgainst.totalCount > 0"
                :to="memberReportsLocation(detail.id)"
                class="admin-drawer-link-row focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
              >
                <span class="text-sm text-dp-text-primary">
                  {{ t('admin.memberDetail.reports.summary', { total: detail.reportsAgainst.totalCount, open: detail.reportsAgainst.openCount }) }}
                </span>
                <span class="inline-flex items-center gap-0.5 text-sm font-semibold text-dp-accent">
                  {{ t('admin.memberDetail.reports.viewAll') }}
                  <ChevronRight class="w-4 h-4" aria-hidden="true" />
                </span>
              </RouterLink>
              <p v-else class="text-sm text-dp-text-muted">{{ t('admin.memberDetail.reports.none') }}</p>
            </section>

            <AdminMemberSessions
              :member-id="detail.id"
              :member-name="detail.name"
              :refresh-key="refreshKey"
              @changed="emit('sessionsChanged')"
            />

            <section class="admin-drawer-section" aria-labelledby="admin-member-activity-title">
              <h3 id="admin-member-activity-title" class="admin-drawer-section-title mb-2">{{ t('admin.memberDetail.sections.activity') }}</h3>
              <dl class="grid grid-cols-4 gap-2">
                <div v-for="item in activityCounts" :key="item.key" class="admin-drawer-count">
                  <dt>{{ item.label }}</dt>
                  <dd>{{ item.value.toLocaleString() }}</dd>
                </div>
              </dl>
            </section>

            <section
              v-if="detail.managers.length || detail.managedMembers.length"
              class="admin-drawer-section"
              aria-labelledby="admin-member-relationships-title"
            >
              <h3 id="admin-member-relationships-title" class="admin-drawer-section-title mb-2">{{ t('admin.memberDetail.sections.relationships') }}</h3>
              <dl class="flex flex-col gap-3">
                <div v-if="detail.managers.length">
                  <dt class="text-xs text-dp-text-muted mb-1">{{ t('admin.memberDetail.fields.managers') }}</dt>
                  <dd class="flex flex-wrap gap-1.5">
                    <button
                      v-for="person in detail.managers"
                      :key="person.id"
                      type="button"
                      class="admin-drawer-chip focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
                      :aria-label="t('admin.dashboard.openMemberAria', { name: person.name })"
                      @click="emit('openMember', person.id)"
                    >{{ person.name }}</button>
                  </dd>
                </div>
                <div v-if="detail.managedMembers.length">
                  <dt class="text-xs text-dp-text-muted mb-1">{{ t('admin.memberDetail.fields.managedMembers') }}</dt>
                  <dd class="flex flex-wrap gap-1.5">
                    <button
                      v-for="person in detail.managedMembers"
                      :key="person.id"
                      type="button"
                      class="admin-drawer-chip focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
                      :aria-label="t('admin.dashboard.openMemberAria', { name: person.name })"
                      @click="emit('openMember', person.id)"
                    >{{ person.name }}</button>
                  </dd>
                </div>
              </dl>
            </section>

            <AdminMemberActionHistory :member-id="detail.id" :refresh-key="refreshKey" />
          </template>
        </div>
      </aside>
    </Transition>
  </Teleport>
</template>

<style scoped>
.admin-drawer-scrim {
  position: fixed;
  inset: 0;
  z-index: 60;
  background: var(--color-dp-overlay-scrim-soft);
}

.admin-drawer {
  position: fixed;
  top: 0;
  right: 0;
  bottom: 0;
  z-index: 60;
  display: flex;
  width: min(32rem, 100%);
  flex-direction: column;
  border-left: 1px solid var(--color-dp-border-primary);
  background: var(--color-dp-bg-modal);
  box-shadow: -12px 0 32px rgb(0 0 0 / 0.14);
}

.admin-drawer-header {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 0.75rem;
  padding: 1rem 1rem 0.75rem 1.25rem;
  border-bottom: 1px solid var(--color-dp-border-secondary);
}

.admin-drawer-body {
  flex: 1;
  overflow-y: auto;
  overscroll-behavior: contain;
  padding: 0 1.25rem 1.5rem;
}

.admin-drawer-badge {
  display: inline-flex;
  align-items: center;
  border-radius: 9999px;
  padding: 0.125rem 0.5rem;
  font-weight: 600;
  background: var(--color-dp-bg-tertiary);
  color: var(--color-dp-text-secondary);
}

.admin-drawer-contact {
  display: grid;
  grid-template-columns: minmax(0, 1fr);
  gap: 0.25rem;
  padding: 0.875rem 0;
  font-size: 0.875rem;
}

.admin-drawer-contact > div {
  display: grid;
  grid-template-columns: 4.5rem minmax(0, 1fr);
  gap: 0.5rem;
}

.admin-drawer-contact dt,
.admin-drawer-fields dt {
  color: var(--color-dp-text-muted);
}

.admin-drawer-contact dd,
.admin-drawer-fields dd {
  min-width: 0;
  color: var(--color-dp-text-primary);
}

.admin-drawer-actions {
  display: flex;
  flex-direction: column;
  gap: 0.75rem;
  padding-bottom: 1rem;
  border-bottom: 1px solid var(--color-dp-border-secondary);
}

.admin-drawer-danger-zone {
  padding-top: 0.75rem;
  border-top: 1px dashed var(--color-dp-border-secondary);
}

.admin-drawer-action {
  display: inline-flex;
  min-height: 2.5rem;
  align-items: center;
  justify-content: center;
  gap: 0.375rem;
  padding: 0 0.875rem;
  border-radius: 0.625rem;
  font-size: 0.875rem;
  font-weight: 600;
  background: var(--color-dp-bg-tertiary);
  color: var(--color-dp-text-primary);
  cursor: pointer;
  transition: background-color 0.12s ease;
}

.admin-drawer-action:disabled {
  opacity: 0.5;
  cursor: not-allowed;
}

.admin-drawer-action--danger {
  background: var(--color-dp-danger-soft);
  color: var(--color-dp-danger);
}

.admin-drawer-action--danger:hover:not(:disabled) {
  background: var(--color-dp-danger-soft-hover);
}

.admin-drawer-action--success {
  background: var(--color-dp-success-soft);
  color: var(--color-dp-success);
}

.admin-drawer-action--success:hover:not(:disabled) {
  background: var(--color-dp-success-soft-hover);
}

.admin-drawer-body :deep(.admin-drawer-section) {
  padding: 1rem 0;
  border-bottom: 1px solid var(--color-dp-border-secondary);
}

.admin-drawer-body :deep(.admin-drawer-section:last-child) {
  border-bottom: 0;
}

.admin-drawer-body :deep(.admin-drawer-section-title) {
  font-size: 0.8125rem;
  font-weight: 700;
  color: var(--color-dp-text-secondary);
}

.admin-drawer-body :deep(.admin-drawer-link-button) {
  display: inline-flex;
  align-items: center;
  gap: 0.25rem;
  padding: 0.375rem 0.625rem;
  border-radius: 0.5rem;
  font-size: 0.8125rem;
  font-weight: 600;
  color: var(--color-dp-accent);
  cursor: pointer;
}

.admin-drawer-body :deep(.admin-drawer-link-button:hover:not(:disabled)) {
  background: var(--color-dp-accent-soft);
}

.admin-drawer-body :deep(.admin-drawer-link-button:disabled) {
  opacity: 0.6;
  cursor: default;
}

.admin-drawer-fields {
  display: flex;
  flex-direction: column;
  gap: 0.5rem;
  font-size: 0.875rem;
}

.admin-drawer-fields > div {
  display: grid;
  grid-template-columns: 7rem minmax(0, 1fr);
  gap: 0.5rem;
}

.admin-drawer-link-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 0.75rem;
  margin: 0 -0.5rem;
  padding: 0.5rem;
  border-radius: 0.625rem;
  transition: background-color 0.12s ease;
}

.admin-drawer-link-row:hover {
  background: var(--color-dp-bg-hover);
}

.admin-drawer-count {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 0.125rem;
  padding: 0.5rem 0.25rem;
  border-radius: 0.625rem;
  background: var(--color-dp-bg-secondary);
}

.admin-drawer-count dt {
  font-size: 0.72rem;
  color: var(--color-dp-text-muted);
}

.admin-drawer-count dd {
  font-size: 1rem;
  font-weight: 700;
  color: var(--color-dp-text-primary);
  font-variant-numeric: tabular-nums;
}

.admin-drawer-chip {
  padding: 0.25rem 0.625rem;
  border-radius: 9999px;
  font-size: 0.8125rem;
  font-weight: 500;
  background: var(--color-dp-bg-tertiary);
  color: var(--color-dp-text-primary);
  cursor: pointer;
}

.admin-drawer-chip:hover {
  background: var(--color-dp-accent-soft);
  color: var(--color-dp-accent);
}

.admin-drawer-slide-enter-active,
.admin-drawer-slide-leave-active {
  transition: transform 0.22s ease;
}

.admin-drawer-slide-enter-from,
.admin-drawer-slide-leave-to {
  transform: translateX(100%);
}

.admin-drawer-fade-enter-active,
.admin-drawer-fade-leave-active {
  transition: opacity 0.22s ease;
}

.admin-drawer-fade-enter-from,
.admin-drawer-fade-leave-to {
  opacity: 0;
}

@media (prefers-reduced-motion: reduce) {
  .admin-drawer-slide-enter-active,
  .admin-drawer-slide-leave-active,
  .admin-drawer-fade-enter-active,
  .admin-drawer-fade-leave-active {
    transition: none;
  }
}

@media (max-width: 639px) {
  .admin-drawer {
    width: 100%;
    border-left: 0;
    box-shadow: none;
    padding-top: env(safe-area-inset-top);
    padding-bottom: env(safe-area-inset-bottom);
  }

  .admin-drawer-header {
    padding-left: 1rem;
  }

  .admin-drawer-body {
    padding: 0 1rem 1.5rem;
  }

  .admin-drawer-actions .admin-drawer-action {
    flex: 1 1 auto;
  }

  .admin-drawer-danger-zone .admin-drawer-action {
    width: 100%;
  }

  .admin-drawer-fields > div {
    grid-template-columns: 6rem minmax(0, 1fr);
  }
}
</style>
