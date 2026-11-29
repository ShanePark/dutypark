package com.tistory.shanepark.dutypark.admin.exception

import com.tistory.shanepark.dutypark.common.exceptions.DutyparkException

class AdminConflictException(code: String) : DutyparkException(code, null) {
    override val errorCode: Int = 409
}
