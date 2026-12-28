<script setup lang="ts">
import { ref, computed, watch, nextTick, onBeforeUnmount } from 'vue'
import { X, Plus, ChevronLeft } from '@lucide/vue'
import { useI18n } from 'vue-i18n'
import BaseModal from '@/components/common/BaseModal.vue'
import ScheduleList from '@/components/duty/ScheduleList.vue'
import ScheduleForm from '@/components/duty/ScheduleForm.vue'
import SaveShortcutHint from '@/components/common/SaveShortcutHint.vue'
import InlineErrorMessage from '@/components/common/InlineErrorMessage.vue'
import type { NormalizedAttachment, TaggableFriend } from '@/types'
import { normalizeAttachment } from '@/api/attachment'
import { useSwal } from '@/composables/useSwal'
import { useSaveShortcut } from '@/composables/useSaveShortcut'
import { useAiScheduleConsentStore } from '@/stores/aiScheduleConsent'
import { useContentFilterStore } from '@/stores/contentFilter'
import {
  getAiScheduleConsentAction,
  isAiTimeParsingCandidate,
} from '@/utils/aiScheduleConsentFlow'
import { VISIBILITY_ICONS, VISIBILITY_COLORS, type CalendarVisibility } from '@/utils/visibility'
import { effectiveEndDateTime, extractDate, isRangeInvalid } from '@/utils/scheduleDateTime'
import { isScheduleDescriptionTooLong } from '@/utils/scheduleDescription'
import { hasUnsavedScheduleChanges, type ScheduleDismissalDraft } from '@/utils/formDismissal'
import { dutyLabel, dutyTypeLabel } from '@/utils/dutyAbbreviation'
import { formatDisplayDate, formatDisplayDateRange } from '@/utils/date'

const { showWarning, showError, confirmAction, choose } = useSwal()
const contentFilterStore = useContentFilterStore()
const aiConsentStore = useAiScheduleConsentStore()

interface Schedule {
  id: string
  content: string
  description?: string
  startDateTime: string
  endDateTime: string
  visibility: 'PUBLIC' | 'FRIENDS' | 'FAMILY' | 'PRIVATE'
  isMine: boolean
  ownerMemberId?: number
  canEdit?: boolean
  canReport?: boolean
  canBlockWithReport?: boolean
  version?: number
  createdBy?: { id: number | null; name: string; hasProfilePhoto?: boolean; profilePhotoVersion?: number } | null
  lastEditedBy?: { id: number | null; name: string; hasProfilePhoto?: boolean; profilePhotoVersion?: number } | null
  lastEditedAt?: string | null
  isTagged: boolean
  taggedBy?: string
  attachments?: Array<{
    id: string
    originalFilename: string
    contentType: string
    size: number
    thumbnailUrl?: string
    hasThumbnail: boolean
  }>
  tags?: Array<{ id: number; name: string }>
  daysFromStart?: number
  totalDays?: number
}

interface DutyType {
  abbreviation?: string | null
  shortName?: string
  id: number | null
  name: string
  color: string | null
}

interface Props {
  isOpen: boolean
  date: { year: number; month: number; day: number }
  duty?: { dutyType: string; dutyColor: string; dutyTypeId: number | null; dutyAbbreviation?: string | null }
  schedules: Schedule[]
  dutyTypes: DutyType[]
  canEdit: boolean
  canEditDuty: boolean
  friends: TaggableFriend[]
  memberId: number
  isMyCalendar: boolean
  isLoggedIn?: boolean
  viewerMemberId?: number | null
}

const props = withDefaults(defineProps<Props>(), {
  schedules: () => [],
  dutyTypes: () => [],
  friends: () => [],
})

const { t } = useI18n()

interface ScheduleSaveData {
  ownerMemberId?: number
  expectedVersion?: number
  complete?: (saved: boolean, errorMessage?: string) => void
  id?: string
  content: string
  description: string
  startDateTime: string
  endDateTime: string
  visibility: 'PUBLIC' | 'FRIENDS' | 'FAMILY' | 'PRIVATE'
  tagFriendIds?: number[]
  attachmentSessionId?: string | null
  orderedAttachmentIds?: string[]
  aiTimeParsingRequested: boolean
}

interface SelectedTagSummary {
  id: number
  name: string
}

