import { describe, expect, it, vi } from 'vitest'
import { defineComponent, h } from 'vue'
import { createHostWrapper, findHostNodes, hostText, mountHost } from '@/test/hostRenderer'
import type { Todo, TodoTagMember } from '@/types'
import KanbanCard from './KanbanCard.vue'
import kanbanCard from './KanbanCard.vue?raw'

vi.mock('vue-i18n', async (importOriginal) => ({
  ...(await importOriginal<typeof import('vue-i18n')>()),
  useI18n: () => ({ t: (key: string) => (key === 'duty.todo.fields.assignees' ? '담당자' : key) }),
}))
vi.mock('@/components/common/ProfileAvatar.vue', () => ({ default: defineComponent({ setup: () => () => h('span') }) }))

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

describe('KanbanCard assignees in the tag chips', () => {
  const ME = 1
  const member = (id: number, name: string): TodoTagMember => ({ id, name })

  function todo(overrides: Partial<Todo>): Todo {
    return {
      id: 'todo-1',
      title: 'Title',
      content: '',
      position: 0,
      status: 'TODO',
      createdDate: '2026-11-29',
      completedDate: null,
      dueDate: null,
      isOverdue: false,
      isTagged: false,
      owner: 'Me',
      taggedByMember: null,
      tags: [],
      assignees: [],
      isAssignedToMe: false,
      ...overrides,
    }
  }

  function renderChips(value: Todo) {
    const mounted = mountHost(createHostWrapper(() => h(KanbanCard, { todo: value, currentMemberId: ME })))
    const chips = findHostNodes(
      mounted.root,
      node => String(node.props.class).includes('member-tag-chip--compact'),
    )
    const result = chips.map(chip => ({
      text: hostText(chip).trim(),
      assignee: String(chip.props.class).includes('member-tag-chip--assignee'),
      label: chip.props['aria-label'],
      title: chip.props.title,
    }))
    mounted.app.unmount()
    return result
  }

  it('has no separate assignee row or short label', () => {
    expect(kanbanCard).not.toContain('kanban-card-assignee-label')
    expect(kanbanCard).not.toContain('kanban-card-tags--assignees')
    expect(kanbanCard).not.toContain(':deep(')
  })

  it('lists assignees other than me first, then the remaining tags, highlighting only the assignees', () => {
    const chips = renderChips(todo({
      assignees: [member(ME, 'Me'), member(2, '이동현')],
      tags: [member(3, '박재현')],
      isAssignedToMe: true,
    }))
    expect(chips).toEqual([
      { text: '이동현', assignee: true, label: '이동현 · 담당자', title: '이동현 · 담당자' },
      { text: '박재현', assignee: false, label: undefined, title: undefined },
    ])
  })

  it('dedupes a member who is both tagged and assigned and keeps the +N overflow after two chips', () => {
    const chips = renderChips(todo({
      assignees: [member(2, 'A'), member(4, 'C')],
      tags: [member(3, 'B'), member(2, 'A'), member(5, 'D')],
    }))
    expect(chips.map(chip => [chip.text, chip.assignee])).toEqual([
      ['A', true],
      ['C', true],
      ['+2', false],
    ])
  })

  it('shows nothing when I am the only assignee and nobody is tagged', () => {
    expect(renderChips(todo({ assignees: [member(ME, 'Me')], isAssignedToMe: true }))).toEqual([])
  })

  it('keeps only the owner chip on a to-do tagged to me and highlights it when the owner is assigned', () => {
    const owner = member(7, 'Owner')
    const tagged = { isTagged: true, taggedByMember: owner, tags: [member(ME, 'Me'), member(3, 'B')] }
    expect(renderChips(todo({ ...tagged, assignees: [member(ME, 'Me'), owner] }))).toEqual([
      { text: 'Owner', assignee: true, label: 'Owner · 담당자', title: 'Owner · 담당자' },
    ])
    expect(renderChips(todo({ ...tagged, assignees: [member(3, 'B')] }))).toEqual([
      { text: 'Owner', assignee: false, label: undefined, title: undefined },
    ])
  })
})
