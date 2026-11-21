import Foundation
import Testing
import OustCore
import OustVolume
@testable import OustScan
@testable import OustDuplicates
@testable import OustModel

@Suite @MainActor struct OverviewPresentationTests {
    @Test func revealSurvivesNavigationButNotANewTree() throws {
        let f = try Fixture(); defer { f.remove() }
        let tree = try #require(f.model.tree)
        #expect(f.model.claimStorageReveal(for: f.volume, tree: tree))
        f.model.section = .system
        f.model.section = .overview
        #expect(!f.model.claimStorageReveal(for: f.volume, tree: tree))
        var capacityOnly = f.volume
        capacityOnly.capacity = Capacity(total: 1000, available: 700, availableForImportantUsage: 700)
        f.model.volumes = [capacityOnly]
        #expect(!f.model.claimStorageReveal(for: capacityOnly, tree: tree))
        let next = TreeNode(name: "new", parent: nil, fileID: 3, rootPath: f.root.path)
        f.model.tree = next
        #expect(!f.model.claimStorageReveal(for: f.volume, tree: tree))
        #expect(f.model.claimStorageReveal(for: capacityOnly, tree: next))
        #expect(!f.model.claimStorageReveal(for: capacityOnly, tree: next))
        #expect(f.model.cart.isEmpty && !f.model.canMoveFiles)
    }
    @Test func revealDoesNotRetainDiscardedTreesOrAcceptAReplacedMount() throws {
        let f = try Fixture(); defer { f.remove() }
        weak var old = f.model.tree
        #expect(f.model.claimStorageReveal(for: f.volume, tree: try #require(old)))
        f.model.tree = nil
        #expect(old == nil)
        let tree = TreeNode(name: "replacement", parent: nil, fileID: 4, rootPath: f.root.path)
        f.model.tree = tree
        var replacement = f.volume
        replacement.mountIdentity = VolumeMountIdentity(device: 9, inode: 9, createdSeconds: 9, createdNanoseconds: 0)
        f.model.volumes = [replacement]
        f.model.confirmedOrdinaryMounts[f.root.path] = replacement.mountIdentity
        #expect(!f.model.claimStorageReveal(for: f.volume, tree: tree))
        #expect(f.model.claimStorageReveal(for: replacement, tree: tree))
    }
    @Test(arguments: [false, true]) func completedDuplicatesDescribeTheirOwnVolume(_ found: Bool) throws {
        let f = try Fixture(); defer { f.remove() }
        #expect(f.model.overviewDuplicateState(for: f.volume) == .notAnalyzed)
        let paths = [f.root.appendingPathComponent("first.bin"), f.root.appendingPathComponent("second.bin")]
        for path in paths { try Data([1,2,3]).write(to: path) }
        let files = paths.map { DuplicateFile(url: $0, logicalSize: 3, allocated: 4096, privateSize: 4096, modified: nil, created: nil) }
        let groups = found ? [DuplicateGroup(id: "fixture", files: files, keep: 0, proposed: [1], automatic: nil)] : []
        f.model.showDuplicates(groups, volume: f.volume)
        #expect(f.model.overviewDuplicateState(for: f.volume) == .completed(groups: found ? 1 : 0))
        var other = f.volume; other.mountIdentity = VolumeMountIdentity(device: 9, inode: 9, createdSeconds: 9, createdNanoseconds: 0)
        f.model.volumes = [other]
        f.model.confirmedOrdinaryMounts[f.root.path] = other.mountIdentity
        #expect(f.model.overviewDuplicateState(for: other) == .notAnalyzed)
        #expect(f.model.overviewDuplicateState(for: f.volume) == .notAnalyzed)
        #expect(f.model.cart.isEmpty && !f.model.canMoveFiles)
        for path in paths { #expect(try Data(contentsOf: path) == Data([1,2,3])) }
    }
    @Test func runningAndInvalidatedResultsAreNotCompleted() throws {
        let f = try Fixture(); defer { f.remove() }
        f.model.duplicateRunningVolume = f.volume
        f.model.duplicates = .running
        #expect(f.model.overviewDuplicateState(for: f.volume) == .running)
        f.model.duplicateRunningVolume = nil
        #expect(f.model.overviewDuplicateState(for: f.volume) == .notAnalyzed)
        f.model.showDuplicates([], volume: f.volume)
        #expect(f.model.overviewDuplicateState(for: f.volume) == .completed(groups: 0))
        f.model.invalidateDuplicateResults()
        #expect(f.model.overviewDuplicateState(for: f.volume) == .notAnalyzed)
    }
}
@MainActor private struct Fixture {
    let root: URL
    let volume: VolumeDescriptor
    let model: AppModel
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("oust-presentation-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var v = VolumeDescriptor(name: "Fixture", mountURL: root, scanRoot: root, isBoot: false, isInternal: false, isRemovable: true,
            capacity: Capacity(total: 1000, available: 200, availableForImportantUsage: 200))
        v.mountIdentity = VolumeMountIdentity(device: 7, inode: 7, createdSeconds: 1, createdNanoseconds: 0)
        volume = v
        model = AppModel(home: root, defaults: MemoryDefaults(), disk: DiskIndexModel(store: TreeStore(directory: root.appendingPathComponent("Index"))))
        model.volumes = [v]; model.analysisVolumeID = v.id
        model.confirmedOrdinaryMounts[root.path] = v.mountIdentity
        model.treeVolume = v
        model.tree = TreeNode(name: "Fixture", parent: nil, fileID: 1, rootPath: root.path)
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}
