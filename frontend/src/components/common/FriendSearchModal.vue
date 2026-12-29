<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import { UserPlus, X, Search, ChevronLeft, ChevronRight, Loader2 } from '@lucide/vue'
import type { MemberPreviewDto } from '@/types'
import BaseModal from '@/components/common/BaseModal.vue'
import ProfileAvatar from '@/components/common/ProfileAvatar.vue'

const props = defineProps<{
  isOpen: boolean
  keyword: string
  /** The keyword of the last search that ran, or null before any search. */
  searchedKeyword: string | null
  results: MemberPreviewDto[]
  currentPage: number
  totalPages: number
  totalElements: number
  loading: boolean
}>()

const emit = defineEmits<{
  close: []
  search: []
  requestFriend: [member: MemberPreviewDto]
  changePage: [page: number]
  'update:keyword': [value: string]
}>()

const { t } = useI18n()
const currentPageDisplay = computed(() => props.currentPage + 1)
const isCurrentSearch = computed(() => props.keyword === props.searchedKeyword)

function handleKeywordInput(event: Event) {
  emit('update:keyword', (event.target as HTMLInputElement).value)
}
</script>

<template>
  <BaseModal
    :is-open="isOpen"
    size="2xl"
    height="search"
    rounded
    @close="emit('close')"
  >
    <div class="modal-header">
      <div class="flex items-center gap-3 min-w-0">
        <div class="w-10 h-10 bg-gradient-to-br from-dp-accent to-dp-accent-hover rounded-xl flex items-center justify-center flex-shrink-0">
          <UserPlus class="w-5 h-5 text-dp-text-on-dark" />
        </div>
        <h2>{{ t('friendSearchModal.title') }}</h2>
      </div>
      <button
        class="p-2 rounded-full hover-close-btn cursor-pointer text-dp-text-muted"
        @click="emit('close')"
        :aria-label="t('common.actions.close')"
      >
        <X class="w-5 h-5" />
      </button>
    </div>

    <div class="modal-body-form-lg">
      <div class="flex gap-2">
        <div class="flex-grow relative min-w-0">
          <Search class="w-5 h-5 absolute left-3.5 top-1/2 -translate-y-1/2 text-dp-text-muted" />
          <input
            :value="keyword"
            type="text"
            :placeholder="t('friendSearchModal.searchPlaceholder')"
            class="form-control-neutral w-full friend-search-modal__search-input"
            @input="handleKeywordInput"
            @keyup.enter="!loading && emit('search')"
          />
        </div>
        <button
          class="m-btn m-btn-primary max-sm:bg-none max-sm:shadow-none flex-shrink-0 px-4 sm:px-5 py-3 bg-gradient-to-r from-dp-surface-strong to-dp-surface-strong-alt text-dp-text-on-dark rounded-xl hover:from-dp-surface-strong-alt hover:to-dp-surface-strong-hover transition-all shadow-lg flex items-center gap-2 font-medium cursor-pointer whitespace-nowrap disabled:opacity-50 disabled:cursor-not-allowed"
          :disabled="!keyword.trim() || loading"
          @click="emit('search')"
        >
          <Search class="w-4 h-4" />
          <span class="hidden sm:inline">{{ t('common.actions.search') }}</span>
        </button>
      </div>

      <div v-if="loading" class="flex justify-center py-10">
        <Loader2 class="w-8 h-8 animate-spin text-dp-accent" />
      </div>

      <div v-else-if="isCurrentSearch && results.length > 0" class="space-y-4">
        <div class="space-y-2">
          <div
            v-for="(member, index) in results"
            :key="member.id ?? index"
            class="flex items-center justify-between p-4 rounded-xl hover-bg-light bg-dp-bg-secondary"
          >
            <div class="flex items-center gap-3 min-w-0">
              <ProfileAvatar
                :member-id="member.id"
                :name="member.name"
                :has-profile-photo="member.hasProfilePhoto"
                :profile-photo-version="member.profilePhotoVersion"
                size="md"
              />
              <div class="min-w-0">
                <p class="font-semibold truncate text-dp-text-primary">{{ member.name }}</p>
                <p class="text-sm truncate text-dp-text-secondary">{{ member.team ?? t('friendSearchModal.noTeam') }}</p>
              </div>
            </div>
            <button
              class="px-4 py-2 text-sm font-medium bg-dp-success text-dp-text-on-dark rounded-xl hover:bg-dp-success-hover transition shadow-sm cursor-pointer flex-shrink-0"
              @click="emit('requestFriend', member)"
            >
              {{ t('friendSearchModal.requestFriend') }}
            </button>
          </div>
        </div>

        <div v-if="totalPages > 1" class="flex justify-center items-center gap-2">
          <button
            class="p-2.5 rounded-xl border disabled:opacity-50 disabled:cursor-not-allowed hover-bg-light cursor-pointer border-dp-border-primary"
            :disabled="currentPage === 0"
            @click="emit('changePage', currentPage - 1)"
          >
            <ChevronLeft class="w-4 h-4" />
          </button>

          <template v-for="page in totalPages" :key="page">
            <button
              class="w-10 h-10 rounded-xl border font-medium cursor-pointer"
              :class="page - 1 === currentPage ? 'bg-dp-accent text-dp-text-on-dark border-dp-accent' : 'hover-bg-light'"
              :style="page - 1 !== currentPage ? { borderColor: 'var(--dp-border-primary)' } : {}"
              @click="emit('changePage', page - 1)"
            >
              {{ page }}
            </button>
          </template>

          <button
            class="p-2.5 rounded-xl border disabled:opacity-50 disabled:cursor-not-allowed hover-bg-light cursor-pointer border-dp-border-primary"
            :disabled="currentPage >= totalPages - 1"
            @click="emit('changePage', currentPage + 1)"
          >
            <ChevronRight class="w-4 h-4" />
          </button>
        </div>

        <p class="text-center text-sm text-dp-text-secondary">
          {{ t('friendSearchModal.resultsSummary', { current: currentPageDisplay, total: totalPages, count: totalElements }) }}
        </p>
      </div>

      <div v-else class="text-center py-12">
        <Search class="w-12 h-12 mx-auto mb-3 text-dp-border-secondary" />
        <p class="text-dp-text-secondary">
          {{ isCurrentSearch ? t('friendSearchModal.emptyWithKeyword') : t('friendSearchModal.emptyWithoutKeyword') }}
        </p>
      </div>
    </div>

    <div class="modal-actions modal-actions-end modal-footer-safe">
      <button
        class="flex-1 sm:flex-none px-5 py-2.5 rounded-xl font-medium hover-interactive cursor-pointer bg-dp-bg-tertiary text-dp-text-primary"
        @click="emit('close')"
      >
        {{ t('common.actions.close') }}
      </button>
    </div>
  </BaseModal>
</template>

<style scoped>
.friend-search-modal__search-input {
  padding: 0.75rem 1rem 0.75rem 2.75rem;
  border-radius: 0.75rem;
}
</style>
