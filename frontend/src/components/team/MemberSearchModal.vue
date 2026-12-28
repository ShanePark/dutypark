<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import BaseModal from '@/components/common/BaseModal.vue'
import { useSwal } from '@/composables/useSwal'
import { teamApi } from '@/api/team'
import { resolveApiErrorMessage } from '@/utils/resolveApiError'
import type { MemberInviteCandidateDto } from '@/types'
import { Search, X, ChevronLeft, ChevronRight, Loader2 } from '@lucide/vue'

const props = defineProps<{
  isOpen: boolean
  teamId: number
  saving: boolean
}>()

const emit = defineEmits<{
  close: []
  'update:saving': [boolean]
}>()

const { showError, toastSuccess, confirmAction } = useSwal()
const { t } = useI18n()

// Matches the server rule: at least two Unicode characters of a name, after trimming.
const MIN_KEYWORD_LENGTH = 2

const searchKeyword = ref('')
const trimmedKeyword = computed(() => searchKeyword.value.trim())
const hasValidKeyword = computed(() => Array.from(trimmedKeyword.value).length >= MIN_KEYWORD_LENGTH)
const searchedKeyword = ref<string | null>(null)
const searchLoading = ref(false)
const searchResult = ref<MemberInviteCandidateDto[]>([])
const showResults = computed(() => !searchLoading.value && searchedKeyword.value === trimmedKeyword.value)
const showCandidates = computed(() => showResults.value && searchResult.value.length > 0)
const currentPage = ref(0)
const totalPages = ref(1)
const totalElements = ref(0)
const pageSize = 5

function close() {
  emit('close')
}

function resetSearchState() {
  searchKeyword.value = ''
  searchedKeyword.value = null
  searchResult.value = []
  currentPage.value = 0
  totalPages.value = 1
  totalElements.value = 0
}

watch(() => props.isOpen, (open) => {
  if (!open) return
  resetSearchState()
})

function submitSearch() {
  if (!hasValidKeyword.value || searchLoading.value) return
  searchResult.value = []
  searchedKeyword.value = trimmedKeyword.value
  currentPage.value = 0
  searchMembers()
}

async function searchMembers() {
  if (searchedKeyword.value === null) return
  searchLoading.value = true
  try {
    const response = await teamApi.searchMembersToInvite(
      props.teamId,
      searchedKeyword.value,
      currentPage.value,
      pageSize
    )
    searchResult.value = response.data.content
    totalElements.value = response.data.totalElements
    totalPages.value = response.data.totalPages || 1
  } catch (error) {
    searchedKeyword.value = null
    console.error('Failed to search members:', error)
  } finally {
    searchLoading.value = false
  }
}

function prevPage() {
  if (currentPage.value > 0) {
    currentPage.value--
    searchMembers()
  }
}

function nextPage() {
  if (currentPage.value < totalPages.value - 1) {
    currentPage.value++
    searchMembers()
  }
}

function goToPage(page: number) {
  currentPage.value = page
  searchMembers()
}

async function inviteMember(member: MemberInviteCandidateDto) {
  if (!member.id) return
  if (!await confirmAction({
    title: 'team.memberSearch.confirmAddTitle',
    message: 'team.memberSearch.confirmAdd',
    params: { name: member.name },
    confirmLabel: 'team.memberSearch.columns.add',
  })) return

  emit('update:saving', true)
  try {
    await teamApi.inviteMember(props.teamId, member.id)
    toastSuccess(t('team.memberSearch.addedSuccess', { name: member.name }))
    close()
  } catch (error) {
    console.error('Failed to invite member:', error)
    showError(resolveApiErrorMessage(error, { fallbackKey: 'team.memberSearch.addFailed' }, t))
  } finally {
    emit('update:saving', false)
  }
}
</script>

