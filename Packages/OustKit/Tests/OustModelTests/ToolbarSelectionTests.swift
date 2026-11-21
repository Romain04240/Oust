import Foundation
import Testing
import OustCore
import OustScan
import OustVolume
@testable import OustModel

@Suite @MainActor struct ToolbarSelectionTests {
    @Test(arguments: [true, false]) func replacedOrMissingMountCannotBeSelected(_ boot: Bool) throws {
        let f = try Fixture(boot: boot); defer { f.remove() }
        #expect(f.model.canSelectAnalysisVolumeFromToolbar(f.volume))
        var replacement = f.volume
        replacement.mountIdentity = VolumeMountIdentity(device: 99, inode: 99, createdSeconds: 2, createdNanoseconds: 0)
        f.model.volumes = [replacement]
        #expect(!f.model.selectAnalysisVolumeFromToolbar(f.volume))
        #expect(f.model.analysisVolumeID == nil && f.model.cart.isEmpty)
        f.model.volumes = []
        #expect(!f.model.selectAnalysisVolumeFromToolbar(f.volume))
        #expect(!f.model.canMoveFiles)
    }
    @Test func qualificationLossAndTimeMachineAreRejected() throws {
        let f = try Fixture(boot: false); defer { f.remove() }
        #expect(f.model.canSelectAnalysisVolumeFromToolbar(f.volume))
        f.model.confirmedOrdinaryMounts.removeAll()
        #expect(!f.model.selectAnalysisVolumeFromToolbar(f.volume))
        f.model.confirmedOrdinaryMounts[f.volume.mountURL.path] = f.volume.mountIdentity
        f.model.timeMachineMounts.insert(f.volume.mountURL.path)
        #expect(!f.model.selectAnalysisVolumeFromToolbar(f.volume))
        #expect(f.model.cart.isEmpty && f.model.analysisVolumeID == nil)
    }
    @Test func startupUncertaintyAndChangedRootAreRejected() throws {
        let f = try Fixture(boot: true); defer { f.remove() }
        f.model.startupReadUnverified = true
        #expect(!f.model.selectAnalysisVolumeFromToolbar(f.volume))
        f.model.startupReadUnverified = false
        var moved = f.volume; moved.scanRoot = f.root.appendingPathComponent("different")
        f.model.volumes = [moved]
        #expect(!f.model.selectAnalysisVolumeFromToolbar(f.volume))
        #expect(f.model.cart.isEmpty && f.model.analysisVolumeID == nil)
    }
}
@MainActor private struct Fixture {
    let root: URL
    let volume: VolumeDescriptor
    let model: AppModel
    init(boot: Bool) throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("oust-toolbar-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data([1,2,3]).write(to: root.appendingPathComponent("fictional.bin"))
        var v = VolumeDescriptor(name: "Fixture", mountURL: root, scanRoot: root, isBoot: boot,
            isInternal: boot, isRemovable: !boot,
            capacity: Capacity(total: 1000, available: 500, availableForImportantUsage: 500))
        v.mountIdentity = VolumeMountIdentity(device: 7, inode: 101, createdSeconds: 1, createdNanoseconds: 0)
        volume = v
        model = AppModel(home: root, defaults: MemoryDefaults(), disk: DiskIndexModel(store: TreeStore(directory: root.appendingPathComponent("Index"))))
        model.volumes = [v]
        if !boot { model.confirmedOrdinaryMounts[root.path] = v.mountIdentity }
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}
