<script setup lang="ts">
import { ref, computed, onMounted, onBeforeUnmount, nextTick } from 'vue'
import { useI18n } from 'vue-i18n'
import Sortable from 'sortablejs'
import type { MoveEvent, SortableEvent } from 'sortablejs'
import { ListTodo, Clock, CheckCircle2, Plus, BrushCleaning, MoreHorizontal } from '@lucide/vue'
import { todoApi } from '@/api/todo'
import { friendApi, memberApi } from '@/api/member'
import { reportApi } from '@/api/report'
import { useSwal } from '@/composables/useSwal'
import { useContentFilterStore } from '@/stores/contentFilter'
import { useAuthStore } from '@/stores/auth'
import { useIsPhone } from '@/composables/useIsPhone'
import { useDragClickGuard } from '@/composables/useDragClickGuard'
import { resolveApiErrorMessage } from '@/utils/resolveApiError'
import KanbanColumn from '@/components/todo/KanbanColumn.vue'
import KanbanCard from '@/components/todo/KanbanCard.vue'
import TodoAddModal from '@/components/duty/TodoAddModal.vue'
import TodoDetailModal from '@/components/duty/TodoDetailModal.vue'
import ReportModal from '@/components/common/ReportModal.vue'
import OverflowMenu from '@/components/common/OverflowMenu.vue'
import ErrorState from '@/components/common/ErrorState.vue'
import type { TaggableFriend, Todo, TodoBoard, TodoStatus } from '@/types'
import type { ReportSubmission, ReportTarget } from '@/types/report'

const { t } = useI18n()
const { showSuccess, showError, confirmAction, toastSuccess } = useSwal()
const contentFilterStore = useContentFilterStore()
const authStore = useAuthStore()
const currentMemberId = computed(() => authStore.user?.id ?? null)
// The login state has no profile photo, so the Me pill in the assignee picker reads it from the member API.
const currentMemberHasProfilePhoto = ref(false)
const currentMemberProfilePhotoVersion = ref(0)
const dragClickGuard = useDragClickGuard()

const board = ref<TodoBoard | null>(null)
const boardScroller = ref<HTMLElement | null>(null)
const isLoading = ref(false)
const loadError = ref(false)
const isAddModalOpen = ref(false)
const addModalInitialStatus = ref<TodoStatus>('TODO')
const isDetailModalOpen = ref(false)
const selectedTodo = ref<Todo | null>(null)
const startInEditMode = ref(false)
const activeStatus = ref<TodoStatus>('IN_PROGRESS')
const friends = ref<TaggableFriend[]>([])
const pendingStatusTodoIds = ref<Set<string>>(new Set())
const reportTarget = ref<ReportTarget | null>(null)
const isSubmittingReport = ref(false)
const isClearingCompleted = ref(false)
const isPhone = useIsPhone()

let scrollRafId: number | null = null
let dragFocusRafId: number | null = null
let activeDragStatus: TodoStatus | null = null
let dragStartStatus: TodoStatus | null = null
let dragEdgeStatus: TodoStatus | null = null
let dragFocusTargetStatus: TodoStatus | null = null
let dragUsesTouchInput = false

let sortableInstances: Record<string, Sortable> = {}

const todoList = computed(() => board.value?.todo ?? [])
const inProgressList = computed(() => board.value?.inProgress ?? [])
const doneList = computed(() => board.value?.done ?? [])
const canReportSelectedTodo = computed(() => selectedTodo.value?.isTagged === true)

const counts = computed(() => board.value?.counts ?? { todo: 0, inProgress: 0, done: 0, total: 0 })
const statusTabs = computed<Array<{ status: TodoStatus; label: string; icon: typeof ListTodo }>>(() => [
  { status: 'TODO', label: t('todoBoard.statusShort.todo'), icon: ListTodo },
  { status: 'IN_PROGRESS', label: t('todoBoard.statusShort.inProgress'), icon: Clock },
  { status: 'DONE', label: t('todoBoard.statusShort.done'), icon: CheckCircle2 },
])

function getStatusCount(status: TodoStatus): number {
  switch (status) {
    case 'TODO':
      return counts.value.todo
    case 'IN_PROGRESS':
      return counts.value.inProgress
    case 'DONE':
      return counts.value.done
    default:
      return 0
  }
}

async function loadBoard() {
  isLoading.value = true
  loadError.value = false
  try {
    board.value = await todoApi.getBoard()
    await nextTick()
    initSortables()
    if (counts.value.total > 0 && getStatusCount(activeStatus.value) === 0) {
      activeStatus.value = getDefaultStatus()
    }
    // Use setTimeout to ensure DOM is fully rendered before scrolling on mobile
    setTimeout(() => {
      focusStatus(activeStatus.value, 'instant')
    }, 50)
  } catch (error) {
    console.error('Failed to load board:', error)
    // Without a board there is nothing to keep showing, so offer a retry instead of empty columns.
    if (!board.value) {
      loadError.value = true
    } else {
      showError(t('todoBoard.messages.loadFailed'))
    }
  } finally {
    isLoading.value = false
  }
}

