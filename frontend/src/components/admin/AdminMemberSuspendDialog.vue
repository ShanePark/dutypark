<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { Loader2 } from '@lucide/vue'
import BaseModal from '@/components/common/BaseModal.vue'
import InlineErrorMessage from '@/components/common/InlineErrorMessage.vue'
import CharacterCounter from '@/components/common/CharacterCounter.vue'

const SUSPEND_REASON_MAX_LENGTH = 500

const props = defineProps<{
  open: boolean
  memberName: string
  working: boolean
  /** A server refusal to show under the reason. */
  error: string | null
}>()

const emit = defineEmits<{
  close: []
  confirm: [reason: string]
}>()

const { t } = useI18n()
const reason = ref('')
const showRequired = ref(false)

const message = computed(() => {
  if (props.error) return props.error
  return showRequired.value ? t('admin.memberDetail.suspendDialog.reasonRequired') : ''
})

watch(() => props.open, (open) => {
  if (!open) return
  reason.value = ''
  showRequired.value = false
})

function submit() {
  const value = reason.value.trim()
  if (!value) {
    showRequired.value = true
    return
  }
  emit('confirm', value)
}

function close() {
  if (!props.working) emit('close')
}
</script>

<template>
  <BaseModal
    :is-open="open"
    size="md"
    height="fit"
    rounded
    z-index="admin"
    aria-labelledby="admin-suspend-title"
    aria-describedby="admin-suspend-description"
    @close="close"
  >
    <form @submit.prevent="submit">
      <div class="modal-header">
        <div>
          <h2 id="admin-suspend-title">{{ t('admin.memberDetail.suspendDialog.title', { name: memberName }) }}</h2>
          <p id="admin-suspend-description" class="mt-1 text-sm text-dp-text-secondary">
            {{ t('admin.memberDetail.suspendDialog.description') }}
          </p>
        </div>
      </div>
      <div class="modal-body-form">
        <div>
          <label for="admin-suspend-reason" class="form-label">{{ t('admin.memberDetail.suspendDialog.reasonLabel') }}</label>
          <textarea
            id="admin-suspend-reason"
            v-model="reason"
            rows="4"
            class="form-control-neutral resize-none"
            :maxlength="SUSPEND_REASON_MAX_LENGTH"
            :placeholder="t('admin.memberDetail.suspendDialog.reasonPlaceholder')"
            :aria-invalid="Boolean(message)"
            aria-required="true"
            :disabled="working"
            @input="showRequired = false"
          />
          <div class="mt-1 text-right">
            <CharacterCounter :current="reason.length" :max="SUSPEND_REASON_MAX_LENGTH" />
          </div>
        </div>
      </div>
      <InlineErrorMessage :message="message" />
      <div class="modal-actions modal-actions-end modal-footer-safe">
        <button
          type="button"
          class="flex-1 sm:flex-none px-4 py-2 text-sm font-medium rounded-lg transition cursor-pointer bg-dp-bg-tertiary text-dp-text-primary hover-interactive disabled:opacity-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-accent-ring"
          :disabled="working"
          @click="close"
        >
          {{ t('common.actions.cancel') }}
        </button>
        <button
          type="submit"
          class="flex-1 sm:flex-none inline-flex items-center justify-center gap-2 px-4 py-2 text-sm font-semibold rounded-lg transition cursor-pointer text-white bg-dp-danger hover:bg-dp-danger-hover disabled:opacity-50 disabled:cursor-not-allowed focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-dp-danger"
          :disabled="working"
        >
          <Loader2 v-if="working" class="w-4 h-4 animate-spin" aria-hidden="true" />
          {{ working ? t('admin.memberDetail.suspension.working') : t('admin.memberDetail.suspendDialog.confirm') }}
        </button>
      </div>
    </form>
  </BaseModal>
</template>
