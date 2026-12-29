<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import type { ReleaseNoteCategory } from '@/api/publicContent'
import { useAuthStore } from '@/stores/auth'
import { useLocaleStore } from '@/stores/locale'
import { useIsPhone } from '@/composables/useIsPhone'
import { formatPublicContentLabel } from './publicContentLabel'
import { useGuideContent } from './useGuideContent'
import {
  resolveGuideIcon,
  resolveGuideToneClass,
  type GuideIconComponent,
} from './guideVisuals'
import {
  BookOpen,
  ArrowLeft,
  ChevronDown,
  ChevronUp,
  History,
  ExternalLink,
  Loader2,
  RotateCcw,
} from '@lucide/vue'

interface GuideCardView {
  id: string
  title: string
  icon: GuideIconComponent
  iconClass: string
  items: string[]
}

interface GuideSectionView {
  id: string
  title: string
  icon: GuideIconComponent
  iconClass: string
  isOpen: boolean
  summary: string
  cards: GuideCardView[]
}

const { t } = useI18n()
const authStore = useAuthStore()
const localeStore = useLocaleStore()
const {
  guideContent,
  releaseNotesContent,
  guideLoading,
  guideError,
  releaseNotesLoading,
  releaseNotesError,
  releaseNotesLoadingMore,
  releaseNotesLoadMoreError,
  hasMoreReleaseNotes,
  load,
  retryGuide,
  retryReleaseNotes,
  loadMoreReleaseNotes: fetchMoreReleaseNotes,
  retryLoadMoreReleaseNotes,
} = useGuideContent()

const openFirstOnLoad = !useIsPhone().value
const sectionState = ref<Record<string, boolean>>({})
type GuideTab = 'guide' | 'releaseNotes'
const TABS: { value: GuideTab; labelKey: string }[] = [
  { value: 'guide', labelKey: 'guide.tabs.guide' },
  { value: 'releaseNotes', labelKey: 'guide.tabs.releaseNotes' },
]
const activeTab = ref<GuideTab>('guide')
const releaseNotesPageSize = 5
const visibleReleaseNotesCount = ref(releaseNotesPageSize)

const categoryClassMap: Record<ReleaseNoteCategory, string> = {
  feature: 'bg-dp-accent-soft text-dp-accent border-dp-accent-border',
  improvement: 'bg-dp-success-soft text-dp-success border-dp-success-border',
  fix: 'bg-dp-danger-soft text-dp-danger border-dp-danger-border',
  maintenance: 'bg-dp-bg-tertiary text-dp-text-secondary border-dp-border-secondary',
  security: 'bg-dp-warning-soft text-dp-warning border-dp-warning-border',
}

function formatReleaseDate(date: string) {
  return date.split('-').join('.')
}

const visibleReleaseNotes = computed(() => {
  return (releaseNotesContent.value?.items ?? []).slice(0, visibleReleaseNotesCount.value)
})

const hasMoreVisibleReleaseNotes = computed(() => {
  const loadedCount = releaseNotesContent.value?.items.length ?? 0
  return visibleReleaseNotesCount.value < loadedCount || hasMoreReleaseNotes.value
})

const releaseNotesHeaderTitle = computed(() => {
  if (releaseNotesContent.value) {
    return releaseNotesContent.value.labels.title
  }
  return releaseNotesError.value
    ? t('guide.status.releaseNotesLoadFailed')
    : t('guide.status.loadingReleaseNotes')
})

const guideSections = computed<GuideSectionView[]>(() => {
  const sections = guideContent.value?.sections ?? []

  return sections.map((section, sectionIndex) => {
    const defaultOpen = openFirstOnLoad && sectionIndex === 0

    return {
      id: section.id,
      title: section.title,
      icon: resolveGuideIcon(section.icon),
      iconClass: resolveGuideToneClass(section.tone),
      isOpen: sectionState.value[section.id] ?? defaultOpen,
      summary: section.summary,
      cards: section.cards.map(card => ({
        id: card.id,
        title: card.title,
        icon: resolveGuideIcon(card.icon),
        iconClass: resolveGuideToneClass(card.tone),
        items: card.items,
      })),
    }
  })
})

const hasOpenSections = computed(() => guideSections.value.some(section => section.isOpen))

function toggleSection(id: string) {
  const section = guideSections.value.find(item => item.id === id)
  sectionState.value[id] = !(section?.isOpen ?? false)
}

