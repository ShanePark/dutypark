import Testing
@testable import Dutypark

@MainActor
struct DutyPatternChangeTests {
    private let day = DutyPatternDutyTypeDTO(id: 4, name: "Day", color: "#3B82F6")
    private let night = DutyPatternDutyTypeDTO(id: 8, name: "Night", color: "#312E81")

    @Test
    func updateRequiresAChangedMappingOrHolidayRuleAndRestoresSavedTypes() {
        let pattern = DutyPatternDetailsDTO(
            days: [.init(weekday: .friday, dutyType: night), .init(weekday: .monday, dutyType: day)],
            holidayOff: false,
            effectiveFrom: DateOnly(rawValue: "2026-08-01")
        )
        var state = DutyPatternSelectionState(pattern: pattern, dutyTypes: [day, night])
        #expect(!state.hasChanges(holidayOff: false))
        #expect(state.hasChanges(holidayOff: true))
        state.select(day.id, for: .friday)
        #expect(state.hasChanges(holidayOff: false))
        state.toggle(.friday, defaultDutyTypeID: day.id)
        #expect(state.hasChanges(holidayOff: false))
        state.toggle(.friday, defaultDutyTypeID: day.id)
        #expect(state.dutyTypeID(for: .friday) == night.id)
        #expect(!state.hasChanges(holidayOff: false))
        #expect(state.hasHiddenSelection(visibleDutyTypes: [day]))
        state.toggle(.saturday, defaultDutyTypeID: day.id)
        #expect(state.hasChanges(holidayOff: false))
        #expect(state.dutyTypeID(for: .saturday) == day.id)
    }

    @Test
    func initialPatternCanSaveDefaultWeekdays() {
        let state = DutyPatternSelectionState(pattern: nil, dutyTypes: [day])
        #expect(state.hasChanges(holidayOff: true))
    }
}
