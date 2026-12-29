<script setup lang="ts">
import { ref, computed, onMounted, onUnmounted, watch } from 'vue'
import { useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { useAuthStore } from '@/stores/auth'
import { useMyCalendarStore } from '@/stores/myCalendar'
import { dashboardApi } from '@/api/dashboard'
import { friendApi } from '@/api/member'
import { useSwal } from '@/composables/useSwal'
import { isLightColor } from '@/utils/color'
import { formatDisplayDate, formatDisplayTime } from '@/utils/date'
import type {
  DashboardMyDetail,
  DashboardFriendDetail,
  DashboardFriendInfo,
  MemberPreviewDto,
} from '@/types'
import ProfileAvatar from '@/components/common/ProfileAvatar.vue'
import FittedMemberName from '@/components/common/FittedMemberName.vue'
import FriendSearchModal from '@/components/common/FriendSearchModal.vue'
import IntroSection from '@/components/intro/IntroSection.vue'
import {
  Calendar,
  ClipboardList,
  Users,
  Home,
  ChevronRight,
} from '@lucide/vue'

const router = useRouter()
const authStore = useAuthStore()
const myCalendarStore = useMyCalendarStore()
const { t, locale } = useI18n()
const { showWarning, confirmAction, toastSuccess } = useSwal()

const myInfoLoading = ref(false)
const friendInfoLoading = ref(false)

const myInfoError = ref<string | null>(null)
const friendInfoError = ref<string | null>(null)

const today = computed(() => formatDisplayDate(new Date(), locale.value))

const myInfo = ref<DashboardMyDetail | null>(null)
const friendInfo = ref<DashboardFriendInfo | null>(null)

async function loadMyDashboard() {
  if (!authStore.isLoggedIn) return

  myInfoLoading.value = true
  myInfoError.value = null
  try {
    myInfo.value = await dashboardApi.getMyDashboard()
  } catch (error) {
    console.error('Failed to load my dashboard:', error)
    myInfoError.value = t('dashboard.messages.loadMyFailed')
  } finally {
    myInfoLoading.value = false
  }
}

async function loadFriendsDashboard() {
  if (!authStore.isLoggedIn) return

  friendInfoLoading.value = true
  friendInfoError.value = null
  try {
    friendInfo.value = await dashboardApi.getFriendsDashboard()
  } catch (error) {
    console.error('Failed to load friends dashboard:', error)
    friendInfoError.value = t('dashboard.messages.loadFriendsFailed')
  } finally {
    friendInfoLoading.value = false
  }
}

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
    const aOrder = a.displayOrder ?? Number.MAX_SAFE_INTEGER
    const bOrder = b.displayOrder ?? Number.MAX_SAFE_INTEGER
    return aOrder - bOrder
  })
})

function moveTo(id: number | null) {
  if (!id) return
  router.push(`/duty/${id}`)
}

function dutyLabel(friend: DashboardFriendDetail) {
  if (!friend.duty) return t('dashboard.labels.noDutyInfo')
  return friend.duty.dutyType || t('dashboard.labels.offDuty')
}

function printSchedule(schedule: { content: string; totalDays: number; daysFromStart: number; isTagged: boolean; owner: string }) {
  let text = schedule.content
  if (schedule.totalDays > 1) {
    text = `${text} (${schedule.daysFromStart}/${schedule.totalDays})`
  }
  if (schedule.isTagged) {
    text = `${text} (by ${schedule.owner})`
  }
  return text
}


function printScheduleTime(startDateTime: string) {
  const date = new Date(startDateTime)
  const now = new Date()
  if (date.toLocaleDateString() !== now.toLocaleDateString()) {
    return ''
  }
  if (date.getHours() === 0 && date.getMinutes() === 0) {
    return ''
  }
  return formatDisplayTime(date)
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
  } catch (error) {
    console.error('Failed to search friends:', error)
    searchResult.value = []
  } finally {
    searchLoading.value = false
  }
}