function initSortables() {
  destroySortables()

  const columns: { ref: string; status: TodoStatus }[] = [
    { ref: 'todo-column', status: 'TODO' },
    { ref: 'in-progress-column', status: 'IN_PROGRESS' },
    { ref: 'done-column', status: 'DONE' },
  ]

  columns.forEach(({ ref: refName, status }) => {
    const el = document.querySelector(`[data-column="${status}"]`) as HTMLElement
    if (!el) return

    sortableInstances[refName] = Sortable.create(el, {
      group: 'kanban',
      animation: 200,
      draggable: '.kanban-card-wrapper',
      // A todo whose detail status request is pending must not start a second drag.
      filter: '.kanban-card-wrapper--status-pending',
      preventOnFilter: false,
      ghostClass: 'kanban-ghost',
      chosenClass: 'kanban-chosen',
      dragClass: 'kanban-drag',
      forceFallback: true,
      fallbackClass: 'kanban-fallback',
      fallbackOnBody: true,
      delay: 150,
      delayOnTouchOnly: true,
      touchStartThreshold: 4,
      scroll: true,
      scrollSensitivity: 80,
      scrollSpeed: 10,
      swapThreshold: 0.65,
      onStart: () => {
        activeDragStatus = null
        dragEdgeStatus = null
        dragStartStatus = activeStatus.value
        dragUsesTouchInput = false
        document.addEventListener('pointermove', handleDragPointerMove, { capture: true })
        document.addEventListener('touchmove', handleDragPointerMove, { capture: true, passive: false })
        dragClickGuard.startDrag()
      },
      onMove: handleDragMove,
      onEnd: (event) => {
        const previousActiveStatus = dragStartStatus
        removeDragPointerListeners()
        activeDragStatus = null
        dragEdgeStatus = null
        dragStartStatus = null
        dragUsesTouchInput = false
        dragClickGuard.endDrag()
        void handleDragEnd(event, previousActiveStatus)
      },
    })
  })
}

function handleDragMove(event: MoveEvent) {
  const toColumn = event.to.getAttribute('data-column') as TodoStatus | null
  if (!toColumn || toColumn === activeDragStatus) return

  // After edge navigation, Sortable can keep reporting the source list until the destination is
  // under the finger; that stale report must not undo the move.
  if (
    toColumn === dragStartStatus
    && activeDragStatus !== null
    && activeDragStatus !== dragStartStatus
  ) return

  activeDragStatus = toColumn
  // Only the horizontal scroll follows the target column; Sortable keeps handling the vertical
  // placement inside it.
  activeStatus.value = toColumn
  focusDraggedStatus(toColumn)
}

function handleDragPointerMove(event: PointerEvent | TouchEvent) {
  const touch = 'touches' in event ? event.touches[0] : undefined
  const clientX = touch?.clientX ?? (event as PointerEvent).clientX
  const isTouchInput = 'touches' in event || (event as PointerEvent).pointerType === 'touch'
  if (isTouchInput) dragUsesTouchInput = true
  const container = boardScroller.value
  if (!container || !Number.isFinite(clientX)) return
  if (container.scrollWidth <= container.clientWidth) return

  const rect = container.getBoundingClientRect()
  const insideViewport = clientX >= rect.left && clientX <= rect.right
  if (!insideViewport) {
    dragEdgeStatus = null
    return
  }

  const atLeadingEdge = clientX <= rect.left + 56
  const atTrailingEdge = clientX >= rect.right - 56
  if (!atLeadingEdge && !atTrailingEdge) {
    dragEdgeStatus = null
    return
  }
  if (isTouchInput && event.cancelable) event.preventDefault()
  if (dragEdgeStatus !== null) {
    focusDraggedStatus(dragEdgeStatus)
    return
  }

  const statuses: TodoStatus[] = ['TODO', 'IN_PROGRESS', 'DONE']
  const currentIndex = statuses.indexOf(activeStatus.value)
  if (currentIndex < 0) return

  const direction = atLeadingEdge ? -1 : 1
  const nextStatus = statuses[currentIndex + direction]
  if (!nextStatus) return

  dragEdgeStatus = nextStatus
  activeDragStatus = nextStatus
  focusDraggedStatus(nextStatus)
}

function focusDraggedStatus(status: TodoStatus) {
  activeStatus.value = status
  dragFocusTargetStatus = status

  // Mobile browsers may defer animation frames until the touch ends, so scroll in this touchmove.
  // Mouse dragging keeps the eased animation below.
  if (dragUsesTouchInput) {
    if (dragFocusRafId !== null) {
      window.cancelAnimationFrame(dragFocusRafId)
      dragFocusRafId = null
    }
    const container = boardScroller.value
    const target = container
      ?.querySelector(`[data-column="${status}"]`)
      ?.closest('.kanban-column') as HTMLElement | null
    if (!container || !target) {
      dragFocusTargetStatus = null
      return
    }

    const desiredLeft = target.offsetLeft - (container.clientWidth - target.clientWidth) / 2
    const maxLeft = Math.max(0, container.scrollWidth - container.clientWidth)
    const left = Math.min(Math.max(desiredLeft, 0), maxLeft)
    container.scrollLeft = left
    dragFocusTargetStatus = null
    return
  }

  if (dragFocusRafId !== null) return

  // Eases the scroll position frame by frame and keeps it pinned while the edge is held.
  const moveBoardToDraggedStatus = () => {
    dragFocusRafId = null
    const targetStatus = dragFocusTargetStatus
    const container = boardScroller.value
    if (!targetStatus || !container) {
      dragFocusTargetStatus = null
      return
    }

    const target = container
      .querySelector(`[data-column="${targetStatus}"]`)
      ?.closest('.kanban-column') as HTMLElement | null
    if (!target) {
      dragFocusTargetStatus = null
      return
    }

    const desiredLeft = target.offsetLeft - (container.clientWidth - target.clientWidth) / 2
    const maxLeft = Math.max(0, container.scrollWidth - container.clientWidth)
    const left = Math.min(Math.max(desiredLeft, 0), maxLeft)
    const distance = left - container.scrollLeft
    if (Math.abs(distance) <= 1) {
      container.scrollLeft = left
    } else {
      container.scrollLeft += distance * 0.42
    }

    const shouldKeepMoving = Math.abs(left - container.scrollLeft) > 1
      || dragEdgeStatus === targetStatus
    if (shouldKeepMoving) {
      dragFocusRafId = window.requestAnimationFrame(moveBoardToDraggedStatus)
    } else {
      dragFocusTargetStatus = null
    }
  }

  dragFocusRafId = window.requestAnimationFrame(moveBoardToDraggedStatus)
}

