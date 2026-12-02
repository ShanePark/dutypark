import { beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('./client', () => ({
  default: {
    delete: vi.fn(),
    put: vi.fn(),
  },
}))

import apiClient from './client'
import { todoApi } from './todo'

describe('todo bulk cleanup API contract', () => {
  beforeEach(() => {
    vi.clearAllMocks()
  })

  it('sends all selected completed todo IDs and returns both cleanup counts', async () => {
    vi.mocked(apiClient.delete).mockResolvedValue({ data: { deletedCount: 2, untaggedCount: 1 } })

    await expect(todoApi.deleteCompletedTodos(['todo-1', 'todo-2', 'todo-3'])).resolves.toEqual({
      deletedCount: 2,
      untaggedCount: 1,
    })

    expect(apiClient.delete).toHaveBeenCalledWith('/todos/completed', {
      data: { todoIds: ['todo-1', 'todo-2', 'todo-3'] },
    })
  })
})

describe('todo assignee API contract', () => {
  beforeEach(() => {
    vi.clearAllMocks()
  })

  // Assignees change as a whole list, never one member at a time.
  it('has no inline assign or unassign calls', () => {
    expect(todoApi).not.toHaveProperty('assign')
    expect(todoApi).not.toHaveProperty('unassign')
  })

  it('replaces the whole assignee list in one request and returns the updated to-do', async () => {
    const updated = { id: 't1', assignees: [{ id: 1, name: 'Me' }, { id: 7, name: 'Kim' }] }
    vi.mocked(apiClient.put).mockResolvedValue({ data: updated })

    await expect(todoApi.replaceAssignees('t1', [1, 7])).resolves.toEqual(updated)

    expect(apiClient.put).toHaveBeenCalledTimes(1)
    expect(apiClient.put).toHaveBeenCalledWith('/todos/t1/assignees', { assigneeIds: [1, 7] })
  })
})
