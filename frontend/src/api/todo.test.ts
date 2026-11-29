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

  it('assign uses PUT assignees path and returns todo', async () => {
    const todo = { id: 'todo-1', assignees: [{ id: 7, name: 'Kim' }], isAssignedToMe: false }
    vi.mocked(apiClient.put).mockResolvedValue({ data: todo })

    await expect(todoApi.assign('todo-1', 7)).resolves.toEqual(todo)

    expect(apiClient.put).toHaveBeenCalledWith('/todos/todo-1/assignees/7')
  })

  it('unassign uses DELETE', async () => {
    const todo = { id: 'todo-1', assignees: [], isAssignedToMe: false }
    vi.mocked(apiClient.delete).mockResolvedValue({ data: todo })

    await expect(todoApi.unassign('todo-1', 7)).resolves.toEqual(todo)

    expect(apiClient.delete).toHaveBeenCalledWith('/todos/todo-1/assignees/7')
  })
})