function cancelDragStatusFocus() {
  if (dragFocusRafId !== null) {
    window.cancelAnimationFrame(dragFocusRafId)
    dragFocusRafId = null
  }
  dragFocusTargetStatus = null
}

function removeDragPointerListeners() {
  document.removeEventListener('pointermove', handleDragPointerMove, { capture: true })
  document.removeEventListener('touchmove', handleDragPointerMove, { capture: true })
}

function collectOrderedIds(container: Element | null): string[] {
  if (!(container instanceof HTMLElement)) {
    return []
  }
  // Tagged and own cards share one ordering space per column, so persist every card.
  const orderedIds: string[] = []
  container.querySelectorAll('[data-id]').forEach((item) => {
    const id = item.getAttribute('data-id')
    if (id) orderedIds.push(id)
  })
  return orderedIds
}

// Swaps in a to-do whose status did not change, such as after an assignee change, keeping its place.
function applyTodoUpdate(updatedTodo: Todo) {
  if (selectedTodo.value?.id === updatedTodo.id) {
    selectedTodo.value = updatedTodo
  }
  const currentBoard = board.value
  if (!currentBoard) return
  const replace = (todos: Todo[]) => todos.map((todo) => todo.id === updatedTodo.id ? updatedTodo : todo)
  board.value = {
    ...currentBoard,
    todo: replace(currentBoard.todo),
    inProgress: replace(currentBoard.inProgress),
    done: replace(currentBoard.done),
  }
}

function reconcileTodoStatus(updatedTodo: Todo, orderedIds: string[] = []) {
  // Show the PATCH response now: the board refresh below may fail and must not bring the old
  // status back.
  if (selectedTodo.value?.id === updatedTodo.id) {
    selectedTodo.value = updatedTodo
  }

  const currentBoard = board.value
  if (!currentBoard) return

  const listKey = updatedTodo.status === 'TODO'
    ? 'todo'
    : updatedTodo.status === 'IN_PROGRESS'
      ? 'inProgress'
      : 'done'
  const targetList = currentBoard[listKey].filter((todo) => todo.id !== updatedTodo.id)
  const lists = {
    todo: currentBoard.todo.filter((todo) => todo.id !== updatedTodo.id),
    inProgress: currentBoard.inProgress.filter((todo) => todo.id !== updatedTodo.id),
    done: currentBoard.done.filter((todo) => todo.id !== updatedTodo.id),
  }

  // A drag supplies the complete destination order. For the detail picker the API bumps a moved
  // todo to the top, so that response comes first.
  const targetById = new Map(targetList.map((todo) => [todo.id, todo]))
  targetById.set(updatedTodo.id, updatedTodo)
  const requestedIds = orderedIds.length > 0 ? orderedIds : [updatedTodo.id]
  const seen = new Set<string>()
  const reconciledTarget: Todo[] = []
  for (const id of requestedIds) {
    const todo = targetById.get(id)
    if (todo && !seen.has(todo.id)) {
      seen.add(todo.id)
      reconciledTarget.push(todo)
    }
  }
  for (const todo of targetList) {
    if (!seen.has(todo.id)) {
      seen.add(todo.id)
      reconciledTarget.push(todo)
    }
  }
  if (!seen.has(updatedTodo.id)) {
    reconciledTarget.unshift(updatedTodo)
  }

  lists[listKey] = reconciledTarget
  board.value = {
    ...currentBoard,
    ...lists,
    counts: {
      todo: lists.todo.length,
      inProgress: lists.inProgress.length,
      done: lists.done.length,
      total: lists.todo.length + lists.inProgress.length + lists.done.length,
    },
  }
}

function destroySortables() {
  cancelDragStatusFocus()
  removeDragPointerListeners()
  dragUsesTouchInput = false
  Object.values(sortableInstances).forEach((instance) => {
    if (instance) {
      instance.destroy()
    }
  })
  sortableInstances = {}
  if (dragClickGuard.isDragging.value) {
    dragClickGuard.cancelDrag()
  }
}

async function handleDragEnd(evt: SortableEvent, previousActiveStatus: TodoStatus | null = null) {
  const todoId = evt.item.getAttribute('data-id')
  if (!todoId) return
  if (pendingStatusTodoIds.value.has(todoId)) return

  const fromColumn = evt.from.getAttribute('data-column') as TodoStatus
  const toColumn = evt.to.getAttribute('data-column') as TodoStatus
  const statusToRestore = previousActiveStatus ?? fromColumn

  const orderedIds = collectOrderedIds(evt.to)

  if (fromColumn === toColumn) {
    try {
      await todoApi.updatePositions({
        status: toColumn,
        orderedIds,
      })
      await loadBoard()
    } catch (error) {
      console.error('Failed to update positions:', error)
      showError(t('todoBoard.messages.reorderFailed'))
      await loadBoard()
    }
  } else {
    pendingStatusTodoIds.value.add(todoId)
    try {
      const updatedTodo = await todoApi.changeStatus(todoId, {
        status: toColumn,
        orderedIds,
      })
      reconcileTodoStatus(updatedTodo, orderedIds)
      focusStatus(toColumn, 'smooth')
      await loadBoard()
    } catch (error) {
      console.error('Failed to change status:', error)
      showError(t('todoBoard.messages.changeStatusFailed'))
      await loadBoard()
      // Return to the column that was visible before the drag moved the board.
      activeStatus.value = statusToRestore
      focusStatus(statusToRestore, 'smooth')
    } finally {
      pendingStatusTodoIds.value.delete(todoId)
    }
  }
}