async function loadMoreReleaseNotes() {
  const loadedCount = releaseNotesContent.value?.items.length ?? 0
  if (visibleReleaseNotesCount.value < loadedCount) {
    visibleReleaseNotesCount.value = Math.min(
      visibleReleaseNotesCount.value + releaseNotesPageSize,
      loadedCount,
    )
    return
  }

  await fetchMoreReleaseNotes()
  visibleReleaseNotesCount.value = Math.min(
    visibleReleaseNotesCount.value + releaseNotesPageSize,
    releaseNotesContent.value?.items.length ?? 0,
  )
}

async function retryLoadingMoreReleaseNotes() {
  await retryLoadMoreReleaseNotes()
  visibleReleaseNotesCount.value = Math.min(
    visibleReleaseNotesCount.value + releaseNotesPageSize,
    releaseNotesContent.value?.items.length ?? 0,
  )
}

function openAllSections() {
  sectionState.value = Object.fromEntries(guideSections.value.map(section => [section.id, true]))
}

function closeAllSections() {
  sectionState.value = Object.fromEntries(guideSections.value.map(section => [section.id, false]))
}

watch(
  () => localeStore.locale,
  locale => {
    visibleReleaseNotesCount.value = releaseNotesPageSize
    void load(locale)
  },
  { immediate: true },
)
</script>