async function requestFriend(member: MemberPreviewDto) {
  if (!member.id) return
  if (!await confirmAction({
    title: 'dashboard.friendRequest.title',
    message: 'dashboard.friendRequest.confirm',
    params: { name: member.name },
    confirmLabel: 'friends.messages.sendAction',
  })) return
  try {
    await friendApi.sendFriendRequest(member.id)
    // Remove from search results to show it's been requested
    searchResult.value = searchResult.value.filter((m) => m.id !== member.id)
    await loadFriendsDashboard()
    toastSuccess(t('dashboard.friendRequest.success', { name: member.name }))
  } catch (error) {
    console.error('Failed to send friend request:', error)
    showWarning(t('dashboard.messages.friendRequestFailed'))
  }
}

function goToPage(page: number) {
  if (searchedKeyword.value === null) return
  search(searchedKeyword.value, page)
}

let hasLeft = false
onUnmounted(() => {
  hasLeft = true
})

async function loadDashboard() {
  await Promise.all([loadMyDashboard(), loadFriendsDashboard()])
  // Only now, so the preload never slows the dashboard down. The next page starts its own.
  if (!hasLeft) void myCalendarStore.prefetch()
}

onMounted(async () => {
  if (authStore.isLoggedIn) {
    await loadDashboard()
  }
})

watch(
  () => authStore.isLoggedIn,
  async (isLoggedIn) => {
    if (isLoggedIn) {
      await loadDashboard()
    } else {
      myInfo.value = null
      friendInfo.value = null
    }
  }
)
</script>