const emit = defineEmits<{
  (e: 'close'): void
  (e: 'changeDutyType', dutyTypeId: number | null): void
  (e: 'createSchedule', data: ScheduleSaveData): void
  (e: 'editSchedule', data: ScheduleSaveData): void
  (e: 'deleteSchedule', schedule: Pick<Schedule, 'id' | 'content'>): void
  (e: 'reorderSchedules', scheduleIds: string[]): void
  (e: 'untagSelf', schedule: Pick<Schedule, 'id' | 'content'>): void
  (e: 'reportSchedule', schedule: Pick<Schedule, 'id' | 'content'>): void
}>()

const isCreateMode = ref(false)
const isEditMode = ref(false)
const editingScheduleId = ref<string | null>(null)
const editingSchedule = ref<Schedule | null>(null)
const latestEditingSchedule = computed(() => props.schedules.find(schedule => schedule.id === editingScheduleId.value))
const hasVersionConflict = computed(() => isEditMode.value && latestEditingSchedule.value?.version != null && latestEditingSchedule.value.version !== editingSchedule.value?.version)
const canManageTags = computed(() => props.isMyCalendar && !editingSchedule.value?.isTagged)
const scheduleFormRef = ref<InstanceType<typeof ScheduleForm> | null>(null)
const saveButtonRef = ref<HTMLButtonElement | null>(null)
const isUploading = ref(false)
const isResolvingAiConsent = ref(false)
const contentRef = ref<HTMLElement | null>(null)

useSaveShortcut(saveButtonRef)

const selectedDutyType = ref<string | null>(null)
const unavailableCurrentDuty = computed(() => {
  if (!props.duty || props.duty.dutyTypeId === null) return null
  return props.dutyTypes.some((dutyType) => dutyType.id === props.duty?.dutyTypeId)
    ? null
    : props.duty
})

// The modal instance is reused across days, so a date change must also reset this state.
watch(
  () => [props.date.year, props.date.month, props.date.day, props.duty?.dutyType] as const,
  ([, , , dutyType]) => {
    selectedDutyType.value = dutyType ?? null
  },
  { immediate: true }
)

function handleDutyTypeChange(dutyTypeId: number | null, dutyTypeName: string) {
  if (!props.canEditDuty) return
  selectedDutyType.value = dutyTypeName
  emit('changeDutyType', dutyTypeId)
}

const newSchedule = ref({
  content: '',
  description: '',
  startDateTime: '',
  endDateTime: '',
  visibility: 'FAMILY' as 'PUBLIC' | 'FRIENDS' | 'FAMILY' | 'PRIVATE',
  tagFriendIds: [] as number[],
})
const editAttachments = ref<NormalizedAttachment[]>([])
const selectedTagSummaries = ref<SelectedTagSummary[]>([])
const initialScheduleDraft = ref<ScheduleDismissalDraft | null>(null)
const initialScheduleAttachmentIds = ref<string[]>([])
const datePickerBackdropDismissPending = ref(false)
let isHandlingDismissal = false

function clearDatePickerBackdropDismissPending() {
  datePickerBackdropDismissPending.value = false
  window.removeEventListener('pointerdown', clearDatePickerBackdropDismissPending, true)
  window.removeEventListener('pointercancel', clearDatePickerBackdropDismissPending)
}

function markDatePickerBackdropDismissPending() {
  clearDatePickerBackdropDismissPending()
  datePickerBackdropDismissPending.value = true
  // Registered during document capture, so this runs on the next pointerdown only.
  window.addEventListener('pointerdown', clearDatePickerBackdropDismissPending, true)
  window.addEventListener('pointercancel', clearDatePickerBackdropDismissPending, { once: true })
}

onBeforeUnmount(clearDatePickerBackdropDismissPending)

function currentScheduleDraft(): ScheduleDismissalDraft {
  return {
    content: newSchedule.value.content,
    description: newSchedule.value.description,
    startDateTime: newSchedule.value.startDateTime,
    endDateTime: newSchedule.value.endDateTime,
    visibility: newSchedule.value.visibility,
    tagFriendIds: newSchedule.value.tagFriendIds,
  }
}

function hasUnsavedScheduleDraft() {
  const initialDraft = initialScheduleDraft.value
  if (!initialDraft || (!isCreateMode.value && !isEditMode.value)) return false
  return hasUnsavedScheduleChanges(
    initialDraft,
    currentScheduleDraft(),
    initialScheduleAttachmentIds.value,
    scheduleFormRef.value?.getAttachments().map((attachment) => attachment.id) ?? [],
    scheduleFormRef.value?.getSessionId() != null,
  )
}