<template>
  <div class="max-w-4xl mx-auto px-4 py-6">
    <div class="mb-6">
      <router-link
        v-if="!authStore.isLoggedIn"
        to="/"
        class="inline-flex items-center gap-1.5 mb-4 text-sm transition-colors hover:opacity-80 text-dp-text-secondary"
      >
        <ArrowLeft class="w-4 h-4" />
        {{ t('common.navigation.backHome') }}
      </router-link>

      <div class="flex items-center gap-3 mb-4">
        <div class="w-12 h-12 bg-gradient-to-br from-dp-accent to-dp-accent-hover rounded-xl flex items-center justify-center">
          <BookOpen class="w-6 h-6 text-dp-text-on-dark" />
        </div>
        <div>
          <h1 class="text-2xl font-bold text-dp-text-primary">
            {{ guideContent?.title ?? t('header.menu.guide') }}
          </h1>
          <p v-if="guideContent" class="text-sm text-dp-text-secondary">
            {{ guideContent.description }}
          </p>
        </div>
      </div>

      <div role="tablist" class="grid grid-cols-2 gap-1 rounded-xl bg-dp-bg-tertiary p-1">
        <button
          v-for="tab in TABS"
          :key="tab.value"
          type="button"
          role="tab"
          :aria-selected="activeTab === tab.value"
          class="min-h-11 rounded-lg px-2 py-2 text-sm transition-colors"
          :class="activeTab === tab.value
            ? 'bg-dp-accent-soft text-dp-accent font-bold shadow-sm ring-1 ring-dp-accent-border'
            : 'font-medium text-dp-text-secondary hover:bg-dp-bg-hover'"
          @click="activeTab = tab.value"
        >
          {{ t(tab.labelKey) }}
        </button>
      </div>

      <div v-if="activeTab === 'guide' && guideContent" class="mt-4 flex gap-2">
        <button
          @click="openAllSections"
          class="px-3 py-1.5 text-sm rounded-lg border transition hover:bg-opacity-80 cursor-pointer border-dp-border-secondary text-dp-text-secondary"
        >
          {{ guideContent.actions.expandAll }}
        </button>
        <button
          @click="closeAllSections"
          :disabled="!hasOpenSections"
          class="px-3 py-1.5 text-sm rounded-lg border transition hover:bg-opacity-80 cursor-pointer border-dp-border-secondary text-dp-text-secondary disabled:cursor-not-allowed disabled:opacity-45"
        >
          {{ guideContent.actions.collapseAll }}
        </button>
      </div>
    </div>

    <div v-if="activeTab === 'guide'" class="space-y-4">
      <div
        v-if="guideLoading && !guideContent"
        class="flex min-h-40 items-center justify-center rounded-xl border bg-dp-bg-card border-dp-border-primary"
      >
        <div class="flex items-center gap-2 text-sm text-dp-text-secondary">
          <Loader2 class="h-5 w-5 animate-spin" />
          {{ t('guide.status.loadingGuide') }}
        </div>
      </div>

      <div
        v-else-if="guideError && !guideContent"
        class="rounded-xl border p-6 text-center bg-dp-bg-card border-dp-border-primary"
      >
        <p class="mb-4 text-sm text-dp-text-secondary">{{ t('guide.status.guideLoadFailed') }}</p>
        <button
          type="button"
          class="mx-auto inline-flex min-h-[44px] items-center gap-2 rounded-lg border px-4 py-2 text-sm text-dp-accent border-dp-accent-border hover:bg-dp-accent-soft"
          @click="retryGuide"
        >
          <RotateCcw class="h-4 w-4" />
          {{ t('common.actions.retry') }}
        </button>
      </div>

      <section
        v-for="section in guideSections"
        :key="section.id"
        class="rounded-xl border shadow-sm overflow-hidden bg-dp-bg-card border-dp-border-primary"
      >
        <button
          @click="toggleSection(section.id)"
          :aria-expanded="section.isOpen"
          class="w-full px-5 py-4 flex items-center justify-between cursor-pointer hover:bg-opacity-50 transition bg-dp-bg-secondary"
        >
          <div class="flex items-center gap-3">
            <component :is="section.icon" class="w-5 h-5" :class="section.iconClass" />
            <span class="font-semibold text-dp-text-primary">{{ section.title }}</span>
          </div>
          <ChevronUp
            v-if="section.isOpen"
            class="w-5 h-5"
            :style="{ color: 'var(--dp-text-muted)' }"
          />
          <ChevronDown v-else class="w-5 h-5 text-dp-text-muted" />
        </button>

        <div v-if="section.isOpen" class="p-5 space-y-6">
          <p class="text-dp-text-secondary">{{ section.summary }}</p>

          <div class="space-y-4">
            <div
              v-for="card in section.cards"
              :key="`${section.id}-${card.id}`"
              class="p-4 rounded-lg bg-dp-bg-secondary"
            >
              <h4 class="font-medium mb-2 flex items-center gap-2 text-dp-text-primary">
                <component :is="card.icon" class="w-4 h-4" :class="card.iconClass" />
                {{ card.title }}
              </h4>
              <ul class="text-sm space-y-1.5 ml-6 text-dp-text-secondary">
                <li v-for="(item, itemIndex) in card.items" :key="itemIndex">{{ item }}</li>
              </ul>
            </div>
          </div>
        </div>
      </section>
    </div>

    <section
      v-else-if="activeTab === 'releaseNotes'"
      class="rounded-xl border shadow-sm overflow-hidden bg-dp-bg-card border-dp-border-primary"
    >
      <div class="w-full px-5 py-4 flex items-center justify-between bg-dp-bg-secondary">
        <div class="min-w-0 flex flex-wrap items-center gap-3 text-left">
          <History class="w-5 h-5 text-dp-accent" />
          <span class="font-semibold text-dp-text-primary">
            {{ releaseNotesHeaderTitle }}
          </span>
          <span
            v-if="releaseNotesContent"
            class="rounded-full border px-2 py-1 text-xs border-dp-border-secondary text-dp-text-secondary"
          >
            {{ formatPublicContentLabel(releaseNotesContent.labels.count, {
              count: releaseNotesContent.totalElements,
            }) }}
          </span>
        </div>
      </div>

      <div class="p-5">
        <div
          v-if="releaseNotesLoading && !releaseNotesContent"
          class="flex min-h-32 items-center justify-center gap-2 text-sm text-dp-text-secondary"
        >
          <Loader2 class="h-5 w-5 animate-spin" />
          {{ t('guide.status.loadingReleaseNotes') }}
        </div>

        <div
          v-else-if="releaseNotesError && !releaseNotesContent"
          class="py-6 text-center"
        >
          <p class="mb-4 text-sm text-dp-text-secondary">
            {{ t('guide.status.releaseNotesLoadFailed') }}
          </p>
          <button
            type="button"
            class="mx-auto inline-flex min-h-[44px] items-center gap-2 rounded-lg border px-4 py-2 text-sm text-dp-accent border-dp-accent-border hover:bg-dp-accent-soft"
            @click="retryReleaseNotes"
          >
            <RotateCcw class="h-4 w-4" />
            {{ t('common.actions.retry') }}
          </button>
        </div>

        <div v-else class="space-y-3">
          <article
            v-for="(note, noteIndex) in visibleReleaseNotes"
            :key="note.id"
            class="rounded-lg border p-4 bg-dp-bg-secondary border-dp-border-primary"
          >
            <h3 class="mb-2 text-pretty break-keep text-[17px] font-semibold text-dp-text-primary">{{ note.title }}</h3>

            <div class="mb-3 flex flex-wrap items-center gap-2 text-[13px] text-dp-text-secondary">
              <time :datetime="note.date" class="tabular-nums">{{ formatReleaseDate(note.date) }}</time>
              <span v-if="note.version !== formatReleaseDate(note.date) && note.version !== note.date" class="font-semibold">
                {{ note.version }}
              </span>
              <span
                v-if="noteIndex === 0"
                class="rounded-full border px-2 py-1 text-xs bg-dp-accent-soft text-dp-accent border-dp-accent-border"
              >
                {{ releaseNotesContent?.labels.latest }}
              </span>
              <span
                class="rounded-full border px-2 py-1 text-xs"
                :class="categoryClassMap[note.category]"
              >
                {{ releaseNotesContent?.labels.categoryLabels[note.category] ?? note.category }}
              </span>
            </div>

            <ul class="mb-3 ml-5 list-disc space-y-1.5 text-pretty break-keep text-sm leading-6 text-dp-text-secondary">
              <li v-for="(change, changeIndex) in note.changes" :key="changeIndex">{{ change }}</li>
            </ul>

            <footer class="-mb-2 flex flex-wrap items-center justify-between gap-x-3 gap-y-1 border-t border-dp-border-primary pt-1.5">
              <div class="flex flex-wrap items-center gap-2 max-[360px]:gap-1">
                <span class="text-xs text-dp-text-muted">
                  {{ releaseNotesContent?.labels.areas }}
                </span>
                <span
                  v-for="area in note.areas"
                  :key="`${note.id}-${area}`"
                  class="rounded-full border px-2 py-1 text-xs border-dp-border-secondary text-dp-text-secondary max-[360px]:px-1.5"
                >
                  {{ releaseNotesContent?.labels.areaLabels[area] ?? area }}
                </span>
              </div>
              <a
                :href="note.url"
                target="_blank"
                rel="noreferrer"
                class="inline-flex min-h-11 items-center gap-1.5 text-[13px] font-medium transition-colors text-dp-accent hover:text-dp-accent-hover"
              >
                {{ formatPublicContentLabel(releaseNotesContent?.labels.pr ?? '', {
                  number: note.pr,
                }) }}
                <ExternalLink class="w-4 h-4" />
              </a>
            </footer>
          </article>

          <div
            v-if="releaseNotesLoadMoreError"
            class="rounded-lg border p-4 text-center border-dp-danger-border bg-dp-danger-soft"
          >
            <p class="mb-3 text-sm text-dp-danger">
              {{ t('guide.status.releaseNotesLoadMoreFailed') }}
            </p>
            <button
              type="button"
              class="mx-auto inline-flex min-h-[44px] items-center gap-2 rounded-lg border px-4 py-2 text-sm text-dp-danger border-dp-danger-border"
              :disabled="releaseNotesLoadingMore"
              @click="retryLoadingMoreReleaseNotes"
            >
              <Loader2 v-if="releaseNotesLoadingMore" class="h-4 w-4 animate-spin" />
              <RotateCcw v-else class="h-4 w-4" />
              {{ releaseNotesLoadingMore ? t('guide.status.loadingReleaseNotes') : t('common.actions.retry') }}
            </button>
          </div>

          <button
            v-if="hasMoreVisibleReleaseNotes && !releaseNotesLoadMoreError"
            type="button"
            class="mx-auto flex min-h-[44px] items-center justify-center rounded-lg border px-4 py-2 text-sm transition hover:bg-dp-bg-hover border-dp-border-secondary text-dp-text-secondary"
            :disabled="releaseNotesLoadingMore"
            @click="loadMoreReleaseNotes"
          >
            <Loader2 v-if="releaseNotesLoadingMore" class="mr-2 h-4 w-4 animate-spin" />
            {{ releaseNotesLoadingMore
              ? t('guide.status.loadingReleaseNotes')
              : releaseNotesContent?.labels.loadMore }}
          </button>
        </div>
      </div>
    </section>

    <div v-if="activeTab === 'guide' && guideContent" class="mt-8 p-4 rounded-lg text-center bg-dp-bg-secondary">
      <p class="text-sm text-dp-text-muted">
        {{ guideContent.footer }}
      </p>
    </div>
  </div>
</template>
