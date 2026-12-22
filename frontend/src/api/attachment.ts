import apiClient from './client'
import { translateGlobal } from '@/i18n'
import type {
  AttachmentContextType,
  AttachmentDto,
  CreateSessionRequest,
  CreateSessionResponse,
  NormalizedAttachment,
} from '@/types'

export const attachmentValidation = {
  // Matches dutypark.storage.max-file-size: the proxy's 10 MiB body limit minus 64 KiB for the multipart envelope.
  maxFileSizeBytes: 10 * 1024 * 1024 - 64 * 1024,
  maxFileSizeLabel: '10MB',
  tooLargeMessage(filename?: string): string {
    return filename
      ? translateGlobal('attachmentValidation.tooLargeFile', { filename, size: this.maxFileSizeLabel })
      : translateGlobal('attachmentValidation.tooLargeGeneric', { size: this.maxFileSizeLabel })
  },
  blockedExtensionMessage(filename?: string): string {
    return filename
      ? translateGlobal('attachmentValidation.blockedExtensionFile', { filename })
      : translateGlobal('attachmentValidation.blockedExtensionGeneric')
  },
}

export function normalizeAttachment(dto: AttachmentDto): NormalizedAttachment {
  return {
    id: dto.id,
    name: dto.originalFilename,
    originalFilename: dto.originalFilename,
    contentType: dto.contentType,
    size: dto.size,
    thumbnailUrl: dto.thumbnailUrl,
    downloadUrl: dto.id ? `/api/attachments/${dto.id}/download` : null,
    isImage: dto.contentType ? dto.contentType.startsWith('image/') : false,
    hasThumbnail: dto.hasThumbnail,
    orderIndex: dto.orderIndex,
    createdAt: dto.createdAt,
    createdBy: dto.createdBy,
    previewUrl: null,
  }
}

export function getDownloadUrl(
  attachment: NormalizedAttachment | AttachmentDto,
  inline = false
): string | null {
  const id = attachment.id
  if (!id) return null
  const baseUrl = `/api/attachments/${id}/download`
  return inline ? `${baseUrl}?inline=true` : baseUrl
}

export function formatBytes(bytes: number): string {
  if (!bytes) return '0 Bytes'
  const k = 1024
  const sizes = ['Bytes', 'KB', 'MB', 'GB']
  const i = Math.floor(Math.log(bytes) / Math.log(k))
  return `${Math.round((bytes / Math.pow(k, i)) * 100) / 100} ${sizes[i]}`
}

export function getFileExtension(filename: string): string {
  if (!filename || filename.indexOf('.') === -1) {
    return ''
  }
  return filename.split('.').pop()?.toLowerCase() || ''
}

const ICON_BY_EXTENSION: Record<string, string> = {
  pdf: 'file-text',
  doc: 'file-text',
  docx: 'file-text',
  xls: 'file-spreadsheet',
  xlsx: 'file-spreadsheet',
  csv: 'file-spreadsheet',
  ppt: 'file-text',
  pptx: 'file-text',
  txt: 'file-text',
  md: 'file-text',
  json: 'file-code',
  xml: 'file-code',
  html: 'file-code',
  js: 'file-code',
  ts: 'file-code',
  mp3: 'file-audio',
  wav: 'file-audio',
  mp4: 'file-video',
  mov: 'file-video',
  avi: 'file-video',
  jpg: 'image',
  jpeg: 'image',
  png: 'image',
  gif: 'image',
  webp: 'image',
  svg: 'image',
  zip: 'file-archive',
  rar: 'file-archive',
  '7z': 'file-archive',
}

// Returns a lucide icon name.
export function getAttachmentIcon(
  attachment: NormalizedAttachment | AttachmentDto | { originalFilename?: string; contentType?: string }
): string {
  const filename = ('originalFilename' in attachment ? attachment.originalFilename : '') || ''
  const contentType = attachment.contentType || ''

  const ext = getFileExtension(filename)
  if (ext && ICON_BY_EXTENSION[ext]) {
    return ICON_BY_EXTENSION[ext]
  }

  if (contentType.startsWith('image/')) return 'image'
  if (contentType.startsWith('video/')) return 'file-video'
  if (contentType.startsWith('audio/')) return 'file-audio'
  if (contentType.includes('pdf')) return 'file-text'

  return 'file'
}

export function validateFile(file: File): { valid: boolean; message?: string } {
  if (!file) {
    return { valid: false, message: translateGlobal('attachmentValidation.missingFile') }
  }
  if (file.size > attachmentValidation.maxFileSizeBytes) {
    return {
      valid: false,
      message: attachmentValidation.tooLargeMessage(file.name),
    }
  }
  return { valid: true }
}

export async function fetchAuthenticatedImage(url: string): Promise<string | null> {
  try {
    const response = await fetch(url, {
      credentials: 'include',
    })
    if (!response.ok) return null
    const blob = await response.blob()
    return URL.createObjectURL(blob)
  } catch {
    return null
  }
}

export const attachmentApi = {
  createSession: async (request: CreateSessionRequest): Promise<CreateSessionResponse> => {
    const response = await apiClient.post<CreateSessionResponse>('/attachments/sessions', request)
    return response.data
  },

  discardSession: async (sessionId: string): Promise<void> => {
    await apiClient.delete(`/attachments/sessions/${sessionId}`)
  },

  listAttachments: async (
    contextType: AttachmentContextType,
    contextId: string
  ): Promise<NormalizedAttachment[]> => {
    const response = await apiClient.get<AttachmentDto[]>('/attachments', {
      params: { contextType, contextId },
    })
    return response.data.map(normalizeAttachment)
  },
}