function isScheduleFormBusy() {
  return isUploading.value
    || isResolvingAiConsent.value
    || (scheduleFormRef.value?.isUploading() ?? false)
}

async function confirmDiscardChanges() {
  return confirmAction({
    title: 'common.unsavedChanges.title',
    message: 'common.unsavedChanges.message',
    confirmLabel: 'common.unsavedChanges.discard',
    destructive: true,
    animation: false,
  })
}

async function discardScheduleForm() {
  await scheduleFormRef.value?.discardSession()
}

async function requestUntag(schedule: Pick<Schedule, 'id' | 'content'>) {
  const confirmed = await confirmAction({
    title: 'duty.untagConfirm.title',
    message: 'duty.untagConfirm.message',
    params: { title: schedule.content },
    confirmLabel: 'duty.untagConfirm.action',
    destructive: true,
  })
  if (confirmed) emit('untagSelf', schedule)
}

const formattedDate = computed(() => {
  if (isEditMode.value) return formatDisplayDate(extractDate(newSchedule.value.startDateTime))
  const { year, month, day } = props.date
  return formatDisplayDate(new Date(year, month - 1, day))
})

const visibilityOptions = computed(() => [
  {
    value: 'PUBLIC' as CalendarVisibility,
    label: t('visibility.labels.public'),
    icon: VISIBILITY_ICONS.PUBLIC,
    color: VISIBILITY_COLORS.PUBLIC,
  },
  {
    value: 'FRIENDS' as CalendarVisibility,
    label: t('visibility.labels.friends'),
    icon: VISIBILITY_ICONS.FRIENDS,
    color: VISIBILITY_COLORS.FRIENDS,
  },
  {
    value: 'FAMILY' as CalendarVisibility,
    label: t('visibility.labels.family'),
    icon: VISIBILITY_ICONS.FAMILY,
    color: VISIBILITY_COLORS.FAMILY,
  },
  {
    value: 'PRIVATE' as CalendarVisibility,
    label: t('visibility.labels.private'),
    icon: VISIBILITY_ICONS.PRIVATE,
    color: VISIBILITY_COLORS.PRIVATE,
  },
])

const isScheduleTitleMissing = computed(() => !newSchedule.value.content.trim())
const isScheduleTimeRangeInvalid = computed(() => {
  const { startDateTime, endDateTime } = newSchedule.value
  return isRangeInvalid(startDateTime, endDateTime)
})
const isScheduleDescriptionInvalid = computed(() =>
  isScheduleDescriptionTooLong(newSchedule.value.description.trim())
)
const isScheduleSaveDisabled = computed(() =>
  isScheduleTitleMissing.value || isScheduleTimeRangeInvalid.value || isScheduleDescriptionInvalid.value
    || isUploading.value || isResolvingAiConsent.value
)

// A failed save stays inline in the open editor until the user edits the form again.
const saveError = ref<string | null>(null)
watch(newSchedule, () => {
  saveError.value = null
}, { deep: true })

watch(
  () => props.isOpen,
  (open) => {
    if (open) {
      isCreateMode.value = false
      isEditMode.value = false
      editingScheduleId.value = null
      editAttachments.value = []
      initialScheduleDraft.value = null
      initialScheduleAttachmentIds.value = []
      const { year, month, day } = props.date
      const dateStr = `${year}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`
      newSchedule.value.startDateTime = `${dateStr}T00:00`
      newSchedule.value.endDateTime = `${dateStr}T00:00`
      newSchedule.value.tagFriendIds = []
      selectedTagSummaries.value = []
    } else {
      scheduleFormRef.value?.cleanup()
    }
  }
)

function startCreateMode() {
  isCreateMode.value = true
  isEditMode.value = false
  editingScheduleId.value = null
  editingSchedule.value = null
  editAttachments.value = []
  const { year, month, day } = props.date
  const dateStr = `${year}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`
  newSchedule.value = {
    content: '',
    description: '',
    startDateTime: `${dateStr}T00:00`,
    endDateTime: `${dateStr}T00:00`,
    visibility: 'FAMILY',
    tagFriendIds: [],
  }
  initialScheduleDraft.value = currentScheduleDraft()
  initialScheduleAttachmentIds.value = []
  selectedTagSummaries.value = []
  nextTick(() => {
    if (contentRef.value) {
      contentRef.value.scrollTop = 0
    }
  })
}

