// @vitest-environment node

import { strict as assert } from 'node:assert'
import { readFileSync } from 'node:fs'
import { describe, it } from 'vitest'

const showcase = readFileSync(new URL('./IntroShowcase.vue', import.meta.url), 'utf8')
const section = readFileSync(new URL('./IntroSection.vue', import.meta.url), 'utf8')
const header = readFileSync(new URL('../layout/AppHeader.vue', import.meta.url), 'utf8')
const cta = readFileSync(new URL('./IntroCTA.vue', import.meta.url), 'utf8')
const styles = readFileSync(new URL('../../styles/intro.css', import.meta.url), 'utf8')
const template = showcase.slice(showcase.indexOf('<template>'), showcase.indexOf('<style'))

function ruleFor(source: string, selector: string) {
  const start = source.indexOf(`${selector} {`)
  assert.notEqual(start, -1, `Missing rule for ${selector}`)
  return source.slice(start, source.indexOf('}', start))
}

describe('landing presentation', () => {
  it('jumps from the hero to the same named touch targets used for feature navigation', () => {
    assert.match(template, /@click="select\(0\)"/)
    assert.match(template, /@click="select\(i\)"/)
    assert.match(showcase, /jump\(stopAt\(index\)\)/)
    assert.match(ruleFor(showcase, 'nav button'), /min-height: 44px/)
    assert.match(showcase, /nav button \{\s*min-width: 44px/)
    assert.match(template, /:aria-label="label\(screen\)"/)
    assert.match(template, /:title="label\(screen\)"/)
    assert.match(template, /:aria-current="active === screen \? 'step'/)
    assert.match(showcase, /nav button:hover/)
    assert.match(showcase, /:focus-visible \{[^}]*outline:/)
    for (const key of ['left', 'right', 'home', 'end']) {
      assert.ok(template.includes('@keydown.' + key + '.prevent='))
    }
  })

  it('keeps the center phone interactive, moves the side phones and opens a labelled enlarged view', () => {
    assert.match(template, /:data-slot="slotFor\(i, frame.index\)"/)
    assert.match(template, /:tabindex="linear \|\| active === screen \? 0 : -1"/)
    assert.match(template, /@click="inspect\(screen, i\)"/)
    assert.match(ruleFor(showcase, "[data-slot='0'] .device"), /opacity: 1/)
    assert.match(template, /<dialog[^>]*:aria-label="label\(enlarged \?\? active\)"/)
    assert.match(template, /<AppScreen v-if="enlarged" :screen="enlarged" eager/)
    assert.match(showcase, /\.intro-container:has\(\.screen-viewer\[open\]\)[^{]*\{\s*overflow-y: hidden/)
  })

  it('reserves the tallest full translation in a shared grid to avoid moving the phone', () => {
    assert.match(template, /intro\.features\.\$\{screen\}\.title/)
    assert.match(template, /intro\.features\.\$\{screen\}\.description/)
    assert.match(template, /:aria-describedby="`intro-\$\{screen\}`"/)
    assert.match(ruleFor(showcase, '.copy'), /grid-area: 1 \/ 1/)
    assert.match(ruleFor(showcase, 'article .copy'), /visibility: hidden/)
    assert.match(ruleFor(showcase, '.copy.visible'), /visibility: visible/)
  })

  it('matches the sticky viewport to the scroll container and offers a linear reduced-motion tour', () => {
    assert.match(ruleFor(showcase, '.stage'), /position: sticky/)
    assert.match(ruleFor(showcase, '.stage'), /height: 100dvh/)
    assert.match(ruleFor(section, '.intro-container'), /height: 100dvh/)
    assert.match(section, /provide\('introContainer', containerRef\)/)
    assert.match(section, /<IntroShowcase \/>\s*<IntroCTA \/>/)
    assert.match(showcase, /reduced\.value \|\| compact\.value/)
    assert.match(ruleFor(showcase, '.reel.linear, .linear .stage'), /height: auto/)
    assert.match(showcase, /\.linear \.stage \{ position: relative;/)
    assert.match(ruleFor(showcase, '.linear .copy'), /animation: none/)
  })

  it('returns to the start from a labelled brand button without forcing motion', () => {
    assert.match(section, /<button[^>]*:aria-label="t\('intro.hero.top'\)"[^>]*@click="backToTop"/)
    assert.match(section, /src="\/dutypark.svg"/)
    assert.match(section, /scrollTo\(\{ top: 0/)
    assert.match(section, /prefers-reduced-motion: reduce/)
    assert.match(section, /html:has\(\.intro-container\)[^{]*\{\s*scrollbar-gutter: auto/)
  })

  it('inherits the app typeface throughout the header, product tour and CTA', () => {
    for (const source of [section, showcase, cta, styles]) {
      assert.doesNotMatch(source, /\bfont(?:-family)?\s*:|\bfont-(?:sans|serif|mono)\b/)
    }
  })

  it('uses the shared app palette for the dark landing page', () => {
    const dark = ruleFor(section, '.dark .showroom')
    assert.match(dark, /--paper: var\(--dp-bg-secondary\)/)
    assert.match(dark, /--ink: var\(--dp-text-primary\)/)
    assert.match(dark, /--muted: var\(--dp-text-secondary\)/)
    assert.match(dark, /--accent: var\(--dp-accent-light\)/)
    assert.match(dark, /--glass: var\(--dp-bg-primary\)/)
  })

  it('keeps the controls anchored without switching to a separate bar after a small scroll', () => {
    const controls = ruleFor(section, '.intro-controls')
    assert.match(controls, /position: absolute/)
    assert.match(controls, /inset: 0 0 auto/)
    assert.match(ruleFor(section, '.showroom'), /position: relative/)
    assert.doesNotMatch(section, /@scroll|\.scrolled\b|<header[^>]*:class=/)
    assert.doesNotMatch(controls, /border|box-shadow|backdrop-filter|background/)
    const fade = ruleFor(section, '.intro-controls::before')
    assert.match(fade, /linear-gradient\([^;]*var\(--paper\)[^;]*transparent\)/)
    assert.match(fade, /pointer-events: none/)
    assert.doesNotMatch(fade, /border|box-shadow|backdrop-filter/)
  })

  it('keeps the controls and both tour layouts inside the safe area', () => {
    const controls = ruleFor(section, '.intro-controls')
    const stage = ruleFor(showcase, '.stage')
    assert.match(ruleFor(section, '.showroom'), /--safe-top: env\(safe-area-inset-top, 0px\)/)
    assert.match(controls, /padding-top: var\(--safe-top\)/)
    assert.match(controls, /height: calc\(var\(--controls-height\) \+ var\(--safe-top\)\)/)
    for (const side of ['left', 'right']) {
      const inset = `env(safe-area-inset-${side}, 0px)`
      assert.ok(controls.includes(`padding-${side}: max(var(--gutter), ${inset})`))
      assert.ok(stage.includes(`padding-${side}: ${inset}`))
    }
    assert.match(stage, /padding-top: calc\(var\(--stage-top\) \+ var\(--safe-top\)\)/)
    assert.match(showcase, /\.linear \.stage \{ --stage-top: 68px;/)
    assert.match(showcase, /scroll-margin-top: calc\(v-bind\([^)]+\) \+ var\(--safe-top\)\)/)
  })

  it('exposes the existing persisted locale switcher without scrolling it away', () => {
    assert.match(section, /import LocaleSwitcher from '@\/components\/layout\/LocaleSwitcher.vue'/)
    assert.match(section, /<LocaleSwitcher \/>/)
    assert.match(ruleFor(section, '.intro-controls'), /position: absolute/)
    assert.match(ruleFor(section, '.intro-controls :deep(.locale-suggestion)'), /right: 0/)
  })

  it('uses the same locale and theme controls as the authenticated header', () => {
    assert.match(section, /import LocaleSwitcher from '@\/components\/layout\/LocaleSwitcher.vue'/)
    assert.match(section, /import ThemeSwitcher from '@\/components\/layout\/ThemeSwitcher.vue'/)
    assert.match(section, /<LocaleSwitcher \/>/)
    assert.match(section, /<ThemeSwitcher \/>/)
    assert.match(header, /<LocaleSwitcher \/>/)
    assert.match(header, /<ThemeSwitcher \/>/)
  })

  it('keeps both CTA links visible while the five decorative screens fan out', () => {
    assert.match(cta, /class="intro-cta-actions">\s*<RouterLink to="\/auth\/login"/)
    assert.match(cta, /<RouterLink to="\/guide" class="intro-guide-link"/)
    assert.match(cta, /class="fan" aria-hidden="true"/)
    assert.match(cta, /reduced \? 1 : Math.min\(1, passage \* 2\)/)
    assert.match(cta, /\['team', 'home', 'calendar', 'social', 'todo'\]/)
    assert.match(cta, /v-for="\(screen, i\) in finale"/)
    assert.doesNotMatch(ruleFor(styles, '.intro-cta-actions'), /opacity|visibility/)
  })

  it('gives both actions equal tracks, height, spacing and visible keyboard focus', () => {
    assert.match(ruleFor(styles, '.intro-cta-actions'), /display: grid/)
    assert.match(ruleFor(styles, '.intro-cta-actions'), /gap: 1rem/)
    assert.match(styles, /grid-template-columns: repeat\(2, minmax\(0, 1fr\)\)/)
    assert.match(styles, /\.intro-cta-button,\s*\.intro-guide-link \{[^}]*min-height: 3\.5rem/s)
    assert.doesNotMatch(ruleFor(styles, '.intro-guide-link'), /margin-top/)
    assert.match(styles, /\.intro-guide-link:focus-visible/)
  })
})