async function changeTodoStatus(todo: Todo, status: TodoStatus): Promise<Todo | null> {
  if (todo.status === status) return null
  if (pendingStatusTodoIds.value.has(todo.id)) return null

  const statusToRestore = activeStatus.value
  pendingStatusTodoIds.value.add(todo.id)
  // On mobile the destination column may be off screen, so the board follows as it does for a drag.
  activeStatus.value = status
  try {
    const updatedTodo = await todoApi.changeStatus(todo.id, { status })
    reconcileTodoStatus(updatedTodo)
    toastSuccess(t('todoBoard.messages.changeStatusSuccess'))
    await loadBoard()
    focusStatus(status, 'smooth')
    return updatedTodo
  } catch (error) {
    console.error('Failed to change status:', error)
    showError(t('todoBoard.messages.changeStatusFailed'))
    await loadBoard()
    activeStatus.value = statusToRestore
    focusStatus(statusToRestore, 'smooth')
    return null
  } finally {
    pendingStatusTodoIds.value.delete(todo.id)
  }
}

async function handleSelectedTodoStatusChange(status: TodoStatus) {
  const todo = selectedTodo.value
  if (!todo || todo.status === status) return
  if (pendingStatusTodoIds.value.has(todo.id)) return

  const updatedTodo = await changeTodoStatus(todo, status)
  if (selectedTodo.value?.id !== todo.id || !board.value) return
  if (!updatedTodo) return

  // Another detail modal may have been opened while the request was pending.
  if (selectedTodo.value.id === updatedTodo.id) {
    selectedTodo.value = updatedTodo
  }
}

function openAddModal(status: TodoStatus = 'TODO') {
  addModalInitialStatus.value = status
  isAddModalOpen.value = true
}

function getDefaultStatus(): TodoStatus {
  if (board.value?.inProgress?.length) return 'IN_PROGRESS'
  if (board.value?.todo?.length) return 'TODO'
  return 'DONE'
}

function focusStatus(status: TodoStatus, behavior: ScrollBehavior = 'smooth') {
  cancelDragStatusFocus()
  activeStatus.value = status
  const container = boardScroller.value
  if (!container) return
  if (container.scrollWidth <= container.clientWidth) return
  const target = container.querySelector(`[data-column="${status}"]`)?.closest('.kanban-column') as HTMLElement | null
  if (!target) return
  // Use scrollTo instead of scrollIntoView to prevent unwanted Y-axis scrolling on mobile
  const left = target.offsetLeft - (container.clientWidth - target.clientWidth) / 2
  container.scrollTo({ left, behavior })
}

function handleBoardScroll() {
  if (!boardScroller.value) return
  if (boardScroller.value.scrollWidth <= boardScroller.value.clientWidth) return
  if (scrollRafId !== null) return
  scrollRafId = window.requestAnimationFrame(() => {
    scrollRafId = null
    syncActiveStatusWithScroll()
  })
}

function syncActiveStatusWithScroll() {
  const container = boardScroller.value
  if (!container) return
  if (dragClickGuard.isDragging.value && activeDragStatus) return
  if (dragFocusTargetStatus) return
  const columns = Array.from(container.querySelectorAll('.kanban-column')) as HTMLElement[]
  if (columns.length === 0) return
  const containerRect = container.getBoundingClientRect()
  const centerX = containerRect.left + container.clientWidth / 2
  let closest: { status: TodoStatus; distance: number } | null = null

  for (const column of columns) {
    const dropZone = column.querySelector('[data-column]') as HTMLElement | null
    const status = dropZone?.getAttribute('data-column') as TodoStatus | null
    if (!status) continue
    const rect = column.getBoundingClientRect()
    const columnCenter = rect.left + rect.width / 2
    const distance = Math.abs(centerX - columnCenter)
    if (!closest || distance < closest.distance) {
      closest = { status, distance }
    }
  }

  if (closest && closest.status !== activeStatus.value) {
    activeStatus.value = closest.status
  }
}

function openDetailModal(todo: Todo, editMode = false) {
  selectedTodo.value = todo
  startInEditMode.value = editMode
  isDetailModalOpen.value = true
}

function closeDetailModal() {
  isDetailModalOpen.value = false
  selectedTodo.value = null
  startInEditMode.value = false
}

async function handleAddTodo(data: {
  title: string
  content: string
  status: TodoStatus
  dueDate?: string
  tagFriendIds?: number[]
  assigneeIds?: number[]
  attachmentSessionId?: string
  orderedAttachmentIds?: string[]
}) {
  if (contentFilterStore.isBlocked(data.title, data.content)) {
    showError(t('contentFilter.blocked'))
    return
  }

  try {
    await todoApi.createTodo({
      title: data.title,
      content: data.content,
      status: data.status,
      dueDate: data.dueDate,
      tagFriendIds: data.tagFriendIds,
      assigneeIds: data.assigneeIds,
      attachmentSessionId: data.attachmentSessionId,
      orderedAttachmentIds: data.orderedAttachmentIds,
    })
    toastSuccess(t('todoBoard.messages.createSuccess'))
    isAddModalOpen.value = false
    await loadBoard()
  } catch (error) {
    console.error('Failed to create todo:', error)
    showError(t('todoBoard.messages.createFailed'))
  }
}

async function handleUpdateTodo(data: {
  id: string
  title: string
  content: string
  status: TodoStatus
  dueDate?: string | null
  tagFriendIds?: number[]
  assigneeIds?: number[]
  attachmentSessionId?: string
  orderedAttachmentIds?: string[]
}) {
  if (pendingStatusTodoIds.value.has(data.id)) return
  if (contentFilterStore.isBlocked(data.title, data.content)) {
    showError(t('contentFilter.blocked'))
    return
  }

  pendingStatusTodoIds.value.add(data.id)
  try {
    await todoApi.updateTodo(data.id, {
      title: data.title,
      content: data.content,
      status: data.status,
      dueDate: data.dueDate,
      tagFriendIds: data.tagFriendIds,
      assigneeIds: data.assigneeIds,
      attachmentSessionId: data.attachmentSessionId,
      orderedAttachmentIds: data.orderedAttachmentIds,
    })
    await loadBoard()
    if (selectedTodo.value && board.value) {
      const allTodos = [...board.value.todo, ...board.value.inProgress, ...board.value.done]
      const updatedTodo = allTodos.find(t => t.id === data.id)
      if (updatedTodo) {
        selectedTodo.value = updatedTodo
      }
    }
  } catch (error) {
    console.error('Failed to update todo:', error)
    showError(t('todoBoard.messages.updateFailed'))
  } finally {
    pendingStatusTodoIds.value.delete(data.id)
  }
}

