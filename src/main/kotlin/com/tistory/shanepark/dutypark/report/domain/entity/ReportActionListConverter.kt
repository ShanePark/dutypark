package com.tistory.shanepark.dutypark.report.domain.entity

import com.tistory.shanepark.dutypark.report.domain.enums.ReportAction
import jakarta.persistence.AttributeConverter
import jakarta.persistence.Converter

/** Stores the actions as a comma separated list; no actions is stored as NULL. */
@Converter
class ReportActionListConverter : AttributeConverter<List<ReportAction>, String?> {

    override fun convertToDatabaseColumn(attribute: List<ReportAction>?): String? {
        return attribute?.takeIf { it.isNotEmpty() }?.joinToString(",") { it.name }
    }

    override fun convertToEntityAttribute(dbData: String?): List<ReportAction> {
        return dbData?.split(',')
            ?.map(String::trim)
            ?.filter(String::isNotEmpty)
            ?.mapNotNull { name -> ReportAction.entries.firstOrNull { it.name == name } }
            .orEmpty()
    }
}
