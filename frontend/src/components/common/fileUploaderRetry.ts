// Uppy retries every failed upload by default, which re-sends the whole file even for
// definitive rejections such as 413 (too large) or 400 (blocked extension). Status 0 means
// no response arrived.
export function shouldRetryAttachmentUpload(xhr: Pick<XMLHttpRequest, 'status'>): boolean {
  const { status } = xhr
  return status === 0 || status === 408 || status === 429 || status >= 500
}