async function reloadLatestSchedule() {
  if (!latestEditingSchedule.value || !(await confirmDiscardChanges())) return
  await discardScheduleForm()
  startEditMode(latestEditingSchedule.value)
}

function startEditMode(schedule: Schedule) {
  isCreateMode.value = false
  isEditMode.value = true
  editingScheduleId.value = schedule.id
  editingSchedule.value = schedule

  const start = new Date(schedule.startDateTime)
  const end = new Date(schedule.endDateTime)

  const formatDateTime = (d: Date) =>
    `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}T${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`

  newSchedule.value = {
    content: schedule.content,
    description: schedule.description || '',
    startDateTime: formatDateTime(start),
    endDateTime: formatDateTime(end),
    visibility: schedule.visibility,
    tagFriendIds: schedule.tags?.map((tag) => tag.id) || [],
  }
  selectedTagSummaries.value = (schedule.tags || []).map((tag) => ({
    id: tag.id,
    name: tag.name,
  }))

  editAttachments.value = (schedule.attachments || []).map((a) =>
    normalizeAttachment({
      id: a.id,
      contextType: 'SCHEDULE',
      contextId: schedule.id,
      originalFilename: a.originalFilename,
      contentType: a.contentType,
      size: a.size,
      hasThumbnail: a.hasThumbnail,
      thumbnailUrl: a.thumbnailUrl || null,
      orderIndex: 0,
      createdAt: '',
      createdBy: 0,
    })
  )

  initialScheduleDraft.value = currentScheduleDraft()
  initialScheduleAttachmentIds.value = editAttachments.value.map((attachment) => attachment.id)

  nextTick(() => {
    if (contentRef.value) {
      contentRef.value.scrollTop = 0
    }
  })
}

function exitEditor() {
  saveError.value = null
  isCreateMode.value = false
  isEditMode.value = false
  editingScheduleId.value = null
  editingSchedule.value = null
  editAttachments.value = []
  selectedTagSummaries.value = []
  initialScheduleDraft.value = null
  initialScheduleAttachmentIds.value = []
}

async function cancelEdit() {
  if (isHandlingDismissal || isScheduleFormBusy()) return
  isHandlingDismissal = true
  try {
    if (hasUnsavedScheduleDraft() && !(await confirmDiscardChanges())) return

    await discardScheduleForm()
    exitEditor()
  } finally {
    isHandlingDismissal = false
  }
}

async function requestClose() {
  if (datePickerBackdropDismissPending.value) {
    clearDatePickerBackdropDismissPending()
    return
  }
  if (isHandlingDismissal || isScheduleFormBusy()) return
  isHandlingDismissal = true
  try {
    const isEditing = isCreateMode.value || isEditMode.value
    if (hasUnsavedScheduleDraft() && !(await confirmDiscardChanges())) return

    if (isEditing) {
      await discardScheduleForm()
    }
    emit('close')
  } finally {
    isHandlingDismissal = false
  }
}

function buildScheduleData(): ScheduleSaveData {
  const { year, month, day } = props.date
  const defaultDateTime = `${year}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}T00:00:00`

  const startDateTime = newSchedule.value.startDateTime
    ? `${newSchedule.value.startDateTime}:00`
    : defaultDateTime
  // The API rejects an end before the start, so a same-day end without a time becomes the start.
  const endDateTime = newSchedule.value.endDateTime
    ? effectiveEndDateTime(startDateTime, `${newSchedule.value.endDateTime}:00`)
    : defaultDateTime

  const sessionId = scheduleFormRef.value?.getSessionId() || null
  const attachments = scheduleFormRef.value?.getAttachments() || []
  const orderedIds = attachments.map((a) => a.id)

  return {
    id: isEditMode.value ? editingScheduleId.value || undefined : undefined,
    ownerMemberId: isEditMode.value ? editingSchedule.value?.ownerMemberId : undefined,
    expectedVersion: isEditMode.value ? editingSchedule.value?.version : undefined,
    content: newSchedule.value.content.trim(),
    description: newSchedule.value.description.trim(),
    startDateTime,
    endDateTime,
    visibility: newSchedule.value.visibility,
    tagFriendIds: canManageTags.value ? [...newSchedule.value.tagFriendIds] : undefined,
    attachmentSessionId: sessionId,
    orderedAttachmentIds: orderedIds.length > 0 ? orderedIds : undefined,
    aiTimeParsingRequested: true,
  }
}

