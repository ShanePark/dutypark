<script setup lang="ts">
import { computed, onUnmounted, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import ProfileAvatar from '@/components/common/ProfileAvatar.vue'
import { adminApi } from '@/api/admin'
import { fetchAuthenticatedImage } from '@/api/attachment'
import { formatDisplayDate } from '@/utils/date'
import type { AdminReportDetailDto } from '@/types/adminModeration'

const props = defineProps<{
  report: AdminReportDetailDto
}>()

const { t } = useI18n()

const snapshotUrl = ref<string | null>(null)
const snapshotFailed = ref(false)
let photoRequestId = 0

function releaseSnapshot() {
  if (snapshotUrl.value) URL.revokeObjectURL(snapshotUrl.value)
  snapshotUrl.value = null
}

// The endpoint is admin-only and `no-store`, so it is fetched with credentials into a blob URL.
async function loadSnapshot() {
  const requestId = ++photoRequestId
  releaseSnapshot()
  snapshotFailed.value = false
  if (!props.report.snapshotPhotoAvailable) return

  const blobUrl = await fetchAuthenticatedImage(adminApi.reportSnapshotPhotoUrl(props.report.id))
  if (requestId !== photoRequestId) {
    if (blobUrl) URL.revokeObjectURL(blobUrl)
    return
  }
  if (blobUrl) snapshotUrl.value = blobUrl
  else snapshotFailed.value = true
}

watch(() => [props.report.id, props.report.snapshotPhotoAvailable], loadSnapshot, { immediate: true })

onUnmounted(() => {
  photoRequestId += 1
  releaseSnapshot()
})

const currentMember = computed(() => props.report.reportedMember)
const snapshotName = computed(() => props.report.reportedMemberName)
const nameChanged = computed(() => !!currentMember.value && currentMember.value.name !== snapshotName.value)

const snapshotFallback = computed(() => {
  if (snapshotFailed.value) return t('admin.reports.detail.photo.loadFailed')
  if (props.report.snapshotPhotoPurgedAt) {
    return t('admin.reports.detail.photo.purged', { date: formatDisplayDate(props.report.snapshotPhotoPurgedAt) })
  }
  return t('admin.reports.detail.photo.noSnapshot')
})
</script>

<template>
  <section class="rounded-2xl border border-dp-border-primary bg-dp-bg-card p-4">
    <h3 class="text-base font-semibold text-dp-text-primary">{{ t('admin.reports.detail.photo.title') }}</h3>
    <div class="mt-3 grid grid-cols-2 gap-3">
      <figure class="min-w-0 rounded-xl border border-dp-border-primary p-3">
        <figcaption class="text-xs font-semibold text-dp-text-muted">{{ t('admin.reports.detail.photo.snapshot') }}</figcaption>
        <div class="mt-2 flex aspect-square w-full max-w-40 items-center justify-center overflow-hidden rounded-xl border-2 border-dp-border-primary bg-dp-bg-tertiary">
          <img
            v-if="snapshotUrl"
            :src="snapshotUrl"
            :alt="t('admin.reports.detail.photo.snapshotAlt')"
            class="h-full w-full object-cover"
          >
          <p v-else class="px-2 text-center text-xs text-dp-text-muted">{{ snapshotFallback }}</p>
        </div>
        <p class="mt-2 text-sm font-bold break-words text-dp-text-primary">{{ snapshotName }}</p>
      </figure>

      <figure class="min-w-0 rounded-xl border border-dp-border-primary p-3">
        <figcaption class="flex flex-wrap items-center gap-1.5 text-xs font-semibold text-dp-text-muted">
          {{ t('admin.reports.detail.photo.current') }}
          <span
            v-if="nameChanged"
            class="inline-flex items-center rounded-full px-2 py-0.5 text-[11px] font-bold bg-dp-warning-soft text-dp-warning"
          >{{ t('admin.reports.detail.photo.changed') }}</span>
        </figcaption>
        <template v-if="currentMember">
          <div class="mt-2 aspect-square w-full max-w-40 overflow-hidden rounded-xl bg-dp-bg-tertiary">
            <ProfileAvatar
              :member-id="currentMember.id"
              :name="currentMember.name"
              :has-profile-photo="currentMember.hasProfilePhoto"
              :profile-photo-version="currentMember.profilePhotoVersion"
              shape="portrait"
            />
          </div>
          <p class="mt-2 text-sm font-bold break-words text-dp-text-primary">{{ currentMember.name }}</p>
          <p v-if="!currentMember.hasProfilePhoto" class="text-xs text-dp-text-muted">{{ t('admin.reports.detail.photo.noCurrentPhoto') }}</p>
        </template>
        <p v-else class="mt-2 text-sm text-dp-text-muted">{{ t('admin.reports.detail.photo.memberGone') }}</p>
      </figure>
    </div>
  </section>
</template>
