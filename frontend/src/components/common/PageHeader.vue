<script setup lang="ts">
import type { Component } from 'vue'
import { ChevronLeft } from '@lucide/vue'
import { useI18n } from 'vue-i18n'
import type { RouteLocationRaw } from 'vue-router'
import { useNavigateBack } from '@/composables/useNavigateBack'

const props = withDefaults(defineProps<{
  title: string
  icon?: Component
  showBack?: boolean
  backFallback?: RouteLocationRaw
  /** Renders only below 640px, for pages whose desktop header is bespoke. */
  phoneOnly?: boolean
}>(), {
  showBack: false,
  phoneOnly: false,
  backFallback: '/',
})

const { t } = useI18n()
const { goBack } = useNavigateBack()
</script>

<template>
  <header
    class="page-header mb-4 flex min-h-11 flex-wrap items-center justify-between gap-3"
    :class="{ 'm-only': phoneOnly }"
  >
    <div class="page-header__lead flex min-w-0 items-center gap-2.5">
      <button
        v-if="showBack"
        type="button"
        :aria-label="t('common.navigation.back')"
        class="page-header__back grid h-11 w-11 shrink-0 cursor-pointer place-items-center rounded-xl border border-dp-border-primary bg-dp-bg-tertiary transition-colors hover:bg-dp-bg-hover"
        @click="goBack(props.backFallback)"
      >
        <ChevronLeft class="h-5 w-5 text-dp-text-secondary" />
      </button>
      <span
        v-if="icon"
        class="page-header__icon grid h-9 w-9 shrink-0 place-items-center rounded-xl border border-dp-border-primary bg-dp-bg-tertiary"
      >
        <component :is="icon" class="h-[18px] w-[18px] text-dp-text-secondary" />
      </span>
      <h1 class="page-header__title truncate text-lg font-bold text-dp-text-primary">{{ title }}</h1>
    </div>
    <div v-if="$slots.default" class="page-header__actions flex flex-wrap items-center justify-end gap-2">
      <slot />
    </div>
  </header>
</template>

<style>
/* W4: on phone sub-pages (route meta `phoneSubPage`, see AppLayout) the app header is
   hidden and this header becomes the fixed title bar in its place: back at the leading
   edge, a centered title and the page actions at the trailing edge. Desktop is untouched. */
@media (max-width: 639px) {
  .app-layout--phone-subpage .page-header {
    position: fixed;
    top: 0;
    left: 0;
    right: 0;
    z-index: 40;
    display: grid;
    grid-template-columns: minmax(44px, 1fr) minmax(0, auto) minmax(44px, 1fr);
    align-items: center;
    gap: 0.25rem;
    height: 3rem;
    min-height: 0;
    margin: 0;
    padding: 0 0.25rem;
    background-color: var(--dp-bg-card);
    border-bottom: 1px solid var(--dp-border-primary);
    box-shadow: var(--dp-shadow-sm);
  }

  .app-layout--impersonating.app-layout--phone-subpage .page-header {
    top: 2.5rem;
  }

  .app-layout--phone-subpage .page-header__lead {
    display: contents;
  }

  .app-layout--phone-subpage .page-header__back {
    grid-column: 1;
    justify-self: start;
    width: 44px;
    height: 44px;
    border: 0;
    border-radius: 0.75rem;
    background-color: transparent;
  }

  .app-layout--phone-subpage .page-header__back svg {
    width: 22px;
    height: 22px;
    color: var(--dp-text-primary);
  }

  .app-layout--phone-subpage .page-header__icon {
    display: none;
  }

  .app-layout--phone-subpage .page-header__title {
    grid-column: 2;
    min-width: 0;
    text-align: center;
    font-size: 1.0625rem;
  }

  .app-layout--phone-subpage .page-header__actions {
    grid-column: 3;
    justify-self: end;
    flex-wrap: nowrap;
    gap: 0.25rem;
  }
}
</style>
