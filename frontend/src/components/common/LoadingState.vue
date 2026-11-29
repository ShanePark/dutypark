<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import { Loader2 } from '@lucide/vue'

// `page` matches the existing page loader (`py-20`) pixel for pixel.
const props = withDefaults(defineProps<{
  label?: string
  size?: 'page' | 'section'
}>(), {
  label: undefined,
  size: 'page',
})

const { t } = useI18n()

const boxClass = computed(() =>
  `flex items-center justify-center ${props.size === 'section' ? 'py-8' : 'py-20'}`,
)
</script>

<template>
  <div :class="boxClass" role="status">
    <Loader2 class="w-8 h-8 animate-spin text-dp-accent" aria-hidden="true" />
    <span v-if="label" class="ml-2 text-dp-text-secondary">{{ label }}</span>
    <span v-else class="sr-only">{{ t('common.states.loading') }}</span>
  </div>
</template>
