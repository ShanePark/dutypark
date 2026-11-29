import { describe, expect, it } from 'vitest'
import en from '@/i18n/messages/en'
import ko from '@/i18n/messages/ko'

// Stream C's namespaces follow the shared copy style (docs/design/shared-i18n.md).
const namespaces = [
  'contentFilter', 'header', 'sessionRecovery', 'notifications', 'policy', 'footer', 'more',
  'impersonation', 'pushGuide', 'locales', 'intro', 'dashboard', 'friends', 'auth', 'member',
  'friendSearchModal', 'attachmentValidation', 'fileUploader', 'attachmentGrid', 'imageViewer',
  'imageCropModal', 'profilePhoto', 'pwaInstallGuide', 'guide', 'support', 'aiScheduleConsent',
] as const

function collect(value: unknown, path: string, out: Array<[string, string]>) {
  if (typeof value === 'string') {
    out.push([path, value])
  } else if (value && typeof value === 'object') {
    for (const [key, child] of Object.entries(value)) collect(child, `${path}.${key}`, out)
  }
}

// Notification templates are rendered by the push worker and asserted against their
// current quoting (notificationFormatter, staticTranslate, pushNotificationPresentation),
// so they change together with those surfaces, not in this copy pass.
const excludedPrefixes = ['notifications.changes.', 'notifications.items.']

function strings(messages: Record<string, unknown>): Array<[string, string]> {
  const out: Array<[string, string]> = []
  for (const namespace of namespaces) collect(messages[namespace], namespace, out)
  return out.filter(([path]) => !excludedPrefixes.some(prefix => path.startsWith(prefix)))
}

const koRules: Array<[RegExp, string]> = [
  [/하시겠습니까\?/, 'use ~할까요?'],
  [/해주세요|알려주세요/, 'use 해 주세요'],
  [/할일|진행중|변경사항|로딩중/, 'use the standard spacing'],
  [/\.\.\./, 'use the single ellipsis character'],
  [/[“”‘]/, 'quote names with straight double quotes'],
  [/\[\{\w+\}\]/, 'quote names with straight double quotes'],
]

describe('stream C copy style', () => {
  it('covers every stream C namespace', () => {
    for (const namespace of namespaces) expect(ko[namespace as keyof typeof ko], namespace).toBeDefined()
  })

  it('ko strings follow the shared copy style', () => {
    for (const [path, value] of strings(ko as Record<string, unknown>)) {
      for (const [pattern, rule] of koRules) {
        expect(value, `${path}: ${rule}`).not.toMatch(pattern)
      }
    }
  })

  // The templates keep their quoting, but the spacing rule has no rendering contract to break.
  it('ko notification templates use the standard spacing', () => {
    const templates: Array<[string, string]> = []
    collect(ko.notifications, 'notifications', templates)
    for (const [path, value] of templates) {
      expect(value, `${path}: use the standard spacing`).not.toMatch(/할일|진행중|변경사항|로딩중/)
    }
  })

  it('en strings use the single ellipsis and straight quotes', () => {
    for (const [path, value] of strings(en as Record<string, unknown>)) {
      expect(value, `${path}: use the single ellipsis character`).not.toMatch(/\.\.\./)
      expect(value, `${path}: quote names with straight double quotes`).not.toMatch(/[“”]|\[\{\w+\}\]/)
    }
  })
})
