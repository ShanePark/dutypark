<script setup lang="ts">
import { onMounted, provide, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import LocaleSwitcher from '@/components/layout/LocaleSwitcher.vue'
import ThemeSwitcher from '@/components/layout/ThemeSwitcher.vue'
import IntroShowcase from './IntroShowcase.vue'
import IntroCTA from './IntroCTA.vue'

const { t } = useI18n()
const containerRef = ref<HTMLElement | null>(null)
provide('introContainer', containerRef)

// Route keyboard scrolling to the tour without taking focus from an active control.
onMounted(() => {
  if (document.activeElement === document.body) containerRef.value?.focus({ preventScroll: true })
})

function backToTop() {
  const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches
  containerRef.value?.scrollTo({ top: 0, behavior: reduced ? 'instant' : 'smooth' })
}
</script>

<template>
  <div class="intro-shell showroom">
    <div ref="containerRef" class="intro-container" tabindex="-1">
      <header class="intro-controls">
        <button type="button" class="brand" :aria-label="t('intro.hero.top')" @click="backToTop">
          <img src="/dutypark.svg" width="32" height="32" alt="" />
          {{ t('intro.brand') }}
        </button>
        <LocaleSwitcher />
        <ThemeSwitcher />
      </header>
      <IntroShowcase />
      <IntroCTA />
    </div>
  </div>
</template>

<style scoped>
:global(html:has(.intro-container)) {
  scrollbar-gutter: auto;
}

.showroom {
  --safe-top: env(safe-area-inset-top, 0px);
  --paper: #f6fafc;
  --ink: #101b2e;
  --muted: #364966;
  --accent: #085dcc;
  --glass: #ffffffb3;
  position: relative;
  background: var(--paper);
  color: var(--ink);
  word-break: keep-all;
}

.dark .showroom {
  --paper: var(--dp-bg-secondary);
  --ink: var(--dp-text-primary);
  --muted: var(--dp-text-secondary);
  --accent: var(--dp-accent-light);
  --glass: var(--dp-bg-primary);
}

.intro-container {
  height: 100vh;
  height: 100dvh;
  overflow-x: hidden;
  overflow-y: auto;
  outline: none;
}

.intro-controls {
  --controls-height: 72px;
  --gutter: clamp(1rem, 3.5vw, 4rem);
  position: absolute;
  inset: 0 0 auto;
  z-index: 200;
  display: flex;
  align-items: center;
  height: calc(var(--controls-height) + var(--safe-top));
  gap: 0.125rem;
  padding-top: var(--safe-top);
  padding-left: max(var(--gutter), env(safe-area-inset-left, 0px));
  padding-right: max(var(--gutter), env(safe-area-inset-right, 0px));
}

.intro-controls::before {
  content: '';
  position: absolute;
  inset: 0;
  z-index: -1;
  pointer-events: none;
  background: linear-gradient(var(--paper) 48%, color-mix(in srgb, var(--paper) 88%, transparent) 66%, transparent);
}

.brand {
  display: inline-flex;
  align-items: center;
  gap: 0.55rem;
  margin-right: auto;
  min-height: 44px;
  font-size: 1.3rem;
  font-weight: bold;
  letter-spacing: -0.04em;
  cursor: pointer;
}

.brand img {
  border-radius: 18%;
  box-shadow: 0 1px 4px #1b192617;
}

.intro-controls :deep(.locale-toggle-btn),
.intro-controls :deep(.theme-toggle-btn) {
  color: var(--ink);
}

.intro-controls :deep(.locale-toggle-btn:hover),
.intro-controls :deep(.theme-toggle-btn:hover) {
  background-color: color-mix(in srgb, var(--ink) 6%, transparent);
}

.intro-controls :deep(button:focus-visible) {
  outline: 2px solid var(--accent);
  outline-offset: 2px;
}

.intro-controls :deep(.locale-suggestion) {
  right: 0;
  max-width: calc(100vw - 2rem);
}

@media (max-width: 940px) {
  .intro-controls { --controls-height: 60px; }
}
</style>
