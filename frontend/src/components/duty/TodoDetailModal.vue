<script setup lang="ts">
import { ref, computed, nextTick, shallowRef, watch } from 'vue'
import {
  X,
  MoreHorizontal,
  Pencil,
  Siren,
  Trash2,
  List,
  Calendar,
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  Plus,
} from '@lucide/vue'
import { useI18n } from 'vue-i18n'
import BaseModal from '@/components/common/BaseModal.vue'
import OverflowMenu from '@/components/common/OverflowMenu.vue'
import FileUploader from '@/components/common/FileUploader.vue'
import AttachmentGrid from '@/components/common/AttachmentGrid.vue'
import CharacterCounter from '@/components/common/CharacterCounter.vue'
import DatePickerField from '@/components/common/DatePickerField.vue'
import FriendTagSelector from '@/components/common/FriendTagSelector.vue'
import SaveShortcutHint from '@/components/common/SaveShortcutHint.vue'
import ProfileAvatar from '@/components/common/ProfileAvatar.vue'
import CopyTextButton from '@/components/common/CopyTextButton.vue'
import TodoStatusPicker from '@/components/todo/TodoStatusPicker.vue'
import TodoAssigneePicker, { type AssigneeCandidate } from '@/components/todo/TodoAssigneePicker.vue'
import TodoAssigneeEditor, { type TodoParticipant } from '@/components/todo/TodoAssigneeEditor.vue'
import TodoParticipantsSheet from '@/components/todo/TodoParticipantsSheet.vue'
import { attachmentApi } from '@/api/attachment'
import { todoApi } from '@/api/todo'
import { useSwal } from '@/composables/useSwal'
import { useIsPhone } from '@/composables/useIsPhone'
import { useSaveShortcut } from '@/composables/useSaveShortcut'
import { hasUnsavedTodoChanges } from '@/utils/formDismissal'
import { formatDisplayDate, formatDisplayDateTime } from '@/utils/date'
import { useTouchedFields } from '@/composables/useTouchedFields'
import type { TagMemberLike } from '@/utils/tagMembers'
import type { NormalizedAttachment, TaggableFriend, Todo as TodoDto, TodoStatus } from '@/types'

type TodoDetailItem = Omit<TodoDto, 'attachments'>

const { showWarning, showError, confirmAction } = useSwal()
const { t } = useI18n()
const isPhone = useIsPhone()

function getStatusLabel(status: string): string {
  switch (status) {
    case 'TODO':
      return t('duty.todo.status.todo')
    case 'IN_PROGRESS':
      return t('duty.todo.status.inProgress')
    case 'DONE':
      return t('duty.todo.status.done')
    default:
      return status
  }
}

interface Props {
  isOpen: boolean
  todo: TodoDetailItem | null
  friends?: TaggableFriend[]
  startInEditMode?: boolean
  showBackToList?: boolean
  canReport?: boolean
  canChangeStatus?: boolean
  statusChangePending?: boolean
  currentMemberId?: number | null
  currentMemberHasProfilePhoto?: boolean
  currentMemberProfilePhotoVersion?: number
}

const props = withDefaults(defineProps<Props>(), {
  startInEditMode: false,
  showBackToList: true,
  canReport: false,
  canChangeStatus: false,
  statusChangePending: false,
  friends: () => [],
  currentMemberId: null,
  currentMemberHasProfilePhoto: false,
  currentMemberProfilePhotoVersion: 0,
})

const emit = defineEmits<{
  (e: 'close'): void
  (e: 'update', data: {
    id: string
    title: string
    content: string
    status: TodoStatus
    dueDate?: string | null
    tagFriendIds?: number[]
    assigneeIds?: number[]
    attachmentSessionId?: string
    orderedAttachmentIds?: string[]
  }): void
  (e: 'delete', todo: Pick<TodoDetailItem, 'id' | 'title'>): void
  (e: 'untagSelf', todo: Pick<TodoDetailItem, 'id' | 'title'>): void
  (e: 'status-change', status: TodoStatus): void
  (e: 'report', todo: Pick<TodoDetailItem, 'id' | 'title'>): void
  (e: 'backToList'): void
  (e: 'assignees-updated', todo: TodoDto): void
}>()

const isEditMode = ref(false)
// Only an editor pushed from the detail view has a detail to go back to.
const isEditFromDetail = ref(false)
const editFields = useTouchedFields<'title'>()
const editTitle = ref('')
const editContent = ref('')
const editDueDate = ref('')
const editTagFriendIds = ref<number[]>([])
const editAssigneeIds = ref<number[]>([])
const editAttachments = ref<NormalizedAttachment[]>([])
const sessionId = ref<string | null>(null)
const isUploading = ref(false)
const fileUploaderRef = ref<InstanceType<typeof FileUploader> | null>(null)
const saveButtonRef = ref<HTMLButtonElement | null>(null)
const viewAttachments = ref<NormalizedAttachment[]>([])
const isLoadingAttachments = ref(false)
let isHandlingClose = false

useSaveShortcut(saveButtonRef)

function memberIdsOf(members: TodoDetailItem['tags'] | undefined): number[] {
  return (members ?? []).flatMap((member) => member.id == null ? [] : [member.id])
}

// Tags include every assignee other than the owner, so the editor keeps them as tags too.
function splitPeople(todo: TodoDetailItem) {
  return {
    assigneeIds: memberIdsOf(todo.assignees),
    tagFriendIds: memberIdsOf(todo.tags),
  }
}

