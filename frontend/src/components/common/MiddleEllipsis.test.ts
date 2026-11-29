import { describe, expect, it } from 'vitest'
import { h } from 'vue'
import { createHostWrapper, findHostNode, hostText, mountHost } from '@/test/hostRenderer'
import MiddleEllipsis from './MiddleEllipsis.vue'
import source from './MiddleEllipsis.vue?raw'

const style = source.slice(source.indexOf('<style'))

function mount(props: InstanceType<typeof MiddleEllipsis>['$props']) {
  return mountHost(createHostWrapper(() => h(MiddleEllipsis, props))).root
}

function part(root: ReturnType<typeof mount>, name: 'head' | 'tail') {
  return findHostNode(root, node => node.props.class === `middle-ellipsis__${name}`)
}

function ruleFor(selector: string) {
  const start = style.indexOf(`${selector} {`)
  expect(start, `rule for ${selector}`).toBeGreaterThan(-1)
  return style.slice(start, style.indexOf('}', start))
}

describe('MiddleEllipsis (A8)', () => {
  // The iOS regression: a short e-mail was middle-truncated although it fitted.
  it('keeps every character in the DOM and never inserts its own ellipsis', () => {
    const root = mount({ text: 'test@duty.park' })
    expect(hostText(root)).toBe('test@duty.park')
    expect(hostText(root)).not.toContain('…')
  })

  it('keeps the tail whole and lets only the head shrink', () => {
    const root = mount({ text: 'someone.with.a.long.name@example.com', tailLength: 11 })
    expect(hostText(part(root, 'head')!)).toBe('someone.with.a.long.name@')
    expect(hostText(part(root, 'tail')!)).toBe('example.com')
  })

  it('never lets the tail take more than half of a short text', () => {
    const root = mount({ text: 'a@b.c', tailLength: 8 })
    expect(hostText(part(root, 'head')!)).toBe('a@b')
    expect(hostText(part(root, 'tail')!)).toBe('.c')
  })

  it('splits by characters, not UTF-16 units', () => {
    const root = mount({ text: '김철수😀@duty.park', tailLength: 5 })
    expect(hostText(part(root, 'tail')!)).toBe('.park')
    expect(hostText(root)).toBe('김철수😀@duty.park')
  })

  it('offers the full text on hover', () => {
    const root = mount({ text: 'test@duty.park' })
    expect(findHostNode(root, node => node.props.class === 'middle-ellipsis')?.props.title).toBe('test@duty.park')
  })

  // Truncation is left to the browser, so it only happens when the text really overflows.
  it('truncates in CSS only when the text overflows', () => {
    const root = ruleFor('.middle-ellipsis')
    expect(root).toContain('display: inline-flex')
    expect(root).toContain('max-width: 100%')
    expect(root).toContain('min-width: 0')
    const head = ruleFor('.middle-ellipsis__head')
    expect(head).toContain('overflow: hidden')
    expect(head).toContain('text-overflow: ellipsis')
    expect(head).toContain('flex: 0 1 auto')
    expect(ruleFor('.middle-ellipsis__tail')).toContain('flex: none')
    expect(style).toContain('white-space: pre')
    expect(source).not.toContain('ResizeObserver')
  })
})