async function handleDeleteTodo(todo: Pick<Todo, 'id' | 'title'>) {
  if (pendingStatusTodoIds.value.has(todo.id)) return
  const confirmed = await confirmAction({
    title: 'todoBoard.messages.deleteTitle',
    message: 'todoBoard.messages.deleteConfirm',
    params: { title: todo.title },
    confirmLabel: 'common.actions.delete',
    destructive: true,
  })
  if (!confirmed || pendingStatusTodoIds.value.has(todo.id)) return

  pendingStatusTodoIds.value.add(todo.id)
  try {
    await todoApi.deleteTodo(todo.id)
    toastSuccess(t('todoBoard.messages.deleteSuccess'))
    closeDetailModal()
    await loadBoard()
  } catch (error) {
    console.error('Failed to delete todo:', error)
    showError(t('todoBoard.messages.deleteFailed'))
  } finally {
    pendingStatusTodoIds.value.delete(todo.id)
  }
}

async function handleDeleteCompletedTodos() {
  if (isClearingCompleted.value) return

  // Snapshot before the confirmation: a todo completed while it is open stays for the next cleanup.
  const completedTodos = doneList.value
  const completedTodoIds = completedTodos.map((todo) => todo.id)
  if (completedTodoIds.length === 0) return

  isClearingCompleted.value = true
  try {
    const confirmed = await confirmAction({
      title: 'todoBoard.messages.deleteCompletedTitle',
      message: 'todoBoard.messages.deleteCompletedConfirm',
      confirmLabel: 'todoBoard.actions.clear',
      destructive: true,
    })
    if (!confirmed) return

    await todoApi.deleteCompletedTodos(completedTodoIds)
    toastSuccess(t('todoBoard.messages.deleteCompletedSuccess'))
    await loadBoard()
  } catch (error) {
    console.error('Failed to delete completed todos:', error)
    showError(t('todoBoard.messages.deleteCompletedFailed'))
  } finally {
    isClearingCompleted.value = false
  }
}

async function handleUntagSelf(todo: Pick<Todo, 'id' | 'title'>) {
  if (pendingStatusTodoIds.value.has(todo.id)) return
  const confirmed = await confirmAction({
    title: 'todoBoard.messages.untagTitle',
    message: 'todoBoard.messages.untagConfirm',
    params: { title: todo.title },
    confirmLabel: 'todoBoard.actions.untag',
    destructive: true,
  })
  if (!confirmed || pendingStatusTodoIds.value.has(todo.id)) return

  pendingStatusTodoIds.value.add(todo.id)
  try {
    await todoApi.untagSelf(todo.id)
    showSuccess(t('todoBoard.messages.untagSuccess'))
    closeDetailModal()
    await loadBoard()
  } catch (error) {
    console.error('Failed to untag self:', error)
    showError(t('todoBoard.messages.untagFailed'))
  } finally {
    pendingStatusTodoIds.value.delete(todo.id)
  }
}

function openTodoReport(todo: Pick<Todo, 'id' | 'title'>) {
  if (pendingStatusTodoIds.value.has(todo.id)) return
  if (!selectedTodo.value?.isTagged || selectedTodo.value.id !== todo.id) return

  reportTarget.value = {
    targetType: 'TODO',
    targetId: todo.id,
    targetName: todo.title,
  }
}

async function handleReportSubmit(submission: ReportSubmission) {
  const target = reportTarget.value
  if (!target || isSubmittingReport.value) return
  if (pendingStatusTodoIds.value.has(target.targetId)) return

  isSubmittingReport.value = true
  pendingStatusTodoIds.value.add(target.targetId)
  try {
    await reportApi.createReport({
      targetType: target.targetType,
      targetId: target.targetId,
      reason: submission.reason,
      detail: submission.detail || undefined,
      alsoBlock: submission.alsoBlock,
    })
    reportTarget.value = null
    toastSuccess(t('report.messages.submitted'))

    // Blocking the owner also removes the tag, so both the board and the friend list are stale.
    if (submission.alsoBlock) {
      closeDetailModal()
      await Promise.all([loadBoard(), loadFriends()])
    }
  } catch (error) {
    console.error('Failed to submit report:', error)
    showError(resolveApiErrorMessage(error, { fallbackKey: 'report.messages.submitFailed' }, t))
  } finally {
    pendingStatusTodoIds.value.delete(target.targetId)
    isSubmittingReport.value = false
  }
}

async function loadFriends() {
  try {
    const response = await friendApi.getFriends()
    friends.value = response.data
  } catch (error) {
    console.error('Failed to load friends:', error)
  }
}

async function loadMyProfilePhoto() {
  try {
    const response = await memberApi.getMyInfo()
    currentMemberHasProfilePhoto.value = response.data.hasProfilePhoto ?? false
    currentMemberProfilePhotoVersion.value = response.data.profilePhotoVersion ?? 0
  } catch (error) {
    console.error('Failed to load profile photo:', error)
  }
}

function handleBackToList() {
  closeDetailModal()
}

onMounted(() => {
  loadBoard()
  loadFriends()
  loadMyProfilePhoto()
})

onBeforeUnmount(() => {
  if (scrollRafId !== null) {
    window.cancelAnimationFrame(scrollRafId)
    scrollRafId = null
  }
  destroySortables()
})
</script>

