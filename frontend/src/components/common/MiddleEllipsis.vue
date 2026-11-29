<script setup lang="ts">
import { computed } from 'vue'

const props = withDefaults(defineProps<{
  text: string
  /** Characters kept whole at the end, e.g. the domain of an e-mail. */
  tailLength?: number
}>(), {
  tailLength: 8,
})

// The browser ellipsizes only the head and only when the row is too narrow, so text that
// fits is never cut (the iOS bug middle-truncated a short e-mail that fitted).
const parts = computed(() => {
  const characters = Array.from(props.text)
  const tailSize = Math.max(0, Math.min(props.tailLength, Math.floor(characters.length / 2)))
  const split = characters.length - tailSize
  return {
    head: characters.slice(0, split).join(''),
    tail: characters.slice(split).join(''),
  }
})
</script>

<template>
  <span class="middle-ellipsis" :title="text"><span class="middle-ellipsis__head">{{ parts.head }}</span><span class="middle-ellipsis__tail">{{ parts.tail }}</span></span>
</template>

<style scoped>
.middle-ellipsis {
  display: inline-flex;
  max-width: 100%;
  min-width: 0;
  vertical-align: bottom;
}

/* `pre` keeps a space at the split point that `nowrap` would collapse at the flex item edge. */
.middle-ellipsis__head {
  flex: 0 1 auto;
  min-width: 0;
  overflow: hidden;
  white-space: pre;
  text-overflow: ellipsis;
}

.middle-ellipsis__tail {
  flex: none;
  white-space: pre;
}
</style>
