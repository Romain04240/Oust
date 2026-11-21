import Foundation
import Testing
import OustCore
import OustScan
import OustVolume
@testable import OustModel

@Suite(.serialized) @MainActor struct DuplicateSearchOwnershipTests {
    @Test(arguments: [false, true]) func oldSearchCannotClearNewSearch(_ oldBoot: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("oust-review-duprace-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let bootRoot = root.appendingPathComponent("boot"), otherRoot = root.appendingPathComponent("external")
        for dir in [bootRoot, otherRoot] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        let file = otherRoot.appendingPathComponent("fictional.bin"); try Data([1,2,3]).write(to: file)
        let model = AppModel(home: bootRoot, defaults: MemoryDefaults(), disk: DiskIndexModel(store: TreeStore(directory: root.appendingPathComponent("Index"))))
        func volume(_ url: URL, boot: Bool) -> VolumeDescriptor {
            var v = VolumeDescriptor(name: url.lastPathComponent, mountURL: url, scanRoot: url,
                isBoot: boot, isInternal: boot, isRemovable: !boot,
                capacity: Capacity(total: 1000, available: 500, availableForImportantUsage: 500))
            v.mountIdentity = VolumeMountIdentity(device: boot ? 1 : 2, inode: 1, createdSeconds: 1, createdNanoseconds: 0)
            return v
        }
        let boot = volume(bootRoot, boot: true), external = volume(otherRoot, boot: false)
        model.volumes = [boot, external]; model.analysisVolumeID = external.id
        model.confirmedOrdinaryMounts[external.mountURL.path] = external.mountIdentity
        let former = oldBoot ? boot : external, newer = oldBoot ? external : boot
        model.analysisVolumeID = former.isBoot ? nil : former.id
        model.showDuplicates([], volume: former)
        let gate = ReviewGate()
        model.duplicateSearchWillRead = { attempt in await gate.hold(attempt.volume?.id ?? "nil") }
        let old = Task {
            if oldBoot { await model.findDuplicates(in: [bootRoot]) }
            else { await model.findDuplicates(on: external) }
        }
        var next: Task<Void, Never>?
        defer { old.cancel(); next?.cancel(); gate.releaseAll() }
        for _ in 0..<100 where !gate.contains(former.id) { try await Task.sleep(for: .milliseconds(5)) }
        #expect(gate.contains(former.id))
        if oldBoot { model.invalidateDuplicateResults() }
        else { model.registerVolumeEvent(.unmounted(external.mountURL)) }
        #expect(!model.duplicates.isRunning)
        next = Task {
            if oldBoot { await model.findDuplicates(on: external) }
            else { await model.findDuplicates(in: [bootRoot]) }
        }
        for _ in 0..<100 where !gate.contains(newer.id) { try await Task.sleep(for: .milliseconds(5)) }
        #expect(gate.contains(newer.id))
        #expect(model.overviewDuplicateState(for: newer) == .running)
        let active = try #require(model.duplicateSearchAttempt)
        await model.findDuplicates(in: [bootRoot])
        #expect(model.duplicateSearchAttempt?.id == active.id)
        print("REVIEW_BEFORE_OLD_EXIT boot_status=\(model.overviewDuplicateState(for: newer)) phase_running=\(model.duplicates.isRunning)")
        gate.release(former.id)
        await old.value
        print("REVIEW_AFTER_OLD_EXIT boot_status=\(model.overviewDuplicateState(for: newer)) phase_running=\(model.duplicates.isRunning) owner=\(model.duplicateRunningVolume?.id ?? "nil") new_still_held=\(gate.contains(newer.id))")
        #expect(model.overviewDuplicateState(for: newer) == .running)
        #expect(model.duplicates.isRunning && model.duplicateRunningVolume?.id == newer.id)
        next?.cancel(); gate.release(newer.id); await next?.value
        #expect(model.cart.isEmpty && !model.canMoveFiles)
        #expect(try Data(contentsOf: file) == Data([1,2,3]))
    }
    @Test func staleReadFailureCannotInvalidateNewCompletedResults() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("oust-duplate-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = AppModel(home: root, defaults: MemoryDefaults(), disk: DiskIndexModel(store: TreeStore(directory: root.appendingPathComponent("Index"))))
        let old = try #require(model.beginDuplicateSearch(on: nil))
        let reader = try #require(model.beginDuplicateRead())
        let gate = ReviewGate()
        let task = Task { await model.canSearchDuplicates([root], reader: reader, attempt: old, read: {
            await gate.hold("read")
            return false
        }) }
        defer { task.cancel(); gate.releaseAll() }
        for _ in 0..<100 where !gate.contains("read") { try await Task.sleep(for: .milliseconds(5)) }
        #expect(gate.contains("read"))
        model.invalidateDuplicateResults()
        let next = try #require(model.beginDuplicateSearch(on: nil))
        model.showDuplicates([], volume: nil)
        let date = model.duplicates
        gate.release("read")
        #expect(await task.value == false)
        model.finishDuplicateSearch(old)
        #expect(model.duplicates == date && model.duplicates.hasRun)
        #expect(model.duplicateSearchAttempt?.id == next.id && !model.duplicateExclusionBlocked)
        model.finishDuplicateSearch(next)
        #expect(model.cart.isEmpty && !model.canMoveFiles)
    }

}
@MainActor private final class ReviewGate {
    var holds: [String: CheckedContinuation<Void, Never>] = [:]
    func hold(_ id: String) async { await withCheckedContinuation { holds[id] = $0 } }
    func contains(_ id: String) -> Bool { holds[id] != nil }
    func release(_ id: String) { holds.removeValue(forKey: id)?.resume() }
    func releaseAll() { let all = holds.values; holds.removeAll(); for c in all { c.resume() } }
}