<template>
  <div class="todo-board-container">
    <div class="todo-board-tabs" role="tablist" :aria-label="t('todoBoard.statusTabsAriaLabel')">
      <button
        v-for="tab in statusTabs"
        :key="tab.status"
        type="button"
        class="todo-board-tab"
        :class="[
          `todo-board-tab-${tab.status.toLowerCase().replace('_', '-')}`,
          { active: activeStatus === tab.status }
        ]"
        @click="focusStatus(tab.status)"
        :aria-pressed="activeStatus === tab.status"
      >
        <component :is="tab.icon" class="todo-board-tab-icon" />
        <span class="todo-board-tab-label">{{ tab.label }}</span>
        <span class="todo-board-tab-count">{{ getStatusCount(tab.status) }}</span>
      </button>
    </div>

    <div v-if="isLoading && !board" class="todo-board-loading">
      <div class="todo-board-spinner"></div>
      <p>{{ t('todoBoard.loading') }}</p>
    </div>

    <ErrorState
      v-else-if="loadError && !board"
      :message="t('todoBoard.messages.loadFailed')"
      @retry="loadBoard"
    />

    <div
      v-else
      ref="boardScroller"
      class="todo-board-content"
      @scroll.passive="handleBoardScroll"
      @pointerdown.capture="dragClickGuard.handlePointerDown"
      @click.capture="dragClickGuard.handleClick"
    >
      <div class="todo-board-columns">
        <KanbanColumn
          status="TODO"
          :count="counts.todo"
          clickable-header
          @select="focusStatus"
          @add="openAddModal('TODO')"
        >
          <div data-column="TODO" class="kanban-column-drop-zone">
            <div
              v-for="todo in todoList"
              :key="todo.id"
              :data-id="todo.id"
              :data-is-tagged="todo.isTagged"
              class="kanban-card-wrapper"
              :class="{ 'kanban-card-wrapper--status-pending': pendingStatusTodoIds.has(todo.id) }"
            >
              <KanbanCard :todo="todo" :current-member-id="currentMemberId" @click="openDetailModal(todo)" />
            </div>
            <button
              v-if="todoList.length > 0"
              type="button"
              class="kanban-empty-state kanban-empty-state-clickable kanban-empty-state--compact"
              @click="openAddModal('TODO')"
            >
              <Plus class="kanban-empty-icon" />
              <span>{{ t('todoBoard.actions.clickToAdd') }}</span>
            </button>
            <button
              v-if="todoList.length === 0"
              class="kanban-empty-state kanban-empty-state-clickable"
              @click="openAddModal('TODO')"
            >
              <Plus class="kanban-empty-icon" />
              <span>{{ t('todoBoard.actions.clickToAdd') }}</span>
            </button>
          </div>
        </KanbanColumn>

        <KanbanColumn
          status="IN_PROGRESS"
          :count="counts.inProgress"
          clickable-header
          @select="focusStatus"
          @add="openAddModal('IN_PROGRESS')"
        >
          <div data-column="IN_PROGRESS" class="kanban-column-drop-zone">
            <div
              v-for="todo in inProgressList"
              :key="todo.id"
              :data-id="todo.id"
              :data-is-tagged="todo.isTagged"
              class="kanban-card-wrapper"
              :class="{ 'kanban-card-wrapper--status-pending': pendingStatusTodoIds.has(todo.id) }"
            >
              <KanbanCard :todo="todo" :current-member-id="currentMemberId" @click="openDetailModal(todo)" />
            </div>
            <button
              v-if="inProgressList.length > 0"
              type="button"
              class="kanban-empty-state kanban-empty-state-clickable kanban-empty-state--compact"
              @click="openAddModal('IN_PROGRESS')"
            >
              <Plus class="kanban-empty-icon" />
              <span>{{ t('todoBoard.actions.clickToAdd') }}</span>
            </button>
            <button
              v-if="inProgressList.length === 0"
              class="kanban-empty-state kanban-empty-state-clickable"
              @click="openAddModal('IN_PROGRESS')"
            >
              <Plus class="kanban-empty-icon" />
              <span>{{ t('todoBoard.actions.clickToAdd') }}</span>
            </button>
          </div>
        </KanbanColumn>

        <KanbanColumn
          status="DONE"
          :count="counts.done"
          clickable-header
          @select="focusStatus"
          @add="openAddModal('DONE')"
        >
          <template #header-actions>
            <template v-if="doneList.length > 0">
              <button
                v-if="!isPhone"
                type="button"
                class="todo-board-clear-completed"
                :disabled="isClearingCompleted"
                :aria-label="t('todoBoard.actions.clearCompleted')"
                :title="t('todoBoard.actions.clearCompleted')"
                @click="handleDeleteCompletedTodos"
              >
                <BrushCleaning class="w-4 h-4" />
                <span>{{ t('todoBoard.actions.clearCompleted') }}</span>
              </button>
              <OverflowMenu
                v-else
                :menu-label="t('todoBoard.more')"
                :disabled="isClearingCompleted"
                align="right"
                trigger-class="todo-board-more"
              >
                <template #trigger>
                  <MoreHorizontal class="w-5 h-5" />
                </template>
                <button
                  type="button"
                  role="menuitem"
                  class="todo-board-cleanup-item"
                  @click="handleDeleteCompletedTodos"
                >
                  <BrushCleaning class="w-4 h-4 shrink-0" />
                  {{ t('todoBoard.actions.clearCompleted') }}
                </button>
              </OverflowMenu>
            </template>
          </template>
          <div data-column="DONE" class="kanban-column-drop-zone">
            <div
              v-for="todo in doneList"
              :key="todo.id"
              :data-id="todo.id"
              :data-is-tagged="todo.isTagged"
              class="kanban-card-wrapper"
              :class="{ 'kanban-card-wrapper--status-pending': pendingStatusTodoIds.has(todo.id) }"
            >
              <KanbanCard :todo="todo" :current-member-id="currentMemberId" @click="openDetailModal(todo)" />
            </div>
            <button
              v-if="doneList.length > 0"
              type="button"
              class="kanban-empty-state kanban-empty-state-clickable kanban-empty-state--compact"
              @click="openAddModal('DONE')"
            >
              <Plus class="kanban-empty-icon" />
              <span>{{ t('todoBoard.actions.clickToAdd') }}</span>
            </button>
            <button
              v-if="doneList.length === 0"
              class="kanban-empty-state kanban-empty-state-clickable"
              @click="openAddModal('DONE')"
            >
              <Plus class="kanban-empty-icon" />
              <span>{{ t('todoBoard.actions.clickToAdd') }}</span>
            </button>
          </div>
        </KanbanColumn>
      </div>
    </div>

    <TodoAddModal
      :is-open="isAddModalOpen"
      :initial-status="addModalInitialStatus"
      :friends="friends"
      :current-member-id="currentMemberId"
      :current-member-has-profile-photo="currentMemberHasProfilePhoto"
      :current-member-profile-photo-version="currentMemberProfilePhotoVersion"
      @close="isAddModalOpen = false"
      @save="handleAddTodo"
    />

    <TodoDetailModal
      :is-open="isDetailModalOpen"
      :todo="selectedTodo"
      :friends="friends"
      :start-in-edit-mode="startInEditMode"
      :show-back-to-list="false"
      :can-change-status="true"
      :can-report="canReportSelectedTodo"
      :status-change-pending="selectedTodo ? pendingStatusTodoIds.has(selectedTodo.id) : false"
      :current-member-id="currentMemberId"
      :current-member-has-profile-photo="currentMemberHasProfilePhoto"
      :current-member-profile-photo-version="currentMemberProfilePhotoVersion"
      @close="closeDetailModal"
      @update="handleUpdateTodo"
      @status-change="handleSelectedTodoStatusChange"
      @delete="handleDeleteTodo"
      @untag-self="handleUntagSelf"
      @report="openTodoReport"
      @back-to-list="handleBackToList"
      @assignees-updated="applyTodoUpdate"
    />

    <ReportModal
      :is-open="!!reportTarget"
      :target="reportTarget"
      :is-submitting="isSubmittingReport"
      @close="reportTarget = null"
      @submit="handleReportSubmit"
    />

  </div>
