<script setup lang="ts">
import { useI18n } from 'vue-i18n'
import { useThemeStore } from '@/stores/theme'
import type { Screen } from './showcaseMotion'

defineProps<{ screen: Screen; eager?: boolean }>()
const { t, locale } = useI18n()
const themeStore = useThemeStore()
const captures = import.meta.glob<string>('./art/{ko,en}/*.webp', {
  eager: true,
  query: '?url',
  import: 'default',
})
</script>

<template>
  <div class="handset">
    <div class="bezel">
      <img
        :src="captures[`./art/${locale}/${screen}${themeStore.isDark ? '-dark' : ''}.webp`]"
        :alt="t('intro.hero.featureAlt', { title: t(`intro.features.${screen}.label`) })"
        :loading="eager ? 'eager' : 'lazy'"
        width="880"
        height="1912"
        draggable="false"
      />
    </div>
  </div>
</template>

<style scoped>
.handset {
  width: 100%;
  container-type: inline-size;
}

/* Both radii use the handset width so their difference always equals the inset. */
.bezel {
  position: relative;
  padding: 3cqi;
  border-radius: 15cqi;
  background: #101013;
  box-shadow: 0 10px 24px rgb(0 0 0 / 12%);
}

/* The 440pt screen spans 94cqi inside the bezel. Keep the island 11pt from its top. */
.bezel::after {
  content: '';
  position: absolute;
  pointer-events: none;
  inset-inline: 0;
  margin-inline: auto;
  top: 5.35cqi;
  width: 26.92cqi;
  aspect-ratio: 126 / 37;
  border-radius: 999px;
  background: #000;
}

.bezel img {
  display: block;
  width: 100%;
  height: auto;
  border-radius: 12cqi;
}
</style>
