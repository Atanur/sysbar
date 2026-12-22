import Testing
@testable import SysbarCore

@Suite struct MemoryInUseTests {
    @Test func inUseLeavesOutCompressedAndPurgeablePages() {
        let pages = VMPages(internal: 10, purgeable: 2, wired: 3, compressed: 4)
        #expect(MemoryProbe.inUseBytes(pages: pages, pageSize: 100) == 1_100)
        #expect(MemoryProbe.usedBytes(pages: pages, pageSize: 100) == 1_500)
    }

    @Test func menuBarShowsWhatIsInUse() {
        let gib: UInt64 = 1_073_741_824
        let memory = MemoryReading(usedBytes: 12 * gib, inUseBytes: 8 * gib, totalBytes: 16 * gib, pressure: .normal)
        #expect(memory.inUseFraction == 0.5)
        #expect(memory.fraction == 0.75)
    }
}