function resetEditPeople(todo: TodoDetailItem) {
  const people = splitPeople(todo)
  editAssigneeIds.value = people.assigneeIds
  editTagFriendIds.value = people.tagFriendIds
}

function hasUnsavedEditChanges() {
  if (!props.todo || !isEditMode.value) return false
  const initialPeople = splitPeople(props.todo)
  return hasUnsavedTodoChanges(
    {
      title: props.todo.title,
      content: props.todo.content,
      status: props.todo.status,
      dueDate: props.todo.dueDate || '',
      tagFriendIds: initialPeople.tagFriendIds,
      assigneeIds: initialPeople.assigneeIds,
    },
    {
      title: editTitle.value,
      content: editContent.value,
      status: props.todo.status,
      dueDate: editDueDate.value,
      tagFriendIds: editTagFriendIds.value,
      assigneeIds: editAssigneeIds.value,
    },
    viewAttachments.value.map((attachment) => attachment.id),
    editAttachments.value.map((attachment) => attachment.id),
    sessionId.value !== null,
  )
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

const selectedTagSummaries = computed(() => {
  return editTagFriendIds.value.flatMap((id) => {
    const friend = props.friends.find((candidate) => candidate.id === id)
    return friend ? [{ id: friend.id, name: friend.name }] : []
  })
})

const isEditTitleMissing = computed(() => !editTitle.value.trim())
const showEditTitleInvalid = computed(() => editFields.showInvalid('title', isEditTitleMissing.value))
const isEditSaveDisabled = computed(() => {
  return isEditTitleMissing.value || isUploading.value || props.statusChangePending
})

watch(
  () => props.isOpen,
  async (open) => {
    if (open && props.todo) {
      editTitle.value = props.todo.title
      editContent.value = props.todo.content
      editDueDate.value = props.todo.dueDate || ''
      resetEditPeople(props.todo)
      sessionId.value = null
      isUploading.value = false
      isEditFromDetail.value = false
      editFields.reset()

      // Load attachments from API
      await loadAttachments()

      if (props.startInEditMode && !props.todo.isTagged) {
        isEditMode.value = true
      } else {
        isEditMode.value = false
      }
    }
  }
)

// The to-do and attachment state the loaded list belongs to. A board update replaces the
// whole to-do on every status change; reloading then would make the
// attachments flicker, so only a different to-do or attachment state triggers a reload.
let loadedAttachmentKey: string | null = null
// The to-do a save emits does not carry its attachments, so an edit that changed them
// reloads once the saved to-do arrives.
let reloadAttachmentsAfterSave = false

function attachmentKeyOf(todo: TodoDetailItem) {
  return `${todo.id}:${todo.hasAttachments}`
}

watch(
  () => props.todo,
  async (newTodo, oldTodo) => {
    if (!props.isOpen || !newTodo || !oldTodo) return
    if (newTodo.id === oldTodo.id) {
      // Same todo was updated: reset the edit fields to it
      editTitle.value = newTodo.title
      editContent.value = newTodo.content
      editDueDate.value = newTodo.dueDate || ''
      resetEditPeople(newTodo)
    }
    if (reloadAttachmentsAfterSave || attachmentKeyOf(newTodo) !== loadedAttachmentKey) {
      reloadAttachmentsAfterSave = false
      await loadAttachments()
    }
  },
  { deep: true }
)

async function loadAttachments() {
  if (!props.todo) return
  loadedAttachmentKey = attachmentKeyOf(props.todo)
  isLoadingAttachments.value = true
  viewAttachments.value = []
  try {
    viewAttachments.value = await attachmentApi.listAttachments('TODO', props.todo.id)
    editAttachments.value = [...viewAttachments.value]
  } catch (error) {
    console.error('Failed to load attachments:', error)
    viewAttachments.value = []
    editAttachments.value = []
  } finally {
    isLoadingAttachments.value = false
  }
}

const isTaggedTodo = computed(() => props.todo?.isTagged ?? false)

// The tagged viewer's actions start at the footer's left edge unless the back button pushes them
// right (a phone footer spans the width), so the menu opens toward the inside of the modal.
const reportMenuAlign = computed(() => isTaggedTodo.value && !props.showBackToList && !isPhone.value ? 'left' : 'right')

const statusText = computed(() => {
  const todo = props.todo
  if (!todo) return ''
  const label = getStatusLabel(todo.status)
  return todo.status === 'DONE' && todo.completedDate ? `${label} (${formatDisplayDate(todo.completedDate)})` : label
})

const statusBadgeClass = computed(() => {
  switch (props.todo?.status) {
    case 'IN_PROGRESS':
      return 'bg-dp-warning-soft text-dp-warning'
    case 'DONE':
      return 'bg-dp-success-soft text-dp-success'
    default:
      return 'bg-dp-bg-tertiary text-dp-text-primary'
  }
})

function selfCandidate(id: number, name: string): AssigneeCandidate {
  return {
    id,
    name,
    hasProfilePhoto: props.currentMemberHasProfilePhoto,
    profilePhotoVersion: props.currentMemberProfilePhotoVersion,
  }
}

// The viewer always reads "Me", with the signed-in member's photo.
function toPerson(member: TagMemberLike, key: string, isAuthor: boolean): TodoParticipant {
  const id = member.id ?? null
  const isViewer = id != null && id === props.currentMemberId
  return {
    key,
    id,
    name: isViewer ? t('duty.todo.labels.me') : member.name,
    hasProfilePhoto: isViewer ? props.currentMemberHasProfilePhoto : member.hasProfilePhoto ?? false,
    profilePhotoVersion: isViewer ? props.currentMemberProfilePhotoVersion : member.profilePhotoVersion ?? 0,
    isAuthor,
  }
}

const authorName = computed(() => {
  if (!props.todo) return ''
  if (!props.todo.isTagged) return t('duty.todo.labels.authorSelf')
  return props.todo.taggedByMember?.name || props.todo.owner
})

// The author first, then every tagged member in tag order; each person once.
const participants = computed<TodoParticipant[]>(() => {
  const todo = props.todo
  if (!todo) return []
  const seenIds = new Set<number>()
  const people: TodoParticipant[] = []
  const add = (person: TodoParticipant) => {
    if (person.id != null) {
      if (seenIds.has(person.id)) return
      seenIds.add(person.id)
    }
    people.push(person)
  }

  if (!todo.isTagged) {
    add({ ...toPerson({ id: props.currentMemberId, name: '' }, `todo-author-${todo.id}`, true), name: t('duty.todo.labels.me') })
  } else if (todo.taggedByMember?.name) {
    add(toPerson(todo.taggedByMember, `todo-author-${todo.id}`, true))
  } else if (todo.owner) {
    add(toPerson({ id: null, name: todo.owner }, `todo-author-${todo.id}`, true))
  }
  todo.tags.forEach((tag, index) => {
    if (tag.name) add(toPerson(tag, `todo-participant-${tag.id ?? `${todo.id}-${index}`}`, false))
  })
  return people
})

const assigneeRows = computed<TodoParticipant[]>(() => {
  const todo = props.todo
  if (!todo) return []
  return todo.assignees
    .filter((assignee) => assignee.name)
    .map((assignee, index) => toPerson(assignee, `todo-assignee-${assignee.id ?? `${todo.id}-${index}`}`, false))
})

const assigneeIds = computed(() => memberIdsOf(props.todo?.assignees))

// "{author} and {n} others"; just the author's name when nobody else takes part.
const participantsSummary = computed(() => {
  const [author, ...others] = participants.value
  if (!author) return ''
  if (others.length === 0) return author.name
  return t('duty.todo.labels.participantsSummary', {
    name: author.name,
    others: t('duty.todo.labels.participantsSummaryOthers', { count: others.length }, others.length),
  })
})

const visibleStackParticipants = computed(() => participants.value.slice(0, 4))

const isEditingAssignees = ref(false)
const isSavingAssignees = ref(false)
const isParticipantsSheetOpen = ref(false)
// 변경 or + 담당자 지정, whichever the current layout and assignees show; focus returns here
// when an edit ends. Both hide while editing, and a save can swap one for the other.
const assigneeTrigger = shallowRef<HTMLElement | null>(null)
// The control that opened the participants sheet, taken from the click so focus can return to it.
const participantsSheetAnchor = shallowRef<HTMLElement | null>(null)

function setAssigneeTrigger(element: unknown) {
  assigneeTrigger.value = element as HTMLElement | null
}

function startAssigneeEdit() {
  if (props.statusChangePending) return
  isEditingAssignees.value = true
}

function finishAssigneeEdit() {
  isEditingAssignees.value = false
  void nextTick(() => assigneeTrigger.value?.focus?.())
}

function openParticipantsSheet(event?: Event) {
  participantsSheetAnchor.value = (event?.currentTarget as HTMLElement | null | undefined) ?? null
  isParticipantsSheetOpen.value = true
}

function cancelAssigneeEdit() {
  if (isSavingAssignees.value) return
  finishAssigneeEdit()
}

async function saveAssignees(ids: number[]) {
  const todo = props.todo
  if (!todo || isSavingAssignees.value) return
  const current = assigneeIds.value
  if (ids.length === current.length && ids.every((id) => current.includes(id))) {
    finishAssigneeEdit()
    return
  }

  isSavingAssignees.value = true
  try {
    const updated = await todoApi.replaceAssignees(todo.id, ids)
    emit('assignees-updated', updated)
    finishAssigneeEdit()
  } catch {
    // Edit mode stays with its selection so the member can retry.
    showError(t('duty.todo.messages.replaceAssigneesFailed'))
  } finally {
    isSavingAssignees.value = false
  }
}

// Closing the modal or moving to another to-do discards the edit.
watch(
  () => [props.isOpen, props.todo?.id] as const,
  ([open, id], [, previousId]) => {
    if (!open || id !== previousId) {
      isEditingAssignees.value = false
      isParticipantsSheetOpen.value = false
    }
  },
)

// Friends are tagged first; only the owner and the tagged members, in tag order, can be assigned.
const editAssigneeCandidates = computed<AssigneeCandidate[]>(() => {
  const me: AssigneeCandidate[] = props.currentMemberId != null ? [selfCandidate(props.currentMemberId, '')] : []
  // A tag kept from before may no longer be a friend; the to-do's own record names it.
  const knownMembers = [...props.friends, ...(props.todo?.tags ?? [])]
  const tagged = editTagFriendIds.value.flatMap((id) => {
    const member = knownMembers.find((candidate) => candidate.id === id)
    return member ? [{ ...member, id }] : []
  })
  return [...me, ...tagged]
})

const showsEditAssigneeTagHint = computed(() => props.friends.length > 0 && editTagFriendIds.value.length === 0)

// Untagging a member also unassigns them; unassigning keeps the tag.
watch(editTagFriendIds, (ids, previousIds) => {
  const untagged = previousIds.filter((id) => !ids.includes(id))
  if (untagged.length === 0) return
  editAssigneeIds.value = editAssigneeIds.value.filter((id) => !untagged.includes(id))
})

function enterEditMode() {
  if (!props.todo || props.todo.isTagged || props.statusChangePending) return
  isEditMode.value = true
  isEditFromDetail.value = true
  isEditingAssignees.value = false
  editFields.reset()
  editTitle.value = props.todo.title
  editContent.value = props.todo.content
  editDueDate.value = props.todo.dueDate || ''
  resetEditPeople(props.todo)
  editAttachments.value = [...viewAttachments.value]
  sessionId.value = null
  isUploading.value = false
}

async function cancelEdit() {
  if (isHandlingClose || isUploading.value) return
  isHandlingClose = true
  try {
    if (hasUnsavedEditChanges() && !(await confirmDiscardChanges())) return

    await fileUploaderRef.value?.discardSession()
    isEditMode.value = false
    isEditFromDetail.value = false
    if (props.todo) {
      editTitle.value = props.todo.title
      editContent.value = props.todo.content
      editDueDate.value = props.todo.dueDate || ''
      resetEditPeople(props.todo)
      editAttachments.value = [...viewAttachments.value]
    }
    sessionId.value = null
    isUploading.value = false
  } finally {
    isHandlingClose = false
  }
}

function saveEdit() {
  if (!props.todo) return
  if (props.statusChangePending) return
  if (!editTitle.value.trim()) {
    return
  }
  if (isUploading.value) {
    showWarning(t('duty.todo.warnings.uploadInProgress'))
    return
  }

  const orderedAttachmentIds = editAttachments.value.map((a) => a.id)
  const viewAttachmentIds = viewAttachments.value.map((a) => a.id)
  reloadAttachmentsAfterSave = sessionId.value !== null
    || orderedAttachmentIds.join() !== viewAttachmentIds.join()

  emit('update', {
    id: props.todo.id,
    title: editTitle.value.trim(),
    content: editContent.value.trim(),
    status: props.todo.status,
    dueDate: editDueDate.value || null,
    tagFriendIds: [...editTagFriendIds.value],
    assigneeIds: [...editAssigneeIds.value],
    attachmentSessionId: sessionId.value || undefined,
    orderedAttachmentIds: orderedAttachmentIds,
  })

  // Cleanup after save
  if (fileUploaderRef.value) {
    fileUploaderRef.value.cleanup()
  }
  isEditMode.value = false
  isEditFromDetail.value = false
  sessionId.value = null
  isUploading.value = false
}

async function handleClose() {
  // A late assignee response would land on whichever to-do is open by then.
  if (isHandlingClose || isUploading.value || isSavingAssignees.value) return
  isHandlingClose = true
  try {
    if (hasUnsavedEditChanges() && !(await confirmDiscardChanges())) return

    if (isEditMode.value) {
      await fileUploaderRef.value?.discardSession()
    }
    isEditMode.value = false
    isEditFromDetail.value = false
    sessionId.value = null
    isUploading.value = false
    emit('close')
  } finally {
    isHandlingClose = false
  }
}

function onSessionCreated(sid: string) {
  sessionId.value = sid
}

function onAttachmentsUpdate(newAttachments: NormalizedAttachment[]) {
  editAttachments.value = newAttachments
}

function onUploadStart() {
  isUploading.value = true
}

function onUploadComplete() {
  isUploading.value = false
}

function onUploadError(message: string) {
  showError(message)
}
</script>

<template>
  <BaseModal
    :is-open="isOpen && !!todo"
    :size="isEditMode ? 'xl' : '3xl'"
    height="default"
    aria-labelledby="todo-detail-modal-title"
    @close="handleClose"
  >
    <template v-if="todo">
      <div class="modal-header">
        <button
          v-if="isEditMode && isEditFromDetail"
          type="button"
          class="modal-back-btn m-only"
          :aria-label="t('common.navigation.back')"
          :title="t('common.navigation.back')"
          :disabled="isUploading"
          @click="cancelEdit"
        >
          <ChevronLeft class="w-6 h-6" aria-hidden="true" />
        </button>
        <div class="min-w-0 flex-1">
          <div class="flex flex-wrap items-center gap-2">
            <h2 id="todo-detail-modal-title" class="truncate">{{ todo.title }}</h2>
          </div>
          <p class="mt-1 text-xs text-dp-text-muted">
            {{ t('duty.todo.labels.createdBy', { name: authorName, dateTime: formatDisplayDateTime(todo.createdDate) }) }}
          </p>
        </div>
        <button
          type="button"
          @click="handleClose"
          class="p-2 hover-close-btn rounded-full transition flex-shrink-0 cursor-pointer disabled:cursor-not-allowed disabled:opacity-50"
          :disabled="isUploading || isSavingAssignees"
          :aria-label="t('common.actions.close')"
          :title="t('common.actions.close')"
        >
          <X class="w-6 h-6 text-dp-text-primary" />
        </button>
      </div>

      <!-- On desktop the grid row grows with the taller column, so the side column's background and
           bottom padding run to the end of the scroll; a stretched flex row stops at the scroll box. -->
      <div
        v-if="!isEditMode"
        class="todo-detail-body min-h-0 flex-1 overflow-x-hidden overflow-y-auto"
        :class="isPhone ? 'space-y-4 p-3' : 'grid grid-cols-[minmax(0,1fr)_auto]'"
      >
        <dl
          v-if="isPhone"
          class="todo-detail-properties overflow-hidden rounded-xl border border-dp-border-primary bg-dp-bg-secondary"
        >
          <div class="todo-detail-property">
            <dt class="todo-detail-property-label">{{ t('duty.todo.fields.status') }}</dt>
            <dd class="min-w-0">
              <TodoStatusPicker
                v-if="canChangeStatus"
                :status="todo.status"
                :disabled="statusChangePending"
                @change="emit('status-change', $event)"
              />
              <span v-else class="todo-detail-status-badge" :class="statusBadgeClass">
                <CheckCircle2 v-if="todo.status === 'DONE'" class="h-4 w-4 flex-shrink-0" aria-hidden="true" />
                {{ statusText }}
              </span>
            </dd>
          </div>
          <div v-if="todo.dueDate" class="todo-detail-property">
            <dt class="todo-detail-property-label">{{ t('duty.todo.labels.due') }}</dt>
            <dd class="min-w-0 text-sm" :class="todo.isOverdue ? 'font-medium text-dp-danger' : 'text-dp-text-primary'">
              {{ formatDisplayDate(todo.dueDate) }}
              <span v-if="todo.isOverdue">({{ t('duty.todo.labels.overdue') }})</span>
            </dd>
          </div>
          <div
            class="todo-detail-property"
            :class="{ 'todo-detail-property--editing': isEditingAssignees }"
          >
            <dt class="todo-detail-property-label">{{ t('duty.todo.fields.assignees') }}</dt>
            <dd v-if="isEditingAssignees" class="todo-detail-property-editor min-w-0">
              <TodoAssigneeEditor
                :participants="participants"
                :selected-ids="assigneeIds"
                :saving="isSavingAssignees"
                @save="saveAssignees"
                @cancel="cancelAssigneeEdit"
              />
            </dd>
            <dd v-else class="flex min-w-0 items-center gap-2">
              <template v-if="assigneeRows.length > 0">
                <ul class="todo-detail-assignees flex min-w-0 flex-1 flex-wrap gap-x-3 gap-y-1.5">
                  <li
                    v-for="person in assigneeRows"
                    :key="person.key"
                    class="flex min-w-0 items-center gap-1.5 text-sm text-dp-text-primary"
                  >
                    <ProfileAvatar
                      :member-id="person.id"
                      :name="person.name"
                      :has-profile-photo="person.hasProfilePhoto"
                      :profile-photo-version="person.profilePhotoVersion"
                      size="sm"
                      aria-hidden="true"
                    />
                    <span class="min-w-0 truncate">{{ person.name }}</span>
                  </li>
                </ul>
                <button
                  :ref="setAssigneeTrigger"
                  type="button"
                  class="todo-detail-change-button -mr-1 min-h-11 shrink-0 px-3"
                  :disabled="statusChangePending"
                  @click="startAssigneeEdit"
                >{{ t('common.actions.change') }}</button>
              </template>
              <button
                v-else
                :ref="setAssigneeTrigger"
                type="button"
                class="todo-detail-assign-button flex min-h-11 w-full cursor-pointer items-center justify-center gap-1.5 rounded-lg border border-dashed border-dp-accent-border bg-dp-accent-soft px-3 text-sm font-bold text-dp-accent transition hover:bg-dp-accent-soft-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring disabled:cursor-not-allowed disabled:opacity-50"
                :disabled="statusChangePending"
                @click="startAssigneeEdit"
              >
                <Plus class="h-4 w-4 flex-shrink-0" aria-hidden="true" />
                {{ t('duty.todo.actions.assign') }}
              </button>
            </dd>
          </div>
          <div v-if="!isEditingAssignees" class="todo-detail-property">
            <dt class="todo-detail-property-label">{{ t('duty.todo.fields.participants') }}</dt>
            <dd class="min-w-0">
              <button
                type="button"
                class="todo-detail-participants-button flex min-h-11 w-full cursor-pointer items-center gap-2 rounded-lg text-left text-sm text-dp-text-primary transition hover:bg-dp-bg-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
                aria-haspopup="dialog"
                :aria-expanded="isParticipantsSheetOpen"
                @click="openParticipantsSheet"
              >
                <span class="flex shrink-0 -space-x-2" aria-hidden="true">
                  <span
                    v-for="person in visibleStackParticipants"
                    :key="person.key"
                    class="todo-detail-avatar-stack-item rounded-full"
                  >
                    <ProfileAvatar
                      :member-id="person.id"
                      :name="person.name"
                      :has-profile-photo="person.hasProfilePhoto"
                      :profile-photo-version="person.profilePhotoVersion"
                      size="sm"
                    />
                  </span>
                </span>
                <span class="min-w-0 flex-1 truncate">{{ participantsSummary }}</span>
                <ChevronRight class="h-4 w-4 shrink-0 text-dp-text-muted" aria-hidden="true" />
              </button>
            </dd>
          </div>
        </dl>

        <div class="todo-detail-main min-w-0 flex-1 space-y-4" :class="{ 'p-5': !isPhone }">
          <div v-if="todo.content" class="flex items-start gap-2">
            <p class="flex-1 min-w-0 whitespace-pre-wrap break-all text-dp-text-primary">{{ todo.content }}</p>
            <CopyTextButton :text="todo.content" class="shrink-0" />
          </div>

          <div v-if="isLoadingAttachments" class="text-sm text-dp-text-secondary">
            {{ t('duty.todo.labels.loadingAttachments') }}
          </div>
          <AttachmentGrid
            v-else
            :attachments="viewAttachments"
            :columns="2"
          />
        </div>

        <aside
          v-if="!isPhone"
          class="todo-detail-aside w-60 shrink-0 space-y-5 border-l border-dp-border-primary bg-dp-bg-secondary p-4 md:w-64 md:p-5"
        >
          <section>
            <h3 class="todo-detail-aside-label">{{ t('duty.todo.fields.status') }}</h3>
            <TodoStatusPicker
              v-if="canChangeStatus"
              :status="todo.status"
              :disabled="statusChangePending"
              @change="emit('status-change', $event)"
            />
            <span v-else class="todo-detail-status-badge" :class="statusBadgeClass">
              <CheckCircle2 v-if="todo.status === 'DONE'" class="h-4 w-4 flex-shrink-0" aria-hidden="true" />
              {{ statusText }}
            </span>
          </section>

          <section v-if="todo.dueDate">
            <h3 class="todo-detail-aside-label">{{ t('duty.todo.labels.due') }}</h3>
            <p class="flex items-center gap-1.5 text-sm" :class="todo.isOverdue ? 'font-medium text-dp-danger' : 'text-dp-text-primary'">
              <Calendar class="h-4 w-4 flex-shrink-0" :class="todo.isOverdue ? '' : 'text-dp-text-muted'" aria-hidden="true" />
              <span>
                {{ formatDisplayDate(todo.dueDate) }}
                <span v-if="todo.isOverdue">({{ t('duty.todo.labels.overdue') }})</span>
              </span>
            </p>
          </section>

          <section>
            <div class="mb-2 flex min-h-8 items-center justify-between gap-2">
              <h3 class="todo-detail-aside-label !mb-0">{{ t('duty.todo.fields.assignees') }}</h3>
              <button
                v-if="assigneeRows.length > 0 && !isEditingAssignees"
                :ref="setAssigneeTrigger"
                type="button"
                class="todo-detail-change-button -mr-2 min-h-8 px-2"
                :disabled="statusChangePending"
                @click="startAssigneeEdit"
              >{{ t('common.actions.change') }}</button>
            </div>
            <TodoAssigneeEditor
              v-if="isEditingAssignees"
              :participants="participants"
              :selected-ids="assigneeIds"
              :saving="isSavingAssignees"
              @save="saveAssignees"
              @cancel="cancelAssigneeEdit"
            />
            <ul v-else-if="assigneeRows.length > 0" class="todo-detail-assignees space-y-2">
              <li
                v-for="person in assigneeRows"
                :key="person.key"
                class="flex min-w-0 items-center gap-2 text-sm text-dp-text-primary"
              >
                <ProfileAvatar
                  :member-id="person.id"
                  :name="person.name"
                  :has-profile-photo="person.hasProfilePhoto"
                  :profile-photo-version="person.profilePhotoVersion"
                  size="sm"
                  aria-hidden="true"
                />
                <span class="min-w-0 truncate">{{ person.name }}</span>
              </li>
            </ul>
            <button
              v-else
              :ref="setAssigneeTrigger"
              type="button"
              class="todo-detail-assign-button flex min-h-10 w-full cursor-pointer items-center justify-center gap-1.5 rounded-lg border border-dashed border-dp-accent-border bg-dp-accent-soft px-3 text-sm font-bold text-dp-accent transition hover:bg-dp-accent-soft-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring disabled:cursor-not-allowed disabled:opacity-50"
              :disabled="statusChangePending"
              @click="startAssigneeEdit"
            >
              <Plus class="h-4 w-4 flex-shrink-0" aria-hidden="true" />
              {{ t('duty.todo.actions.assign') }}
            </button>
          </section>

          <section v-if="!isEditingAssignees">
            <h3 class="todo-detail-aside-label">{{ t('duty.todo.labels.participantsCount', { count: participants.length }) }}</h3>
            <ul class="todo-detail-participants space-y-2">
              <li
                v-for="person in participants"
                :key="person.key"
                class="flex min-w-0 items-center gap-2 text-sm text-dp-text-primary"
              >
                <ProfileAvatar
                  :member-id="person.id"
                  :name="person.name"
                  :has-profile-photo="person.hasProfilePhoto"
                  :profile-photo-version="person.profilePhotoVersion"
                  size="sm"
                  aria-hidden="true"
                />
                <span class="min-w-0 truncate">{{ person.name }}</span>
                <span
                  v-if="person.isAuthor"
                  class="shrink-0 rounded-full bg-dp-bg-tertiary px-2 py-0.5 text-[11px] font-bold text-dp-text-secondary"
                >{{ t('duty.todo.labels.authorBadge') }}</span>
              </li>
            </ul>
          </section>
        </aside>
      </div>

      <div v-else class="modal-body-form-compact">
        <div>
          <label class="form-label">
            {{ t('duty.todo.fields.title') }} <span class="text-dp-danger">*</span>
            <CharacterCounter :current="editTitle.length" :max="50" />
          </label>
          <input
            v-model="editTitle"
            type="text"
            maxlength="50"
            class="form-control"
            :aria-invalid="showEditTitleInvalid"
            @blur="editFields.touch('title')"
          />
        </div>

        <div>
          <label class="form-label">{{ t('duty.todo.fields.content') }}</label>
          <textarea
            v-model="editContent"
            rows="6"
            class="form-control"
          ></textarea>
        </div>

        <div>
          <label class="form-label">
            <Calendar class="w-4 h-4 inline-block mr-1 -mt-0.5" />
            {{ t('duty.todo.fields.dueDate') }}
          </label>
          <DatePickerField
            v-model="editDueDate"
            :aria-label="t('duty.todo.fields.dueDate')"
          />
        </div>

        <div v-if="friends.length > 0 || editTagFriendIds.length > 0">
          <label class="block text-sm font-medium mb-2 text-dp-text-secondary">{{ t('duty.todo.fields.participants') }}</label>
          <FriendTagSelector
            v-model="editTagFriendIds"
            :friends="friends"
            :selected-summaries="selectedTagSummaries"
          />
        </div>

        <div v-if="editAssigneeCandidates.length > 0">
          <label class="form-label">{{ t('duty.todo.fields.assignees') }}</label>
          <TodoAssigneePicker
            v-model="editAssigneeIds"
            :candidates="editAssigneeCandidates"
            :current-member-id="props.currentMemberId"
          />
          <p v-if="showsEditAssigneeTagHint" class="mt-1 text-xs text-dp-text-muted">{{ t('duty.todo.labels.assigneeTagHint') }}</p>
        </div>

        <div>
          <label class="form-label">{{ t('duty.todo.fields.attachments') }}</label>
          <FileUploader
            v-if="isEditMode"
            ref="fileUploaderRef"
            context-type="TODO"
            :target-context-id="todo?.id"
            :existing-attachments="editAttachments"
            @session-created="onSessionCreated"
            @update:attachments="onAttachmentsUpdate"
            @upload-start="onUploadStart"
            @upload-complete="onUploadComplete"
            @error="onUploadError"
          />
        </div>
      </div>

      <div
        :class="[
          'modal-footer-safe',
          isEditMode
            ? 'modal-actions-compact modal-actions-end'
            : 'p-3 sm:p-4 flex-shrink-0 border-t border-dp-border-primary',
        ]"
      >
        <template v-if="!isEditMode">
          <div class="flex flex-wrap items-center justify-between gap-2">
            <button
              v-if="showBackToList"
              @click="emit('backToList')"
              :disabled="isSavingAssignees"
              class="flex min-h-11 w-full items-center justify-center gap-1 px-3 py-2 text-sm rounded-lg transition btn-outline cursor-pointer disabled:cursor-not-allowed disabled:opacity-50 sm:w-auto sm:flex-none"
              :title="t('duty.todo.actions.backToList')"
            >
              <List class="w-4 h-4" />
              <span class="whitespace-nowrap">{{ t('duty.todo.actions.list') }}</span>
            </button>

            <div
              class="todo-detail-footer-actions flex min-w-0 w-full items-stretch justify-end gap-2 sm:w-auto sm:flex-none"
              :class="{ 'sm:ml-auto': !isTaggedTodo }"
            >
              <div
                class="todo-detail-primary-actions grid min-w-0 flex-1 gap-2"
                :class="isTaggedTodo ? 'grid-cols-1' : 'grid-cols-2'"
              >
                <button
                  v-if="isTaggedTodo"
                  type="button"
                  class="todo-detail-primary-action flex min-h-11 min-w-0 w-full cursor-pointer items-center justify-center gap-1 rounded-lg border border-dp-danger-border bg-dp-danger-soft px-3 py-2 text-center text-sm font-bold text-dp-danger transition hover:bg-dp-danger-soft-hover disabled:cursor-not-allowed disabled:opacity-50"
                  @click="emit('untagSelf', { id: todo.id, title: todo.title })"
                  :disabled="statusChangePending || isSavingAssignees"
                >
                  <X class="h-4 w-4 flex-shrink-0" />
                  <span class="min-w-0 whitespace-normal break-words text-center leading-tight">{{ t('duty.todo.actions.removeTag') }}</span>
                </button>

                <template v-if="!isTaggedTodo">
                  <button
                    @click="enterEditMode"
                    :disabled="statusChangePending || isSavingAssignees"
                    class="todo-detail-primary-action flex min-h-11 min-w-0 w-full cursor-pointer items-center justify-center gap-1 rounded-lg border border-dp-accent-border px-3 py-2 text-center text-sm text-dp-accent transition hover:bg-dp-accent-soft disabled:cursor-not-allowed disabled:opacity-50"
                  >
                    <Pencil class="w-4 h-4 flex-shrink-0" />
                    <span class="whitespace-nowrap">{{ t('duty.todo.actions.edit') }}</span>
                  </button>
                  <button
                    @click="emit('delete', { id: todo.id, title: todo.title })"
                    :disabled="statusChangePending || isSavingAssignees"
                    class="todo-detail-primary-action flex min-h-11 min-w-0 w-full cursor-pointer items-center justify-center gap-1 rounded-lg border border-dp-danger-border px-3 py-2 text-center text-sm text-dp-danger transition hover:bg-dp-danger-soft disabled:cursor-not-allowed disabled:opacity-50"
                  >
                    <Trash2 class="w-4 h-4 flex-shrink-0" />
                    <span class="whitespace-nowrap">{{ t('common.actions.delete') }}</span>
                  </button>
                </template>
              </div>

              <OverflowMenu
                v-if="canReport"
                class="shrink-0"
                :menu-label="t('report.actions.menu')"
                :disabled="statusChangePending"
                :align="reportMenuAlign"
                placement="above"
                trigger-class="todo-detail-report-trigger flex min-h-11 min-w-11 shrink-0 items-center justify-center rounded-lg px-2 py-2 text-sm transition btn-outline cursor-pointer disabled:cursor-not-allowed disabled:opacity-50"
              >
                <template #trigger>
                  <MoreHorizontal class="w-4 h-4" />
                </template>

                <button
                  v-if="canReport"
                  type="button"
                  role="menuitem"
                  class="flex w-full min-h-11 cursor-pointer items-center gap-2.5 px-4 py-2.5 text-left text-sm text-dp-danger transition hover:bg-dp-danger-soft"
                  @click="emit('report', { id: todo.id, title: todo.title })"
                >
                  <Siren class="h-4 w-4 flex-shrink-0" />
                  {{ t('report.actions.report') }}
                </button>
              </OverflowMenu>
            </div>
          </div>
        </template>
        <template v-else>
          <button
            type="button"
            @click="cancelEdit"
            :disabled="isUploading"
            class="m-btn m-btn-outline flex-1 sm:flex-none px-4 py-2 rounded-lg transition btn-outline cursor-pointer disabled:cursor-not-allowed disabled:opacity-50"
          >
            <span>{{ t('common.actions.cancel') }}</span>
          </button>
          <button
            ref="saveButtonRef"
            @click="saveEdit"
            :disabled="isEditSaveDisabled"
            aria-keyshortcuts="Control+Enter Meta+Enter"
            class="m-btn m-btn-primary flex-1 sm:flex-none inline-flex items-center justify-center gap-2 whitespace-nowrap px-4 py-2 bg-dp-accent text-dp-text-on-dark rounded-lg hover:bg-dp-accent-hover transition disabled:opacity-50 disabled:cursor-not-allowed cursor-pointer"
          >
            <span>{{ isUploading ? t('duty.common.uploading') : t('duty.todo.actions.save') }}</span>
            <SaveShortcutHint />
          </button>
        </template>
      </div>

      <TodoParticipantsSheet
        :open="isParticipantsSheetOpen"
        :participants="participants"
        :assignee-ids="assigneeIds"
        :anchor="participantsSheetAnchor"
        @close="isParticipantsSheetOpen = false"
      />
    </template>
  </BaseModal>
