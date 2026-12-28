<script setup lang="ts">
import { ref, computed, onMounted, onUnmounted, nextTick, watch } from 'vue'
import { useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { dashboardApi } from '@/api/dashboard'
import { friendApi } from '@/api/member'
import { blockApi } from '@/api/block'
import { useSwal } from '@/composables/useSwal'
import { useNotificationStore } from '@/stores/notification'
import Sortable from 'sortablejs'
import type { DashboardFriendInfo, DashboardFriendRequestDto, MemberPreviewDto } from '@/types'
import type { BlockedMember } from '@/types/block'
import FriendSearchModal from '@/components/common/FriendSearchModal.vue'
import PageHeader from '@/components/common/PageHeader.vue'
import ErrorState from '@/components/common/ErrorState.vue'
import FriendRequestList from '@/components/member/FriendRequestList.vue'
import FriendCard from '@/components/member/FriendCard.vue'
import FriendActionMenu from '@/components/member/FriendActionMenu.vue'
import BlockedMemberList from '@/components/member/BlockedMemberList.vue'
import HelpButton from '@/components/common/HelpButton.vue'
import HelpModal from '@/components/common/HelpModal.vue'
import HelpSection from '@/components/common/HelpSection.vue'
import { ArrowUpDown, Check, GripVertical, RefreshCw, Users, UserPlus } from '@lucide/vue'

const router = useRouter()
const notificationStore = useNotificationStore()
const { t } = useI18n()
const { showWarning, confirmAction, toastSuccess } = useSwal()

watch(() => notificationStore.friendsRefreshTrigger, (newValue) => {
  if (newValue > 0) {
    loadFriendInfo()
  }
})

const isHelpModalOpen = ref(false)

const loading = ref(false)
const error = ref<string | null>(null)
const friendInfo = ref<DashboardFriendInfo | null>(null)

const blockedMembers = ref<BlockedMember[]>([])
const blockedLoading = ref(false)
const blockedLoadFailed = ref(false)
const unblockingId = ref<number | null>(null)

const openDropdownId = ref<number | null>(null)
const dropdownPosition = ref({ top: 0, left: 0 })
const MENU_WIDTH = 240 // 15rem, matches FriendActionMenu on desktop

const isReordering = ref(false)
const friendListRef = ref<HTMLElement | null>(null)
const isSavingFriendOrder = ref(false)

const showSearchModal = ref(false)
const searchKeyword = ref('')
// The keyword of the last search that ran; `searchKeyword` is only the field being edited.
const searchedKeyword = ref<string | null>(null)
const searchResult = ref<MemberPreviewDto[]>([])
const searchPage = ref(0)
const searchTotalPage = ref(0)
const searchTotalElements = ref(0)
const searchPageSize = 5
const searchLoading = ref(false)

const sortedFriends = computed(() => {
  if (!friendInfo.value) return []
  return [...friendInfo.value.friends].sort((a, b) => {
    return (a.displayOrder ?? Number.MAX_SAFE_INTEGER) - (b.displayOrder ?? Number.MAX_SAFE_INTEGER)
  })
})

const openDropdownFriend = computed(() => {
  if (!openDropdownId.value || !friendInfo.value) return null
  return friendInfo.value.friends.find(f => f.member.id === openDropdownId.value) || null
})

async function loadFriendInfo() {
  loading.value = true
  error.value = null
  try {
    friendInfo.value = await dashboardApi.getFriendsDashboard()
    if (friendInfo.value.friends.length < 2) isReordering.value = false
  } catch (e) {
    console.error('Failed to load friend info:', e)
    error.value = t('friends.messages.loadFailed')
  } finally {
    loading.value = false
  }
}

async function loadBlockedMembers() {
  blockedLoading.value = true
  blockedLoadFailed.value = false
  try {
    blockedMembers.value = await blockApi.getBlockedMembers()
  } catch (e) {
    console.error('Failed to load blocked members:', e)
    // An empty list would read as "nothing is blocked", so the failure is kept separate.
    blockedMembers.value = []
    blockedLoadFailed.value = true
  } finally {
    blockedLoading.value = false
  }
}

async function acceptFriendRequest(req: DashboardFriendRequestDto) {
  if (!friendInfo.value || !req.fromMember.id) return
  try {
    await friendApi.acceptFriendRequest(req.fromMember.id)
    await loadFriendInfo()
    notificationStore.fetchFriendRequestCount()
    toastSuccess(t('friends.messages.acceptSuccess', { name: req.fromMember.name }))
  } catch (e) {
    console.error('Failed to accept friend request:', e)
    showWarning(t('friends.messages.acceptFailed'))
  }
}

async function rejectFriendRequest(req: DashboardFriendRequestDto) {
  if (!friendInfo.value || !req.fromMember.id) return
  if (!await confirmAction({
    title: 'friends.messages.rejectTitle',
    message: 'friends.messages.rejectConfirm',
    params: { name: req.fromMember.name },
    confirmLabel: 'friends.messages.rejectAction',
  })) return
  try {
    await friendApi.rejectFriendRequest(req.fromMember.id)
    friendInfo.value.pendingRequestsTo = friendInfo.value.pendingRequestsTo.filter(
      (r) => r.fromMember.id !== req.fromMember.id
    )
    notificationStore.fetchFriendRequestCount()
    toastSuccess(t('friends.messages.rejectSuccess', { name: req.fromMember.name }))
  } catch (e) {
    console.error('Failed to reject friend request:', e)
    showWarning(t('friends.messages.rejectFailed'))
  }
}

async function cancelRequest(req: DashboardFriendRequestDto) {
  if (!friendInfo.value || !req.toMember.id) return
  if (!await confirmAction({
    title: 'friends.messages.cancelTitle',
    message: 'friends.messages.cancelConfirm',
    params: { name: req.toMember.name },
    confirmLabel: 'friends.actions.cancelRequest',
  })) return
  try {
    await friendApi.cancelFriendRequest(req.toMember.id)
    await loadFriendInfo()
    toastSuccess(t('friends.messages.cancelSuccess'))
  } catch (e) {
    console.error('Failed to cancel friend request:', e)
    showWarning(t('friends.messages.cancelFailed'))
  }
}

async function addFamily(member: { id: number | null; name: string }) {
  if (!friendInfo.value || !member.id) return
  const alreadySent = friendInfo.value.pendingRequestsFrom.some((r) => r.toMember.id === member.id)
  if (alreadySent) {
    showWarning(t('friends.messages.familyAlreadyRequested'))
    return
  }
  if (!await confirmAction({
    title: 'friends.messages.familyRequestTitle',
    message: 'friends.messages.familyRequestConfirm',
    params: { name: member.name },
    confirmLabel: 'friends.messages.sendAction',
  })) return
  try {
    await friendApi.sendFamilyRequest(member.id)
    await loadFriendInfo()
    toastSuccess(t('friends.messages.familyRequestSuccess', { name: member.name }))
  } catch (e) {
    console.error('Failed to send family request:', e)
    showWarning(t('friends.messages.familyRequestFailed'))
  }
}

async function demoteFromFamily(member: { id: number | null; name: string }) {
  if (!friendInfo.value || !member.id) return
  if (!await confirmAction({
    title: 'friends.messages.removeFamilyTitle',
    message: 'friends.messages.removeFamilyConfirm',
    params: { name: member.name },
    confirmLabel: 'friends.actions.removeFamily',
  })) return
  try {
    await friendApi.demoteFromFamily(member.id)
    const friend = friendInfo.value.friends.find((f) => f.member.id === member.id)
    if (friend) {
      friend.isFamily = false
    }
    toastSuccess(t('friends.messages.removeFamilySuccess', { name: member.name }))
  } catch (e) {
    console.error('Failed to demote from family:', e)
    showWarning(t('friends.messages.removeFamilyFailed'))
  }
}

async function unfriend(member: { id: number | null; name: string }) {
  if (!friendInfo.value || !member.id) return
  if (!await confirmAction({
    title: 'friends.messages.unfriendTitle',
    message: 'friends.messages.unfriendConfirm',
    params: { name: member.name },
    confirmLabel: 'friends.messages.unfriendAction',
    destructive: true,
  })) return
  try {
    await friendApi.unfriend(member.id)
    friendInfo.value.friends = friendInfo.value.friends.filter((f) => f.member.id !== member.id)
    toastSuccess(t('friends.messages.unfriendSuccess', { name: member.name }))
  } catch (e) {
    console.error('Failed to unfriend:', e)
    showWarning(t('friends.messages.unfriendFailed'))
  }
}

async function blockFriend(member: { id: number | null; name: string }) {
  if (!friendInfo.value || !member.id) return
  if (!await confirmAction({
    title: 'friends.block.confirmTitle',
    message: 'friends.block.confirmMessage',
    params: { name: member.name },
    confirmLabel: 'friends.block.confirmAction',
    destructive: true,
  })) return
  try {
    await blockApi.block(member.id)
    await Promise.all([loadFriendInfo(), loadBlockedMembers()])
    toastSuccess(t('friends.block.blockSuccess', { name: member.name }))
  } catch (e) {
    console.error('Failed to block member:', e)
    showWarning(t('friends.block.blockFailed'))
  }
}

async function unblockMember(member: BlockedMember) {
  if (unblockingId.value !== null) return
  if (!await confirmAction({
    title: 'friends.block.unblockConfirmTitle',
    message: 'friends.block.unblockConfirmMessage',
    params: { name: member.name },
    confirmLabel: 'friends.block.unblockAction',
  })) return
  unblockingId.value = member.id
  try {
    await blockApi.unblock(member.id)
    blockedMembers.value = blockedMembers.value.filter((m) => m.id !== member.id)
    toastSuccess(t('friends.block.unblockSuccess', { name: member.name }))
  } catch (e) {
    console.error('Failed to unblock member:', e)
    showWarning(t('friends.block.unblockFailed'))
  } finally {
    unblockingId.value = null
  }
}

// The menu keeps a full-screen click catcher above the confirmation dialog's layer, so it has to
// close the moment an item is picked; left open, the catcher swallows the dialog's buttons.
function addFamilyFromMenu() {
  const friend = openDropdownFriend.value
  if (!friend) return
  closeDropdown()
  addFamily(friend.member)
}

function demoteFromFamilyFromMenu() {
  const friend = openDropdownFriend.value
  if (!friend) return
  closeDropdown()
  demoteFromFamily(friend.member)
}

function unfriendFromMenu() {
  const friend = openDropdownFriend.value
  if (!friend) return
  closeDropdown()
  unfriend(friend.member)
}

function blockFromMenu() {
  const friend = openDropdownFriend.value
  if (!friend) return
  closeDropdown()
  blockFriend(friend.member)
}

function toggleDropdown(memberId: number, event: Event) {
  event.stopPropagation()
  if (openDropdownId.value === memberId) {
    openDropdownId.value = null
    return
  }
  openDropdownId.value = memberId
  const button = event.currentTarget as HTMLElement
  const rect = button.getBoundingClientRect()
  const cardTop = (button.closest('.friend-card')?.getBoundingClientRect().top ?? rect.top)
  // The popover is position: absolute in the document, so it scrolls along with the friend list.
  // Align it with the top of the friend's own card so it covers that card instead of the one below.
  dropdownPosition.value = {
    top: cardTop + window.scrollY,
    left: Math.max(8, rect.right - MENU_WIDTH) + window.scrollX
  }
}

function closeDropdown() {
  openDropdownId.value = null
}

function moveTo(memberId?: number | null) {
  if (!memberId || isReordering.value) return
  router.push(`/duty/${memberId}`)
}

function openSearchModal() {
  showSearchModal.value = true
  searchKeyword.value = ''
  searchedKeyword.value = null
  searchPage.value = 0
  searchResult.value = []
  searchTotalPage.value = 0
  searchTotalElements.value = 0
}

function closeSearchModal() {
  showSearchModal.value = false
}

async function search(keyword = searchKeyword.value, page = 0) {
  if (!keyword.trim()) {
    searchedKeyword.value = null
    searchResult.value = []
    searchTotalPage.value = 0
    searchTotalElements.value = 0
    return
  }

  searchLoading.value = true
  try {
    const response = await friendApi.searchPossibleFriends(
      keyword,
      page,
      searchPageSize
    )
    searchedKeyword.value = keyword
    searchPage.value = page
    searchResult.value = response.data.content
    searchTotalPage.value = response.data.totalPages
    searchTotalElements.value = response.data.totalElements
  } catch (e) {
    console.error('Failed to search friends:', e)
    searchResult.value = []
  } finally {
    searchLoading.value = false
  }
}

async function requestFriend(member: MemberPreviewDto) {
  if (!member.id) return
  if (!await confirmAction({
    title: 'friends.messages.friendRequestTitle',
    message: 'friends.messages.friendRequestConfirm',
    params: { name: member.name },
    confirmLabel: 'friends.messages.sendAction',
  })) return
  try {
    await friendApi.sendFriendRequest(member.id)
    closeSearchModal()
    await loadFriendInfo()
    toastSuccess(t('friends.messages.friendRequestSuccess', { name: member.name }))
  } catch (e) {
    console.error('Failed to send friend request:', e)
    showWarning(t('friends.messages.friendRequestFailed'))
  }
}

function goToPage(page: number) {
  if (searchedKeyword.value === null) return
  search(searchedKeyword.value, page)
}

watch([friendListRef, isReordering], ([list, editing], _, onCleanup) => {
  if (!list || !editing) return

  const sortable = new Sortable(list, {
    animation: 150,
    draggable: '.friend-card',
    handle: '.friend-drag-handle',
    ghostClass: 'sortable-ghost',
    fallbackClass: 'sortable-fallback',
    fallbackOnBody: true,
    forceFallback: true,
    chosenClass: 'sortable-chosen',
    onUpdate: () => {
      const friendIds = Array.from(list.querySelectorAll('.friend-card'))
        .map((el) => Number(el.getAttribute('data-member-id')))
        .filter(id => id > 0)
      void updateFriendsOrder(friendIds)
    },
  })
  const stop = watch(isSavingFriendOrder, saving => sortable.option('disabled', saving), { immediate: true })
  onCleanup(() => {
    stop()
    sortable.destroy()
  })
}, { flush: 'post' })

async function moveFriend(index: number, direction: -1 | 1) {
  if (!isReordering.value || isSavingFriendOrder.value) return
  const ids = sortedFriends.value.map(friend => friend.member.id)
  const target = index + direction
  const memberId = ids[index]
  if (!memberId || target < 0 || target >= ids.length) return
  ids.splice(index, 1)
  ids.splice(target, 0, memberId)
  const handle = document.activeElement
  void updateFriendsOrder(ids.filter((id): id is number => id !== null))
  await nextTick()
  if (handle instanceof HTMLElement) handle.focus()
}

async function updateFriendsOrder(friendIds: number[]) {
  if (!isReordering.value || !friendInfo.value) return
  if (isSavingFriendOrder.value) return
  if (friendIds.length === 0) return

  const currentFriendIds = sortedFriends.value
    .map((friend) => friend.member.id)
    .filter((id): id is number => id !== null && id > 0)
  if (friendIds.length !== currentFriendIds.length || new Set(friendIds).size !== currentFriendIds.length) return
  if (friendIds.every((id, index) => id === currentFriendIds[index])) return

  const previousFriends = friendInfo.value.friends
  applyFriendOrder(friendIds)
  isSavingFriendOrder.value = true

  try {
    await friendApi.updateFriendsOrder(friendIds)
  } catch (e) {
    console.error('Failed to update friend order:', e)
    friendInfo.value.friends = previousFriends
    showWarning(t('friends.messages.reorderFailed'))
  } finally {
    isSavingFriendOrder.value = false
  }
}

function applyFriendOrder(friendIds: number[]) {
  if (!friendInfo.value || friendIds.length === 0) return

  const friendMap = new Map(friendInfo.value.friends.map((f) => [f.member.id, f]))
  const orderedFriends = friendIds
    .map((id) => friendMap.get(id))
    .filter((friend): friend is NonNullable<typeof friend> => friend != null)
  const orderedSet = new Set(friendIds)
  const remainingFriends = friendInfo.value.friends.filter(
    (friend) => friend.member.id === null || !orderedSet.has(friend.member.id),
  )

  friendInfo.value.friends = [...orderedFriends, ...remainingFriends].map((friend, index) => ({
    ...friend,
    displayOrder: index + 1,
  }))
}

onMounted(async () => {
  document.addEventListener('click', closeDropdown)
  loadBlockedMembers()
  await loadFriendInfo()
})

onUnmounted(() => {
  document.removeEventListener('click', closeDropdown)
})
</script>

<template>
  <div class="max-w-4xl mx-auto px-4 py-6">
    <PageHeader class="friends-page-header" :title="t('header.menu.friends')" show-back back-fallback="/more">
      <HelpButton
        :label="t('friends.help.openAriaLabel')"
        @click="isHelpModalOpen = true"
      />
      <button
        type="button"
        class="inline-flex h-11 w-11 shrink-0 items-center justify-center gap-2 rounded-xl bg-gradient-to-r from-dp-surface-strong to-dp-surface-strong-alt text-dp-text-on-dark shadow-lg transition-all hover:from-dp-surface-strong-alt hover:to-dp-surface-strong-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring sm:w-auto sm:px-4 font-medium cursor-pointer"
        :aria-label="t('friends.actions.addFriend')"
        @click="openSearchModal"
      >
        <UserPlus class="w-4 h-4" />
        <span class="hidden sm:inline">{{ t('friends.actions.addFriend') }}</span>
      </button>
    </PageHeader>

    <div v-if="loading" class="flex justify-center py-16">
      <div class="w-8 h-8 border-3 rounded-full animate-spin" :style="{ borderColor: 'var(--dp-border-secondary)', borderTopColor: 'var(--dp-text-primary)' }"></div>
    </div>

    <ErrorState v-else-if="error" :message="error" @retry="loadFriendInfo" />

    <template v-else-if="friendInfo">
      <FriendRequestList
        :requests-to="friendInfo.pendingRequestsTo"
        :requests-from="friendInfo.pendingRequestsFrom"
        @accept="acceptFriendRequest"
        @reject="rejectFriendRequest"
        @cancel="cancelRequest"
      />

      <div class="friend-section" :class="{ 'friend-section-sorting': isReordering }">
        <div class="mb-3 flex items-center gap-2 px-1">
          <Users class="h-5 w-5 text-dp-text-secondary" />
          <span class="font-semibold text-dp-text-primary">{{ t('friends.sections.list') }}</span>
          <span
            v-if="friendInfo.friends.length"
            class="rounded-full bg-dp-bg-tertiary px-2 py-0.5 text-xs font-medium text-dp-text-secondary"
          >
            {{ friendInfo.friends.length }}
          </span>
          <button
            v-if="sortedFriends.length > 1"
            type="button"
            class="friend-reorder-toggle ml-auto inline-flex min-h-10 shrink-0 cursor-pointer items-center justify-center gap-1.5 rounded-xl border px-3 text-sm font-semibold focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
            :class="isReordering
              ? 'border-transparent bg-dp-accent-hover text-dp-text-on-dark'
              : 'border-dp-border-secondary bg-dp-bg-card text-dp-text-secondary hover:bg-dp-bg-hover'"
            :disabled="isSavingFriendOrder"
            @click="isReordering = !isReordering"
          >
            <Check v-if="isReordering" class="h-4 w-4" aria-hidden="true" />
            <ArrowUpDown v-else class="h-4 w-4" aria-hidden="true" />
            {{ isReordering ? t('common.actions.done') : t('friends.actions.reorder') }}
          </button>
        </div>

        <p v-if="isReordering" class="mb-3 flex items-center gap-2 px-1 text-sm text-dp-text-secondary">
          <ArrowUpDown class="h-4 w-4 shrink-0" aria-hidden="true" />
          {{ t('friends.labels.reorderHint') }}
        </p>

        <div v-if="sortedFriends.length === 0" class="text-center py-8">
          <Users class="w-12 h-12 mx-auto mb-3 text-dp-text-muted" />
          <p class="text-sm text-dp-text-secondary">{{ t('friends.labels.noFriends') }}</p>
          <button
            class="mt-4 px-4 py-2 text-sm font-medium bg-dp-accent text-dp-text-on-dark rounded-lg hover:bg-dp-accent-hover transition cursor-pointer"
            @click="openSearchModal"
          >
            {{ t('friends.actions.addFriend') }}
          </button>
        </div>

        <div
          v-else
          ref="friendListRef"
          class="friend-list-surface overflow-hidden rounded-2xl border border-dp-border-primary bg-dp-bg-card"
        >
          <FriendCard
            v-for="(friend, index) in sortedFriends"
            :key="friend.member.id ?? 'unknown'"
            :friend="friend"
            :reordering="isReordering"
            @move="moveFriend(index, $event)"
            @select="moveTo(friend.member.id)"
            @open-menu="toggleDropdown"
          />

          <button
            v-if="!isReordering"
            type="button"
            class="friend-card-add flex min-h-[72px] w-full items-center gap-3 px-4 text-left text-dp-text-secondary transition hover:bg-dp-bg-tertiary hover:text-dp-text-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-dp-accent-ring cursor-pointer"
            :aria-label="t('friends.actions.addFriend')"
            @click="openSearchModal"
          >
            <span class="grid h-9 w-9 shrink-0 place-items-center rounded-full bg-dp-bg-tertiary">
              <UserPlus class="h-4 w-4" aria-hidden="true" />
            </span>
            <span class="font-medium text-sm">{{ t('friends.actions.addFriend') }}</span>
          </button>
        </div>
      </div>
    </template>

    <BlockedMemberList
      v-if="!loading"
      class="mt-6"
      :members="blockedMembers"
      :loading="blockedLoading"
      :load-failed="blockedLoadFailed"
      :unblocking-id="unblockingId"
      @unblock="unblockMember"
      @retry="loadBlockedMembers"
    />

    <FriendActionMenu
      :friend="openDropdownFriend"
      :position="dropdownPosition"
      @close="closeDropdown"
      @add-family="addFamilyFromMenu"
      @remove-family="demoteFromFamilyFromMenu"
      @unfriend="unfriendFromMenu"
      @block="blockFromMenu"
    />

    <FriendSearchModal
      :is-open="showSearchModal"
      :keyword="searchKeyword"
      :searched-keyword="searchedKeyword"
      :results="searchResult"
      :current-page="searchPage"
      :total-pages="searchTotalPage"
      :total-elements="searchTotalElements"
      :loading="searchLoading"
      @close="closeSearchModal"
      @update:keyword="searchKeyword = $event"
      @search="search"
      @request-friend="requestFriend"
      @change-page="goToPage"
    />

    <HelpModal
      :is-open="isHelpModalOpen"
      :title="t('friends.help.title')"
      @close="isHelpModalOpen = false"
    >
      <HelpSection :icon="GripVertical" :text="t('friends.help.reorderText')" />
      <HelpSection :icon="RefreshCw" :text="t('friends.help.saveText')" />
    </HelpModal>
  </div>
</template>

<style scoped>
.friends-page-header {
  flex-wrap: nowrap !important;
}
</style>
