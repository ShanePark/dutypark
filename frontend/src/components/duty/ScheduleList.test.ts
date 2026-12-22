import { describe, expect, it, vi } from 'vitest'
import { h, nextTick } from 'vue'
import { createI18n } from 'vue-i18n'
import { createHostWrapper, findHostNode, findHostNodes, hostText, mountHost, type HostNode } from '@/test/hostRenderer'
import en from '@/i18n/messages/en'
import ko from '@/i18n/messages/ko'

vi.mock('@/components/common/ProfileAvatar.vue', async () => {
  const { defineComponent, h } = await import('vue')
  return {
    default: defineComponent({
      props: ['memberId', 'name', 'hasProfilePhoto', 'profilePhotoVersion'],
      setup: props => () => h('profile-avatar', { memberId: props.memberId, name: props.name }),
    }),
  }
})
vi.mock('@/components/common/OverflowMenu.vue', () => ({ default: { render: () => null } }))

const { default: ScheduleList } = await import('./ScheduleList.vue')

type Schedule = InstanceType<typeof ScheduleList>['$props']['schedules'][number]

const owner = { id: 3, name: 'Owner' }
// What the server sends for a member whose account was deleted.
const deleted = { id: 9, name: '', hasProfilePhoto: false, profilePhotoVersion: 0 }

function schedule(overrides: Partial<Schedule> = {}): Schedule {
  return {
    id: 's1',
    content: 'Dinner',
    startDateTime: '2026-12-22T18:00:00',
    endDateTime: '2026-12-22T19:00:00',
    visibility: 'FRIENDS',
    isMine: false,
    ownerMemberId: 3,
    isTagged: true,
    owner: 'Owner',
    taggedBy: 'Owner',
    taggedByMember: owner,
    tags: [{ id: 1, name: 'Viewer' }, { id: 2, name: 'Friend' }],
    ...overrides,
  }
}

function mountList(value: Schedule) {
  const i18n = createI18n({ legacy: false, locale: 'ko', messages: { ko, en } })
  const { root } = mountHost(createHostWrapper(() => h(ScheduleList, {
    schedules: [value], canEdit: false, isMyCalendar: true, memberId: 1,
  })), {}, [i18n])
  return { root, locale: i18n.global.locale }
}

const chips = (root: HostNode) =>
  findHostNodes(root, node => String(node.props.class ?? '').split(' ').includes('member-tag-chip'))

function editorRow(root: HostNode): HostNode | null {
  const label = findHostNode(root, node =>
    node.type === 'span' && [ko, en].some(messages => hostText(node) === messages.duty.schedule.list.lastEditor))
  return label?.parent ?? null
}

const avatar = (node: HostNode) => findHostNode(node, child => child.type === 'profile-avatar')!.props

describe('ScheduleList members with a deleted account', () => {
  it('labels a deleted creator as the author and follows the language', async () => {
    const { root, locale } = mountList(schedule({ createdBy: deleted }))

    expect(chips(root).map(hostText)).toEqual(['탈퇴한 회원', 'Friend'])
    expect(chips(root)[0]!.props['aria-label']).toBe('탈퇴한 회원, 작성자')
    expect(avatar(chips(root)[0]!)).toMatchObject({ memberId: 9, name: '탈퇴한 회원' })

    locale.value = 'en'
    await nextTick()
    expect(chips(root).map(hostText)).toEqual(['Deleted account', 'Friend'])
  })

  it('labels a deleted last editor and follows the language', async () => {
    const { root, locale } = mountList(schedule({ createdBy: owner, lastEditedBy: deleted }))

    expect(hostText(editorRow(root)!)).toBe('최종 수정자탈퇴한 회원')
    expect(avatar(editorRow(root)!)).toMatchObject({ memberId: 9, name: '탈퇴한 회원' })

    locale.value = 'en'
    await nextTick()
    expect(hostText(editorRow(root)!)).toBe('Last edited byDeleted account')
  })

  it('keeps the current name of a creator and an editor who still have an account', () => {
    const { root } = mountList(schedule({ createdBy: { id: 4, name: 'Creator' }, lastEditedBy: { id: 5, name: 'Editor' } }))

    expect(chips(root).map(hostText)).toEqual(['Creator', 'Friend'])
    expect(hostText(editorRow(root)!)).toBe('최종 수정자Editor')
  })

  it('names the owner when the creator is unknown', () => {
    const { root } = mountList(schedule({ createdBy: null, lastEditedBy: null }))

    expect(chips(root).map(hostText)).toEqual(['Owner', 'Friend'])
    expect(editorRow(root)).toBeNull()
  })
})
