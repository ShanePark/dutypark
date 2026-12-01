import { beforeEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick, reactive } from 'vue'
import { createHostWrapper, findHostNode, findHostNodes, hostText, mountHost, triggerHost, type HostNode } from '@/test/hostRenderer'

const mocks = vi.hoisted(() => ({
  teamApi: { uploadDutyBatch: vi.fn() },
  swal: { showWarning: vi.fn(), showError: vi.fn(), toastSuccess: vi.fn() },
}))
vi.mock('@/i18n', () => ({ translateGlobal: (key: string) => key }))
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: (key: string) => key, te: () => false }) }))
vi.mock('@/composables/useSwal', () => ({ useSwal: () => mocks.swal }))
vi.mock('@/api/team', () => ({ teamApi: mocks.teamApi }))
vi.mock('@lucide/vue', () => {
  const icon = defineComponent({ setup: () => () => h('span') })
  return { X: icon, Loader2: icon, AlertCircle: icon }
})
vi.mock('@/components/common/BaseModal.vue', () => ({
  default: defineComponent({
    props: ['isOpen', 'closeOnBackdrop', 'closeOnEscape'],
    setup: (props, { slots }) => () => props.isOpen
      ? h('dialog', { 'data-close-on-backdrop': props.closeOnBackdrop, 'data-close-on-escape': props.closeOnEscape }, slots.default?.())
      : null,
  }),
}))

const { default: BatchUploadModal } = await import('./BatchUploadModal.vue')

async function settle() {
  for (let i = 0; i < 10; i++) await Promise.resolve()
  await nextTick()
}
function deferred<T>() {
  let resolve!: (value: T) => void
  const promise = new Promise<T>((yes) => { resolve = yes })
  return { promise, resolve }
}
function mountBatch() {
  const state = reactive({ isOpen: true, saving: false })
  const mounted = mountHost(createHostWrapper(() => h(BatchUploadModal, {
    isOpen: state.isOpen,
    teamId: 7,
    saving: state.saving,
    onClose: () => { state.isOpen = false },
    'onUpdate:saving': (value: boolean) => { state.saving = value },
  })))
  return { ...mounted, state }
}
function fileInput(root: HostNode) {
  return findHostNode(root, node => node.type === 'input' && node.props.type === 'file')!
}
function numberInputs(root: HostNode) {
  return findHostNodes(root, node => node.type === 'input' && node.props.type === 'number')
}
function buttonWithText(root: HostNode, text: string) {
  return findHostNode(root, node => node.type === 'button' && hostText(node).trim() === text)
}
function inlineErrorText(root: HostNode) {
  const node = findHostNode(root, candidate => String(candidate.props.class ?? '').includes('modal-inline-error'))
  return node ? hostText(node).trim() : null
}
function chooseFile(root: HostNode) {
  triggerHost(fileInput(root), 'onChange', { target: { files: [new Blob(['x']) as unknown as File] } })
}

describe('BatchUploadModal', () => {
  beforeEach(() => {
    vi.clearAllMocks()
  })

  it('pairs cancel with the accent upload button', () => {
    const { root } = mountBatch()
    const cancel = buttonWithText(root, 'common.actions.cancel')
    const upload = buttonWithText(root, 'common.actions.upload')
    expect(String(cancel?.props.class)).toContain('m-btn m-btn-outline')
    expect(String(upload?.props.class)).toContain('m-btn m-btn-primary')
    expect(buttonWithText(root, 'common.actions.close')).toBeNull()
  })

  it('marks the file and period invalid only after they are touched', async () => {
    const { root } = mountBatch()
    expect(fileInput(root).props['aria-invalid']).toBe(false)
    const [year] = numberInputs(root)
    triggerHost(year!, 'onInput', { target: { value: '1999' } })
    await settle()
    expect(numberInputs(root)[0]!.props['aria-invalid']).toBe(false)

    triggerHost(fileInput(root), 'onBlur')
    triggerHost(numberInputs(root)[0]!, 'onBlur')
    await settle()
    expect(fileInput(root).props['aria-invalid']).toBe(true)
    expect(numberInputs(root)[0]!.props['aria-invalid']).toBe(true)
    expect(numberInputs(root)[1]!.props['aria-invalid']).toBe(true)
  })

  it('shows a rejected upload inline and clears it after a change', async () => {
    mocks.teamApi.uploadDutyBatch.mockRejectedValue(new Error('boom'))
    const { root, state } = mountBatch()
    chooseFile(root)
    await settle()
    triggerHost(buttonWithText(root, 'common.actions.upload')!, 'onClick')
    await settle()

    expect(inlineErrorText(root)).toBe('team.batchUpload.failed')
    expect(mocks.swal.showError).not.toHaveBeenCalled()
    expect(state.isOpen).toBe(true)

    chooseFile(root)
    await settle()
    expect(inlineErrorText(root)).toBeNull()
  })

  it('rejects a file over the upload limit before sending it', async () => {
    const { root } = mountBatch()
    const tooLarge = { name: 'duty.xlsx', size: 10 * 1024 * 1024 - 64 * 1024 + 1 } as File
    triggerHost(fileInput(root), 'onChange', { target: { files: [tooLarge] } })
    await settle()
    triggerHost(buttonWithText(root, 'common.actions.upload')!, 'onClick')
    await settle()

    expect(mocks.teamApi.uploadDutyBatch).not.toHaveBeenCalled()
    expect(inlineErrorText(root)).toBe('attachmentValidation.tooLargeFile')
  })

  it('shows an unsuccessful result inline', async () => {
    mocks.teamApi.uploadDutyBatch.mockResolvedValue({ data: { result: false } })
    const { root } = mountBatch()
    chooseFile(root)
    await settle()
    triggerHost(buttonWithText(root, 'common.actions.upload')!, 'onClick')
    await settle()

    expect(inlineErrorText(root)).toBe('team.batchUpload.failed')
    expect(mocks.swal.showError).not.toHaveBeenCalled()
  })

  it('blocks dismissal while the upload is pending', async () => {
    const request = deferred<{ data: { result: boolean } }>()
    mocks.teamApi.uploadDutyBatch.mockReturnValue(request.promise)
    const { root, state } = mountBatch()
    chooseFile(root)
    await settle()
    triggerHost(buttonWithText(root, 'common.actions.upload')!, 'onClick')
    await settle()

    const dialog = findHostNode(root, node => node.type === 'dialog')!
    expect(dialog.props['data-close-on-backdrop']).toBe(false)
    expect(dialog.props['data-close-on-escape']).toBe(false)
    const cancel = buttonWithText(root, 'common.actions.cancel')!
    expect(cancel.props.disabled).toBe(true)
    triggerHost(cancel, 'onClick')
    await settle()
    expect(state.isOpen).toBe(true)

    request.resolve({ data: { result: true } })
    await settle()
    expect(mocks.swal.toastSuccess).toHaveBeenCalledWith('team.batchUpload.success')
    expect(state.isOpen).toBe(false)
  })
})
