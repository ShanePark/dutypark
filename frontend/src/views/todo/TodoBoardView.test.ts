import { describe, expect, it } from 'vitest'
import kanbanColumn from '@/components/todo/KanbanColumn.vue?raw'
import todoBoardView from './TodoBoardView.vue?raw'
import en from '@/i18n/messages/en'
import ko from '@/i18n/messages/ko'

const templateAt = todoBoardView.indexOf('<template>')
const styleAt = todoBoardView.indexOf('<style')
const script = todoBoardView.slice(0, templateAt)
const template = todoBoardView.slice(templateAt, styleAt > -1 ? styleAt : todoBoardView.length)
const style = styleAt > -1 ? todoBoardView.slice(styleAt) : ''
const dragMoveAt = script.indexOf('function handleDragMove')
const dragMoveEndAt = script.indexOf('function collectOrderedIds')
const dragMoveHandler = script.slice(dragMoveAt, dragMoveEndAt)
const dragPointerMoveAt = script.indexOf('function handleDragPointerMove')
const dragPointerMoveEndAt = script.indexOf('function removeDragPointerListeners')
const dragPointerMoveHandler = script.slice(dragPointerMoveAt, dragPointerMoveEndAt)

describe('todo board compact layout', () => {
  it('collapses the cleanup label by column width, keeping the tooltip and accessible name', () => {
    expect(kanbanColumn).toContain('container: kanban-column / inline-size')
    expect(style).toMatch(/@container kanban-column [^{]+\{[\s\S]*?\.todo-board-clear-completed span \{\s*display: none/)
    expect(template).toContain(`:aria-label="t('todoBoard.actions.clearCompleted')"`)
    expect(template).toContain(`:title="t('todoBoard.actions.clearCompleted')"`)
  })

  it('keeps mobile add targets separate from the cleanup action in the shared accessible menu', () => {
    const actions = template.split('<template #header-actions>')[1]?.split('</OverflowMenu>')[0] ?? ''
    const [desktop, mobile] = actions.split('<OverflowMenu')
    expect(script).toContain('const isPhone = useIsPhone()')
    expect(desktop).toContain('v-if="!isPhone"')
    expect(desktop).toContain('class="todo-board-clear-completed"')
    expect(mobile).toContain('v-else')
    expect(mobile).toContain(`:menu-label="t('todoBoard.more')"`)
    expect(mobile).toContain('role="menuitem"')
    expect(mobile).toContain("{{ t('todoBoard.actions.clearCompleted') }}")
    for (const action of [desktop, mobile]) {
      expect(action).toContain(':disabled="isClearingCompleted"')
      expect(action).toContain('@click="handleDeleteCompletedTodos"')
    }
    expect(kanbanColumn).toMatch(/@media \(max-width: 639px\)[\s\S]*?\.kanban-column-add-btn \{[^}]*width: 44px;[^}]*height: 44px;/)
  })

  it('prioritizes labels and counts on narrow phones and reserves the same border space when selected', () => {
    expect(style).toMatch(/@media \(max-width: [^)]+\) \{[\s\S]*?\.todo-board-tab-icon \{\s*display: none/)
    expect(style.match(/\.todo-board-tab\.active \{[^}]*\}/)?.[0]).not.toContain('border-width')
  })
})

describe('todo board mobile drag navigation', () => {
  it('tracks the Sortable destination while dragging and follows it horizontally', () => {
    expect(script).toContain('function handleDragMove')
    expect(script).toContain('event.to.getAttribute(\'data-column\')')
    expect(script).toContain('activeStatus.value = toColumn')
    expect(dragMoveHandler).toContain('focusDraggedStatus(toColumn)')
    expect(script).toContain('onMove: handleDragMove')
  })

  it('follows the finger edge while the next column is still off screen', () => {
    expect(script).toContain('function handleDragPointerMove')
    expect(script).toContain("document.addEventListener('pointermove', handleDragPointerMove")
    expect(script).toContain("document.addEventListener('touchmove', handleDragPointerMove")
    expect(script).toContain('dragEdgeStatus')
    expect(script).toContain('focusDraggedStatus(nextStatus)')
  })

  it('captures fallback touch movement before Sortable can consume it', () => {
    expect(script).toContain('forceFallback: true')
    expect(script).toContain('fallbackOnBody: true')
    expect(script).toContain(
      "document.addEventListener('pointermove', handleDragPointerMove, { capture: true })",
    )
    expect(script).toContain(
      "document.addEventListener('touchmove', handleDragPointerMove, { capture: true, passive: false })",
    )
    expect(script).toContain(
      "document.removeEventListener('pointermove', handleDragPointerMove, { capture: true })",
    )
    expect(script).toContain(
      "document.removeEventListener('touchmove', handleDragPointerMove, { capture: true })",
    )
  })

  it('moves the actual board scroller to the edge-selected column after touch handling', () => {
    const focusesDestinationAfterTouchFrame =
      /requestAnimationFrame\([\s\S]*?focusStatus\(nextStatus,\s*['"](?:smooth|instant|auto)['"]\)/
        .test(dragPointerMoveHandler)

    const dragScrollCall = dragPointerMoveHandler.match(
      /(?:focusDraggedStatus|scrollToDraggedStatus|scrollDragStatus)\(nextStatus\)/,
    )
    const dragScrollFunctionName = dragScrollCall?.[0].split('(')[0]
    const dragScrollFunctionAt = dragScrollFunctionName
      ? script.indexOf(`function ${dragScrollFunctionName}`)
      : -1
    const nextFunctionAt = dragScrollFunctionAt >= 0
      ? script.indexOf('\nfunction ', dragScrollFunctionAt + 1)
      : -1
    const dragScrollFunction = dragScrollFunctionAt >= 0
      ? script.slice(dragScrollFunctionAt, nextFunctionAt >= 0 ? nextFunctionAt : undefined)
      : ''
    const dragScrollSetsCalculatedLeft =
      /(?:scrollLeft\s*=\s*left|scrollTo\(\{\s*left(?:,|\s*\}))/s.test(dragScrollFunction)

    expect(
      focusesDestinationAfterTouchFrame || dragScrollSetsCalculatedLeft,
      'edge drag must focus the destination after the touch frame or directly set the board scroll left',
    ).toBe(true)
    expect(dragScrollFunction).toContain('container.scrollWidth - container.clientWidth')
    expect(dragScrollFunction).toContain('Math.min')
  })

  it('moves the board synchronously during the mobile touchmove gesture', () => {
    expect.soft(script).toContain(
      "document.addEventListener('touchmove', handleDragPointerMove, { capture: true, passive: false })",
    )
    expect.soft(dragPointerMoveHandler).toContain('event.preventDefault()')
    expect.soft(dragPointerMoveHandler).toContain('focusDraggedStatus(nextStatus)')

    const focusDraggedStatusAt = script.indexOf('function focusDraggedStatus')
    const cancelDragStatusFocusAt = script.indexOf('function cancelDragStatusFocus')
    const focusDraggedStatusHandler = script.slice(
      focusDraggedStatusAt,
      cancelDragStatusFocusAt > focusDraggedStatusAt ? cancelDragStatusFocusAt : undefined,
    )
    const deferredMoverAt = focusDraggedStatusHandler.indexOf('const moveBoardToDraggedStatus')
    const firstAnimationFrameAt = focusDraggedStatusHandler.indexOf('requestAnimationFrame')
    const synchronousPathEnd = [deferredMoverAt, firstAnimationFrameAt]
      .filter((index) => index >= 0)
      .reduce((earliest, index) => Math.min(earliest, index), focusDraggedStatusHandler.length)
    const synchronousPath = focusDraggedStatusHandler.slice(0, synchronousPathEnd)

    expect.soft(synchronousPath).toContain('boardScroller.value')
    expect.soft(synchronousPath).toMatch(
      /(?:container\.scrollLeft\s*(?:=|\+=)|container\.scrollTo\(\{\s*left)/,
    )
  })

  it('keeps the edge-selected status active while Sortable still reports the source column', () => {
    expect(dragMoveHandler).toContain('toColumn === dragStartStatus')
    expect(dragMoveHandler).toContain('activeDragStatus !== dragStartStatus')
    expect(dragMoveHandler).toContain('return')
    expect(script).toContain('if (dragClickGuard.isDragging.value && activeDragStatus) return')
  })

  it('keeps Sortable touch ordering active inside the destination column', () => {
    expect(script).toContain("draggable: '.kanban-card-wrapper'")
    expect(script).toContain("filter: '.kanban-card-wrapper--status-pending'")
    expect(script).not.toContain('.todo-status-picker')
    expect(script).toContain('preventOnFilter: false')
    expect(script).toContain('delayOnTouchOnly: true')
    expect(script).toContain('touchStartThreshold: 4')
    expect(script).toContain('swapThreshold: 0.65')
    expect(style).toContain('.kanban-card-wrapper {')
    expect(style).toContain('touch-action: manipulation')
    expect(style).not.toContain('touch-action: none')
  })

  it('keeps the destination order API and reload-on-failure recovery unchanged', () => {
    expect(script).toContain('todoApi.changeStatus(todoId, {')
    expect(script).toContain('status: toColumn')
    expect(script).toContain('orderedIds')
    expect(script).toContain("showError(t('todoBoard.messages.changeStatusFailed'))")
    expect(script).toMatch(/showError\(t\('todoBoard\.messages\.changeStatusFailed'\)\)[\s\S]*?await loadBoard\(\)/)
    expect(script).toContain('dragStartStatus = activeStatus.value')
    expect(script).toContain('void handleDragEnd(event, previousActiveStatus)')
    expect(script).toContain('const statusToRestore = previousActiveStatus ?? fromColumn')
    expect(script).toContain('activeStatus.value = statusToRestore')
    expect(script).toContain("focusStatus(statusToRestore, 'smooth')")
  })

  it('keeps the empty column add action visually identifiable', () => {
    expect(style).toContain('border: 2px dashed var(--dp-accent-border);')
  })

  it('offers a compact empty-state style add row after the last card of every non-empty column', () => {
    const columns = [
      { status: 'TODO', list: 'todoList' },
      { status: 'IN_PROGRESS', list: 'inProgressList' },
      { status: 'DONE', list: 'doneList' },
    ]
    const compactClass = 'class="kanban-empty-state kanban-empty-state-clickable kanban-empty-state--compact"'
    for (const { status, list } of columns) {
      const zoneStart = template.indexOf(`<div data-column="${status}" class="kanban-column-drop-zone">`)
      const zone = template.slice(zoneStart, template.indexOf('</KanbanColumn>', zoneStart))
      const buttons = zone.match(/<button\s[\s\S]*?<\/button>/g) ?? []
      const addRow = buttons.find((button) => button.includes(compactClass)) ?? ''
      const emptyState = buttons.find((button) => button.includes(`v-if="${list}.length === 0"`)) ?? ''

      expect(zoneStart, `${status} drop zone`).toBeGreaterThan(-1)
      expect(addRow, `${status} add row`).toContain(`v-if="${list}.length > 0"`)
      expect(addRow).toContain('type="button"')
      expect(addRow).toContain(`@click="openAddModal('${status}')"`)
      expect(addRow).toContain('<Plus class="kanban-empty-icon" />')
      expect(addRow).toContain("t('todoBoard.actions.clickToAdd')")
      // The row sits after the cards and is never a Sortable item.
      expect(zone.indexOf('class="kanban-card-wrapper"')).toBeLessThan(zone.indexOf(compactClass))
      expect(addRow).not.toContain('kanban-card-wrapper')
      // The empty column keeps its full-height card.
      expect(emptyState).toContain('class="kanban-empty-state kanban-empty-state-clickable"')
      expect(emptyState).not.toContain('kanban-empty-state--compact')
      expect(emptyState).toContain(`@click="openAddModal('${status}')"`)
    }
    expect(script).toContain("draggable: '.kanban-card-wrapper'")
  })

  it('keeps the compact add row a low, inline, full-width touch target', () => {
    const base = style.match(/\.kanban-empty-state \{[\s\S]*?\}/)?.[0] ?? ''
    const compact = style.match(/\.kanban-empty-state--compact \{[\s\S]*?\}/)?.[0] ?? ''
    expect(base).toContain('width: 100%')
    expect(compact).toContain('flex-direction: row')
    expect(compact).toContain('min-height: 44px')
    // Only layout changes: border, colours and hover come from the empty state.
    expect(compact).not.toMatch(/border|color|background/)
    expect(style).toContain('.kanban-empty-state-clickable:hover {')
  })

  it('tells every card who is signed in so it can leave my own assignment off the chips', () => {
    const cards = template.match(/<KanbanCard[^>]*>/g) ?? []
    expect(cards).toHaveLength(3)
    expect(cards.every(card => card.includes(':current-member-id="currentMemberId"'))).toBe(true)
  })

  it('keeps status changes in the detail modal instead of repeating them on list cards', () => {
    expect(template).toContain('<KanbanCard')
    expect(template).not.toContain('@status-change="handleStatusChange(todo, $event)"')
    expect(template).not.toContain(':status-change-pending="pendingStatusTodoIds.has(todo.id)"')
    expect(template).toContain('@status-change="handleSelectedTodoStatusChange"')
    expect(script).toContain('async function handleSelectedTodoStatusChange(status: TodoStatus)')
    expect(script).toContain('todoApi.changeStatus(todo.id, { status })')
    expect(script).toContain("toastSuccess(t('todoBoard.messages.changeStatusSuccess'))")
    expect(script).toContain("showError(t('todoBoard.messages.changeStatusFailed'))")
  })

  it('reconciles the board from the successful status response before refreshing', () => {
    expect(script).toContain('const updatedTodo = await todoApi.changeStatus(todo.id, { status })')
    expect(script).toContain('reconcileTodoStatus(updatedTodo)')
    expect(script).toMatch(
      /const updatedTodo = await todoApi\.changeStatus\(todo\.id, \{ status \}\)[\s\S]*?reconcileTodoStatus\(updatedTodo\)[\s\S]*?await loadBoard\(\)/,
    )
    expect(script).toContain('if (selectedTodo.value?.id === updatedTodo.id)')
  })

  it('keeps the successful local reconciliation when the follow-up refresh fails', () => {
    expect(script).toContain("showError(t('todoBoard.messages.loadFailed'))")
    expect(script).toMatch(
      /reconcileTodoStatus\(updatedTodo\)[\s\S]*?await loadBoard\(\)[\s\S]*?finally[\s\S]*?pendingStatusTodoIds\.value\.delete\(todo\.id\)/,
    )
  })

  it('connects the detail modal status control and keeps the selected todo in sync', () => {
    expect(template).toContain(':can-change-status="true"')
    expect(template).toContain('@status-change="handleSelectedTodoStatusChange"')
    expect(script).toContain('async function handleSelectedTodoStatusChange(status: TodoStatus)')
    expect(script).toContain('selectedTodo.value = updatedTodo')
  })

  it('starts with the status tabs, without a page header or help entry point', () => {
    expect(template).not.toContain('<PageHeader')
    expect(template).not.toContain('<HelpButton')
    expect(template).not.toContain('<HelpModal')
    expect(template.indexOf('<div class="todo-board-container">'))
      .toBeLessThan(template.indexOf('class="todo-board-tabs"'))
    expect(template.slice(
      template.indexOf('<div class="todo-board-container">') + '<div class="todo-board-container">'.length,
      template.indexOf('class="todo-board-tabs"'),
    ).trim()).toBe('<div')
    expect('help' in ko.todoBoard).toBe(false)
    expect('help' in en.todoBoard).toBe(false)
  })

  it('blocks competing status changes for the same todo while its request is pending', () => {
    expect(script).toContain('const pendingStatusTodoIds = ref<Set<string>>(new Set())')
    expect(script).toContain('if (pendingStatusTodoIds.value.has(todo.id)) return')
    expect(script).toContain('pendingStatusTodoIds.value.add(todo.id)')
    expect(script).toContain('pendingStatusTodoIds.value.delete(todo.id)')
    expect(script).toContain('finally')
    expect(template).toContain(':status-change-pending="selectedTodo ? pendingStatusTodoIds.has(selectedTodo.id) : false"')
  })

  it('does not let an earlier status request replace a newly opened detail todo', () => {
    expect(script).toContain('if (selectedTodo.value?.id !== todo.id || !board.value) return')
  })

  it('keeps pending cards out of Sortable and guards drag persistence', () => {
    expect(script).toContain("filter: '.kanban-card-wrapper--status-pending'")
    expect(script).toMatch(/async function handleDragEnd[\s\S]*?if \(pendingStatusTodoIds\.value\.has\(todoId\)\) return/)
    expect(template).toContain(":class=\"{ 'kanban-card-wrapper--status-pending': pendingStatusTodoIds.has(todo.id) }\"")
  })

  it('marks cross-column drag status requests as pending until they settle', () => {
    expect(script).toMatch(/async function handleDragEnd[\s\S]*?pendingStatusTodoIds\.value\.add\(todoId\)/)
    expect(script).toMatch(/pendingStatusTodoIds\.value\.add\(todoId\)[\s\S]*?finally[\s\S]*?pendingStatusTodoIds\.value\.delete\(todoId\)/)
  })

  it('guards detail mutations while the todo status request is pending', () => {
    expect(script).toMatch(/async function handleUpdateTodo[\s\S]*?if \(pendingStatusTodoIds\.value\.has\(data\.id\)\) return/)
    expect(script).toMatch(/async function handleDeleteTodo[\s\S]*?if \(pendingStatusTodoIds\.value\.has\(todo\.id\)\) return/)
    expect(script).toMatch(/async function handleUntagSelf[\s\S]*?if \(pendingStatusTodoIds\.value\.has\(todo\.id\)\) return/)
  })

  it('keeps the report action available for tagged todos in the board detail flow', () => {
    expect(script).toContain("import ReportModal from '@/components/common/ReportModal.vue'")
    expect(script).toContain("import { reportApi } from '@/api/report'")
    expect(script).toContain("import type { ReportSubmission, ReportTarget } from '@/types/report'")
    expect(script).toContain('const reportTarget = ref<ReportTarget | null>(null)')
    expect(script).toContain('const canReportSelectedTodo = computed(')
    expect(template).toContain(':can-report="canReportSelectedTodo"')
    expect(template).toContain('@report="openTodoReport"')
    expect(template).toContain('<ReportModal')
    expect(script).toContain('async function handleReportSubmit(submission: ReportSubmission)')
    expect(script).toContain('await reportApi.createReport({')
  })

  it('serializes tag removal with status and report mutations', () => {
    expect(script).toMatch(/async function handleUntagSelf[\s\S]*?pendingStatusTodoIds\.value\.add\(todo\.id\)/)
    expect(script).toMatch(/async function handleUntagSelf[\s\S]*?finally[\s\S]*?pendingStatusTodoIds\.value\.delete\(todo\.id\)/)
    expect(script).toMatch(/function openTodoReport[\s\S]*?pendingStatusTodoIds\.value\.has\(todo\.id\)/)
  })

  it('serializes save, delete, and report with the same per-todo lock', () => {
    expect(script).toMatch(/async function handleUpdateTodo[\s\S]*?pendingStatusTodoIds\.value\.add\(data\.id\)[\s\S]*?finally[\s\S]*?pendingStatusTodoIds\.value\.delete\(data\.id\)/)
    expect(script).toMatch(/async function handleDeleteTodo[\s\S]*?pendingStatusTodoIds\.value\.add\(todo\.id\)[\s\S]*?finally[\s\S]*?pendingStatusTodoIds\.value\.delete\(todo\.id\)/)
    expect(script).toMatch(/async function handleReportSubmit[\s\S]*?pendingStatusTodoIds\.value\.add\(target\.targetId\)[\s\S]*?finally[\s\S]*?pendingStatusTodoIds\.value\.delete\(target\.targetId\)/)
  })

  it('offers a cleanup action for all completed todos, including tagged cards', () => {
    expect(script).not.toContain('completedOwnedList')
    expect(script).not.toContain('completedTaggedList')
    expect(template).toContain('<template #header-actions>')
    expect(template).toContain('v-if="doneList.length > 0"')
    expect(template).toContain('@click="handleDeleteCompletedTodos"')
    expect(template).toContain(':disabled="isClearingCompleted"')
    expect(template).toContain('aria-label="t(\'todoBoard.actions.clearCompleted\')"')
    expect(script).toContain('BrushCleaning')
    expect(template).toContain('<BrushCleaning class="w-4 h-4" />')
    expect(script).not.toContain('Trash2')
    expect(ko.todoBoard.messages.deleteCompletedTitle).toContain('완료 항목')
    expect(ko.todoBoard.messages.deleteCompletedConfirm).toBe('내가 만든 항목은 삭제되고, 태그된 항목은 내 보드에서만 제거됩니다.')
    expect(ko.todoBoard.messages.deleteCompletedSuccess).toBe('완료 항목을 정리했습니다.')
    expect(en.todoBoard.messages.deleteCompletedTitle).toContain('completed items')
    expect(en.todoBoard.messages.deleteCompletedConfirm).toBe('Items you created will be deleted. Tagged items will only be removed from your board.')
    expect(en.todoBoard.messages.deleteCompletedSuccess).toBe('Completed items cleared.')
  })

  it('captures every completed ID before confirmation', () => {
    const handlerStart = script.indexOf('async function handleDeleteCompletedTodos')
    const handler = script.slice(handlerStart, script.indexOf('\nfunction ', handlerStart + 1))

    expect(handler).toContain('const completedTodos = doneList.value')
    expect(handler).toContain('const completedTodoIds = completedTodos.map((todo) => todo.id)')
    expect(handler).toMatch(/completedTodoIds\.length === 0[\s\S]*?return/)
    expect(handler).toContain('await confirmAction(')
    expect(handler).toContain('todoApi.deleteCompletedTodos(completedTodoIds)')
    expect(handler).not.toContain('ownedCount')
    expect(handler).not.toContain('taggedCount')
    expect(handler).not.toContain('deletedCount')
    expect(handler).not.toContain('untaggedCount')
    expect(handler.indexOf('const completedTodoIds')).toBeLessThan(handler.indexOf('await confirmAction('))
    expect(handler.indexOf('await confirmAction(')).toBeLessThan(handler.indexOf('todoApi.deleteCompletedTodos('))
    expect(handler).toContain('isClearingCompleted.value = true')
    expect(handler).toContain('finally')
  })

  it('asks each confirmation as a question with a short action verb', () => {
    expect(script).not.toMatch(/\bconfirmDelete\(/)
    expect(script).not.toMatch(/[^.\w]confirm\(/)
    for (const [handlerName, title, confirmLabel] of [
      ['handleDeleteTodo', 'todoBoard.messages.deleteTitle', 'common.actions.delete'],
      ['handleDeleteCompletedTodos', 'todoBoard.messages.deleteCompletedTitle', 'todoBoard.actions.clear'],
      ['handleUntagSelf', 'todoBoard.messages.untagTitle', 'todoBoard.actions.untag'],
    ] as const) {
      const start = script.indexOf(`async function ${handlerName}`)
      const handler = script.slice(start, script.indexOf('\nasync function ', start + 1))
      expect(handler).toContain('await confirmAction({')
      expect(handler).toContain(`title: '${title}'`)
      expect(handler).toContain(`confirmLabel: '${confirmLabel}'`)
      expect(handler).toContain('destructive: true')
    }
    expect(ko.todoBoard.messages.deleteTitle).toBe('할 일을 삭제할까요?')
    expect(ko.todoBoard.messages.untagTitle).toBe('참여를 취소할까요?')
    expect(ko.todoBoard.messages.deleteConfirm).toBe('"{title}" 할 일을 삭제합니다.')
    expect(ko.todoBoard.messages.untagConfirm).toBe('"{title}" 할 일이 내 목록에서 사라지고, 담당자였다면 담당도 해제됩니다.')
    expect(en.todoBoard.messages.deleteTitle).toBe('Delete this to-do?')
    expect(en.todoBoard.messages.untagTitle).toBe('Leave this to-do?')
  })

  it('uses the spaced status wording and keeps the phone status chips on one line', () => {
    expect(ko.todoBoard.status).toEqual({ todo: '할 일', inProgress: '진행 중', done: '완료' })
    expect(ko.todoBoard.statusShort).toEqual({ todo: '할 일', inProgress: '진행 중', done: '완료' })
    expect(ko.todoBoard.statusTabsAriaLabel).toBe('할 일 상태')
    expect(ko.todoBoard.loading).toBe('로딩 중…')
    expect(JSON.stringify(ko.todoBoard)).not.toMatch(/할일|진행중|\.\.\.|하시겠습니까|[“”]/)
    expect(JSON.stringify(en.todoBoard)).not.toMatch(/\.\.\.|[“”]/)
    const labelRule = style.match(/\.todo-board-tab-label \{[^}]*\}/)?.[0] ?? ''
    expect(labelRule).toContain('min-width: 0')
    expect(labelRule).toContain('text-overflow: ellipsis')
    expect(labelRule).toContain('overflow: hidden')
  })

  it('shows a retryable error state instead of an empty board when the first load fails', () => {
    expect(script).toContain("import ErrorState from '@/components/common/ErrorState.vue'")
    expect(script).toContain('const loadError = ref(false)')
    expect(script).toMatch(/async function loadBoard[\s\S]*?if \(!board\.value\) \{\s*loadError\.value = true/)
    expect(template).toMatch(/<ErrorState\s+v-else-if="loadError && !board"[\s\S]*?@retry="loadBoard"/)
  })
})
