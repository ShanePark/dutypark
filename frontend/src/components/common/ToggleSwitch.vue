<script setup lang="ts">
import { Loader2 } from '@lucide/vue'

const props = withDefaults(defineProps<{
  modelValue: boolean
  disabled?: boolean
  loading?: boolean
  /** The accessible name; pass it unless a visible label names the switch through aria-labelledby. */
  label?: string
}>(), {
  disabled: false,
  loading: false,
  label: undefined,
})

const emit = defineEmits<{
  'update:modelValue': [value: boolean]
}>()

function toggle() {
  if (props.disabled || props.loading) return
  emit('update:modelValue', !props.modelValue)
}
</script>

<template>
  <button
    type="button"
    role="switch"
    class="toggle-switch"
    :class="{ 'toggle-switch--on': modelValue }"
    :aria-checked="modelValue"
    :aria-label="label"
    :aria-busy="loading || undefined"
    :disabled="disabled || loading"
    @click="toggle"
  >
    <span class="toggle-switch__thumb">
      <Loader2 v-if="loading" class="w-3.5 h-3.5 animate-spin text-dp-accent" aria-hidden="true" />
    </span>
  </button>
</template>

<style scoped>
/* Moved from SettingsView's `.push-switch`. */
.toggle-switch {
  position: relative;
  display: inline-flex;
  flex-shrink: 0;
  width: 3rem;
  height: 1.75rem;
  border-radius: 9999px;
  background-color: var(--dp-border-secondary);
  cursor: pointer;
  transition: background-color 0.2s ease, box-shadow 0.15s ease;
}

.toggle-switch--on {
  background-color: var(--dp-accent);
}

.toggle-switch:hover:not(:disabled),
.toggle-switch:focus-visible {
  box-shadow: 0 0 0 4px var(--dp-accent-bg);
  outline: none;
}

.toggle-switch:disabled {
  cursor: not-allowed;
}

/* While loading the spinner already says "busy"; only a truly unavailable switch dims. */
.toggle-switch:disabled:not([aria-busy='true']) {
  opacity: 0.5;
}

.toggle-switch__thumb {
  position: absolute;
  top: 0.25rem;
  left: 0.25rem;
  width: 1.25rem;
  height: 1.25rem;
  border-radius: 9999px;
  display: flex;
  align-items: center;
  justify-content: center;
  background-color: var(--dp-text-on-dark);
  box-shadow: var(--dp-shadow-sm);
  transition: transform 0.2s ease;
}

.toggle-switch--on .toggle-switch__thumb {
  transform: translateX(1.25rem);
}
</style>
