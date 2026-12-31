package com.tistory.shanepark.dutypark.common.slack

/**
 * 슬랙은 서버 밖의 채널이므로 알림에 담는 사용자 입력은 여기서 한 번 걸러 보낸다.
 * 운영자가 상황을 판단할 만큼만 남긴다.
 */
object SlackTextMasking {

    const val EMPTY = "-"

    fun preview(text: String?, maxLength: Int): String {
        val trimmed = text?.trim()?.takeIf(String::isNotEmpty) ?: return EMPTY
        if (trimmed.length <= maxLength) {
            return trimmed
        }
        return trimmed.take(maxLength) + "… (+${trimmed.length - maxLength} chars)"
    }
}