<template>
  <IntroSection v-if="!authStore.isLoggedIn" />

  <div v-else class="mx-auto max-w-4xl px-4 py-[18px] sm:py-[30px] text-dp-text-primary">
    <section class="mb-[18px] rounded-2xl shadow-sm border overflow-hidden bg-dp-bg-card border-dp-border-primary">
      <RouterLink
        :to="`/duty/${authStore.user?.id}`"
        class="dashboard-panel-header dashboard-today-header min-h-14 px-4 sm:min-h-[66px] sm:px-[22px]"
      >
        <div class="flex min-w-0 items-center gap-3">
          <ProfileAvatar
            :member-id="myInfo?.member.id"
            :name="myInfo?.member.name"
            :has-profile-photo="myInfo?.member.hasProfilePhoto"
            :profile-photo-version="myInfo?.member.profilePhotoVersion"
            aria-hidden="true"
          />
          <span class="truncate text-lg font-bold" :title="myInfo?.member.name">
            {{ myInfo?.member.name || t('dashboard.labels.loadingName') }}
          </span>
        </div>
        <span class="dashboard-action text-dp-accent-hover dark:text-dp-accent-light">
          {{ t('dashboard.actions.myCalendar') }}
          <ChevronRight class="size-4" />
        </span>
      </RouterLink>

      <div v-if="myInfoError" class="text-center py-4 text-dp-danger">
        {{ myInfoError }}
      </div>
      <div v-else class="grid grid-cols-1 gap-3.5 px-4 py-[15px] sm:p-[22px] md:grid-cols-2 md:gap-6">
        <div class="flex flex-wrap items-center justify-between gap-1.5">
          <div class="flex items-center gap-2 text-[15px] font-semibold sm:text-[17px]">
            <Calendar class="size-[17px] text-dp-text-secondary" />
            {{ today }}
          </div>
          <div class="flex min-w-0 items-center gap-2 text-sm text-dp-text-secondary">
            <span class="shrink-0">{{ t('dashboard.labels.duty') }}</span>
            <div v-if="myInfoLoading" class="size-4 border-2 border-dp-border-secondary border-t-dp-text-primary rounded-full animate-spin"></div>
            <span
              v-else-if="myInfo?.duty"
              class="px-2.5 py-0.5 rounded-md font-semibold wrap-anywhere"
              :style="{
                backgroundColor: myInfo.duty.dutyColor || 'var(--dp-duty-fallback)',
                color: isLightColor(myInfo.duty.dutyColor) ? 'var(--dp-text-on-light)' : 'var(--dp-text-on-dark)'
              }"
            >
              {{ myInfo.duty.dutyType || t('dashboard.labels.offDuty') }}
            </span>
            <span v-else>{{ t('dashboard.labels.none') }}</span>
          </div>
        </div>

        <div class="flex flex-wrap items-center justify-between gap-1.5 border-t pt-3 md:border-t-0 md:py-1.5 md:border-l md:pl-6 border-dp-border-primary">
          <div class="flex items-center gap-2 text-[15px] font-medium">
            <ClipboardList class="size-[17px] text-dp-text-secondary" />
            {{ t('dashboard.labels.todaySchedules') }}
          </div>
          <div v-if="myInfoLoading" class="size-5 border-2 border-dp-border-secondary border-t-dp-text-primary rounded-full animate-spin"></div>
          <ul v-else-if="myInfo?.schedules.length" class="w-full min-w-0 text-sm">
            <li
              v-for="schedule in myInfo.schedules"
              :key="schedule.id"
              class="py-1.5 border-b last:border-0 flex items-start justify-between gap-2 border-dp-border-primary"
            >
              <span class="wrap-anywhere">{{ printSchedule(schedule) }}</span>
              <span class="shrink-0 text-dp-text-secondary">{{ printScheduleTime(schedule.startDateTime) }}</span>
            </li>
          </ul>
          <span v-else class="text-[13px] text-dp-text-secondary">
            {{ t('dashboard.labels.noSchedules') }}
          </span>
        </div>
      </div>
    </section>

    <section>
      <RouterLink to="/friends" class="dashboard-panel-header min-h-12 px-0.5 sm:min-h-[60px]">
        <div class="flex items-center gap-2 text-lg font-bold">
          <Users class="size-5" />
          {{ t('dashboard.labels.friends') }}
          <span v-if="friendInfo?.friends.length" class="px-2 rounded-full text-[13px] bg-dp-accent-soft text-dp-accent-hover dark:text-dp-accent-light">
            {{ friendInfo.friends.length }}
          </span>
        </div>
        <span class="dashboard-action text-dp-accent-hover dark:text-dp-accent-light">
          {{ t('header.menu.friends') }}
          <ChevronRight class="size-4" />
        </span>
      </RouterLink>

      <div v-if="friendInfoError" class="text-center py-4 text-dp-danger">
        {{ friendInfoError }}
      </div>
      <div v-else-if="friendInfoLoading" class="flex justify-center py-10">
        <div class="size-8 border-3 border-dp-border-secondary border-t-dp-text-primary rounded-full animate-spin"></div>
      </div>
      <div v-else-if="sortedFriends.length === 0" class="text-center py-8">
        <Users class="size-12 mx-auto mb-3 text-dp-text-muted" />
        <p class="text-sm text-dp-text-secondary">{{ t('dashboard.labels.noFriends') }}</p>
        <button
          class="mt-4 px-4 py-2 text-sm font-medium bg-dp-accent text-dp-text-on-dark rounded-lg hover:bg-dp-accent-hover transition cursor-pointer"
          @click="openSearchModal"
        >
          {{ t('dashboard.actions.addFriend') }}
        </button>
      </div>

      <div v-else class="dashboard-friend-grid">
        <button
          v-for="friend in sortedFriends"
          :key="friend.member.id ?? friend.member.name"
          type="button"
          class="dashboard-friend-card"
          :disabled="!friend.member.id"
          @click="moveTo(friend.member.id)"
        >
          <ProfileAvatar
            class="dashboard-friend-card__photo"
            :member-id="friend.member.id"
            :name="friend.member.name"
            :has-profile-photo="friend.member.hasProfilePhoto"
            :profile-photo-version="friend.member.profilePhotoVersion"
            shape="circle"
            aria-hidden="true"
          />

          <span class="dashboard-friend-card__name" :class="{ 'row-span-2': !friend.member.team }">
            <span class="sr-only">{{ friend.member.name }}</span>
            <FittedMemberName class="truncate" :name="friend.member.name" :title="friend.member.name" aria-hidden="true" />
            <template v-if="friend.isFamily">
              <Home class="size-3.5 shrink-0 text-dp-warning" :title="t('dashboard.labels.familyMember')" />
              <span class="sr-only">{{ t('dashboard.labels.familyMember') }}</span>
            </template>
          </span>

          <span class="dashboard-friend-card__team truncate" :title="friend.member.team || undefined">{{ friend.member.team }}</span>
          <span
            class="dashboard-friend-card__duty truncate"
            :class="{ 'dashboard-friend-card__duty--missing': !friend.duty }"
            :style="friend.duty ? {
              backgroundColor: friend.duty.dutyColor || 'var(--dp-duty-fallback)',
              color: isLightColor(friend.duty.dutyColor) ? 'var(--dp-text-on-light)' : 'var(--dp-text-on-dark)'
            } : undefined"
            :title="friend.duty ? dutyLabel(friend) : undefined"
          >{{ dutyLabel(friend) }}</span>
        </button>
      </div>
    </section>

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
  </div>
