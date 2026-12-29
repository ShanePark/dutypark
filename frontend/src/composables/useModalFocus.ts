import { watch, type Ref } from 'vue'

const panels: HTMLElement[] = []

function tabStops(panel: HTMLElement) {
  const elements = panel.querySelectorAll<HTMLElement>(
    'button, input, select, textarea, a[href], [tabindex], [contenteditable="true"]',
  )
  return Array.from(elements).filter(el =>
    el.tabIndex >= 0 && !el.matches(':disabled') && !el.closest('[inert]')
    && el.getClientRects().length > 0 && getComputedStyle(el).visibility === 'visible',
  )
}

function handleTab(event: KeyboardEvent) {
  if (event.key !== 'Tab' || event.defaultPrevented) return
  const panel = panels.at(-1)
  const active = document.activeElement
  // A separate overlay such as SweetAlert handles its own keyboard events.
  if (!panel || (active !== document.body && !panel.contains(active))) return

  const stops = tabStops(panel)
  const first = stops[0] ?? panel
  const last = stops.at(-1) ?? panel
  if (active !== document.body && active !== panel && active !== (event.shiftKey ? first : last)) return

  event.preventDefault()
  const target = event.shiftKey ? last : first
  target.focus()
}

/** Bind to a v-if panel. Pickers with their own initial and return focus can opt into Tab handling alone. */
export function useModalFocus(panelRef: Ref<HTMLElement | null>, { manageFocus = true } = {}) {
  watch(panelRef, (panel, _, onCleanup) => {
    if (!panel) return
    const opener = manageFocus ? document.activeElement : null
    panels.push(panel)
    if (panels.length === 1) document.addEventListener('keydown', handleTab)
    if (manageFocus) {
      const initial = tabStops(panel)[0] ?? panel
      initial.focus({ preventScroll: true })
    }

    onCleanup(() => {
      const top = panels.at(-1) === panel
      panels.splice(panels.indexOf(panel), 1)
      if (!panels.length) document.removeEventListener('keydown', handleTab)
      if (top && opener instanceof HTMLElement && opener.isConnected) {
        opener.focus({ preventScroll: true })
      }
    })
  }, { flush: 'post' })
}
