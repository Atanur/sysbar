import Testing
@testable import SysbarCore

@Suite struct LocalCardTests {
    @Test func savedCardArrangementsDropTheRemovedLoadCard() {
        let arrangement = Arrangement<LocalCard>(
            storedOrder: ["network", "load", "cpu", "gpu", "memory", "power", "disk"],
            storedSelection: ["load", "cpu", "network"],
            defaultSelection: LocalCard.allCases, emptyMeansDefault: false
        )
        #expect(arrangement.order == [.network, .cpu, .gpu, .memory, .power, .disk])
        #expect(arrangement.selected == [.network, .cpu])
    }

    @Test func localCardsKeepTheStoredNamesOfTheMetrics() {
        #expect(MenuBarMetric.allCases.map(\.rawValue) == LocalCard.allCases.map(\.rawValue))
    }
}
