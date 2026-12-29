<script setup lang="ts">
import type { Component } from 'vue'

defineProps<{
  icon: Component
  text: string
}>()
</script>

<template>
  <div class="flex items-center gap-3 border-t border-dp-border-primary pt-4 first:border-0 first:pt-0">
    <span class="grid h-10 w-10 shrink-0 place-items-center rounded-xl bg-dp-bg-tertiary text-dp-accent">
      <component :is="icon" class="h-5 w-5" aria-hidden="true" />
    </span>
    <p class="text-[0.9375rem] leading-relaxed break-keep text-pretty text-dp-text-primary">{{ text }}</p>
  </div>
</template>
