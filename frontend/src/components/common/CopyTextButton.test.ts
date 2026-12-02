import { describe, expect, it } from 'vitest'
import source from './CopyTextButton.vue?raw'

const button = source.slice(source.indexOf('<button'), source.indexOf('>', source.indexOf('@click')))

// The hover colour would override the success colour while the pointer is still on the button.
describe('CopyTextButton', () => {
  it('applies the hover style only before the text is copied', () => {
    expect(button).not.toMatch(/(^|\s)class="[^"]*hover-icon-btn/)
    expect(button).toContain(":class=\"copied ? 'text-dp-success' : 'text-dp-text-muted hover-icon-btn'\"")
  })
})
