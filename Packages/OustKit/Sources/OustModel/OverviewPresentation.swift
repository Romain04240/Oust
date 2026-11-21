import Foundation
import OustCore
import OustScan

public enum OverviewDuplicateState: Equatable {
    case notAnalyzed, running, completed(groups: Int)
}

/// Ne retient pas les arbres volumineux. La trace survit seulement à la vue.
final class StorageRevealRecord {
    let volume: VolumeDescriptor
    weak var tree: TreeNode?
    init(volume: VolumeDescriptor, tree: TreeNode) { self.volume = volume; self.tree = tree }
}

private func sameTarget(_ lhs: VolumeDescriptor, _ rhs: VolumeDescriptor) -> Bool {
    lhs.id == rhs.id && lhs.mountIdentity == rhs.mountIdentity && lhs.mountURL == rhs.mountURL
        && lhs.scanRoot == rhs.scanRoot && lhs.isBoot == rhs.isBoot
        && lhs.isInternal == rhs.isInternal && lhs.isRemovable == rhs.isRemovable
}

extension AppModel {
    /// Une publication peut être recalculée au retour à l’accueil sans devenir
    /// une première analyse. Cette trace cosmétique ne met aucune donnée en cache.
    public func claimStorageReveal(for volume: VolumeDescriptor, tree: TreeNode) -> Bool {
        guard analyzedTree(for: volume) === tree,
              volumes.contains(where: { sameTarget($0, volume) }), canAnalyzeVolume(volume),
              !volume.isBoot || !startupReadUnverified else { return false }
        storageRevealRecords = storageRevealRecords.filter { $0.value.tree != nil }
        if let previous = storageRevealRecords[volume.id], previous.tree === tree,
           sameTarget(previous.volume, volume) { return false }
        storageRevealRecords[volume.id] = StorageRevealRecord(volume: volume, tree: tree)
        return true
    }

    public func overviewDuplicateState(for volume: VolumeDescriptor) -> OverviewDuplicateState {
        guard volumes.contains(where: { sameTarget($0, volume) }), canAnalyzeVolume(volume),
              !volume.isBoot || !startupReadUnverified else { return .notAnalyzed }
        if duplicates.isRunning {
            return duplicateRunningVolume.map { sameTarget($0, volume) } == true ? .running : .notAnalyzed
        }
        guard duplicates.hasRun, duplicatesVolumeID == volume.id,
              duplicateResultVolume.map({ sameTarget($0, volume) }) == true else { return .notAnalyzed }
        return .completed(groups: duplicateGroups.count)
    }
}
