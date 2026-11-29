/// <reference types="node" />

import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { describe, expect, it } from 'vitest'

const styles = readFileSync(resolve(process.cwd(), 'src/style.css'), 'utf8')

describe('SweetAlert2 container styles', () => {
  it('only applies the backdrop blur while a non-toast dialog is shown', () => {
    expect(styles).toContain('body:not(.swal2-toast-shown) .swal2-container {')
    expect(styles).not.toContain('.swal2-container:not(.swal2-toast-shown) {')
  })
})

describe('Calendar search highlight styles', () => {
  it('leaves the highlight flash to the calendar grid instead of a global cell glow', () => {
    expect(styles).not.toContain('highlight-pulse-glow')
    expect(styles).not.toContain('outline: 1px solid var(--dp-warning)')
    expect(styles).not.toContain('outline-offset: -1px')
    expect(styles).not.toContain('z-index: 10')
  })
})

describe('line clamp utilities', () => {
  // An unlayered .line-clamp-2 beats every layered utility, so the phone-only max-sm:line-clamp-3 on the
  // notification list never applied. Tailwind already ships .line-clamp-2 with the same declarations.
  it('leaves line-clamp-2 to Tailwind so responsive clamp variants can override it', () => {
    expect(styles).not.toMatch(/^\.line-clamp-2\s*\{/m)
  })
})

describe('member tag chip gloss tokens', () => {
  function themeBlock(header: string) {
    const start = styles.indexOf(`\n${header} {`)
    expect(start, `${header} block`).toBeGreaterThan(-1)
    return styles.slice(start, styles.indexOf('\n}', start))
  }

  // The sheen is a translucent overlay, so each chip keeps its own
  // background-color (and its hover colour) underneath.
  it('defines a light sheen, inner highlight and faint drop shadow', () => {
    const light = themeBlock(':root')
    expect(light).toContain('--dp-tag-chip-sheen: linear-gradient(180deg, rgb(255 255 255 / 0) 0%, rgb(15 23 42 / 0.05) 100%);')
    expect(light).toContain('--dp-tag-chip-highlight: rgb(255 255 255 / 0.95);')
    expect(light).toContain('--dp-tag-chip-drop: 0 1px 2px rgb(15 23 42 / 0.08), 0 1px 1px rgb(15 23 42 / 0.04);')
    expect(light).toContain('--dp-tag-chip-drop-mini: 0 0.5px 1px rgb(15 23 42 / 0.14);')
  })

  it('lifts the top edge instead of sinking the bottom in dark mode', () => {
    const dark = themeBlock('.dark')
    expect(dark).toContain('--dp-tag-chip-sheen: linear-gradient(180deg, rgb(255 255 255 / 0.12) 0%, rgb(255 255 255 / 0) 100%);')
    expect(dark).toContain('--dp-tag-chip-highlight: rgb(255 255 255 / 0.1);')
    expect(dark).toContain('--dp-tag-chip-drop: 0 1px 2px rgb(0 0 0 / 0.45);')
    expect(dark).toContain('--dp-tag-chip-drop-mini: 0 0.5px 1px rgb(0 0 0 / 0.45);')
  })
})

describe('mobile web parity phone block', () => {
  const PHONE_MARKER = '/* Mobile web parity: phone-only overrides'
  const markerIndex = styles.indexOf(PHONE_MARKER)

  /** The body of the first `@media` block with this query at or after `from`. */
  function mediaBlock(query: string, from = 0) {
    const start = styles.indexOf(`@media ${query} {`, from)
    expect(start, `@media ${query} block`).toBeGreaterThan(-1)
    let depth = 0
    for (let index = styles.indexOf('{', start); index < styles.length; index++) {
      if (styles[index] === '{') depth++
      if (styles[index] === '}' && --depth === 0) {
        return { start, end: index + 1, body: styles.slice(styles.indexOf('{', start) + 1, index) }
      }
    }
    throw new Error(`unterminated @media ${query}`)
  }

  const phone = mediaBlock('(max-width: 639px)', markerIndex)

  function rules(body: string) {
    const withoutComments = body.replace(/\/\*[\s\S]*?\*\//g, '')
    return [...withoutComments.matchAll(/([^{}]+)\{([^{}]*)\}/g)].map(([, selector, declarations]) => ({
      selectors: selector!.split(',').map(part => part.trim()).filter(Boolean),
      declarations: declarations!,
    }))
  }

  function declarationsFor(selector: string) {
    const found = rules(phone.body).filter(rule => rule.selectors.includes(selector))
    expect(found.length, `phone rule for ${selector}`).toBeGreaterThan(0)
    return found.map(rule => rule.declarations).join('\n')
  }

  it('is the last, unlayered rule of the stylesheet so it beats the component classes', () => {
    expect(markerIndex).toBeGreaterThan(-1)
    expect(styles.slice(phone.end).trim()).toBe('')
    expect(styles.slice(markerIndex)).not.toContain('@layer')
  })

  it('rounds and borders modal panels (W2)', () => {
    const container = declarationsFor('.modal-container')
    expect(container).toContain('border-radius: 1rem')
    expect(container).toContain('border: 1px solid var(--dp-border-primary)')
  })

  it('gives modal headers and their dismiss controls touch-sized targets (A1)', () => {
    expect(declarationsFor('.modal-header')).toContain('min-height: 56px')
    for (const selector of ['.hover-close-btn', '.modal-back-btn']) {
      const button = declarationsFor(selector)
      expect(button).toContain('width: 44px')
      expect(button).toContain('height: 44px')
      expect(declarationsFor(`${selector} svg`)).toContain('width: 20px')
      expect(declarationsFor(`${selector} svg`)).toContain('height: 20px')
      expect(declarationsFor(`${selector}:disabled`)).toContain('opacity: 0.5')
    }
  })

  it('paints footers like the panel with a divider and tall, one-line buttons (A4)', () => {
    for (const selector of ['.modal-actions', '.modal-actions-compact']) {
      const footer = declarationsFor(selector)
      expect(footer).toContain('background-color: var(--dp-bg-modal)')
      expect(footer).toContain('border-top: 1px solid var(--dp-border-primary)')
      const button = declarationsFor(`${selector} button`)
      expect(button).toContain('min-height: 44px')
      expect(button).toContain('white-space: nowrap')
    }
    expect(declarationsFor('.modal-inline-error + .modal-actions')).toContain('border-top: 0')
    expect(declarationsFor('.modal-inline-error + .modal-actions-compact')).toContain('border-top: 0')
  })

  it('defines the button helpers only for phones', () => {
    const button = declarationsFor('.m-btn')
    expect(button).toContain('min-height: 44px')
    expect(button).toContain('white-space: nowrap')
    expect(button).toContain('text-overflow: ellipsis')
    expect(declarationsFor('.m-btn-primary')).toContain('var(--dp-accent)')
    expect(declarationsFor('.m-btn-outline')).toContain('background-color: var(--dp-bg-card)')
    expect(declarationsFor('.m-btn-outline')).toContain('border: 1px solid var(--dp-border-primary)')
    expect(declarationsFor('.m-btn-danger')).toContain('var(--dp-danger)')
    expect(declarationsFor('.m-btn-danger-text')).toContain('color: var(--dp-danger)')
    expect(declarationsFor('.m-btn:disabled')).toContain('opacity: 0.5')

    const outsidePhone = styles.slice(0, phone.start) + styles.slice(phone.end)
    expect(outsidePhone).not.toMatch(/\.m-btn/)
    expect(outsidePhone).not.toMatch(/\.m-hidden/)
    expect(outsidePhone).not.toMatch(/\.m-one-line/)
  })

  it('swaps phone-only and desktop-only markup at the breakpoint', () => {
    expect(declarationsFor('.m-hidden')).toContain('display: none !important')
    expect(declarationsFor('.m-one-line')).toContain('white-space: nowrap')
    expect(declarationsFor('.m-one-line')).toContain('text-overflow: ellipsis')
    const desktop = mediaBlock('(min-width: 640px)', markerIndex)
    expect(rules(desktop.body).find(rule => rule.selectors.includes('.m-only'))?.declarations)
      .toContain('display: none !important')
  })

  describe('SweetAlert confirms (W1/A3)', () => {
    const confirm = '.swal2-popup:not(.swal2-toast)'

    it('never styles toasts', () => {
      const swalSelectors = rules(phone.body)
        .flatMap(rule => rule.selectors)
        .filter(selector => selector.includes('swal2'))
      expect(swalSelectors.length).toBeGreaterThan(0)
      for (const selector of swalSelectors) {
        expect(selector, selector).toContain(confirm)
      }
    })

    it('fits the popup to the phone with one full-width row of equal buttons', () => {
      expect(declarationsFor(confirm)).toContain('width: min(340px, 100vw - 2rem) !important')
      const actions = declarationsFor(`${confirm} .swal2-actions`)
      expect(actions).toContain('width: 100%')
      expect(actions).toContain('flex-wrap: nowrap')
      const button = declarationsFor(`${confirm} .swal2-actions button`)
      expect(button).toContain('flex: 1 1 0')
      expect(button).toContain('min-height: 44px')
    })

    it('wraps a label too long for its half instead of cutting it off', () => {
      const button = declarationsFor(`${confirm} .swal2-actions button`)
      expect(button).toContain('white-space: normal')
      expect(button).toContain('word-break: keep-all')
      expect(button).not.toContain('text-overflow: ellipsis')
    })

    it('leads with an outlined cancel', () => {
      const cancel = declarationsFor(`${confirm} .swal2-actions .swal2-cancel`)
      expect(cancel).toContain('order: -1')
      expect(cancel).toContain('background-color: var(--dp-bg-card) !important')
      expect(cancel).toContain('border: 1px solid var(--dp-border-primary)')
    })

    it('stacks three-way choices instead of squeezing them into one row', () => {
      expect(declarationsFor(`${confirm}.dp-swal-choice .swal2-actions`)).toContain('flex-direction: column')
    })
  })
})
