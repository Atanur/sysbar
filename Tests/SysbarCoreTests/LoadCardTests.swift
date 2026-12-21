import Foundation
import Testing
@testable import SysbarCore

@Suite struct LoadCardTests {
    private func sample(_ one: Double, _ five: Double = 0, _ fifteen: Double = 0, cores: Int = 4) -> LoadCardSample {
        LoadCardSample(load: LoadAverage(one: one, five: five, fifteen: fifteen), cores: cores)
    }

    @Test func loadIsAShareOfTheCores() {
        #expect(LoadPercent.fraction(2, cores: 8) == 0.25)
        #expect(LoadPercent.fraction(12, cores: 4) == 3)
    }

    @Test func loadHasNoShareWithoutACoreCount() {
        #expect(LoadPercent.fraction(1, cores: 0) == nil)
        #expect(LoadPercent.fraction(1, cores: -1) == nil)
    }

    @Test func graphStaysAtOneHundredPercentUntilASampleGoesOver() {
        #expect(LoadPercent.graphRange([]) == 0...1)
        #expect(LoadPercent.graphRange([0.1, 0.4]) == 0...1)
        #expect(LoadPercent.graphRange([0.2, 2.5, 1.1]) == 0...2.5)
    }

    @Test func cardShowsOneMinuteLargeAndAllThreeBeside() {
        let content = LoadCardContent(samples: [sample(1), sample(6, 2, 1)], isLinux: false)
        #expect(content.value == "150%")
        #expect(content.detail == "150% · 50% · 25%")
        #expect(content.note == "Cores: 4")
        #expect(content.series == [0.25, 1.5])
        #expect(content.range == 0...1.5)
        #expect(content.load == LoadLevel(fraction: 1.5))
    }

    @Test func tooltipGivesRawValuesAndCoresAndOnlyLinuxMentionsDisks() {
        let mac = LoadCardContent(samples: [sample(0.5, 0.25, 0.75)], isLinux: false).help
        let linux = LoadCardContent(samples: [sample(0.5, 0.25, 0.75)], isLinux: true).help
        let raw = [0.5, 0.25, 0.75].map { Format.decimal($0, digits: 2) }
        #expect(raw.allSatisfy { mac.contains($0) })
        #expect(mac.contains("Cores: 4"))
        #expect(mac.contains("Above 100%"))
        #expect(!mac.contains("disk"))
        #expect(linux.contains("disk"))
    }

    @Test func unknownCoreCountShowsADashAndKeepsTheRawValues() {
        let content = LoadCardContent(samples: [sample(1, cores: 0)], isLinux: false)
        #expect(content.value == "–")
        #expect(content.detail.isEmpty)
        #expect(content.note.isEmpty)
        #expect(content.series.isEmpty)
        #expect(content.load == nil)
        #expect(content.help.contains(Format.decimal(1, digits: 2)))
    }

    @Test func noReadingShowsADash() {
        let content = LoadCardContent(samples: [], isLinux: false)
        #expect(content.value == "–")
        #expect(content.help.isEmpty)
    }

    @Test func savedCardArrangementsKeepTheirOrderAndSelection() {
        let arrangement = Arrangement<LocalCard>(
            storedOrder: ["network", "cpu", "gpu", "memory", "power", "disk"], storedSelection: ["cpu", "network"],
            defaultSelection: LocalCard.defaults, emptyMeansDefault: false
        )
        #expect(arrangement.order == [.network, .cpu, .gpu, .memory, .power, .disk, .load])
        #expect(arrangement.selected == [.network, .cpu])
    }

    @Test func localCardsKeepTheStoredNamesOfTheMetrics() {
        #expect(MenuBarMetric.allCases.map(\.rawValue) == LocalCard.defaults.map(\.rawValue))
        #expect(LocalCard.allCases.compactMap(\.metric) == MenuBarMetric.allCases)
    }

    @Test func thisMacReportsItsLoad() {
        let load = LoadAverage.current()
        #expect(load != nil)
        #expect((load?.one ?? -1) >= 0)
    }

    @Test func animationMovesTheLoadBetweenSamples() {
        let memory = MemoryReading(usedBytes: 1, totalBytes: 2, pressure: .normal)
        func snapshot(_ one: Double) -> Snapshot {
            Snapshot(
                timestamp: Date(timeIntervalSince1970: 0), cpuUsage: 0, memory: memory, power: nil, systemPower: nil,
                load: LoadAverage(one: one, five: one, fifteen: one), cores: 4
            )
        }
        let middle = Snapshot.interpolated(from: snapshot(1), to: snapshot(3), fraction: 0.5)
        #expect(middle.load?.one == 2)
        #expect(middle.cores == 4)
    }
}