async function confirmSaveWithoutAi(messageKey: string): Promise<boolean | null> {
  const confirmed = await confirmAction({
    title: 'aiScheduleConsent.schedule.promptTitle',
    message: messageKey,
    confirmLabel: 'aiScheduleConsent.schedule.saveWithoutAi',
  })
  return confirmed ? false : null
}

async function resolveAiTimeParsingRequest(data: ScheduleSaveData): Promise<boolean | null> {
  if (!props.isMyCalendar || editingSchedule.value?.isTagged) return true
  if (!isAiTimeParsingCandidate(data.startDateTime, data.endDateTime)) return true

  let consent
  try {
    consent = await aiConsentStore.loadForMember(props.memberId, true)
  } catch (error) {
    console.error('Failed to refresh AI schedule parsing consent:', error)
    return confirmSaveWithoutAi('aiScheduleConsent.schedule.loadFailedContinue')
  }

  const action = getAiScheduleConsentAction(consent)
  if (action === 'request-ai') return true
  if (action === 'without-ai') return false

  const choice = await choose(
    [
      t('aiScheduleConsent.schedule.promptDescription'),
      t('aiScheduleConsent.optionalDescription'),
      t('aiScheduleConsent.schedule.manualHint'),
    ].join('\n\n'),
    t('aiScheduleConsent.schedule.promptTitle'),
    t('aiScheduleConsent.schedule.consentAndParse'),
    t('aiScheduleConsent.schedule.saveWithoutAi'),
  )

  if (choice === 'cancel') return null
  if (choice === 'confirm') {
    try {
      await aiConsentStore.grant(props.memberId)
      return true
    } catch (error) {
      console.error('Failed to grant AI schedule parsing consent:', error)
      return confirmSaveWithoutAi('aiScheduleConsent.schedule.grantFailed')
    }
  }

  try {
    await aiConsentStore.revoke(props.memberId)
    return false
  } catch (error) {
    console.error('Failed to record declined AI schedule parsing consent:', error)
    return confirmSaveWithoutAi('aiScheduleConsent.messages.updateFailed')
  }
}

async function saveSchedule() {
  if (!newSchedule.value.content.trim()) {
    return
  }
  if (isScheduleTimeRangeInvalid.value || isScheduleDescriptionInvalid.value) {
    return
  }

  if (scheduleFormRef.value?.isUploading()) {
    showWarning(t('duty.schedule.warnings.uploadInProgress'))
    return
  }

  saveError.value = null
  if (contentFilterStore.isBlocked(newSchedule.value.content, newSchedule.value.description)) {
    saveError.value = t('contentFilter.blocked')
    return
  }

  isResolvingAiConsent.value = true
  try {
    const data = buildScheduleData()
    const aiTimeParsingRequested = await resolveAiTimeParsingRequest(data)
    if (aiTimeParsingRequested === null) return
    data.aiTimeParsingRequested = aiTimeParsingRequested

    const saved = await new Promise<boolean>((resolve) => {
      data.complete = (succeeded, errorMessage) => {
        if (!succeeded && errorMessage) saveError.value = errorMessage
        resolve(succeeded)
      }
      if (isEditMode.value) {
        emit('editSchedule', data)
      } else {
        emit('createSchedule', data)
      }
    })
    if (!saved) return

    exitEditor()
  } finally {
    isResolvingAiConsent.value = false
  }
}

function handleUploadStart() {
  isUploading.value = true
}

function handleUploadComplete() {
  isUploading.value = false
}

function handleUploadError(message: string) {
  showError(message)
}
</script>

