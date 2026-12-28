import { describe, expect, it } from 'vitest'
import fileUploader from './FileUploader.vue?raw'

describe('FileUploader interaction contract', () => {
  it('uses the compact file choice only for an idle, empty schedule in a short desktop window', () => {
    expect(fileUploader).toContain("'drop-zone--compact': contextType === 'SCHEDULE' && !hasAttachments && !isDragging")
    expect(fileUploader).toMatch(/@media \(min-width: 640px\) and \(max-height: 50rem\)\s*\{\s*\.drop-zone--compact\s*\{[^}]*flex-direction: row;/)
    expect(fileUploader).toMatch(/\.drop-zone--compact \.drop-text-desktop\s*\{[^}]*display: none;/)
    expect(fileUploader).toMatch(/\.drop-zone--compact \.drop-text-compact\s*\{[^}]*display: inline;/)
    expect(fileUploader).toContain("t('fileUploader.chooseFile')")
    expect(fileUploader).toContain("t('fileUploader.maxSize', { size: attachmentValidation.maxFileSizeLabel })")
  })

  it('opens the file picker from a native non-submit button for keyboard and touch input', () => {
    expect(fileUploader).toMatch(/<button\s+type="button"\s+class="drop-zone cursor-pointer"[^>]*@click="fileInputRef\?\.click\(\)"/)
  })

  it('handles clipboard and drop input through the common Uppy path', () => {
    expect(fileUploader).toContain('extractClipboardImageFiles')
    expect(fileUploader).toContain('extractDroppedFiles')
    expect(fileUploader).toContain('hasDroppedFiles')
    expect(fileUploader).toContain('shouldPreventClipboardDefault')
    expect(fileUploader).toContain('function addFilesToUppy(files: File[])')
    expect(fileUploader).toContain('event.preventDefault()')
    expect(fileUploader).toContain('function handleDialogPaste(event: ClipboardEvent)')
    expect(fileUploader).toContain('if (files.length === 0) return')
  })

  it('binds and removes listeners on the nearest modal dialog', () => {
    expect(fileUploader).toContain("closest<HTMLElement>('[role=\"dialog\"]')")
    expect(fileUploader).toContain("dialogElement.addEventListener('dragover'")
    expect(fileUploader).toContain("dialogElement.addEventListener('drop'")
    expect(fileUploader).toContain("dialogElement.addEventListener('paste'")
    expect(fileUploader).toContain("window.addEventListener('dragend'")
    expect(fileUploader).toContain("window.addEventListener('drop'")
    expect(fileUploader).toContain("dialogElement.removeEventListener('dragover'")
    expect(fileUploader).toContain("dialogElement.removeEventListener('drop'")
    expect(fileUploader).toContain("dialogElement.removeEventListener('paste'")
    expect(fileUploader).toContain("window.removeEventListener('dragend'")
    expect(fileUploader).toContain("window.removeEventListener('drop'")
    expect(fileUploader).toContain('detachDialogListeners()')
  })

  it('scrolls to newly added files and highlights completed uploads', () => {
    expect(fileUploader).toContain('nextTick')
    expect(fileUploader).toContain("block: 'nearest'")
    expect(fileUploader).toContain("behavior: prefersReducedMotion() ? 'auto' : 'smooth'")
    expect(fileUploader).toContain('highlightAttachment(normalized.id)')
    expect(fileUploader).toContain('highlightTimers')
    expect(fileUploader).toContain('attachment-item--highlighted')
    expect(fileUploader).toContain('@media (prefers-reduced-motion: reduce)')
  })

  it('shows a modal-wide drop affordance while dragging files', () => {
    expect(fileUploader).toContain('const dialogTarget = shallowRef<HTMLElement | null>(null)')
    expect(fileUploader).toContain("dialogElement.classList.add('file-uploader-dialog')")
    expect(fileUploader).toContain("dialogElement.classList.remove('file-uploader-dialog')")
    expect(fileUploader).toContain('<Teleport v-if="isDragging && dialogTarget" :to="dialogTarget">')
    expect(fileUploader).toContain('class="file-uploader-drop-overlay"')
    expect(fileUploader).toContain('pointer-events: none')
    expect(fileUploader).toContain("t('fileUploader.dropOverlay')")
  })

  it('retries uploads only when a retry can help', () => {
    expect(fileUploader).toContain("import { shouldRetryAttachmentUpload } from './fileUploaderRetry'")
    expect(fileUploader).toContain('shouldRetry: shouldRetryAttachmentUpload,')
  })

  it('does not log restriction errors that restriction-failed already reports', () => {
    expect(fileUploader).toContain('if (!(e instanceof RestrictionError))')
  })
})
