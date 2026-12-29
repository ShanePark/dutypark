import Swal from 'sweetalert2'
import { translateGlobal } from '@/i18n'

function readCssVar(name: string, fallback: string): string {
  if (typeof window === 'undefined') return fallback
  const value = getComputedStyle(document.documentElement).getPropertyValue(name).trim()
  return value || fallback
}

function getSwalColors() {
  return {
    confirmButtonColor: readCssVar('--dp-accent', 'var(--dp-accent)'),
    cancelButtonColor: readCssVar('--dp-bg-tertiary', 'var(--dp-bg-tertiary)'),
    dangerButtonColor: readCssVar('--dp-danger-hover', 'var(--dp-danger-hover)'),
  }
}

const Toast = Swal.mixin({
  toast: true,
  position: 'top-end',
  showConfirmButton: false,
  timer: 2000,
  timerProgressBar: false,
  showClass: {
    popup: 'swal2-show',
  },
  hideClass: {
    popup: 'swal2-hide',
  },
  customClass: {
    popup: 'colored-toast',
  },
})

export interface ConfirmActionOptions {
  /** i18n key: a question naming the target, e.g. "친구를 삭제할까요?". */
  title: string
  /** i18n key for an optional body line. */
  message?: string
  /** Interpolation values for `title` and `message`. */
  params?: Record<string, unknown>
  /** i18n key: a short verb such as 삭제 / Remove. Labels are rendered as HTML by Swal, so they are never interpolated. */
  confirmLabel: string
  /** i18n key; defaults to 취소 / Cancel. */
  cancelLabel?: string
  destructive?: boolean
  animation?: boolean
}

export function useSwal() {
  type ChoiceResult = 'confirm' | 'deny' | 'cancel'

  const showError = (message: string, title = translateGlobal('common.swal.error')) => {
    const colors = getSwalColors()
    return Swal.fire({
      icon: 'error',
      title,
      text: message,
      confirmButtonText: translateGlobal('common.actions.confirm'),
      confirmButtonColor: colors.confirmButtonColor,
    })
  }

  const showWarning = (message: string, title = translateGlobal('common.swal.warning')) => {
    const colors = getSwalColors()
    return Swal.fire({
      icon: 'warning',
      title,
      text: message,
      confirmButtonText: translateGlobal('common.actions.confirm'),
      confirmButtonColor: colors.confirmButtonColor,
    })
  }

  const showSuccess = (message: string, title = translateGlobal('common.swal.success')) => {
    const colors = getSwalColors()
    return Swal.fire({
      icon: 'success',
      title,
      text: message,
      confirmButtonText: translateGlobal('common.actions.confirm'),
      confirmButtonColor: colors.confirmButtonColor,
    })
  }

  const showInfo = (message: string, title = translateGlobal('common.swal.info')) => {
    const colors = getSwalColors()
    return Swal.fire({
      icon: 'info',
      title,
      text: message,
      confirmButtonText: translateGlobal('common.actions.confirm'),
      confirmButtonColor: colors.confirmButtonColor,
    })
  }

  const confirm = (
    message: string,
    title = translateGlobal('common.swal.confirm'),
    confirmButtonText = title,
    cancelButtonText = translateGlobal('common.actions.cancel'),
    options: { animation?: boolean } = {},
  ) => {
    const colors = getSwalColors()
    return Swal.fire({
      icon: 'question',
      title,
      text: message,
      showCancelButton: true,
      confirmButtonText,
      cancelButtonText,
      confirmButtonColor: colors.confirmButtonColor,
      cancelButtonColor: colors.cancelButtonColor,
      ...(options.animation === undefined ? {} : { animation: options.animation }),
    }).then((result) => result.isConfirmed)
  }

  const choose = (
    message: string,
    title: string,
    confirmButtonText: string,
    denyButtonText: string,
    cancelButtonText = translateGlobal('common.actions.cancel'),
  ): Promise<ChoiceResult> => {
    const colors = getSwalColors()
    return Swal.fire({
      icon: 'question',
      title,
      text: message,
      showConfirmButton: true,
      showDenyButton: true,
      showCancelButton: true,
      confirmButtonText,
      denyButtonText,
      cancelButtonText,
      confirmButtonColor: colors.confirmButtonColor,
      denyButtonColor: colors.cancelButtonColor,
      cancelButtonColor: colors.cancelButtonColor,
      customClass: { popup: 'dp-swal-choice' },
    }).then((result) => {
      if (result.isConfirmed) return 'confirm'
      if (result.isDenied) return 'deny'
      return 'cancel'
    })
  }

  const confirmDelete = (
    message: string,
    title = translateGlobal('common.swal.confirmDelete'),
    confirmButtonText = translateGlobal('common.actions.delete'),
  ) => {
    const colors = getSwalColors()
    return Swal.fire({
      icon: 'warning',
      title,
      text: message,
      showCancelButton: true,
      focusCancel: true,
      focusConfirm: false,
      confirmButtonText,
      cancelButtonText: translateGlobal('common.actions.cancel'),
      confirmButtonColor: colors.dangerButtonColor,
      cancelButtonColor: colors.cancelButtonColor,
    }).then((result) => result.isConfirmed)
  }

  // The title and body may interpolate user-provided names, so they go through text-only options
  // (titleText, text), never the HTML ones.
  const confirmAction = ({
    title,
    message,
    params,
    confirmLabel,
    cancelLabel = 'common.actions.cancel',
    destructive = false,
    animation,
  }: ConfirmActionOptions): Promise<boolean> => {
    const colors = getSwalColors()
    return Swal.fire({
      icon: destructive ? 'warning' : 'question',
      titleText: translateGlobal(title, params),
      ...(message === undefined ? {} : { text: translateGlobal(message, params) }),
      showCancelButton: true,
      focusCancel: destructive,
      focusConfirm: !destructive,
      confirmButtonText: translateGlobal(confirmLabel),
      cancelButtonText: translateGlobal(cancelLabel),
      confirmButtonColor: destructive ? colors.dangerButtonColor : colors.confirmButtonColor,
      cancelButtonColor: colors.cancelButtonColor,
      ...(animation === undefined ? {} : { animation }),
    }).then((result) => result.isConfirmed)
  }

  // Toast messages often interpolate user-provided names, so they must stay text (titleText), never HTML.
  // The success check icon is drawn by CSS on .colored-toast-success.
  const toastSuccess = (message: string) => {
    return Toast.fire({
      icon: undefined,
      titleText: message,
      customClass: {
        popup: 'colored-toast colored-toast-success',
      },
    })
  }

  const toastInfo = (message: string) => {
    return Toast.fire({
      icon: undefined,
      titleText: message,
      customClass: {
        popup: 'colored-toast colored-toast-info',
      },
    })
  }

  const toastError = (message: string) => {
    return Toast.fire({
      icon: undefined,
      titleText: message,
      customClass: {
        popup: 'colored-toast colored-toast-error',
      },
    })
  }

  return {
    showError,
    showWarning,
    showSuccess,
    showInfo,
    confirm,
    confirmAction,
    choose,
    confirmDelete,
    toastSuccess,
    toastInfo,
    toastError,
  }
}
