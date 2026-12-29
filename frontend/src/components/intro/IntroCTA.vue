<script setup lang="ts">
import { ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { ArrowUpRight, BookOpen } from '@lucide/vue'
import '@/styles/intro.css'
import AppScreen from './AppScreen.vue'
import { useScene } from './useScene'

const { t } = useI18n()
const finish = ref<HTMLElement | null>(null)
const { passage, reduced } = useScene(finish)
const finale = ['team', 'home', 'calendar', 'social', 'todo'] as const
</script>

<template>
  <section ref="finish" class="finish">
    <h2>{{ t('intro.cta.title') }}</h2>
    <p class="break-keep text-balance">{{ t('intro.cta.description') }}</p>
    <div class="intro-cta-actions">
      <RouterLink to="/auth/login" class="intro-cta-button">
        {{ t('intro.cta.login') }}
        <ArrowUpRight :size="19" aria-hidden="true" />
      </RouterLink>
      <RouterLink to="/guide" class="intro-guide-link">
        <BookOpen :size="19" aria-hidden="true" />
        {{ t('intro.cta.guide') }}
      </RouterLink>
    </div>
    <div class="fan" aria-hidden="true" :style="{ '--open': reduced ? 1 : Math.min(1, passage * 2) }">
      <AppScreen
        v-for="(screen, i) in finale"
        :key="screen"
        :screen="screen"
        :style="{ '--offset': i - 2, '--depth': Math.abs(i - 2), zIndex: 2 - Math.abs(i - 2) }"
      />
    </div>
  </section>
</template>

<style scoped>
.finish {
  min-height: 100dvh;
  overflow: hidden;
  display: grid;
  align-content: end;
  justify-items: center;
  text-align: center;
  text-wrap: balance;
  padding: max(5rem, 12dvh) 1rem 0;
  background:
    radial-gradient(ellipse 52% 62% at 29% 93%, #1ac7c94d, transparent),
    radial-gradient(ellipse 62% 68% at 73% 96%, #127cfa94, transparent);
}
.dark .finish { background: none; }
h2 {
  font-size: clamp(1.75rem, min(5.3vw, 8dvh), 5.65rem);
  font-weight: 760;
  line-height: 1.17;
  letter-spacing: -.036em;
}
p {
  color: var(--muted);
  font-size: clamp(.95rem, 1.38vw, 1.35rem);
  line-height: 1.6;
  margin: 1rem 0 1.6rem;
}
.fan {
  display: grid;
  justify-items: center;
  align-items: start;
  height: 47dvh;
  width: 100%;
  margin-top: 8dvh;
  isolation: isolate;
}
.fan > * {
  grid-area: 1 / 1;
  width: min(27vw, 37dvh, 420px);
  transform: translate(
    calc(var(--offset) * var(--open) * 82%),
    calc(var(--depth) * 10% + (1 - var(--open)) * 35%)
  ) rotate(calc(var(--offset) * var(--open) * 9deg));
}
@media (max-width: 760px), (max-aspect-ratio: 4/5) {
  h2 { font-size: clamp(1.75rem, min(10vw, 6dvh), 4.25rem); }
  .fan > * { width: min(54vw, 36dvh); }
  .fan { height: 39dvh; margin-top: 6dvh; }
}
@media (max-height: 600px), (max-width: 639px) and (max-height: 680px) {
  .fan { height: 30dvh; margin-top: 6dvh; }
  p { margin: .75rem 0 1rem; }
}
@media (min-width: 500px) and (max-height: 350px) {
  .fan { height: 24dvh; }
}
</style>
