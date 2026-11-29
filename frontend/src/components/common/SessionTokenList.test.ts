import { describe, expect, it, vi } from 'vitest'
import { h, nextTick, ref } from 'vue'
import { createHostWrapper, findHostNode, findHostNodes, hostText, mountHost, triggerHost } from '@/test/hostRenderer'
import type { RefreshTokenDto } from '@/types'
import SessionTokenList from './SessionTokenList.vue'

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    locale: ref('ko'),
    t: (key: string, params?: Record<string, unknown>) =>
      params ? `t:${key}:${JSON.stringify(params)}` : `t:${key}`,
  }),
}))

function token(id: number, minutesAgo: number, extra: Partial<RefreshTokenDto> = {}): RefreshTokenDto {
  const lastUsed = new Date(Date.now() - minutesAgo * 60_000).toISOString()
  return {
    memberName: 'Tester',
    memberId: 1,
    validUntil: lastUsed,
    createdDate: lastUsed,
    lastUsed,
    remoteAddr: `10.0.0.${id}`,
    id,
    userAgent: { os: 'Mac OS X', browser: 'Chrome', device: 'Other' },
    isCurrentLogin: false,
    ...extra,
  } as RefreshTokenDto
}

function mount(props: Record<string, unknown>) {
  return mountHost(createHostWrapper(() => h(SessionTokenList, props as never))).root
}

/** The phone card list renders one card per visible token with its address. */
function phoneCards(root: ReturnType<typeof mount>) {
  const list = findHostNode(root, node => String(node.props.class ?? '').includes('session-token-list__cards'))!
  return list.children.filter(node => node.type === 'div')
}

const tokens = [
  token(1, 600),
  token(2, 5),
  token(3, 50),
  token(4, 1, { isCurrentLogin: true }),
  token(5, 30),
  token(6, 300),
  token(7, 3000),
  token(8, 100),
]

describe('SessionTokenList recent limit (B6)', () => {
  it('lists every session when no limit is given', () => {
    const root = mount({ tokens })
    expect(phoneCards(root)).toHaveLength(8)
    expect(findHostNode(root, node => hostText(node).includes('t:member.sessions.viewAll'))).toBeNull()
  })

  it('shows the current device plus the 5 most recent, then a view all button', async () => {
    const root = mount({ tokens, recentLimit: 5 })
    const cards = phoneCards(root)
    expect(cards).toHaveLength(6)
    expect(cards.map(card => hostText(card).match(/10\.0\.0\.(\d)/)?.[1])).toEqual(['4', '2', '5', '3', '8', '6'])

    const viewAll = findHostNodes(root, node => node.type === 'button')
      .find(node => hostText(node).includes('t:member.sessions.viewAll'))!
    expect(hostText(viewAll)).toContain('{"count":8}')
    triggerHost(viewAll, 'onClick')
    await nextTick()
    expect(phoneCards(root)).toHaveLength(8)
    expect(findHostNode(root, node => hostText(node).includes('t:member.sessions.viewAll'))).toBeNull()
  })

  it('hides the view all button when the limit already covers every session', () => {
    const root = mount({ tokens: tokens.slice(0, 4), recentLimit: 5 })
    expect(phoneCards(root)).toHaveLength(4)
    expect(findHostNode(root, node => hostText(node).includes('t:member.sessions.viewAll'))).toBeNull()
  })

  it('formats loopback and IPv6 addresses', () => {
    const root = mount({
      tokens: [
        token(1, 1, { remoteAddr: '0:0:0:0:0:0:0:1', isCurrentLogin: true }),
        token(2, 2, { remoteAddr: '2001:0db8:0:0:0:0:0:1' }),
      ],
    })
    const text = hostText(root)
    expect(text).toContain('t:common.network.local')
    expect(text).toContain('2001:db8::1')
    expect(text).not.toContain('0:0:0:0:0:0:0:1')
  })
})
