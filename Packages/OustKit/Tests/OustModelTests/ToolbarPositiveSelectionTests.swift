import Foundation
import Testing
import OustCore
import OustScan
import OustVolume
@testable import OustModel

@Suite @MainActor struct ToolbarPositiveSelectionTests {
    @Test(arguments: [false, true]) func positiveSelectionPreservesCartAndFixture(_ seeded: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("oust-review-toolbar-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("fictional.bin")
        let payload = Data([4,3,2,1]); try payload.write(to: file)
        let model = AppModel(home: root, defaults: MemoryDefaults(), disk: DiskIndexModel(store: TreeStore(directory: root.appendingPathComponent("Index"))))
        func volume(_ name: String, boot: Bool) -> VolumeDescriptor {
            var v = VolumeDescriptor(name: name, mountURL: root.appendingPathComponent(name), scanRoot: root.appendingPathComponent(name), isBoot: boot, isInternal: boot, isRemovable: !boot, capacity: Capacity(total: 1000, available: 500, availableForImportantUsage: 500))
            v.mountIdentity = VolumeMountIdentity(device: boot ? 7 : 8, inode: 101, createdSeconds: 1, createdNanoseconds: 0)
            return v
        }
        let boot = volume("boot", boot: true), external = volume("external", boot: false)
        model.volumes = [boot, external]
        model.confirmedOrdinaryMounts[external.mountURL.path] = external.mountIdentity
        if seeded { model.cart = ["manual-choice"] }
        let choices = model.cart
        model.searchText = "fixture"; model.section = .system
        #expect(model.selectAnalysisVolumeFromToolbar(external))
        #expect(model.analysisVolumeID == external.id && model.section == .overview && model.searchText.isEmpty)
        #expect(model.cart == choices && !model.canMoveFiles)
        #expect(model.selectAnalysisVolumeFromToolbar(boot))
        await model.analysisVolumeGainCheck?.value
        #expect(model.analysisVolumeID == nil && model.analyzedVolume?.id == boot.id)
        #expect(model.cart == choices && !model.canMoveFiles)
        #expect(try Data(contentsOf: file) == payload)
    }
}
