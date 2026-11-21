import Foundation
import OustCore
import OustDuplicates

struct DuplicateSearchAttempt {
    let id = UUID()
    let volume: VolumeDescriptor?
    let progress = DuplicateProgress()
}

extension AppModel {
    func beginDuplicateSearch(on volume: VolumeDescriptor?) -> DuplicateSearchAttempt? {
        guard duplicateSearchAttempt == nil, !duplicates.isRunning, !Task.isCancelled else { return nil }
        let attempt = DuplicateSearchAttempt(volume: volume)
        duplicateSearchAttempt = attempt
        duplicateRunningVolume = volume
        duplicateProgress = attempt.progress
        duplicates = .running
        return attempt
    }

    func isCurrentDuplicateSearch(_ attempt: DuplicateSearchAttempt) -> Bool {
        guard duplicateSearchAttempt?.id == attempt.id, !Task.isCancelled, !attempt.progress.isCancelled else { return false }
        guard let volume = attempt.volume else { return true }
        return volumes.contains { current in
            current.id == volume.id && current.mountIdentity == volume.mountIdentity
                && current.mountURL == volume.mountURL && current.scanRoot == volume.scanRoot
                && current.isBoot == volume.isBoot && current.isInternal == volume.isInternal
                && current.isRemovable == volume.isRemovable
        } && canAnalyzeVolume(volume) && (!volume.isBoot || !startupReadUnverified)
    }

    func finishDuplicateSearch(_ attempt: DuplicateSearchAttempt) {
        // Le lecteur se libère toujours chez l’appelant ; seul le propriétaire
        // peut retirer l’état visible, même si une autre recherche est déjà finie.
        guard duplicateSearchAttempt?.id == attempt.id else { return }
        duplicateSearchAttempt = nil
        duplicateRunningVolume = nil
        if duplicates.isRunning { duplicates = .idle }
    }

    func revokeDuplicateSearch() {
        duplicateSearchAttempt?.progress.cancel()
        duplicateSearchAttempt = nil
        duplicateRunningVolume = nil
        if duplicates.isRunning { duplicates = .idle }
    }
}
