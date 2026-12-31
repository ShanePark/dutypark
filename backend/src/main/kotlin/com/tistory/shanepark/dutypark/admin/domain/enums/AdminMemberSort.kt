package com.tistory.shanepark.dutypark.admin.domain.enums

import org.springframework.data.domain.Sort

enum class AdminMemberSort(val defaultDirection: Sort.Direction) {
    LAST_ACTIVE(Sort.Direction.DESC),
    JOINED(Sort.Direction.DESC),
    NAME(Sort.Direction.ASC),
}
