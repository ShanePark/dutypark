<script setup lang="ts">
import { computed, nextTick, onMounted, onUnmounted, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import {
  ArrowDown, ArrowUpRight, CalendarDays, ContactRound, Flag, House,
  ListChecks, UsersRound, X, ZoomIn,
} from '@lucide/vue'
import AppScreen from './AppScreen.vue'
import { useScene } from './useScene'
import { articleInset, reelAt, resizeOffset, screens, slotFor, stopAt, type Screen, type TourLayout } from './showcaseMotion'

const { t } = useI18n()
const reel = ref<HTMLElement | null>(null)
const { progress, reduced, jump } = useScene(reel, restorePosition)
const frame = computed(() => reelAt(progress.value))
const icons = { calendar: CalendarDays, team: UsersRound, social: ContactRound, todo: ListChecks, dday: Flag, home: House }
const hues = { calendar: 212, team: 167, social: 256, todo: 190, dday: 348, home: 227 }
const active = computed(() => screens[frame.value.index]!)
const label = (screen: Screen) => t(`intro.features.${screen}.label`)

const compact = ref(false)
const linear = computed(() => reduced.value || compact.value)
let size: MediaQueryList
function checkSize() {
  compact.value = size.matches
}
onMounted(() => {
  size = window.matchMedia('(max-height: 600px), (max-width: 359px)')
  checkSize()
  size.addEventListener('change', checkSize)
})
onUnmounted(() => size.removeEventListener('change', checkSize))

function select(index: number) {
  if (linear.value) {
    const article = reel.value?.querySelectorAll('article')[index]
    article?.focus({ preventScroll: true })
    article?.scrollIntoView()
  } else {
    reel.value?.querySelectorAll<HTMLButtonElement>('nav button')[index]?.focus({ preventScroll: true })
    jump(stopAt(index))
  }
}

const viewer = ref<HTMLDialogElement | null>(null)
const enlarged = ref<Screen>()
let layout: TourLayout | undefined
function restorePosition(port: HTMLElement, scene: HTMLElement, previousOffset: number) {
  const next = {
    viewport: port.clientHeight,
    height: scene.offsetHeight,
    articles: linear.value ? Array.from(scene.querySelectorAll('article'), article => article.offsetTop) : undefined,
  }
  if (layout && (layout.viewport !== next.viewport || !!layout.articles !== linear.value)) {
    const top = resizeOffset(layout, next, previousOffset, enlarged.value)
    if (top !== port.scrollTop) port.scrollTop = top
  }
  layout = next
}

async function inspect(screen: Screen, index: number) {
  if (!linear.value && index !== frame.value.index) return select(index)
  enlarged.value = screen
  await nextTick()
  viewer.value?.showModal()
  viewer.value?.scrollTo(0, 0)
}
</script>

<template>
  <section ref="reel" class="reel" :class="{ linear }">
    <div class="stage" :style="{ '--tone': hues[active], '--close': frame.closeUp }">
      <div class="spread">
        <div class="copy hero" :class="{ visible: frame.intro }">
          <h1>{{ t('intro.hero.title') }}<br /><span>{{ t('intro.hero.accent') }}</span></h1>
          <p>{{ t('intro.hero.description') }}</p>
          <div class="actions">
            <RouterLink class="primary" to="/auth/login">
              {{ t('intro.hero.cta') }} <ArrowUpRight :size="19" aria-hidden="true" />
            </RouterLink>
            <button type="button" @click="select(0)">
              {{ t('intro.hero.tour') }} <ArrowDown :size="17" aria-hidden="true" />
            </button>
          </div>
        </div>

        <article
          v-for="(screen, i) in screens"
          :key="screen"
          :tabindex="linear ? -1 : undefined"
          :data-slot="slotFor(i, frame.index)"
          :style="{ '--slot': slotFor(i, frame.index) }"
        >
          <div class="copy" :class="{ visible: !frame.intro && active === screen }">
            <div class="caption">
              <span>{{ String(i + 1).padStart(2, '0') }}</span>
              {{ label(screen) }}
            </div>
            <h2>{{ t(`intro.features.${screen}.title`) }}</h2>
            <p :id="`intro-${screen}`">{{ t(`intro.features.${screen}.description`) }}</p>
          </div>
          <div class="slot">
            <button
              class="device"
              type="button"
              :inert="!linear && Math.abs(slotFor(i, frame.index)) > 1"
              :tabindex="linear || active === screen ? 0 : -1"
              :aria-haspopup="linear || active === screen ? 'dialog' : undefined"
              :aria-label="linear || active === screen
                ? t('intro.hero.zoom', { title: label(screen) })
                : t('intro.hero.featureAriaLabel', { title: label(screen) })"
              @click="inspect(screen, i)"
            >
              <AppScreen :screen="screen" :eager="i < 2 || screen === 'home'" />
              <span class="zoom"><ZoomIn :size="21" aria-hidden="true" /></span>
            </button>
          </div>
        </article>
      </div>

      <nav v-if="!linear" :aria-label="t('intro.hero.tour')">
        <button
          v-for="(screen, i) in screens"
          :key="screen"
          type="button"
          :aria-label="label(screen)"
          :title="label(screen)"
          :aria-describedby="`intro-${screen}`"
          :aria-current="active === screen ? 'step' : undefined"
          @keydown.left.prevent="select((i + screens.length - 1) % screens.length)"
          @keydown.right.prevent="select((i + 1) % screens.length)"
          @keydown.home.prevent="select(0)"
          @keydown.end.prevent="select(screens.length - 1)"
          @click="select(i)"
        >
          <component :is="icons[screen]" :size="18" aria-hidden="true" />
          <span>{{ label(screen) }}</span>
        </button>
      </nav>
    </div>
  </section>

  <dialog
    ref="viewer"
    class="screen-viewer"
    :aria-label="label(enlarged ?? active)"
    @click.self="viewer?.close()"
    @close="enlarged = undefined"
  >
    <button type="button" :aria-label="t('common.actions.close')" @click="viewer?.close()">
      <X :size="22" aria-hidden="true" />
    </button>
    <AppScreen v-if="enlarged" :screen="enlarged" eager />
  </dialog>
</template>

<style scoped>
button, a { cursor: pointer; }
:is(button, a):focus-visible { outline: 3px solid var(--accent); outline-offset: 4px; }
.reel { height: 540dvh; }
.stage {
  --stage-top: 78px;
  position: sticky;
  top: 0;
  height: 100dvh;
  overflow: hidden;
  isolation: isolate;
  display: grid;
  grid-template-rows: 1fr auto;
  padding-top: calc(var(--stage-top) + var(--safe-top));
  padding-left: env(safe-area-inset-left, 0px);
  padding-right: env(safe-area-inset-right, 0px);
  padding-bottom: max(3.5dvh, env(safe-area-inset-bottom));
  /* Fade to the page color before the sticky stage meets the header or the next section. */
  background:
    radial-gradient(ellipse 48% 44% at 76% 52%, hsl(var(--tone) 94% 65% / 25%), transparent),
    radial-gradient(ellipse 52% 29% at 98% 37%, #40f1de26, transparent);
}
.dark .stage { background: none; }
.spread {
  width: min(88%, 1500px);
  margin-inline: auto;
  display: grid;
  grid-template-columns: 44% 56%;
  align-items: center;
}
article { display: contents; }
.copy {
  grid-area: 1 / 1;
  display: none;
  padding-left: 3%;
  position: relative;
  z-index: 4;
}
/* Reserve the tallest translated feature so the phones stay aligned between steps. */
article .copy { display: block; visibility: hidden; }
.copy.visible { display: block; visibility: visible; animation: come-in .55s cubic-bezier(.2,.74,.2,1) both; }
@keyframes come-in {
  from { opacity: 0; transform: translateY(1.25rem); }
}
h1, h2 {
  font-size: clamp(2.25rem, min(4.9vw, 8dvh), 5.15rem);
  font-weight: 760;
  line-height: 1.17;
  letter-spacing: -.036em;
  word-spacing: .045em;
  white-space: pre-line;
  text-wrap: balance;
}
h1 { font-size: clamp(2.6rem, min(5.65vw, 10.5dvh), 7rem); }
h1:lang(en) { font-size: min(4.55vw, 10.5dvh, 4.85rem); }
h1 span {
  color: transparent;
  background: linear-gradient(106deg, var(--accent), #078596);
  padding-right: .06em;
  background-clip: text;
}
.dark h1 span {
  background-image: linear-gradient(106deg, var(--accent), color-mix(in srgb, var(--accent), var(--ink) 40%));
}
p {
  color: var(--muted);
  font-size: clamp(1rem, 1.38vw, 1.35rem);
  line-height: 1.63;
  letter-spacing: -.008em;
  max-width: min(19em, 90%);
  margin: 1.4em 0 0;
  white-space: pre-line;
  text-wrap: balance;
}
.caption {
  font-weight: 650;
  display: flex;
  align-items: center;
  gap: .7rem;
  margin-bottom: 1.5rem;
  color: var(--accent);
}
.caption span::after {
  content: '';
  display: inline-block;
  background: currentColor;
  width: 2.3rem;
  height: 1px;
  margin-left: .7rem;
  vertical-align: middle;
}
.actions { display: flex; gap: 1.5rem; flex-wrap: wrap; margin-top: 2.1rem; }
.actions :is(button, a), nav button {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: .5rem;
  min-height: 44px;
  font-weight: 630;
  letter-spacing: -.005em;
  border-radius: 3rem;
  transition: color .2s, background-color .2s, transform .2s;
}
.actions .primary {
  padding: .95rem 1.5rem;
  color: var(--paper);
  background-color: var(--ink);
  box-shadow: 0 10px 22px -12px #13275266;
}
.slot {
  --reach: 60%;
  --wing: .69;
  grid-area: 1 / 2;
  container-type: size;
  align-self: stretch;
  display: grid;
  place-items: center;
  pointer-events: none;
}
[data-slot='0'] .slot { z-index: 3; }
.device {
  width: min(26vw, 46cqh, 420px);
  border-radius: 15% / 7.1%;
  position: relative;
  opacity: 0;
  visibility: hidden;
  transform: translateX(calc(var(--slot) * 55%)) scale(.58);
  transition: transform .66s cubic-bezier(.2,.8,.24,1), opacity .42s, visibility .42s;
}
[data-slot='0'] .device {
  opacity: 1;
  visibility: visible;
  pointer-events: auto;
  cursor: zoom-in;
  transform: perspective(1300px) rotateY(calc(-13deg + var(--close) * 13deg))
    rotate(calc(-5deg + var(--close) * 5deg)) scale(calc(.79 + var(--close) * .21));
}
:is([data-slot='-1'], [data-slot='1']) .device {
  visibility: visible;
  pointer-events: auto;
  opacity: calc(1 - var(--close) * .62);
  transform: perspective(1300px) translate(calc(var(--slot) * var(--reach)), calc(6% - var(--close) * 6%))
    rotateY(calc(var(--slot) * (22deg + var(--close) * 16deg)))
    rotate(calc(var(--slot) * (12deg - var(--close) * 10deg)))
    scale(calc(var(--wing) - var(--close) * .12));
}
.zoom, dialog button {
  width: 44px;
  height: 44px;
  display: grid;
  place-items: center;
  color: var(--ink);
  background: var(--glass);
  border-radius: 50%;
  backdrop-filter: blur(20px);
  box-shadow: 0 4px 16px #152c5c29;
}
.zoom {
  opacity: 0;
  position: absolute;
  bottom: 9%;
  right: -8%;
  transition: opacity .25s;
}
[data-slot='0'] .zoom, .linear .zoom { opacity: 1; }
nav {
  display: flex;
  justify-self: center;
  align-items: center;
  background: var(--glass);
  border: 1px solid #ffffff52;
  padding: 5px;
  gap: 2px;
  border-radius: 3rem;
  box-shadow: 0 8px 34px -10px #192d5026;
  backdrop-filter: blur(24px);
}
nav button {
  min-width: 44px;
  padding-inline: 1rem;
  color: var(--muted);
  font-size: .9rem;
}
nav button[aria-current] { background: var(--ink); color: var(--paper); }
.dark nav {
  border-color: var(--dp-border-primary);
  box-shadow: var(--dp-shadow-md);
}
.dark nav button[aria-current] {
  background: var(--dp-accent-bg);
  color: color-mix(in srgb, var(--accent), var(--ink) 25%);
  box-shadow: var(--dp-shadow-sm);
}
:global(.intro-container:has(.screen-viewer[open])) { overflow-y: hidden; }
dialog {
  background: none;
  overflow: auto;
  margin: auto;
  width: min(100%, 640px);
  max-width: 100%;
  max-height: 100dvh;
  padding: 20px;
  overscroll-behavior: contain;
}
dialog::backdrop { background: #030917be; backdrop-filter: blur(15px); }
dialog button { position: sticky; top: 0; margin: 0 0 -44px auto; z-index: 1; }
@media (hover: hover) {
  .actions :is(button, a):hover, nav button:hover { transform: translateY(-2px); color: var(--accent); }
  .actions .primary:hover, nav button[aria-current]:hover { background: var(--accent); color: var(--paper); }
  .dark nav button[aria-current]:hover { background: var(--dp-accent-bg-hover); color: var(--ink); }
  [data-slot] .device:hover { opacity: 1; }
  .device:hover .zoom { background: var(--ink); color: var(--paper); }
}
@media (max-width: 1000px) {
  nav button { padding-inline: .8rem; }
  nav button:not([aria-current]) span { display: none; }
  .actions { gap: .9rem; font-size: .9rem; }
  .actions .primary { padding: .7rem 1rem; }
}
@media (max-width: 760px), (max-aspect-ratio: 4/5) {
  .stage {
    --stage-top: clamp(78px, 12dvh, 8rem);
    padding-bottom: max(1rem, env(safe-area-inset-bottom));
    background: radial-gradient(ellipse 85% 33% at 50% 65%, hsl(var(--tone) 94% 65% / 25%), transparent);
  }
  .spread { width: 100%; grid-template-columns: 100%; grid-template-rows: auto 1fr; }
  .copy { padding: 0 1rem; text-align: center; }
  h1, h2 { font-size: min(11.5vw, 6.25dvh); }
  h1:lang(en), h2:lang(en) { font-size: min(10.25vw, 6dvh); }
  p { margin: .8rem auto 0; max-width: 22em; font-size: clamp(.88rem, 3.6vw, 1.05rem); line-height: 1.45; }
  .actions { margin-top: 1rem; gap: 1.1rem; justify-content: center; font-size: .9rem; }
  .actions .primary { padding: .7rem 1.2rem; }
  .slot { grid-area: 2 / 1; --reach: calc(47% + var(--close) * 8%); --wing: .57; }
  .device { width: min(53vw, 44cqh); }
  .caption { justify-content: center; margin: .7rem auto; font-size: .85rem; }
  nav, .dark nav { box-shadow: none; }
  nav button { padding-inline: 0; }
  nav button[aria-current] { padding-inline: .75rem; }
}
@media (max-width: 440px) {
  nav button[aria-current] { padding-inline: 0; }
  nav button span { display: none; }
}
@media (max-width: 389px) {
  .actions { gap: .75rem; font-size: .85rem; }
  .actions .primary { padding-inline: 1rem; }
}
.reel.linear, .linear .stage { height: auto; }
.linear .stage { position: relative; background: none; }
.linear .spread, .linear article { display: grid; grid-template-columns: 100%; grid-template-rows: auto; }
.linear .copy { display: block; visibility: visible; grid-area: auto; animation: none; text-align: center; padding: 1rem; }
.linear .slot { grid-area: auto; container-type: normal; }
.linear article { scroll-margin-top: calc(v-bind("articleInset + 'px'") + var(--safe-top)); padding-bottom: 3rem; }
.linear .caption, .linear .actions { justify-content: center; }
.linear p { margin-inline: auto; }
.linear .device {
  margin: 1rem auto;
  width: min(68vw, 300px);
  cursor: zoom-in;
  visibility: visible;
  pointer-events: auto;
  opacity: 1;
  transform: none;
}
.linear h1, .linear h2 { font-size: clamp(2.125rem, 8vw, 4.25rem); }
@media (max-width: 639px) {
  .linear .stage { --stage-top: 68px; }
  .linear .copy { padding-block: .5rem; }
  .linear .caption { margin-block: 1rem .5rem; }
}
@media (max-height: 600px) and (min-width: 640px) {
  .linear .spread { grid-template-columns: 50% 50%; align-items: start; }
  .linear .hero { position: sticky; top: calc(74px + var(--safe-top)); grid-row: 1 / 7; }
  .linear .copy { padding: .75rem; }
  .linear .device { width: min(40vw, 300px); }
  .linear .copy :is(h1, h2) { font-size: 2.3rem; }
  .linear .copy h1:lang(en) { font-size: min(5vw, 2.3rem); }
  .linear .actions { margin-top: 1rem; }
  .linear .stage { overflow: clip; }
}
@media (prefers-reduced-motion: reduce) {
  .reel * { transition: none; animation: none; }
}
</style>
