import Foundation
import Testing
@testable import SysbarCore

private let first = """
os=Darwin
cores=8
proc=8.0 1000 Safari
pnet=100 1000 500 Safari
pnet=101 3000 100 Safari
pnet=200 0 0 Sync Agent
pgpu=100 1000000000 Safari
pgpu=300 5 WindowServer
ioproc=8.0 1000 Safari
ioproc=0.0 2000 Sync Agent
ioproc=1.0 3000 WindowServer
ioproc=0.0 10 nettop
"""

private let second = """
os=Darwin
cores=8
proc=8.0 1000 Safari
pnet=100 5000 1500 Safari
pnet=101 3000 300 Safari
pnet=200 0 0 Sync Agent
pnet=400 999999 999999 Sync Agent
pgpu=100 2000000000 Safari
pgpu=300 3 WindowServer
ioproc=0.0 2000 Sync Agent
ioproc=1.0 3000 WindowServer
"""

@Suite struct RemoteProcessRatesTests {
    private func parse(_ output: String) throws -> RemoteRawSample {
        try #require(RemoteMetricsParser.parse(output))
    }

    @Test func parsesPerProcessCountersByProcessId() throws {
        let raw = try parse(first)

        #expect(raw.processNetwork.count == 3)
        #expect(raw.processNetwork[200] == RemoteProcessCounter(name: "Sync Agent", value: ByteCounters(received: 0, sent: 0)))
        #expect(raw.processGPU[100] == RemoteProcessCounter(name: "Safari", value: 1_000_000_000))
    }

    @Test func appsWithCountersJoinTheListOnce() throws {
        let raw = try parse(first)

        #expect(raw.processes.map(\.name) == ["Safari", "Sync Agent", "WindowServer"])
    }

    @Test func unreadableCountersAreSkipped() throws {
        let raw = try parse("os=Darwin\npnet=x 1 2 A\npnet=5 1 A\npgpu=6 - B\npgpu=7 9")

        #expect(raw.processNetwork.isEmpty)
        #expect(raw.processGPU.isEmpty)
    }

    @Test func aMachineWithoutCountersShowsOnlyCPUAndMemory() throws {
        var tracker = RemoteTracker()
        let snapshot = tracker.ingest(try parse("os=Linux\nproc=1.0 100 nginx"), atNanos: 0, date: .distantPast)

        #expect(snapshot.processColumns == [.cpu, .memory])
        #expect(snapshot.processes.first?.networkInbound == nil)
        #expect(snapshot.processes.first?.gpu == 0)
    }

    @Test func eachColumnNeedsItsOwnCounters() throws {
        var tracker = RemoteTracker()
        let net = tracker.ingest(try parse("os=Darwin\npnet=1 1 1 A"), atNanos: 0, date: .distantPast)
        let gpu = tracker.ingest(try parse("os=Darwin\npgpu=1 1 A"), atNanos: 1, date: .distantPast)

        #expect(net.processColumns == [.cpu, .memory, .network])
        #expect(gpu.processColumns == [.cpu, .memory, .gpu])
    }

    @Test func ratesNeedTwoSamplesAndAreSummedPerApp() throws {
        var tracker = RemoteTracker()
        let early = tracker.ingest(try parse(first), atNanos: 0, date: .distantPast)
        let later = tracker.ingest(try parse(second), atNanos: 2_000_000_000, date: .distantPast)

        #expect(early.processColumns == [.cpu, .memory, .gpu, .network])
        #expect(early.processes.allSatisfy { $0.networkInbound == nil && $0.gpu == 0 })

        let safari = try #require(later.processes.first { $0.name == "Safari" })
        #expect(safari.networkInbound == 2_000)
        #expect(safari.networkOutbound == 600)
        #expect(safari.gpu == 0.5)
        // A process seen for the first time is a baseline; a counter that went backwards is zero.
        let agent = try #require(later.processes.first { $0.name == "Sync Agent" })
        #expect(agent.networkInbound == 0)
        #expect(later.processes.first { $0.name == "WindowServer" }?.gpu == 0)
    }

    @Test func aReusedProcessIdStartsOver() throws {
        var tracker = RemoteTracker()
        _ = tracker.ingest(try parse("os=Darwin\nproc=1 1 A\nproc=1 1 B\npnet=1 10 10 A"), atNanos: 0, date: .distantPast)
        let later = tracker.ingest(
            try parse("os=Darwin\nproc=1 1 B\npnet=1 900 900 B"), atNanos: 1_000_000_000, date: .distantPast
        )

        #expect(later.processes.first?.networkInbound == 0)
    }

    /// Runs the real script on this Mac: network and GPU counters carry process ids and app names.
    @Test func onAMacTheScriptReportsPerProcessNetworkCounters() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-s"]
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        input.fileHandleForWriting.write(Data(RemoteScript.source.utf8))
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let raw = try parse(String(decoding: data, as: UTF8.self))

        #expect(!raw.processNetwork.isEmpty)
        #expect(raw.processNetwork.keys.allSatisfy { $0 > 0 })
    }
}

@Suite struct RemoteProcessClockTests {
    private func later(_ first: String, _ second: String, atNanos nanos: UInt64) throws -> RemoteProcess {
        var tracker = RemoteTracker()
        _ = tracker.ingest(try #require(RemoteMetricsParser.parse(first)), atNanos: 0, date: .distantPast)
        let snapshot = tracker.ingest(try #require(RemoteMetricsParser.parse(second)), atNanos: nanos, date: .distantPast)
        return try #require(snapshot.processes.first)
    }

    @Test func ratesUseTheRemoteClockNotTheArrivalTimes() throws {
        // Four seconds passed on the machine; the replies arrived two seconds apart.
        let app = try later(
            "os=Darwin\nproc=1 1 A\npgpu=1 0 A\npnet=1 0 0 A\nclock=1000000000",
            "os=Darwin\nproc=1 1 A\npgpu=1 2000000000 A\npnet=1 4000 8000 A\nclock=5000000000",
            atNanos: 2_000_000_000
        )
        #expect(app.gpu == 0.5)
        #expect(app.networkInbound == 1_000)
        #expect(app.networkOutbound == 2_000)
    }

    @Test func aGPUShareStopsAtTheWholeInterval() throws {
        // Queues that run side by side can add up to more than the time that passed.
        let app = try later(
            "os=Darwin\nproc=1 1 A\npgpu=1 0 A", "os=Darwin\nproc=1 1 A\npgpu=1 3000000000 A",
            atNanos: 2_000_000_000
        )
        #expect(app.gpu == 1)
    }
}
