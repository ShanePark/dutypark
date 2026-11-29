<script setup lang="ts">
import { computed, getCurrentInstance } from 'vue'
import { useI18n } from 'vue-i18n'
import { AlertTriangle, Loader2 } from '@lucide/vue'

const props = withDefaults(defineProps<{
  message: string
  title?: string
  retryLabel?: string
  retrying?: boolean
  size?: 'page' | 'section'
}>(), {
  title: undefined,
  retryLabel: undefined,
  retrying: false,
  size: 'page',
})

const emit = defineEmits<{
  retry: []
}>()

const { t } = useI18n()

// A retry only makes sense when the host can actually reload, so the button follows the listener.
const canRetry = Boolean(getCurrentInstance()?.vnode.props?.onRetry)

const boxClass = computed(() => [
  'flex flex-col items-center justify-center gap-3 px-4 text-center',
  props.size === 'section' ? 'py-8' : 'py-20',
])
</script>

<template>
  <div :class="boxClass" role="alert">
    <AlertTriangle class="w-8 h-8 text-dp-danger" aria-hidden="true" />
    <p v-if="title" class="font-semibold text-dp-text-primary">{{ title }}</p>
    <p class="text-sm text-dp-text-secondary">{{ message }}</p>
    <button
      v-if="canRetry"
      type="button"
      class="btn btn-primary m-btn m-btn-primary mt-1 gap-1.5 text-sm cursor-pointer"
      :disabled="retrying"
      @click="emit('retry')"
    >
      <Loader2 v-if="retrying" class="w-4 h-4 animate-spin" aria-hidden="true" />
      <span>{{ retryLabel ?? t('common.actions.retry') }}</span>
    </button>
  </div>
</template>
