package com.tistory.shanepark.dutypark.common.slack

/**
 * 외부 운영 채널로 나가는 알림. 고정 문구, 운영 enum, 팀이 관리하는 라벨(팀 이름, 근무 유형 이름)만 담는다.
 * 개인 정보(이름, 이메일, IP, 회원·record ID), 문의·신고·요청 본문, 예외 메시지와 stack trace 는 담지 않으며,
 * 그런 값을 실을 수 있는 필드는 의도적으로 제공하지 않는다.
 */
data class SlackEvent(
    val emoji: String,
    val title: String,
    val headline: String? = null,
    val chips: List<String> = emptyList(),
    val level: SlackEventLevel = SlackEventLevel.INFO,
)

/** 알림 왼쪽 색 막대로 나타내는 중요도. */
enum class SlackEventLevel(val color: String) {
    /** 평소 흐름대로 들어온 일 */
    INFO("#2eb886"),

    /** 사람이 확인해야 하는 일 */
    NOTICE("#e8a33d"),

    /** 지금 손대야 하는 일 */
    ALERT("#d64545"),

    /** 기록만 남기면 되는 일 */
    MUTED("#9aa4b2"),
}