<template>
  <BaseModal
    :is-open="isOpen"
    size="lg"
    height="fit"
    @close="close"
  >
    <div class="modal-header">
      <h2>{{ t('team.memberSearch.title') }}</h2>
      <button
        @click="close"
        class="p-1.5 rounded-full hover-close-btn cursor-pointer"
        :aria-label="t('common.actions.close')"
      >
        <X class="w-5 h-5" />
      </button>
    </div>

    <div class="modal-body-form">
      <div class="flex gap-2">
        <input
          v-model="searchKeyword"
          type="text"
          :placeholder="t('team.memberSearch.searchPlaceholder')"
          :aria-label="t('team.memberSearch.searchPlaceholder')"
          :aria-describedby="!hasValidKeyword ? 'team-member-search-hint' : undefined"
          class="form-control-neutral flex-1"
          @keyup.enter="submitSearch"
        />
        <button
          type="button"
          @click="submitSearch"
          :disabled="!hasValidKeyword || searchLoading"
          :aria-label="t('common.actions.search')"
          class="m-btn m-btn-primary max-sm:min-w-11 disabled:opacity-50 disabled:cursor-not-allowed px-4 py-2 text-dp-text-on-dark rounded-lg hover:bg-dp-surface-strong-hover transition bg-dp-surface-strong cursor-pointer flex items-center justify-center"
        >
          <Search class="w-5 h-5" />
        </button>
      </div>

      <p v-if="!hasValidKeyword" id="team-member-search-hint" class="text-sm text-dp-text-secondary">
        {{ t('team.invite.searchHint') }}
      </p>
      <div v-else-if="searchLoading" class="flex items-center justify-center py-8">
        <Loader2 class="w-6 h-6 animate-spin text-dp-accent" />
      </div>
      <div v-else-if="showCandidates" class="overflow-x-auto">
        <table class="w-full">
          <thead class="bg-dp-bg-secondary">
            <tr>
              <th class="px-3 py-2 text-left text-sm text-dp-text-secondary">#</th>
              <th class="px-3 py-2 text-left text-sm text-dp-text-secondary">{{ t('team.memberSearch.columns.name') }}</th>
              <th class="px-3 py-2 text-center text-sm text-dp-text-secondary">{{ t('team.memberSearch.columns.add') }}</th>
            </tr>
          </thead>
          <tbody class="border-dp-border-primary">
            <tr v-for="(member, index) in searchResult" :key="member.id ?? index" class="hover-bg-light border-b border-dp-border-primary">
              <td class="px-3 py-2 text-sm text-dp-text-muted">
                {{ currentPage * pageSize + index + 1 }}
              </td>
              <td class="px-3 py-2 text-sm font-medium text-dp-text-primary">{{ member.name }}</td>
              <td class="px-3 py-2 text-center">
                <button
                  type="button"
                  @click="inviteMember(member)"
                  :disabled="!!member.teamId || saving"
                  class="max-sm:min-h-10 max-sm:rounded-lg max-sm:whitespace-nowrap px-3 py-1 bg-dp-accent text-dp-text-on-dark text-sm rounded hover:bg-dp-accent-hover transition disabled:opacity-50 disabled:cursor-not-allowed cursor-pointer"
                >
                  {{ member.teamId ? t('team.memberSearch.alreadyAssigned') : t('team.memberSearch.columns.add') }}
                </button>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <div v-else-if="showResults" class="text-center py-4 text-dp-text-muted">
        {{ t('team.memberSearch.empty') }}
      </div>

      <div v-if="showCandidates" class="space-y-2">
        <div class="text-sm text-dp-text-muted">
          {{ t('team.memberSearch.pagination', { current: currentPage + 1, total: totalPages, count: totalElements }) }}
        </div>
        <div class="flex flex-wrap items-center gap-1">
          <button
            @click="prevPage"
            :disabled="currentPage === 0"
            class="px-2 sm:px-3 py-1 border rounded hover-bg-light transition disabled:opacity-50 border-dp-border-secondary cursor-pointer"
          >
            <ChevronLeft class="w-4 h-4" />
          </button>
          <button
            v-for="i in totalPages"
            :key="i"
            @click="goToPage(i - 1)"
            class="px-2 sm:px-3 py-1 text-sm border rounded transition cursor-pointer"
            :class="i - 1 === currentPage ? 'bg-dp-accent text-dp-text-on-dark border-dp-accent-border' : ''"
            :style="i - 1 !== currentPage ? { borderColor: 'var(--dp-border-secondary)' } : {}"
          >
            {{ i }}
          </button>
          <button
            @click="nextPage"
            :disabled="currentPage >= totalPages - 1"
            class="px-2 sm:px-3 py-1 border rounded hover-bg-light transition disabled:opacity-50 cursor-pointer"
            :style="{ borderColor: 'var(--dp-border-secondary)' }"
          >
            <ChevronRight class="w-4 h-4" />
          </button>
        </div>
      </div>
    </div>

    <!-- A read-only picker closes from its header X on phones, so the footer close is desktop-only. -->
    <div class="m-hidden modal-actions modal-actions-end modal-footer-safe">
      <button
        type="button"
        @click="close"
        class="flex-1 sm:flex-none px-4 py-2 rounded-lg font-medium hover-interactive cursor-pointer bg-dp-bg-tertiary text-dp-text-secondary"
      >
        {{ t('common.actions.close') }}
      </button>
    </div>
  </BaseModal>
</template>
