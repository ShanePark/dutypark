<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import { policyApi } from '@/api/policy'
import { useLocalizedResource } from '@/composables/useLocalizedResource'
import { renderPolicyMarkdown } from '@/utils/policyMarkdown'

const { t } = useI18n()
const { data: policy, isLoading, error } = useLocalizedResource(locale => policyApi.getPolicy('PRIVACY', locale))

const renderedContent = computed(() => {
  if (!policy.value?.content) return ''
  return renderPolicyMarkdown(policy.value.content, 'PRIVACY')
})
</script>

<template>
  <div class="min-h-screen py-8 px-4 bg-dp-bg-secondary">
    <div class="max-w-3xl mx-auto">
      <div
        class="rounded-lg shadow-sm p-6 sm:p-8"
        :style="{
          backgroundColor: 'var(--dp-bg-primary)',
          border: '1px solid var(--dp-border-default)',
        }"
      >
        <h1 class="text-2xl font-bold mb-6 text-dp-text-primary">
          {{ t('policy.privacy.title') }}
        </h1>

        <div v-if="policy" class="prose max-w-none wrap-anywhere text-dp-text-secondary" v-html="renderedContent">
        </div>

        <div v-else-if="isLoading" class="flex flex-col items-center justify-center py-12">
          <div class="animate-spin rounded-full h-8 w-8 border-2 border-dp-accent-border border-t-transparent"></div>
          <p class="mt-3 text-sm text-dp-text-muted">{{ t('policy.loading') }}</p>
        </div>

        <div v-else-if="error" class="text-center py-12">
          <p class="text-dp-text-muted">{{ t('policy.privacy.loadError') }}</p>
        </div>

        <div v-else class="text-center py-12">
          <p class="text-dp-text-muted">{{ t('policy.unavailable') }}</p>
        </div>
      </div>

      <div class="text-center mt-6">
        <router-link
          to="/"
          class="inline-flex min-h-[44px] items-center justify-center gap-1 whitespace-nowrap rounded-full px-3 py-2 text-sm text-dp-text-muted transition-colors hover:bg-dp-bg-hover hover:text-dp-text-primary"
        >
          <span aria-hidden="true" class="leading-none">←</span>
          {{ t('common.navigation.backHome') }}
        </router-link>
      </div>
    </div>
  </div>
</template>