</template>

<style scoped>
.dashboard-panel-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 0.5rem;
}

.dashboard-today-header {
  background: linear-gradient(110deg, var(--dp-accent-bg), var(--dp-bg-card));
  border-bottom: 1px solid var(--dp-border-primary);
}

.dashboard-action {
  display: flex;
  align-items: center;
  gap: 0.125rem;
  flex-shrink: 0;
  font-size: 0.875rem;
  font-weight: 600;
}

.dashboard-panel-header:focus-visible {
  outline: 2px solid var(--dp-accent);
  outline-offset: -3px;
  border-radius: 0.875rem;
}

.dashboard-friend-grid {
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: 0.625rem;
}

.dashboard-friend-card {
  /* The combined height of the three text rows, so the photo never makes the card taller. */
  --photo-size: 4.6875rem;
  display: grid;
  grid-template-columns: min(45%, var(--photo-size)) minmax(0, 1fr);
  grid-template-rows: 1.25rem 1.125rem auto;
  gap: 0.125rem 0.5rem;
  text-align: left;
  padding: 0.6875rem 0.5rem;
  border: 1px solid var(--dp-border-primary);
  border-radius: 0.875rem;
  background: var(--dp-bg-card);
  box-shadow: var(--dp-shadow-sm);
  cursor: pointer;
}

.dashboard-friend-card:focus-visible {
  outline: 2px solid var(--dp-accent);
  outline-offset: 2px;
}

.dashboard-friend-card__photo {
  grid-row: 1 / 4;
  align-self: center;
  width: 100%;
  height: auto;
  aspect-ratio: 1;
  border-width: 1px;
}

.dashboard-friend-card__name {
  display: flex;
  align-items: center;
  gap: 0.3125rem;
  min-width: 0;
  font-size: 0.9375rem;
  font-weight: 700;
  line-height: 1.2;
}

.dashboard-friend-card__team {
  font-size: 0.75rem;
  color: var(--dp-text-secondary);
}

.dashboard-friend-card__team:empty {
  display: none;
}

.dashboard-friend-card__duty {
  grid-column: 2;
  grid-row: 3;
  margin-top: 0.4375rem;
  padding: 0.125rem 0.375rem;
  border-radius: 0.4375rem;
  background: var(--dp-bg-tertiary);
  font-size: 0.8125rem;
  font-weight: 600;
  line-height: 1.375rem;
  text-align: center;
}

.dashboard-friend-card__duty--missing {
  padding-inline: 0.125rem;
  color: var(--dp-text-secondary);
  font-weight: 500;
}

@media (max-width: 349px) {
  .dashboard-friend-card__duty--missing {
    font-size: 0.75rem;
  }
}

@media (hover: hover) and (pointer: fine) {
  .dashboard-panel-header:hover .dashboard-action {
    text-decoration: underline;
  }

  .dashboard-friend-card:hover {
    border-color: var(--dp-accent);
    box-shadow: var(--dp-shadow-md);
  }
}

@media (min-width: 640px) {
  .dashboard-friend-grid {
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 0.875rem;
  }

  .dashboard-friend-card {
    --photo-size: 5.875rem;
    grid-template-rows: 1.6875rem 1.3125rem auto;
    column-gap: 0.75rem;
    padding: 0.875rem 0.75rem;
  }

  .dashboard-friend-card__name {
    font-size: 1rem;
  }

  .dashboard-friend-card__team {
    font-size: 0.8125rem;
  }

  .dashboard-friend-card__duty {
    margin-top: 0.75rem;
    font-size: 0.875rem;
    line-height: 1.625rem;
  }
}

@media (min-width: 832px) {
  .dashboard-friend-grid {
    grid-template-columns: repeat(4, minmax(0, 1fr));
  }
}
</style>
