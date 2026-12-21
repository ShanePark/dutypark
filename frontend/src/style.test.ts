/// <reference types="node" />

import { readdirSync, readFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import { dirname, join, resolve } from 'node:path'
import { compile } from 'tailwindcss'
import { describe, expect, it } from 'vitest'

const require = createRequire(import.meta.url)
const styles = readFileSync(resolve(process.cwd(), 'src/style.css'), 'utf8')
const introStyles = readFileSync(resolve(process.cwd(), 'src/styles/intro.css'), 'utf8')

describe('Font faces', () => {
  it('serves every bundled font as WOFF2', () => {
    const sources = [...styles.matchAll(/@font-face\s*\{[^}]*?src:\s*([^;]+);/g)].map(match => match[1]!)
    expect(sources).toHaveLength(2)
    for (const source of sources) {
      const file = source.match(/^url\('\.\/([^']+\.woff2)'\) format\('woff2'\)$/)?.[1]
      expect(file, source).toBeDefined()
      const signature = readFileSync(resolve(process.cwd(), 'src', file!)).toString('latin1', 0, 4)
      expect(signature, file).toBe('wOF2')
    }
  })
})

describe('SweetAlert2 container styles', () => {
  it('only applies the backdrop blur while a non-toast dialog is shown', () => {
    expect(styles).toContain('body:not(.swal2-toast-shown) .swal2-container {')
    expect(styles).not.toContain('.swal2-container:not(.swal2-toast-shown) {')
  })
})

describe('SweetAlert2 toast styles', () => {
  // Toasts fire with no icon, so SweetAlert2 hides the icon box with an inline display: none.
  // Forcing a display on it kept an empty icon column that indented every toast message.
  it('lets SweetAlert2 hide the toast icon box', () => {
    const forced = cssRules(styles)
      .filter(rule => rule.selectors.some(selector => /\.swal2-toast\b.*\.swal2-icon\b/.test(selector)))
      .filter(rule => /(^|[;\s])display\s*:/.test(rule.declarations))
      .map(rule => rule.selectors.join(', '))
    expect(forced).toEqual([])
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

interface CssRule {
  selectors: string[]
  declarations: string
  /** Name of the innermost `@layer` block, or null when the rule is unlayered. */
  layer: string | null
  /** Offset of the rule in the source, for comparing with marker comments. */
  offset: number
}

/** Every style rule in `source`, at any depth, skipping keyframe steps and `@font-face`/`@theme` bodies. */
function cssRules(source: string): CssRule[] {
  // Blank out comments but keep offsets, so rule offsets line up with marker comments.
  const css = source.replace(/\/\*[\s\S]*?\*\//g, comment => ' '.repeat(comment.length))
  const found: CssRule[] = []
  const stack: { prelude: string; start: number }[] = []
  let preludeStart = 0
  for (let index = 0; index < css.length; index++) {
    const char = css[index]
    if (char === ';') preludeStart = index + 1
    if (char === '{') {
      stack.push({ prelude: css.slice(preludeStart, index).trim(), start: index + 1 })
      preludeStart = index + 1
    }
    if (char === '}') {
      const block = stack.pop()!
      const parents = stack.map(entry => entry.prelude)
      if (!block.prelude.startsWith('@') && !parents.some(parent => /^@(keyframes|font-face|theme)\b/.test(parent))) {
        const layer = [...parents].reverse().find(parent => parent.startsWith('@layer '))
        found.push({
          selectors: block.prelude.split(',').map(part => part.trim()),
          declarations: css.slice(block.start, index),
          layer: layer ? layer.slice('@layer '.length).trim() : null,
          offset: css.lastIndexOf(block.prelude, block.start),
        })
      }
      preludeStart = index + 1
    }
  }
  return found
}

const PHONE_MARKER = '/* Mobile web parity: phone-only overrides'
const VENDOR_MARKER = '/* Vendor overrides:'

describe('unlayered rules that would beat utilities', () => {
  /** Unlayered rules beat every Tailwind layer, whatever their specificity. */
  const unlayeredRules = () => cssRules(styles).filter(rule => rule.layer === null)

  function declarationsFor(selector: string) {
    return cssRules(styles)
      .filter(rule => rule.selectors.includes(selector))
      .map(rule => rule.declarations)
      .join('\n')
  }

  // Unlayered `a` rules overrode `text-dp-accent`, `hover:underline` and friends on every link.
  // Tailwind's preflight already makes links inherit color and decoration in the base layer.
  it('leaves link color and decoration to the base layer so link utilities apply', () => {
    const linkRules = unlayeredRules().filter(rule => rule.selectors.some(selector => /^a(:hover)?$/.test(selector)))
    expect(linkRules).toEqual([])
  })

  // An unlayered `.cursor-pointer` beat `disabled:cursor-not-allowed` on disabled buttons.
  it('leaves cursor-pointer to Tailwind so disabled:cursor-not-allowed can override it', () => {
    const cursorRules = unlayeredRules().filter(rule => rule.selectors.includes('.cursor-pointer'))
    expect(cursorRules).toEqual([])
  })

  it('styles links inside rendered policy markdown', () => {
    expect(declarationsFor('.prose a')).toContain('color: var(--dp-accent)')
    expect(declarationsFor('.prose a')).toMatch(/\bunderline\b/)
    expect(declarationsFor('.prose a:hover')).toContain('color: var(--dp-accent-hover)')
  })

  it('scrolls a wide policy table inside its own box instead of the page', () => {
    expect(declarationsFor('.prose .policy-table-scroll')).toMatch(/\boverflow-x-auto\b|overflow-x:\s*auto/)
  })

  // Preflight removes list markers and the typography plugin is not installed, so policy lists lost theirs.
  it('shows list markers in rendered policy markdown', () => {
    expect(declarationsFor('.prose ul')).toMatch(/list-style(-type)?:\s*disc/)
    expect(declarationsFor('.prose ol')).toMatch(/list-style(-type)?:\s*decimal/)
  })
})

// Shared classes sit in a layer so utilities on the same element override them. Only vendor
// overrides and the phone block stay unlayered, at the end of the file and in that order.
describe('cascade layer structure', () => {
  const vendorIndex = styles.indexOf(VENDOR_MARKER)
  const phoneIndex = styles.indexOf(PHONE_MARKER)
  const VENDOR_CLASS = /\.(swal2-|colored-toast|pcr-|pickr|sortable-)/

  it('keeps the vendor overrides between the layered classes and the phone block', () => {
    expect(vendorIndex).toBeGreaterThan(-1)
    expect(phoneIndex).toBeGreaterThan(vendorIndex)
    expect(styles.slice(vendorIndex)).not.toContain('@layer')
  })

  it('layers every class rule before the vendor overrides', () => {
    const unlayered = cssRules(styles)
      .filter(rule => rule.offset < vendorIndex && rule.selectors.some(selector => /\.[_a-zA-Z-]/.test(selector)))
      .filter(rule => !['base', 'components', 'utilities'].includes(rule.layer ?? ''))
      .map(rule => rule.selectors.join(', '))
    expect(unlayered).toEqual([])
  })

  it('allows only vendor classes in the unlayered vendor section', () => {
    const strays = cssRules(styles)
      .filter(rule => rule.offset > vendorIndex && rule.offset < phoneIndex)
      .filter(rule => rule.layer !== null || !rule.selectors.every(selector => VENDOR_CLASS.test(selector)))
      .map(rule => rule.selectors.join(', '))
    expect(strays).toEqual([])
  })
})

/** A Tailwind compiler for `css`, with `@import 'tailwindcss'` read from node_modules. */
async function tailwindCompiler(css: string) {
  const tailwindIndex = require.resolve('tailwindcss/index.css')
  return compile(css, {
    base: process.cwd(),
    loadStylesheet: async () => ({
      path: tailwindIndex,
      base: dirname(tailwindIndex),
      content: readFileSync(tailwindIndex, 'utf8'),
    }),
  })
}

/** Selects an element in an interaction or form state, so a rule for it only applies in that state. */
const STATE_PSEUDO = /:(hover|active|focus-visible|focus-within|focus|disabled)(?![\w-])/g
const STATE_ATTRIBUTE = /\[(readonly|disabled|aria-[\w-]+)[^\]]*\]/g
const isStateSelector = (selector: string) => new RegExp(STATE_PSEUDO.source).test(selector)
  || new RegExp(STATE_ATTRIBUTE.source).test(selector)

interface CompiledRule {
  selectors: string[]
  layer: string | null
  properties: string[]
}

/**
 * Every rule of Tailwind's output for `style.css`, with `@apply` expanded and nested `&:hover`
 * selectors resolved. `properties` are the rule's own declarations, custom properties excluded.
 */
function compiledRules(source: string): CompiledRule[] {
  const css = source.replace(/\/\*[\s\S]*?\*\//g, '')
  const found: CompiledRule[] = []
  const stack: { prelude: string; start: number; selectors: string[] | null; layer: string | null; skip: boolean }[] = []
  let preludeStart = 0
  for (let index = 0; index < css.length; index++) {
    const char = css[index]
    if (char === ';') preludeStart = index + 1
    if (char === '{') {
      const prelude = css.slice(preludeStart, index).trim()
      const parent = stack.at(-1)
      let selectors = parent?.selectors ?? null
      let layer = parent?.layer ?? null
      if (prelude.startsWith('@layer ')) layer = prelude.slice('@layer '.length).trim()
      else if (!prelude.startsWith('@')) {
        const parts = prelude.split(',').map(part => part.trim())
        selectors = selectors
          ? selectors.flatMap(outer => parts.map(part => (part.includes('&') ? part.replaceAll('&', outer) : `${outer} ${part}`)))
          : parts
      }
      const skip = (parent?.skip ?? false) || /^@(keyframes|font-face|property|theme)\b/.test(prelude)
      stack.push({ prelude, start: index + 1, selectors, layer, skip })
      preludeStart = index + 1
    }
    if (char === '}') {
      const block = stack.pop()!
      if (block.selectors && !block.skip) {
        let body = css.slice(block.start, index)
        for (let previous = ''; previous !== body;) {
          previous = body
          body = body.replace(/[^{};]*\{[^{}]*\}/g, '')
        }
        const properties = body.split(';').map(declaration => declaration.split(':')[0]!.trim())
          .filter(property => property && !property.startsWith('--'))
        if (properties.length) found.push({ selectors: block.selectors, layer: block.layer, properties })
      }
      preludeStart = index + 1
    }
  }
  return found
}

/** The element a selector styles, without its state: `.a:hover .b:not(:disabled)::before` → `.b::before`. */
function subjectKey(selector: string) {
  return selector
    .replace(/:(not|has|is|where)\([^()]*\)/g, '')
    .split(/\s*[\s>+~]\s*/)
    .at(-1)!
    .replace(STATE_PSEUDO, '')
    .replace(STATE_ATTRIBUTE, '')
}

function definedClasses(source: string) {
  const css = source.replace(/\/\*[\s\S]*?\*\//g, '').replace(/url\([^)]*\)/g, '')
  return new Set([...css.matchAll(/\.(-?[_a-zA-Z][\w-]*)/g)].map(match => match[1]!))
}

// A custom class named like a utility collides with the real utility (row-7, cursor-pointer,
// text-dp-text-on-dark-*, line-clamp-2 all did), so no class we define may be one Tailwind generates.
describe('custom class names', () => {
  it('never reuse a Tailwind utility name', async () => {
    const names = new Set([...definedClasses(styles), ...definedClasses(introStyles)])
    const themeStart = styles.indexOf('@theme {')
    const theme = styles.slice(themeStart, styles.indexOf('\n}\n', themeStart) + 2)
    const compiler = await tailwindCompiler(`@import 'tailwindcss';\n${theme}`)
    const generated = compiler.build([...names])
    const collisions = [...names].filter(name => generated.includes(`.${name.replace(/[^\w-]/g, '\\$&')}`))
    expect(collisions).toEqual([])
  })
})

// Utilities outrank @layer components, so a component's `:hover` rule cannot paint over a
// `bg-*` on the same element. `.hover-interactive:hover` lost to `bg-dp-bg-tertiary` that way.
// A state rule that sets a property its element's base rules leave to utilities therefore sits in
// @layer utilities, where `.x:hover` (0,2,0) beats `bg-*` (0,1,0) and follows Tailwind's `hover:bg-*`.
describe('interaction state rules', () => {
  const rules = tailwindCompiler(styles).then(compiler => compiledRules(compiler.build([])))

  it('sit in @layer utilities when they set a property their base rule leaves to utilities', async () => {
    const components = (await rules).filter(rule => rule.layer === 'components')
    const baseProperties = new Map<string, Set<string>>()
    for (const rule of components) {
      for (const selector of rule.selectors.filter(selector => !isStateSelector(selector))) {
        const properties = baseProperties.get(subjectKey(selector)) ?? new Set<string>()
        rule.properties.forEach(property => properties.add(property))
        baseProperties.set(subjectKey(selector), properties)
      }
    }
    const setByBase = (selector: string, property: string) => [...baseProperties.get(subjectKey(selector)) ?? []]
      // A shorthand covers its longhands (`border` → `border-color`), but not radius or offset.
      .some(base => property === base || (property.startsWith(`${base}-`) && !/radius|offset/.test(property)))
    const misplaced = components.flatMap(rule => rule.selectors.filter(isStateSelector).flatMap(selector =>
      rule.properties.filter(property => !setByBase(selector, property)).map(property => `${selector} { ${property} }`)))
    expect([...new Set(misplaced)]).toEqual([])
  })

  it('are the only rules in the utilities layer', async () => {
    const utilities = (await rules).filter(rule => rule.layer === 'utilities')
    expect(utilities.length).toBeGreaterThan(0)
    expect(utilities.flatMap(rule => rule.selectors.filter(selector => !isStateSelector(selector)))).toEqual([])
  })
})

// Every shared class is used somewhere; classes built at runtime are matched by prefix.
describe('shared component classes', () => {
  const RUNTIME_PREFIXES = ['modal-size-', 'modal-height-', 'modal-overlay-padding-', 'dday-badge-upcoming-']

  function sourceFiles(dir: string): string[] {
    return readdirSync(dir, { withFileTypes: true }).flatMap(entry => {
      const path = join(dir, entry.name)
      if (entry.isDirectory()) return sourceFiles(path)
      return /\.(vue|ts)$/.test(entry.name) && !/\.test\.ts$/.test(entry.name) ? [path] : []
    })
  }

  it('are all used by a component, view or script', () => {
    const sources = sourceFiles(resolve(process.cwd(), 'src')).map(file => readFileSync(file, 'utf8')).join('\n')
    const layered = cssRules(styles).filter(rule => rule.layer === 'components' || rule.layer === 'utilities')
    expect(layered.length).toBeGreaterThan(0)
    const names = new Set(layered.flatMap(rule => [...definedClasses(rule.selectors.join(','))]))
    const unused = [...names].filter(name =>
      !RUNTIME_PREFIXES.some(prefix => name.startsWith(prefix))
      && !new RegExp(`(^|[^\\w-])${name}([^\\w-]|$)`).test(sources))
    expect(unused).toEqual([])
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

  it('rounds and borders modal panels', () => {
    const container = declarationsFor('.modal-container')
    expect(container).toContain('border-radius: 1rem')
    expect(container).toContain('border: 1px solid var(--dp-border-primary)')
  })

  it('gives modal headers and their dismiss controls touch-sized targets', () => {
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

  it('paints footers like the panel with a divider and tall, one-line buttons', () => {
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
    // Equal footer halves: a long label wraps between words instead of clipping.
    const wrap = declarationsFor('.modal-actions .m-btn-wrap')
    expect(wrap).toContain('white-space: normal')
    expect(wrap).toContain('word-break: keep-all')
    expect(wrap).toContain('overflow-wrap: anywhere')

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

  describe('SweetAlert confirms', () => {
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

describe('scoped component styles', () => {
  const components = import.meta.glob('/src/**/*.vue', { query: '?raw', import: 'default', eager: true }) as Record<string, string>

  it('keeps every selector whole inside one :global()', () => {
    // The scoped-style compiler drops whatever follows `:global(...)`: `:global(.dark) .menu`
    // becomes a bare `.dark` rule that styles <html> and leaves the menu on its light style.
    // Write `:global(.dark .menu)` instead.
    const dropped = Object.entries(components).flatMap(([path, source]) => {
      const styles = [...source.matchAll(/<style[^>]*>([\s\S]*?)<\/style>/g)].map(match => match[1]!)
      return styles.flatMap(style => style
        .replace(/\/\*[\s\S]*?\*\//g, '')
        .match(/:global\((?:[^()]|\([^()]*\))*\)\s*[^{,\s][^{]*/g) ?? [])
        .map(selector => `${path}: ${selector.trim()}`)
    })
    expect(Object.keys(components).length).toBeGreaterThan(0)
    expect(dropped).toEqual([])
  })
})
