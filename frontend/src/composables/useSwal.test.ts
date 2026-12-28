import { beforeEach, describe, expect, it, vi } from 'vitest'

const mocks = vi.hoisted(() => ({
  fire: vi.fn(),
  toastFire: vi.fn(),
  translateGlobal: vi.fn((key: string, values?: Record<string, unknown>) =>
    values ? `translated:${key}:${JSON.stringify(values)}` : `translated:${key}`),
}))

vi.mock('sweetalert2', () => ({
  default: {
    fire: mocks.fire,
    mixin: vi.fn(() => ({ fire: mocks.toastFire })),
  },
}))

vi.mock('@/i18n', () => ({
  translateGlobal: mocks.translateGlobal,
}))

import { useSwal } from './useSwal'

describe('useSwal', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    mocks.fire.mockResolvedValue({ isConfirmed: true })
  })

  it('keeps the shared delete label when no custom label is provided', async () => {
    const { confirmDelete } = useSwal()

    await expect(confirmDelete('Delete this item?')).resolves.toBe(true)

    expect(mocks.fire).toHaveBeenCalledWith(expect.objectContaining({
      title: 'translated:common.swal.confirmDelete',
      confirmButtonText: 'translated:common.actions.delete',
      focusCancel: true,
      focusConfirm: false,
    }))
  })

  it('uses a caller-provided destructive action label', async () => {
    const { confirmDelete } = useSwal()

    await expect(confirmDelete(
      'Disconnect this account?',
      'Disconnect account',
      'Disconnect',
    )).resolves.toBe(true)

    expect(mocks.fire).toHaveBeenCalledWith(expect.objectContaining({
      title: 'Disconnect account',
      confirmButtonText: 'Disconnect',
    }))
  })

  it('uses the dialog title as the default confirm action label', async () => {
    const { confirm } = useSwal()

    await expect(confirm('Remove this item?', 'Remove item')).resolves.toBe(true)

    expect(mocks.fire).toHaveBeenCalledWith(expect.objectContaining({
      title: 'Remove item',
      confirmButtonText: 'Remove item',
    }))
  })

  it('can disable dialog animations for immediate confirmations', async () => {
    const { confirm } = useSwal()

    await expect(confirm(
      'Discard unsaved changes?',
      'Unsaved changes',
      'Discard',
      'Cancel',
      { animation: false },
    )).resolves.toBe(true)

    expect(mocks.fire).toHaveBeenCalledWith(expect.objectContaining({
      animation: false,
    }))
  })

  it.each(['toastSuccess', 'toastInfo', 'toastError'] as const)(
    '%s renders the message as text, not HTML',
    async (toast) => {
      const message = 'Sent to <img src=x onerror=alert(1)>.'

      await useSwal()[toast](message)

      const options = mocks.toastFire.mock.calls[0]![0]
      expect(options.titleText).toBe(message)
      expect(options).not.toHaveProperty('title')
      expect(options).not.toHaveProperty('html')
    },
  )

  it('returns the selected three-way choice with custom labels', async () => {
    mocks.fire.mockResolvedValue({ isDenied: true })
    const { choose } = useSwal()

    await expect(choose(
      'Disclosure',
      'Use AI?',
      'Consent and use AI',
      'Save without AI',
    )).resolves.toBe('deny')

    expect(mocks.fire).toHaveBeenCalledWith(expect.objectContaining({
      showDenyButton: true,
      confirmButtonText: 'Consent and use AI',
      denyButtonText: 'Save without AI',
    }))
  })

  // Three long labels cannot share one non-wrapping row on a phone, so the phone CSS stacks them.
  it('marks three-way choices so phones can stack their buttons', async () => {
    const { choose } = useSwal()

    await choose('Disclosure', 'Use AI?', 'Consent and use AI', 'Save without AI')

    expect(mocks.fire).toHaveBeenCalledWith(expect.objectContaining({
      customClass: { popup: 'dp-swal-choice' },
    }))
  })

  describe('confirmAction', () => {
    it('asks a titled question with a short verb and the shared cancel label', async () => {
      const { confirmAction } = useSwal()

      await expect(confirmAction({
        title: 'friends.confirm.deleteTitle',
        message: 'friends.confirm.deleteMessage',
        params: { name: 'Kim' },
        confirmLabel: 'common.actions.delete',
      })).resolves.toBe(true)

      const options = mocks.fire.mock.calls[0]![0]
      expect(options).toMatchObject({
        titleText: 'translated:friends.confirm.deleteTitle:{"name":"Kim"}',
        text: 'translated:friends.confirm.deleteMessage:{"name":"Kim"}',
        showCancelButton: true,
        focusCancel: false,
        focusConfirm: true,
        confirmButtonText: 'translated:common.actions.delete',
        cancelButtonText: 'translated:common.actions.cancel',
        confirmButtonColor: 'var(--dp-accent)',
        cancelButtonColor: 'var(--dp-bg-tertiary)',
      })
    })

    // Swal renders `title` and button labels as HTML; interpolated names must stay text.
    it('never routes interpolated copy through an HTML option', async () => {
      const { confirmAction } = useSwal()

      await confirmAction({
        title: 'friends.confirm.deleteTitle',
        params: { name: '<img src=x onerror=alert(1)>' },
        confirmLabel: 'common.actions.delete',
      })

      const options = mocks.fire.mock.calls[0]![0]
      expect(options).not.toHaveProperty('title')
      expect(options).not.toHaveProperty('html')
      expect(options.confirmButtonText).toBe('translated:common.actions.delete')
    })

    it('omits the body when there is no message', async () => {
      const { confirmAction } = useSwal()

      await confirmAction({ title: 'a.title', confirmLabel: 'a.confirm' })

      expect(mocks.fire.mock.calls[0]![0]).not.toHaveProperty('text')
    })

    it('marks destructive actions as dangerous and defaults Enter to cancel', async () => {
      const { confirmAction } = useSwal()

      await confirmAction({
        title: 'a.title',
        confirmLabel: 'common.actions.delete',
        cancelLabel: 'a.keep',
        destructive: true,
        animation: false,
      })

      expect(mocks.fire).toHaveBeenCalledWith(expect.objectContaining({
        icon: 'warning',
        focusCancel: true,
        focusConfirm: false,
        confirmButtonColor: 'var(--dp-danger-hover)',
        cancelButtonText: 'translated:a.keep',
        animation: false,
      }))
    })

    it('resolves false when the dialog is dismissed or cancelled', async () => {
      mocks.fire.mockResolvedValue({ isConfirmed: false, isDismissed: true })
      const { confirmAction } = useSwal()

      await expect(confirmAction({ title: 'a.title', confirmLabel: 'a.confirm' })).resolves.toBe(false)
    })
  })
})
