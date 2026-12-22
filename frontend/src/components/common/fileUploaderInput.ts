/** Text items are left alone so that a normal text paste still reaches the focused control. */
export function extractClipboardImageFiles(
  dataTransfer: Pick<DataTransfer, 'files' | 'items'> | null | undefined,
): File[] {
  const itemFiles = Array.from(dataTransfer?.items ?? [])
    .filter((item) => item.kind === 'file' && item.type.toLowerCase().startsWith('image/'))
    .flatMap((item) => {
      try {
        const file = item.getAsFile()
        return file ? [file] : []
      } catch {
        return []
      }
    })

  const images = itemFiles.length > 0
    ? itemFiles
    : Array.from(dataTransfer?.files ?? []).filter((file) => file.type.startsWith('image/'))
  const timestamp = Date.now()

  return images.map((file, index) => ensureClipboardImageName(file, timestamp, index))
}

function ensureClipboardImageName(file: File, timestamp: number, index: number): File {
  if (file.name.trim()) return file

  const mimeSubtype = file.type.split('/')[1]?.split('+')[0]?.toLowerCase() ?? ''
  const extension = /^[a-z0-9]+$/.test(mimeSubtype)
    ? (mimeSubtype === 'jpeg' ? 'jpg' : mimeSubtype)
    : 'png'

  return new File([file], `pasted-image-${timestamp}-${index + 1}.${extension}`, {
    type: file.type,
    lastModified: file.lastModified,
  })
}

type ClipboardDataTransfer = Pick<DataTransfer, 'items' | 'types'>

const nonTextInputTypes = new Set([
  'button',
  'checkbox',
  'color',
  'date',
  'datetime-local',
  'file',
  'hidden',
  'image',
  'month',
  'number',
  'radio',
  'range',
  'reset',
  'submit',
  'time',
  'week',
])

function isTextInputElement(target: EventTarget | null | undefined): boolean {
  if (!target || typeof target !== 'object') return false

  const element = target as {
    tagName?: unknown
    type?: unknown
    contentEditable?: unknown
    isContentEditable?: unknown
    parentElement?: unknown
    getAttribute?: (name: string) => string | null
  }

  if (element.isContentEditable === true || element.contentEditable === 'true') return true

  const tagName = typeof element.tagName === 'string' ? element.tagName.toLowerCase() : ''
  if (tagName === 'textarea') return true
  if (tagName === 'input') {
    const inputType = typeof element.type === 'string'
      ? element.type.toLowerCase()
      : element.getAttribute?.('type')?.toLowerCase() ?? 'text'
    return !nonTextInputTypes.has(inputType)
  }

  const parent = element.parentElement
  if (parent && typeof parent === 'object') {
    const parentElement = parent as {
      contentEditable?: unknown
      isContentEditable?: unknown
    }
    if (parentElement.isContentEditable === true || parentElement.contentEditable === 'true') {
      return true
    }
  }

  return false
}

/** `types` covers browsers that omit items from ClipboardEvent.clipboardData. */
function hasClipboardText(dataTransfer: ClipboardDataTransfer | null | undefined): boolean {
  if (!dataTransfer) return false
  if (Array.from(dataTransfer.items ?? []).some((item) => item.kind === 'string')) return true

  return Array.from(dataTransfer.types ?? []).some((type) => type.toLowerCase().startsWith('text/'))
}

/**
 * False when the paste carries text for a focused text control, so its normal insertion still
 * happens. FileUploader uploads the image files either way.
 */
export function shouldPreventClipboardDefault(
  target: EventTarget | null | undefined,
  dataTransfer: ClipboardDataTransfer | null | undefined,
): boolean {
  if (!hasClipboardText(dataTransfer)) return true
  return !isTextInputElement(target)
}

/**
 * False for text and link drags, so they keep working inside form controls. Some browsers expose
 * a file item before they populate `dataTransfer.files`.
 */
export function hasDroppedFiles(
  dataTransfer: Pick<DataTransfer, 'files' | 'items' | 'types'> | null | undefined,
): boolean {
  if (!dataTransfer) return false
  if (dataTransfer.files.length > 0) return true
  if (Array.from(dataTransfer.items).some((item) => item.kind === 'file')) return true
  return Array.from(dataTransfer.types).includes('Files')
}

/**
 * An image dragged from another browser window may expose only file DataTransferItems. Prefer the
 * FileList so items are not queried twice.
 */
export function extractDroppedFiles(
  dataTransfer: Pick<DataTransfer, 'files' | 'items'> | null | undefined,
): File[] {
  const files = Array.from(dataTransfer?.files ?? [])
  if (files.length > 0) return files

  return Array.from(dataTransfer?.items ?? [])
    .filter((item) => item.kind === 'file')
    .flatMap((item) => {
      try {
        const file = item.getAsFile()
        return file ? [file] : []
      } catch {
        return []
      }
    })
}
