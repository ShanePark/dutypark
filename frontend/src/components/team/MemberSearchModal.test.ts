import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick, ref } from 'vue'
import { createHostWrapper, findHostNode, findHostNodes, hostText, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'
import memberSearchModal from './MemberSearchModal.vue?raw'

const mocks = vi.hoisted(() => ({
  searchMembersToInvite: vi.fn(),
  inviteMember: vi.fn(),
  confirmAction: vi.fn(),
  toastSuccess: vi.fn(),
  showError: vi.fn(),
}))

vi.mock('vue-i18n', async original => ({
  ...await original<typeof import('vue-i18n')>(),
  useI18n: () => ({ locale: ref('ko'), t: (key: string) => `t:${key}` }),
}))
vi.mock('@/api/team', () => ({
  teamApi: { searchMembersToInvite: mocks.searchMembersToInvite, inviteMember: mocks.inviteMember },
}))
vi.mock('@/composables/useSwal', () => ({
  useSwal: () => ({ confirmAction: mocks.confirmAction, toastSuccess: mocks.toastSuccess, showError: mocks.showError }),
}))
vi.mock('@/components/common/BaseModal.vue', () => ({
  default: defineComponent({
    props: { isOpen: Boolean },
    setup: (props, { slots }) => () => props.isOpen ? h('modal', slots.default?.()) : null,
  }),
}))

import MemberSearchModal from './MemberSearchModal.vue'

const apps: ReturnType<typeof mountHost>['app'][] = []
const events: string[] = []

async function settle() {
  for (let index = 0; index < 6; index++) {
    await Promise.resolve()
    await nextTick()
  }
}

async function mountOpen() {
  const isOpen = ref(false)
  const mounted = mountHost(createHostWrapper(() => h(MemberSearchModal, {
    isOpen: isOpen.value,
    teamId: 3,
    saving: false,
    onClose: () => events.push('close'),
    onMemberAdded: () => events.push('member-added'),
  })))
  apps.push(mounted.app)
  isOpen.value = true
  await settle()
  return mounted.root
}

function input(root: HostNode) {
  return findHostNode(root, node => node.type === 'input')!
}

async function search(root: HostNode, keyword: string) {
  triggerHost(input(root), 'onUpdate:modelValue', keyword)
  triggerHost(input(root), 'onInput', { target: { value: keyword } })
  await settle()
  const searchButton = findHostNode(root, node => node.type === 'button' && node.props['aria-label'] === 't:common.actions.search')!
  triggerHost(searchButton, 'onClick')
  await settle()
}

function candidatesPage(content: unknown[]) {
  return { data: { content, totalElements: content.length, totalPages: 1 } }
}

beforeEach(() => {
  vi.clearAllMocks()
  events.splice(0)
  mocks.searchMembersToInvite.mockResolvedValue(candidatesPage([{ id: 42, name: '김철수', teamId: null }]))
})
afterEach(() => { apps.splice(0).forEach(app => app.unmount()) })

describe('team member search modal', () => {
  it('does not render candidate email addresses', () => {
    expect(memberSearchModal).not.toContain('member.email')
    expect(memberSearchModal).not.toContain('team.memberSearch.columns.email')
  })

  it('shows the translated server reason when sending an invitation fails', () => {
    expect(memberSearchModal).toContain(
      "showError(resolveApiErrorMessage(error, { fallbackKey: 'team.memberSearch.addFailed' }, t))",
    )
  })

  it('does not list members on open and asks for at least two characters', async () => {
    const root = await mountOpen()

    expect(mocks.searchMembersToInvite).not.toHaveBeenCalled()
    expect(hostText(root)).toContain('t:team.invite.searchHint')
    expect(hostText(root)).not.toContain('t:team.memberSearch.empty')
  })

  it.each(['', '   ', '김', ' 김 ', '😀'])('does not search for the too-short keyword %j', async (keyword) => {
    const root = await mountOpen()

    await search(root, keyword)

    expect(mocks.searchMembersToInvite).not.toHaveBeenCalled()
    expect(hostText(root)).toContain('t:team.invite.searchHint')
  })

  it('links the short-query hint and applies the same threshold to the button and Enter', async () => {
    const root = await mountOpen()
    const button = findHostNode(root, node => node.props['aria-label'] === 't:common.actions.search')!
    expect(button.props.disabled).toBe(true)
    for (const keyword of [' 😀 ', '😀A']) {
      input(root).value = keyword
      triggerHost(input(root), 'onUpdate:modelValue', keyword)
      await settle()
      expect(button.props.disabled).toBe(keyword !== '😀A')
      triggerHost(input(root), 'onKeyup', { key: 'Enter' })
      await settle()
      if (keyword !== '😀A') {
        const hint = findHostNode(root, node => node.props.id === 'team-member-search-hint')!
        expect(input(root).props['aria-describedby']).toBe(hint.props.id)
        expect(hostText(hint)).toContain('t:team.invite.searchHint')
        expect(mocks.searchMembersToInvite).not.toHaveBeenCalled()
      }
    }
    expect(mocks.searchMembersToInvite).toHaveBeenCalledExactlyOnceWith(3, '😀A', 0, 5)
  })

  it('searches with the trimmed keyword from the first page once it has two characters', async () => {
    const root = await mountOpen()

    await search(root, '  김철 ')

    expect(mocks.searchMembersToInvite).toHaveBeenCalledExactlyOnceWith(3, '김철', 0, 5)
    expect(hostText(root)).toContain('김철수')
    expect(hostText(root)).not.toContain('t:team.invite.searchHint')
  })

  it('hides stale candidates and pagination when the keyword changes', async () => {
    const root = await mountOpen()
    await search(root, '김철')
    expect(hostText(root)).toContain('t:team.memberSearch.pagination')
    input(root).value = '김영'
    triggerHost(input(root), 'onUpdate:modelValue', input(root).value)
    await settle()
    expect(hostText(root)).not.toContain('김철수')
    expect(hostText(root)).not.toContain('t:team.memberSearch.pagination')
    expect(hostText(root)).not.toContain('t:team.memberSearch.empty')
  })

  it('sends an invitation without claiming the member joined the team', async () => {
    mocks.confirmAction.mockResolvedValue(true)
    mocks.inviteMember.mockResolvedValue({ data: '' })
    const root = await mountOpen()
    await search(root, '김철')

    const inviteButton = findHostNodes(root, node => node.type === 'button' && hostText(node).includes('t:team.memberSearch.columns.add'))
      .find(node => node.props.disabled === false)!
    triggerHost(inviteButton, 'onClick')
    await settle()

    expect(mocks.confirmAction).toHaveBeenCalledWith(expect.objectContaining({
      title: 'team.memberSearch.confirmAddTitle',
      message: 'team.memberSearch.confirmAdd',
      confirmLabel: 'team.memberSearch.columns.add',
    }))
    expect(mocks.inviteMember).toHaveBeenCalledExactlyOnceWith(3, 42)
    expect(mocks.toastSuccess).toHaveBeenCalledExactlyOnceWith('t:team.memberSearch.addedSuccess')
    expect(events).toEqual(['close'])
  })
})
