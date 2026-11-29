import Testing
@testable import Dutypark

struct DPModalHeaderTests {
    @Test
    func idleHeaderShowsAnEnabledCloseButtonAndNoBackButton() {
        let state = DPModalHeaderControlState(
            hasBack: false,
            isBackDisabled: false,
            isCloseDisabled: false,
            isWorking: false
        )

        #expect(!state.showsBack)
        #expect(!state.showsProgress)
        #expect(state.isCloseEnabled)
    }

    @Test
    func backHandlerShowsTheBackButton() {
        let state = DPModalHeaderControlState(
            hasBack: true,
            isBackDisabled: false,
            isCloseDisabled: false,
            isWorking: false
        )

        #expect(state.showsBack)
        #expect(state.isBackEnabled)
    }

    @Test
    func disabledFlagsDisableTheirOwnControlOnly() {
        let closeDisabled = DPModalHeaderControlState(
            hasBack: true,
            isBackDisabled: false,
            isCloseDisabled: true,
            isWorking: false
        )
        let backDisabled = DPModalHeaderControlState(
            hasBack: true,
            isBackDisabled: true,
            isCloseDisabled: false,
            isWorking: false
        )

        #expect(!closeDisabled.isCloseEnabled)
        #expect(closeDisabled.isBackEnabled)
        #expect(backDisabled.isCloseEnabled)
        #expect(!backDisabled.isBackEnabled)
    }

    @Test
    func workingReplacesCloseWithProgressAndLocksNavigation() {
        let state = DPModalHeaderControlState(
            hasBack: true,
            isBackDisabled: false,
            isCloseDisabled: false,
            isWorking: true
        )

        #expect(state.showsProgress)
        #expect(!state.isCloseEnabled)
        #expect(state.showsBack)
        #expect(!state.isBackEnabled)
    }
}
