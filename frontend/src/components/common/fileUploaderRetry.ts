// Uppy retries every failed upload by default, which re-sends the whole file even for
// definitive rejections such as 413 (too large) or 400 (blocked extension).
// Retry only when the request never got a response (status 0) or the server signals a
// transient condition.
export function shouldRetryAttachmentUpload(xhr: Pick<XMLHttpRequest, 'status'>): boolean {
  const { status } = xhr
  return status === 0 || status === 408 || status === 429 || status >= 500
}