</template>

<style scoped>
.todo-board-container {
  /* 100dvh - header (3rem) - footer plus a small gap (72px) - safe area */
  height: calc(100dvh - 3rem - 72px - env(safe-area-inset-bottom));
  display: flex;
  flex-direction: column;
  padding: 0.5rem;
  padding-bottom: 0;
  background-color: var(--dp-bg-secondary);
  max-width: 896px;
  margin: 0 auto;
  overflow: hidden;
}

@media (min-width: 640px) {
  .todo-board-container {
    /* Desktop: header 3.5rem, footer plus a small gap 100px */
    height: calc(100dvh - 3.5rem - 100px - env(safe-area-inset-bottom));
    padding: 1rem;
    padding-bottom: 0;
  }
}

.todo-board-tabs {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 0.5rem;
  margin-bottom: 0.75rem;
  flex-shrink: 0;
}

.todo-board-tab {
  display: grid;
  grid-template-columns: auto 1fr auto;
  align-items: center;
  gap: 0.35rem;
  padding: 0.55rem 0.6rem;
  border-radius: 0.75rem;
  border: 1px solid var(--dp-border-primary);
  background-color: var(--dp-bg-card);
  color: var(--dp-text-secondary);
  font-size: 0.75rem;
  font-weight: 600;
  cursor: pointer;
  transition: all 0.15s ease;
  min-height: 44px;
}

.todo-board-tab:hover {
  background-color: var(--dp-bg-hover);
  transform: translateY(-1px);
}

.todo-board-tab.active {
  background-color: var(--dp-bg-card);
  box-shadow: inset 0 0 0 1px currentColor, var(--dp-shadow-sm);
}

.todo-board-tab-todo {
  color: var(--dp-accent);
}

.todo-board-tab-todo.active {
  border-color: var(--dp-accent);
}

.todo-board-tab-in-progress {
  color: var(--dp-warning);
}

.todo-board-tab-in-progress.active {
  border-color: var(--dp-warning);
}

.todo-board-tab-done {
  color: var(--dp-success);
}

.todo-board-tab-done.active {
  border-color: var(--dp-success);
}

.todo-board-tab-icon {
  width: 0.95rem;
  height: 0.95rem;
}

@media (max-width: 374px) {
  .todo-board-tab {
    grid-template-columns: 1fr auto;
    gap: 0.25rem;
    padding-inline: 0.375rem;
  }

  .todo-board-tab-icon {
    display: none;
  }
}

