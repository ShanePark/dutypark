import { beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('./client', () => ({
  default: {
    post: vi.fn(),
    delete: vi.fn(),
  },
}))

import apiClient from './client'
import { teamApi } from './team'

describe('member team creation API contract', () => {
  beforeEach(() => {
    vi.clearAllMocks()
  })

  it('checks a team name through the authenticated team endpoint', async () => {
    vi.mocked(apiClient.post).mockResolvedValue({ data: 'OK' })

    await teamApi.checkTeamName('응급 팀')

    expect(apiClient.post).toHaveBeenCalledWith('/teams/check', { name: '응급 팀' })
  })

  it('creates a team through the authenticated team endpoint', async () => {
    vi.mocked(apiClient.post).mockResolvedValue({ data: { id: 7 } })

    await teamApi.createTeam({ name: '응급 팀', description: '' })

    expect(apiClient.post).toHaveBeenCalledWith('/teams', {
      name: '응급 팀',
      description: '',
    })
  })

  it('leaves the current team through the self membership endpoint', async () => {
    vi.mocked(apiClient.delete).mockResolvedValue({ data: '' })

    await teamApi.leaveTeam()

    expect(apiClient.delete).toHaveBeenCalledWith('/teams/my/membership')
  })
})

describe('team invitation API contract', () => {
  beforeEach(() => {
    vi.clearAllMocks()
  })

  it('sends an invitation through the existing manage members endpoint', async () => {
    vi.mocked(apiClient.post).mockResolvedValue({ data: '' })

    await teamApi.inviteMember(3, 42)

    expect(apiClient.post).toHaveBeenCalledWith('/teams/manage/3/members', null, {
      params: { memberId: 42 },
    })
  })

  it('accepts and rejects an invitation by its notification id without a body', async () => {
    vi.mocked(apiClient.post).mockResolvedValue({ data: '' })

    await teamApi.acceptInvitation('5f0c1d2e-uuid')
    await teamApi.rejectInvitation('5f0c1d2e-uuid')

    expect(apiClient.post).toHaveBeenNthCalledWith(1, '/teams/invitations/5f0c1d2e-uuid/accept')
    expect(apiClient.post).toHaveBeenNthCalledWith(2, '/teams/invitations/5f0c1d2e-uuid/reject')
  })
})
