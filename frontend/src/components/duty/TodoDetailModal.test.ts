import { describe, expect, it } from 'vitest'
import todoDetailModal from './TodoDetailModal.vue?raw'
import todoStatusPicker from '@/components/todo/TodoStatusPicker.vue?raw'
import dutyView from '@/views/duty/DutyView.vue?raw'
import todoBoardView from '@/views/todo/TodoBoardView.vue?raw'
import todoAddModal from './TodoAddModal.vue?raw'

describe('TodoDetailModal status changes', () => {
  it('gives the dialog an accessible title and labels the close action', () => {
    expect(todoDetailModal).toContain('aria-labelledby="todo-detail-modal-title"')
    expect(todoDetailModal).toContain('<h2 id="todo-detail-modal-title"')
    expect(todoDetailModal).toMatch(
      /<button[\s\S]*?@click="handleClose"[\s\S]*?:aria-label="t\('common\.actions\.close'\)"[\s\S]*?:title="t\('common\.actions\.close'\)"/,
    )
  })

  it('keeps the status control in the side column instead of beside the title or in the footer', () => {
    expect(todoDetailModal).toContain('TodoStatusPicker')
    expect(todoDetailModal).toContain('canChangeStatus')
    expect(todoDetailModal).toContain("emit('status-change', $event)")
    expect(todoDetailModal).not.toContain(':footer="true"')
    const footerStart = todoDetailModal.indexOf("'modal-footer-safe'")
    const footerBlock = todoDetailModal.slice(footerStart, todoDetailModal.indexOf('<TodoParticipantsSheet', footerStart))
    expect(footerStart).toBeGreaterThan(-1)
    expect(footerBlock).not.toContain('TodoStatusPicker')
    expect(footerBlock).not.toContain('getStatusLabel(todo.status)')
    expect(footerBlock).not.toContain('statusText')
    const headerStart = todoDetailModal.indexOf('<div class="modal-header">')
    const headerBlock = todoDetailModal.slice(headerStart, todoDetailModal.indexOf('todo-detail-body', headerStart))
    expect(headerStart).toBeGreaterThan(-1)
    expect(headerBlock).toContain('todo-detail-modal-title')
    expect(headerBlock).not.toContain('TodoStatusPicker')
    expect(headerBlock).not.toContain('getStatusLabel(todo.status)')
    expect(todoDetailModal).not.toContain('editStatus')
  })

  it('disables conflicting detail mutations while a status change is pending', () => {
    expect(todoDetailModal).toMatch(/@click="enterEditMode"[\s\S]*?:disabled="statusChangePending"/)
    expect(todoDetailModal).toMatch(/@click="emit\('delete', \{ id: todo\.id, title: todo\.title \}\)"[\s\S]*?:disabled="statusChangePending"/)
    expect(todoDetailModal).toMatch(/v-if="isTaggedTodo"[\s\S]*?:disabled="statusChangePending"/)
    expect(todoDetailModal).toMatch(/<OverflowMenu[\s\S]*?:disabled="statusChangePending"/)
    expect(todoDetailModal).toContain('disabled:cursor-not-allowed disabled:opacity-50')
    expect(todoDetailModal).toContain('if (props.statusChangePending) return')
  })

  it('preserves the existing status when saving non-status edits', () => {
    expect(todoDetailModal).toContain('status: props.todo.status')
  })

  it('keeps the non-status actions available', () => {
    expect(todoDetailModal).toContain("emit('untagSelf'")
    expect(todoDetailModal).toContain('enterEditMode')
    expect(todoDetailModal).toContain("emit('delete'")
  })

  it('exposes edit and delete as direct owner actions', () => {
    expect(todoDetailModal).toMatch(/@click="enterEditMode"[\s\S]*?class="todo-detail-primary-action flex min-h-11/)
    expect(todoDetailModal).toMatch(/@click="emit\('delete', \{ id: todo\.id, title: todo\.title \}\)"[\s\S]*?class="todo-detail-primary-action flex min-h-11/)
  })

  it('keeps tagged todo removal visible in the footer', () => {
    expect(todoDetailModal).toMatch(/@click="emit\('untagSelf', \{ id: todo\.id, title: todo\.title \}\)"[\s\S]*?class="todo-detail-primary-action flex min-h-11/)
    expect(todoDetailModal).toContain('<OverflowMenu\n                v-if="canReport"')
    expect(todoDetailModal).not.toMatch(/<OverflowMenu[\s\S]*?emit\('untagSelf'/)
  })

  it('keeps primary footer actions equal-width while reserving report for its own trigger', () => {
    expect(todoDetailModal).toContain('todo-detail-footer-actions')
    expect(todoDetailModal).toContain('todo-detail-primary-actions')
    expect(todoDetailModal).toContain("isTaggedTodo ? 'grid-cols-1' : 'grid-cols-2'")
    expect(todoDetailModal).toContain('todo-detail-report-trigger')
  })

  // The phone property table shows the plain picker, so its trigger must stay a 44px target.
  it('keeps the status picker a 44px touch target and drops the footer variant', () => {
    expect(todoStatusPicker).toMatch(/\.todo-status-picker-trigger \{[^}]*min-height: 2\.75rem;/)
    expect(todoStatusPicker).not.toContain('footer')
  })

  it('keeps the footer visible while long content scrolls in the body', () => {
    expect(todoDetailModal).toContain("'modal-footer-safe'")
    expect(todoDetailModal).toContain('flex-shrink-0 border-t border-dp-border-primary')
    expect(todoDetailModal).toContain('class="modal-body-form-compact"')
  })

  it('expands the remaining detail actions across the mobile footer', () => {
    expect(todoDetailModal).toMatch(/v-if="showBackToList"[\s\S]*?class="flex min-h-11 w-full items-center justify-center gap-1 px-3 py-2 text-sm rounded-lg transition btn-outline cursor-pointer disabled:cursor-not-allowed disabled:opacity-50 sm:w-auto sm:flex-none"/)
    expect(todoDetailModal).toMatch(/class="todo-detail-footer-actions flex min-w-0 w-full items-stretch justify-end gap-2 sm:w-auto sm:flex-none"/)
    expect(todoDetailModal).toMatch(/@click="enterEditMode"[\s\S]*?class="todo-detail-primary-action flex min-h-11/)
    expect(todoDetailModal).toMatch(/emit\('delete'[\s\S]*?class="todo-detail-primary-action flex min-h-11/)
  })

  it('gives the back link and primary actions separate full-width rows on narrow screens', () => {
    const backLinkIndex = todoDetailModal.indexOf('v-if="showBackToList"')
    const actionRowIndex = todoDetailModal.indexOf('todo-detail-footer-actions')

    expect(backLinkIndex).toBeGreaterThan(-1)
    expect(actionRowIndex).toBeGreaterThan(backLinkIndex)
    expect(todoDetailModal).toMatch(/class="flex min-h-11 w-full[\s\S]*?sm:w-auto sm:flex-none/)
    expect(todoDetailModal).toMatch(/class="todo-detail-footer-actions flex min-w-0 w-full[\s\S]*?sm:w-auto sm:flex-none"/)
  })

  it('allows the tagged todo action label to wrap beside the report trigger', () => {
    const removeTagStart = todoDetailModal.indexOf('emit(\'untagSelf\'')
    const removeTagEnd = todoDetailModal.indexOf('</button>', removeTagStart)
    const removeTagBlock = todoDetailModal.slice(removeTagStart, removeTagEnd)

    expect(removeTagStart).toBeGreaterThan(-1)
    expect(removeTagEnd).toBeGreaterThan(removeTagStart)
    expect(removeTagBlock).toContain('min-w-0 whitespace-normal')
    expect(removeTagBlock).not.toContain('whitespace-nowrap')
  })

  it('does not reintroduce the legacy complete/reopen events', () => {
    for (const view of [dutyView, todoBoardView]) {
      expect(view).not.toContain('@complete=')
      expect(view).not.toContain('@reopen=')
    }
  })
})

describe('TodoDetailModal due date field', () => {
  it('edits the due date with the shared date picker instead of a native date input', () => {
    expect(todoDetailModal).toContain('DatePickerField')
    expect(todoDetailModal).toMatch(/<DatePickerField[\s\S]*?v-model="editDueDate"/)
    expect(todoDetailModal).not.toContain('type="date"')
  })
})

describe('TodoDetailModal assignees in parents', () => {
  it('passes the signed-in member and saves assignees through the edit form or the detail picker', () => {
    for (const view of [dutyView, todoBoardView]) {
      expect(view).toMatch(/<TodoDetailModal[\s\S]*?:current-member-id="[^"]+"/)
      expect(view).not.toContain('@assignment-toggle')
      expect(view).not.toContain('todoApi.assign(')
      expect(view).not.toContain('todoApi.unassign(')
      expect(view).not.toContain('duty.todo.messages.assignFailed')
      expect(view).toContain('assigneeIds: data.assigneeIds')
    }
    expect(todoDetailModal).not.toContain('assignment-toggle')
    expect(todoBoardView).toMatch(/<TodoAddModal[\s\S]*?:current-member-id="currentMemberId"/)
    expect(dutyView).toContain('assignees: apiTodo.assignees ?? []')
    expect(dutyView).toContain('isAssignedToMe: apiTodo.isAssignedToMe ?? false')
    // The detail picker saves on its own; the parents only apply the returned to-do.
    expect(dutyView).toMatch(/<TodoDetailModal[\s\S]*?@assignees-updated="applyTodoUpdate"/)
    expect(todoBoardView).toMatch(/<TodoDetailModal[\s\S]*?@assignees-updated="applyTodoUpdate"/)
  })
})

describe('TodoDetailModal leave and participant copy in parents', () => {
  it('confirms leaving a to-do with the to-do\'s own action label', () => {
    expect(dutyView).toContain("confirmLabel: 'duty.todo.messages.untagAction'")
    expect(dutyView).not.toContain("confirmLabel: 'duty.untagConfirm.action'")
    expect(todoBoardView).toContain("confirmLabel: 'todoBoard.actions.untag'")
  })

  it('labels the tag field Participants in the add form', () => {
    expect(todoAddModal).toContain("t('duty.todo.fields.participants')")
    expect(todoAddModal).not.toContain('duty.todo.fields.friendTag')
    expect(todoDetailModal).not.toContain('duty.todo.fields.friendTag')
  })
})

describe('TodoDetailModal people', () => {
  // People are plain avatar rows: the card's check badge and accent tone would only repeat the
  // assignee list, and the author row and "tagged to-do" text are gone.
  it('shows every person plain, with no chips, assignee badge or author row', () => {
    expect(todoDetailModal).not.toContain('<MemberTagChips')
    expect(todoDetailModal).not.toContain('isAssignee')
    expect(todoDetailModal).not.toContain('duty.todo.labels.owner')
    expect(todoDetailModal).not.toContain('duty.todo.labels.taggedTodo')
    expect(todoDetailModal).toContain('<ProfileAvatar')
  })
})

describe('TodoDetailModal Me pill photo in parents', () => {
  it('passes the signed-in member\'s profile photo to both todo modals', () => {
    expect(todoBoardView).toContain('memberApi.getMyInfo()')
    for (const modal of ['TodoAddModal', 'TodoDetailModal']) {
      expect(todoBoardView).toMatch(new RegExp(
        `<${modal}[\\s\\S]*?:current-member-has-profile-photo="currentMemberHasProfilePhoto"[\\s\\S]*?:current-member-profile-photo-version="currentMemberProfilePhotoVersion"`,
      ))
    }
    expect(dutyView).toMatch(
      /<TodoDetailModal[\s\S]*?:current-member-has-profile-photo="isMyCalendar && memberHasProfilePhoto"[\s\S]*?:current-member-profile-photo-version="isMyCalendar \? memberProfilePhotoVersion : 0"/,
    )
  })
})

describe('TodoDetailModal phone property table', () => {
  // A fixed 5.5rem label column cut "Me and 3 others" short at 390px in English.
  it('sizes the label column to the longest label, lined up across rows', () => {
    const table = /\.todo-detail-properties \{[\s\S]*?\}/.exec(todoDetailModal)?.[0] ?? ''
    const row = /\.todo-detail-property \{[\s\S]*?\}/.exec(todoDetailModal)?.[0] ?? ''
    expect(table).toContain('grid-template-columns: auto minmax(0, 1fr)')
    expect(row).toContain('grid-template-columns: subgrid')
    expect(todoDetailModal).not.toContain('5.5rem')
  })
})
