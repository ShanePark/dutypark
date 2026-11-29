import { describe, expect, it } from 'vitest'
import kanbanCard from './KanbanCard.vue?raw'

describe('KanbanCard', () => {
  it('keeps status controls out of list cards because the column already communicates status', () => {
    expect(kanbanCard).not.toContain('TodoStatusPicker')
    expect(kanbanCard).not.toContain('statusChangePending')
    expect(kanbanCard).not.toContain("(e: 'status-change'")
    expect(kanbanCard).not.toContain('status-change')
    expect(kanbanCard).not.toContain('kanban-card-status-row')
    expect(kanbanCard).not.toContain('todo-status-picker')
  })

  it('keeps the card attachment affordance in the header', () => {
    expect(kanbanCard).toContain('Paperclip')
    expect(kanbanCard).toContain('kanban-card-attachment-icon')
  })
})

describe('KanbanCard due date', () => {
  it('shows the due date in the shared display format', () => {
    expect(kanbanCard).toContain("import { formatDisplayDate } from '@/utils/date'")
    expect(kanbanCard).toContain('formatDisplayDate(props.todo.dueDate)')
    expect(kanbanCard).not.toContain('formatDateNumeric')
  })
})

describe('KanbanCard assignees', () => {
  it('shows assignees from todo.assignees with a short label before falling back to owner and tags', () => {
    expect(kanbanCard).toContain('props.todo.assignees')
    expect(kanbanCard).toContain('kanban-assignee-')
    expect(kanbanCard).toMatch(/v-if="assigneeMembers\.length > 0"[\s\S]*?t\('duty\.todo\.labels\.assigneeShort'\)[\s\S]*?<MemberTagChips[\s\S]*?:members="assigneeMembers"/)
    expect(kanbanCard).toContain('kanban-card-assignee-label')
    const assigneeIndex = kanbanCard.indexOf(':members="assigneeMembers"')
    const ownerIndex = kanbanCard.indexOf(':members="ownerTagMembers"')
    expect(assigneeIndex).toBeGreaterThan(-1)
    expect(assigneeIndex).toBeLessThan(ownerIndex)
  })
})