<template>
  <BaseModal
    :is-open="isOpen"
    size="2xl"
    height="viewport"
    z-index="detail"
    backdrop-event="click"
    @close="requestClose"
  >
    <div class="day-detail-modal-header modal-header">
      <div class="w-full">
        <div class="flex items-center justify-between gap-3">
          <div class="flex flex-1 items-center gap-2 min-w-0">
            <button
              v-if="isCreateMode || isEditMode"
              type="button"
              class="modal-back-btn m-only"
              :aria-label="t('common.navigation.back')"
              :title="t('common.navigation.back')"
              :disabled="isScheduleFormBusy()"
              @click="cancelEdit"
            >
              <ChevronLeft class="w-6 h-6" aria-hidden="true" />
            </button>
            <div class="day-detail-title flex-1 min-w-0">
              <div class="day-detail-heading flex items-center gap-2">
                <span v-if="isCreateMode" class="px-2 py-0.5 bg-dp-success-soft text-dp-success text-xs font-medium rounded">{{ t('duty.schedule.dayDetail.createBadge') }}</span>
                <span v-else-if="isEditMode" class="px-2 py-0.5 bg-dp-accent-soft text-dp-accent-hover text-xs font-medium rounded">{{ t('duty.schedule.dayDetail.editBadge') }}</span>
                <h2>{{ formattedDate }}</h2>
              </div>
            </div>
          </div>
          <button @click="requestClose" :disabled="isScheduleFormBusy()" class="p-2 rounded-full flex-shrink-0 hover-close-btn cursor-pointer disabled:cursor-not-allowed disabled:opacity-50">
            <X class="w-6 h-6 text-dp-text-primary" />
          </button>
        </div>
        <!-- Readers see the duty as the day's colour in the grid behind, so it is not repeated. -->
        <div v-if="!isCreateMode && !isEditMode && canEditDuty && dutyTypes.length > 0" class="flex flex-wrap gap-1.5 mt-2">
          <span
            v-if="unavailableCurrentDuty"
            class="duty-type-btn duty-type-btn-selected min-h-11 px-2.5 py-1 rounded-md text-xs font-medium flex items-center gap-1.5"
            :title="`${unavailableCurrentDuty.dutyType} (${t('team.manage.labels.hidden')})`"
          >
            <span
              class="inline-block w-3 h-3 rounded border"
              :style="{ backgroundColor: unavailableCurrentDuty.dutyColor || 'var(--dp-duty-fallback)', borderColor: 'var(--dp-border-secondary)' }"
            ></span>
            {{ dutyLabel(unavailableCurrentDuty, isMyCalendar) }}
            <span class="text-dp-text-muted">({{ t('team.manage.labels.hidden') }})</span>
          </span>
          <button
            v-for="dutyType in dutyTypes"
            :key="dutyType.id ?? 'off'"
            @click="handleDutyTypeChange(dutyType.id, dutyType.name)"
            :title="dutyType.name"
            :aria-label="dutyType.name"
            class="duty-type-btn min-h-11 px-2.5 py-1 rounded-md text-xs font-medium flex items-center gap-1.5 cursor-pointer"
            :class="{
              'duty-type-btn-selected': selectedDutyType === dutyType.name,
            }"
            :style="{
              color: 'var(--dp-text-primary)',
              backgroundColor: selectedDutyType === dutyType.name && dutyType.color ? dutyType.color + '30' : undefined
            }"
          >
            <span
              class="inline-block w-3 h-3 rounded border"
              :style="{ backgroundColor: dutyType.color || 'var(--dp-duty-fallback)', borderColor: 'var(--dp-border-secondary)' }"
            ></span>
            {{ dutyTypeLabel(dutyType, isMyCalendar) }}
          </button>
        </div>
      </div>
    </div>

        <div ref="contentRef" class="day-detail-modal-content px-3 py-2.5 sm:p-4 overflow-y-auto overflow-x-hidden flex-1 min-h-0">

          <ScheduleList
            v-if="!isCreateMode && !isEditMode"
            :schedules="schedules"
            :can-edit="canEdit"
            :is-my-calendar="isMyCalendar"
            :member-id="memberId"
            :is-logged-in="isLoggedIn"
            :viewer-member-id="viewerMemberId"
            @edit="startEditMode"
            @delete="(schedule) => emit('deleteSchedule', schedule)"
            @reorder="(scheduleIds) => emit('reorderSchedules', scheduleIds)"
            @request-untag="requestUntag"
            @report="(schedule) => emit('reportSchedule', schedule)"
          />

          <section v-if="hasVersionConflict && latestEditingSchedule" class="mb-3 rounded-lg border border-dp-border-primary bg-dp-bg-tertiary p-3 text-sm">
            <h3 class="font-semibold text-dp-text-primary">{{ t('duty.schedule.list.latestVersion') }}</h3>
            <p class="mt-2 font-medium break-words text-dp-text-primary">{{ latestEditingSchedule.content }}</p>
            <p class="mt-1 whitespace-pre-wrap break-words text-dp-text-secondary">{{ latestEditingSchedule.description }}</p>
            <p class="mt-2 text-dp-text-secondary">{{ formatDisplayDateRange(latestEditingSchedule.startDateTime, latestEditingSchedule.endDateTime) }}</p>
            <button type="button" class="mt-3 cursor-pointer text-dp-accent underline" @click="reloadLatestSchedule">{{ t('duty.schedule.list.reloadLatest') }}</button>
          </section>
          <p v-if="isEditMode && editingSchedule?.isTagged" class="mb-3 text-sm text-dp-text-secondary">{{ t('duty.schedule.list.editingOwner', { name: editingSchedule.taggedBy || '' }) }}</p>
          <ScheduleForm
            v-if="isCreateMode || isEditMode"
            ref="scheduleFormRef"
            :form="newSchedule"
            :edit-attachments="editAttachments"
            :visibility-options="visibilityOptions"
            :is-edit-mode="isEditMode"
            :friends="friends"
            :can-tag-friends="canManageTags"
            :selected-tag-summaries="selectedTagSummaries"
            @upload-start="handleUploadStart"
            @upload-complete="handleUploadComplete"
            @error="handleUploadError"
            @date-picker-backdrop-dismiss="markDatePickerBackdropDismissPending"
          />
        </div>

        <InlineErrorMessage v-if="isCreateMode || isEditMode" :message="saveError" />
        <div
          v-if="canEdit || isCreateMode || isEditMode"
          class="day-detail-modal-footer modal-footer-safe px-3 py-2.5 sm:p-4 flex-shrink-0 border-t border-dp-border-primary"
        >
          <div v-if="!isCreateMode && !isEditMode && canEdit" class="flex justify-end">
            <button
              @click="startCreateMode"
              class="m-btn m-btn-primary flex items-center justify-center gap-2 w-full sm:w-auto px-4 py-2 bg-dp-success text-dp-text-on-dark rounded-lg hover:bg-dp-success-hover transition cursor-pointer"
            >
              <Plus class="w-4 h-4" />
              <span>{{ t('duty.schedule.dayDetail.add') }}</span>
            </button>
          </div>
          <div v-else-if="isCreateMode || isEditMode" class="flex justify-end gap-2">
            <button
              @click="cancelEdit"
              :disabled="isScheduleFormBusy()"
              class="m-btn m-btn-outline flex-1 sm:flex-none px-4 py-2 rounded-lg transition btn-outline cursor-pointer disabled:cursor-not-allowed disabled:opacity-50"
            >
              <span>{{ t('common.actions.cancel') }}</span>
            </button>
            <button
              ref="saveButtonRef"
              @click="saveSchedule"
              :disabled="isScheduleSaveDisabled"
              :aria-label="t('duty.schedule.actions.save')"
              aria-keyshortcuts="Control+Enter Meta+Enter"
              class="m-btn m-btn-primary flex-1 sm:flex-none inline-flex items-center justify-center gap-2 whitespace-nowrap px-4 py-2 bg-dp-accent text-dp-text-on-dark rounded-lg hover:bg-dp-accent-hover transition disabled:opacity-50 disabled:cursor-not-allowed cursor-pointer"
            >
              <span>{{ isUploading ? t('duty.common.uploading') : t('duty.schedule.actions.save') }}</span>
              <SaveShortcutHint />
            </button>
          </div>
        </div>
  </BaseModal>
</template>

<style scoped>
.day-detail-title {
  container: day-detail / inline-size;
}

.day-detail-heading {
  white-space: nowrap;
}

@container day-detail (max-width: 15rem) {
  .day-detail-heading {
    flex-direction: column;
    align-items: flex-start;
    gap: 0.125rem;
  }

  .day-detail-heading span {
    padding: 0;
    background: transparent;
  }
}

@media (max-width: 639px) {
  .day-detail-modal-header {
    padding: 0.75rem 0.875rem;
  }

  .day-detail-modal-content {
    padding: 0.625rem 0.875rem;
  }

  .day-detail-modal-footer {
    padding-top: 0.625rem;
    padding-left: 0.875rem;
    padding-right: 0.875rem;
  }

  .modal-inline-error + .day-detail-modal-footer {
    border-top: 0;
  }
}

</style>
