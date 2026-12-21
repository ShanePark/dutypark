import type {
  InquiryStatus,
  UpdateInquiryStatusRequest,
} from '@/types/adminModeration'

/** The server timestamps every answer it receives, so send one only when its text changed. */
export function buildInquiryUpdateRequest(
  status: InquiryStatus,
  memo: string,
  answer: string,
  previousAnswer: string | null,
): UpdateInquiryStatusRequest {
  const normalizedAnswer = answer.trim()
  const normalizedPreviousAnswer = previousAnswer?.trim() ?? ''

  return {
    status,
    // Always send the box contents: an emptied box must clear the stored memo, not be treated as "keep".
    memo: memo.trim(),
    answer: normalizedAnswer && normalizedAnswer !== normalizedPreviousAnswer
      ? normalizedAnswer
      : undefined,
  }
}