.todo-board-tab-label {
  min-width: 0;
  overflow: hidden;
  text-align: left;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.todo-board-tab-count {
  font-size: 0.7rem;
  padding: 0.1rem 0.4rem;
  border-radius: 999px;
  background-color: var(--dp-bg-tertiary);
  color: var(--dp-text-muted);
}

.todo-board-tab-todo.active .todo-board-tab-count {
  background-color: var(--dp-accent);
  color: var(--dp-text-on-dark);
}

.todo-board-tab-in-progress.active .todo-board-tab-count {
  background-color: var(--dp-warning);
  color: var(--dp-text-on-dark);
}

.todo-board-tab-done.active .todo-board-tab-count {
  background-color: var(--dp-success);
  color: var(--dp-text-on-dark);
}

@media (min-width: 640px) {
  .todo-board-tabs {
    display: none;
  }
}

.todo-board-loading {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 1rem;
  flex: 1;
  color: var(--dp-text-muted);
}

.todo-board-spinner {
  width: 2rem;
  height: 2rem;
  border: 3px solid var(--dp-border-secondary);
  border-top-color: var(--dp-accent);
  border-radius: 50%;
  animation: spin 0.8s linear infinite;
}

@keyframes spin {
  to {
    transform: rotate(360deg);
  }
}

.todo-board-content {
  flex: 1;
  min-height: 0;
  overflow-x: auto;
  overflow-y: hidden;
  -webkit-overflow-scrolling: touch;
  scroll-snap-type: x mandatory;
  scroll-padding-inline-start: 0.5rem;
  scroll-padding-inline-end: 0.5rem;
  scrollbar-width: none;
}

.todo-board-content::-webkit-scrollbar {
  display: none;
}

@media (min-width: 640px) {
  .todo-board-content {
    scroll-snap-type: none;
    scroll-padding: 0;
  }
}

.todo-board-columns {
  display: flex;
  gap: 0.65rem;
  height: 100%;
  padding: 0.25rem 0.5rem;
  padding-right: calc(100vw - 62vw - 0.5rem);
  box-sizing: border-box;
}

.todo-board-columns > * {
  scroll-snap-align: center;
}

@media (min-width: 640px) {
  .todo-board-columns {
    gap: 0.75rem;
    padding: 0.25rem;
  }

  .todo-board-columns > * {
    scroll-snap-align: none;
  }
}

@media (min-width: 768px) {
  .todo-board-columns {
    gap: 1rem;
  }
}

@media (min-width: 1024px) {
  .todo-board-columns {
    gap: 1.25rem;
  }
}

.kanban-column-drop-zone {
  display: flex;
  flex-direction: column;
  gap: 0.5rem;
  min-height: 100px;
  flex: 1;
}

.kanban-card-wrapper {
  /* Quick swipes still scroll the board or column; Sortable's 150ms touch delay reserves a long
     press for dragging. */
  touch-action: manipulation;
}

.todo-board-columns :deep(.todo-board-more) {
  display: grid;
  place-items: center;
  width: 44px;
  height: 44px;
  border: 5px solid var(--dp-bg-card);
  border-radius: 0.8125rem;
  color: var(--dp-text-secondary);
  cursor: pointer;
}

.todo-board-columns :deep(.todo-board-more[aria-expanded="true"]),
.todo-board-columns :deep(.todo-board-more:hover) {
  background-color: var(--dp-bg-tertiary);
  color: var(--dp-text-primary);
}

.todo-board-cleanup-item {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 0.5rem;
  margin: 0.3125rem;
  width: calc(100% - 0.625rem);
  min-height: 44px;
  border-radius: 0.5rem;
  background-color: var(--dp-danger-bg);
  color: var(--dp-danger);
  font-size: 0.875rem;
  font-weight: 600;
  cursor: pointer;
}

.todo-board-cleanup-item:hover {
  background-color: var(--dp-danger-bg-hover);
}

.todo-board-clear-completed {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: 0.375rem;
  min-height: 2.25rem;
  padding: 0.375rem;
  border: 1px solid var(--dp-danger-border);
  border-radius: 0.5rem;
  background-color: var(--dp-danger-bg);
  color: var(--dp-danger);
  font-size: 0.75rem;
  font-weight: 600;
  line-height: 1;
  cursor: pointer;
  transition: background-color 0.15s ease, border-color 0.15s ease, color 0.15s ease;
}

@container kanban-column (max-width: 15.25rem) {
  .todo-board-clear-completed span {
    display: none;
  }
}

.todo-board-clear-completed:hover {
  background-color: var(--dp-danger-bg-hover);
  border-color: var(--dp-danger);
  color: var(--dp-danger-hover);
}

.todo-board-columns :deep(.todo-board-more:focus-visible),
.todo-board-cleanup-item:focus-visible,
.todo-board-clear-completed:focus-visible {
  outline: 2px solid var(--dp-accent);
  outline-offset: 2px;
}

.todo-board-clear-completed:disabled {
  cursor: not-allowed;
  opacity: 0.55;
}

.kanban-empty-state {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 0.5rem;
  padding: 2rem 1rem;
  color: var(--dp-text-muted);
  font-size: 0.875rem;
  text-align: center;
  border: 2px dashed var(--dp-accent-border);
  border-radius: 0.5rem;
  min-height: 80px;
  width: 100%;
  background: transparent;
}

.kanban-empty-state-clickable {
  cursor: pointer;
  transition: all 0.15s ease;
}

.kanban-empty-state-clickable:hover {
  border-color: var(--dp-accent);
  color: var(--dp-accent);
  background-color: var(--dp-accent-bg);
}

.kanban-empty-icon {
  width: 1.5rem;
  height: 1.5rem;
  opacity: 0.7;
}

.kanban-empty-state-clickable:hover .kanban-empty-icon {
  opacity: 1;
}

/* The add row after the last card. Sortable only drags `.kanban-card-wrapper`
   and inserts dropped cards after the last wrapper, so this row stays last. */
.kanban-empty-state--compact {
  flex-direction: row;
  gap: 0.375rem;
  flex-shrink: 0;
  min-height: 44px;
  padding: 0.625rem 1rem;
}

.kanban-empty-state--compact .kanban-empty-icon {
  width: 1rem;
  height: 1rem;
}

</style>

<style>
/* SortableJS drag-and-drop styles - must be unscoped for dynamic classes */

.kanban-column-drop-zone:has(.kanban-ghost) .kanban-empty-state {
  display: none;
}

.kanban-ghost {
  opacity: 0.5;
  background-color: var(--dp-accent-bg) !important;
  border: 2px dashed var(--dp-accent) !important;
  border-radius: 0.875rem;
}

.kanban-chosen {
  box-shadow: 0 0 0 2px var(--dp-accent), var(--dp-shadow-lg) !important;
  border-radius: 0.875rem;
}

.kanban-drag {
  opacity: 1 !important;
}

.kanban-fallback {
  opacity: 0 !important;
  pointer-events: none !important;
}
</style>
