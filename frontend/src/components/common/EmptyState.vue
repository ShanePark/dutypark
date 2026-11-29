<script setup lang="ts">
import type { Component } from 'vue'

defineProps<{
  icon?: Component
  title: string
  description?: string
  actionLabel?: string
}>()

const emit = defineEmits<{
  action: []
}>()
</script>

<template>
  <div class="flex flex-col items-center justify-center gap-3 px-4 py-12 text-center">
    <span
      v-if="icon"
      class="flex items-center justify-center w-14 h-14 rounded-full bg-dp-bg-tertiary text-dp-text-muted"
    >
      <component :is="icon" class="w-7 h-7" aria-hidden="true" />
    </span>
    <p class="font-semibold text-dp-text-primary">{{ title }}</p>
    <p v-if="description" class="text-sm text-dp-text-secondary">{{ description }}</p>
    <button
      v-if="actionLabel"
      type="button"
      class="btn btn-primary m-btn m-btn-primary mt-1 text-sm cursor-pointer"
      @click="emit('action')"
    >
      <span>{{ actionLabel }}</span>
    </button>
  </div>
</template>
