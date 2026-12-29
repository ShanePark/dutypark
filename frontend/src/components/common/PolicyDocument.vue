<script setup lang="ts">
import { computed, useTemplateRef } from 'vue'
import { useI18n } from 'vue-i18n'
import { Calendar, ChevronDown, ChevronRight, List } from '@lucide/vue'
import type { PolicyDto } from '@/api/policy'
import { preparePolicyDocument } from '@/utils/policyMarkdown'

const props = defineProps<{ policy: PolicyDto }>()
const { t } = useI18n()
const documentView = computed(() => preparePolicyDocument(
  props.policy,
  props.policy.policyType === 'TERMS' ? t('policy.terms.title') : t('policy.privacy.title'),
))
const contents = useTemplateRef<HTMLDetailsElement>('contents')
const body = useTemplateRef<HTMLElement>('body')

function goToArticle(index: number) {
  const heading = body.value?.querySelectorAll<HTMLElement>('.policy-article')[index]
  if (!heading || !contents.value) return
  // Keep navigation local: a preview and a modal can show the same document at once.
  contents.value.open = false
  heading.focus({ preventScroll: true })
  heading.scrollIntoView({ block: 'start' })
}
</script>

<template>
  <div ref="body" class="prose max-w-none wrap-anywhere text-dp-text-secondary">
    <div v-if="documentView.preface" v-html="documentView.preface"></div>
    <div v-if="documentView.date" class="mb-5 flex items-center gap-2 text-sm">
      <Calendar :size="16" aria-hidden="true" />
      {{ documentView.date }}
    </div>
    <details
      v-if="documentView.articles.length"
      ref="contents"
      class="group mb-5 rounded-xl border border-dp-border-primary text-dp-text-primary"
    >
      <summary
        class="flex cursor-pointer items-center gap-2 rounded-xl bg-dp-bg-secondary px-3.5 py-3 text-[15px] font-bold hover:bg-dp-bg-hover focus-visible:outline-2 focus-visible:outline-dp-accent group-open:rounded-b-none sm:px-4"
      >
        <List :size="18" class="text-dp-accent" aria-hidden="true" />
        {{ t('policy.toc.title') }}
        <span class="text-[13px] font-normal text-dp-text-secondary">
          {{ t('policy.toc.count', { count: documentView.articles.length }) }}
        </span>
        <ChevronDown :size="18" class="ml-auto text-dp-text-secondary group-open:rotate-180" aria-hidden="true" />
      </summary>
      <nav
        :aria-label="t('policy.toc.title')"
        class="grid gap-x-5 border-t border-dp-border-primary px-3.5 py-1 sm:grid-cols-2"
      >
        <button
          v-for="(article, index) in documentView.articles"
          :key="index"
          type="button"
          class="flex min-h-11 items-center gap-2 border-b border-dp-border-primary px-0.5 py-2 text-left text-sm break-keep last:border-0 hover:bg-dp-accent-soft focus-visible:outline-2 focus-visible:outline-dp-accent"
          @click="goToArticle(index)"
        >
          <span class="min-w-[42px] shrink-0 text-[13px] font-bold text-dp-accent-hover dark:text-dp-accent-light">{{ article.number }}</span>
          <span>{{ article.title }}</span>
          <ChevronRight :size="15" class="ml-auto shrink-0 text-dp-text-muted" aria-hidden="true" />
        </button>
      </nav>
    </details>
    <div v-if="documentView.intro" v-html="documentView.intro"></div>
    <template v-for="(article, index) in documentView.articles" :key="index">
      <h2
        tabindex="-1"
        class="policy-article mt-6 flex scroll-mt-16 items-baseline gap-2.5 border-t border-dp-border-primary pt-5 text-lg font-bold break-keep text-dp-text-primary focus-visible:outline-2 focus-visible:outline-dp-accent sm:pt-6 sm:text-[19px]"
      >
        <span class="shrink-0 text-sm text-dp-accent-hover sm:text-[15px] dark:text-dp-accent-light">{{ article.number }}</span>
        <span>{{ article.title }}</span>
      </h2>
      <div v-html="article.html"></div>
    </template>
  </div>
</template>

<style scoped>
summary::-webkit-details-marker {
  display: none;
}

.overflow-y-auto .policy-article {
  scroll-margin-top: 0;
}
</style>
