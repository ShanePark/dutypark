import { describe, expect, it, vi } from 'vitest'
import { defineComponent, h } from 'vue'
import { createHostWrapper, findHostNodes, hostText, mountHost, triggerHost } from '@/test/hostRenderer'
import type { Todo, TodoTagMember } from '@/types'
import KanbanCard from './KanbanCard.vue'
import kanbanCard from './KanbanCard.vue?raw'

vi.mock('vue-i18n', async (importOriginal) => ({
  ...(await importOriginal<typeof import('vue-i18n')>()),
  useI18n: () => ({ t: (key: string) => (key === 'duty.todo.fields.assignee' ? '담당자' : key) }),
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

describe('KanbanCard interactions and tag chips', () => {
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

  it('opens the named card from the keyboard without scrolling the board', () => {
    const onClick = vi.fn()
    const mounted = mountHost(createHostWrapper(() => h(KanbanCard, { todo: todo({}), onClick })))
    const [card] = findHostNodes(mounted.root, node => node.props.class === 'kanban-card')
    expect(card.props.role).toBe('button')
    expect(String(card.props.tabindex)).toBe('0')
    expect(card.props['aria-label']).toBe('Title')
    expect(kanbanCard).toContain('.kanban-card:focus-visible')
    const preventDefault = vi.fn()
    for (const key of ['Enter', ' ', 'Tab']) {
      triggerHost(card, 'onKeydown', { key, preventDefault })
    }
    expect(onClick).toHaveBeenCalledTimes(2)
    expect(preventDefault).toHaveBeenCalledTimes(2)
    triggerHost(card, 'onClick')
    expect(onClick).toHaveBeenCalledTimes(3)
    mounted.app.unmount()
  })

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
      { text: '이동현', assignee: true, label: '이동현, 담당자', title: '이동현, 담당자' },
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

  function renderMembers(value: Todo) {
    const mounted = mountHost(createHostWrapper(() => h(KanbanCard, { todo: value, currentMemberId: ME })))
    const chips = findHostNodes(
      mounted.root,
      node => String(node.props.class).includes('member-tag-chip--compact') && !String(node.props.class).includes('member-tag-chip--count'),
    )
    const result = chips.map(chip => ({
      text: hostText(chip).trim(),
      owner: String(chip.props.class).includes('member-tag-chip--owner'),
      assignee: String(chip.props.class).includes('member-tag-chip--assignee'),
    }))
    mounted.app.unmount()
    return result
  }

  it('leads a to-do tagged to me with the author, then the other tagged people, leaving me out', () => {
    const owner = member(7, 'Owner')
    const tagged = { isTagged: true, taggedByMember: owner, tags: [member(ME, 'Me'), member(3, 'B')] }
    expect(renderMembers(todo({ ...tagged, assignees: [member(ME, 'Me'), owner] }))).toEqual([
      { text: 'Owner', owner: true, assignee: true },
      { text: 'B', owner: false, assignee: false },
    ])
    expect(renderMembers(todo({ ...tagged, assignees: [member(3, 'B')] }))).toEqual([
      { text: 'Owner', owner: true, assignee: false },
      { text: 'B', owner: false, assignee: true },
    ])
    expect(renderChips(todo({ ...tagged, assignees: [member(3, 'B')] }))[1]).toMatchObject({ label: 'B, 담당자' })
  })

  it('keeps an assigned tag on a to-do tagged to me and the same +N overflow after two chips', () => {
    const owner = member(7, 'Owner')
    const chips = renderChips(todo({
      isTagged: true,
      taggedByMember: owner,
      tags: [member(3, 'B'), member(ME, 'Me'), member(2, 'A'), member(5, 'D')],
      assignees: [member(2, 'A')],
    }))
    expect(chips.map(chip => [chip.text, chip.assignee])).toEqual([
      ['Owner', false],
      ['A', true],
      ['+2', false],
    ])
  })

  it('names an author it only knows by name first on a to-do tagged to me', () => {
    const chips = renderMembers(todo({ isTagged: true, owner: 'Old', taggedByMember: null, tags: [member(ME, 'Me'), member(3, 'B')] }))
    expect(chips).toEqual([
      { text: 'Old', owner: true, assignee: false },
      { text: 'B', owner: false, assignee: false },
    ])
  })
})
