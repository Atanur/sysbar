import Testing
@testable import SysbarCore

@Suite struct WelcomeStepTests {
    @Test func theStepsGoInOrderAndStopAtEachEnd() {
        #expect(WelcomeStep.hello.previous == nil)
        #expect(WelcomeStep.hello.next == .placement)
        #expect(WelcomeStep.features.previous == .placement)
        #expect(WelcomeStep.features.next == .windows)
        #expect(WelcomeStep.finish.next == nil)
    }

    @Test func onlyTheChoicesAreNumbered() {
        #expect(WelcomeStep.hello.number == nil)
        #expect(WelcomeStep.allCases.compactMap(\.number) == [1, 2, 3, 4])
        #expect(WelcomeStep.choiceCount == 4)
    }
}
