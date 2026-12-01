import { describe, expect, it } from 'vitest'
import termsView from './TermsView.vue?raw'
import privacyView from './PrivacyView.vue?raw'
import policyModal from '@/components/common/PolicyModal.vue?raw'

function template(source: string) {
  return source.slice(source.indexOf('<template>'))
}

// A language switch reloads the policy; the text already shown must stay until the new one arrives,
// and a failed reload must not replace it with the error message.
describe.each([
  ['TermsView', termsView],
  ['PrivacyView', privacyView],
])('%s', (_name, file) => {
  it('keeps the loaded policy visible while reloading or after a failed reload', () => {
    const source = template(file)
    const content = source.indexOf('v-if="policy"')

    expect(content).toBeGreaterThan(-1)
    expect(content).toBeLessThan(source.indexOf('v-else-if="isLoading"'))
    expect(content).toBeLessThan(source.indexOf('v-else-if="error"'))
  })
})

describe('PolicyModal', () => {
  it('keeps the loaded policy visible while reloading', () => {
    const source = template(policyModal)
    const content = source.indexOf('v-if="modalContent"')

    expect(content).toBeGreaterThan(-1)
    expect(content).toBeLessThan(source.indexOf('v-else-if="isLoading"'))
  })
})
