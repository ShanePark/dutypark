import { describe, expect, it } from 'vitest'
import aiPolicy from '../common/AiSchedulePolicyModal.vue?raw'
import accountDeletionModal from './AccountDeletionModal.vue?raw'
import socialAccountConnectionModal from './SocialAccountConnectionModal.vue?raw'

function baseModalOpenTag(source: string) {
  const match = source.match(/<BaseModal[\s\S]*?>/)
  if (!match) throw new Error('BaseModal not found')
  return match[0]
}

function footer(source: string) {
  const start = source.indexOf('class="modal-actions')
  const open = source.lastIndexOf('<div', start)
  const end = source.indexOf('\n      </div>', start)
  if (start < 0 || end < 0) throw new Error('modal footer not found')
  return source.slice(open, end)
}

function buttons(block: string) {
  return block.match(/<button[\s\S]*?<\/button>/g) ?? []
}

it('keeps the account deletion warnings in primary text on tinted backgrounds', () => {
  for (const tone of ['warning', 'danger']) {
    const warning = accountDeletionModal.slice(accountDeletionModal.indexOf("member.accountDeletion.scope.message"), accountDeletionModal.indexOf("member.accountDeletion.retentionNotice"))
    expect(warning).toMatch(new RegExp(`bg-dp-${tone}-soft[^"]*text-dp-text-primary`))
  }
})

it('shows the withdrawal path independently of the original AI policy text', () => {
  expect(aiPolicy).toContain("t('aiScheduleConsent.revokeHint')")
  expect(aiPolicy).toContain('v-html="content"')
})

describe.each([
  ['AccountDeletionModal', accountDeletionModal],
  ['SocialAccountConnectionModal', socialAccountConnectionModal],
])('%s is a centred dialog, not a bottom sheet', (_, source) => {
  it('uses the rounded modal card without bottom-sheet overrides', () => {
    const tag = baseModalOpenTag(source)
    expect(tag).toMatch(/\n\s+rounded\n/)
    expect(tag).not.toContain('overlay-class')
    expect(tag).not.toContain('overlay-padding="none"')
    expect(tag).not.toMatch(/!rounded|!items-end/)
  })

  it('keeps its footer actions in one row', () => {
    expect(footer(source)).not.toMatch(/flex-col-reverse|sm:flex-row/)
  })
})

describe('AccountDeletionModal footer', () => {
  const actions = buttons(footer(accountDeletionModal))

  it('shows Back as the phone outline button', () => {
    const back = actions.find(button => button.includes("t('member.accountDeletion.back')"))
    expect(back).toBeDefined()
    expect(back).toMatch(/class="[^"]*\bm-btn m-btn-outline\b/)
  })

  it('gives every action an equal share and lets long labels wrap on phones', () => {
    expect(actions).toHaveLength(3)
    for (const action of actions) {
      expect(action).toMatch(/class="[^"]*\bflex-1\b/)
      expect(action).toMatch(/class="[^"]*\bm-btn-wrap\b/)
    }
  })
})

describe('SocialAccountConnectionModal footer', () => {
  const actions = buttons(footer(socialAccountConnectionModal))

  it('keeps only the full-width disconnect action; the header X closes', () => {
    expect(actions).toHaveLength(1)
    expect(actions[0]).toContain("t('member.sso.unlink.action')")
    expect(actions[0]).toMatch(/class="[^"]*\bw-full\b/)
    expect(actions[0]).not.toContain('sm:w-auto')
    expect(footer(socialAccountConnectionModal)).not.toContain("t('common.actions.close')")
  })
})