</template>

<style scoped>
.todo-detail-body {
  max-height: 580px;
}

/* The label column is as wide as the longest label, so the values (the participants summary
   above all) keep the room on a phone. Each row is a subgrid so the columns line up. */
.todo-detail-properties {
  display: grid;
  grid-template-columns: auto minmax(0, 1fr);
}

.todo-detail-property {
  display: grid;
  grid-column: 1 / -1;
  grid-template-columns: 4.75rem minmax(0, 1fr);
  grid-template-columns: subgrid;
  align-items: center;
  column-gap: 0.625rem;
  min-height: 3rem;
  padding: 0.25rem 0.75rem;
  border-top: 1px solid var(--dp-border-primary);
}

.todo-detail-property:first-child {
  border-top: 0;
}

/* While editing, the label sits on its own line and the checklist spans the whole table width. */
.todo-detail-property--editing {
  align-items: start;
  row-gap: 0.25rem;
  padding-top: 0.75rem;
  padding-bottom: 0.75rem;
}

.todo-detail-property-editor {
  grid-column: 1 / -1;
}

.todo-detail-property-label,
.todo-detail-aside-label {
  font-size: 0.75rem;
  font-weight: 600;
  color: var(--dp-text-muted);
}

.todo-detail-aside-label {
  margin-bottom: 0.5rem;
}

.todo-detail-change-button {
  display: inline-flex;
  align-items: center;
  border-radius: 0.375rem;
  font-size: 0.75rem;
  font-weight: 700;
  color: var(--dp-accent);
  cursor: pointer;
  transition: background-color 150ms;
}

.todo-detail-change-button:hover:not(:disabled) {
  background-color: var(--dp-accent-bg);
}

.todo-detail-change-button:focus-visible {
  outline: none;
  box-shadow: 0 0 0 2px var(--dp-accent-ring);
}

.todo-detail-change-button:disabled {
  cursor: not-allowed;
  opacity: 0.5;
}

.todo-detail-status-badge {
  display: inline-flex;
  align-items: center;
  gap: 0.25rem;
  min-height: 2.25rem;
  padding: 0.25rem 0.75rem;
  border-radius: 9999px;
  font-size: 0.875rem;
}

.todo-detail-avatar-stack-item {
  box-shadow: 0 0 0 2px var(--dp-bg-secondary);
}
</style>
