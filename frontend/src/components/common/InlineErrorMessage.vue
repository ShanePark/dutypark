<script setup lang="ts">
import { AlertCircle } from '@lucide/vue'

// Place it right before `.modal-actions`; the phone CSS turns it into the top of the footer.
defineProps<{
  message: string | null
}>()
</script>

<template>
  <p v-if="message" class="modal-inline-error" role="alert">
    <AlertCircle aria-hidden="true" />
    <span>{{ message }}</span>
  </p>
</template>
