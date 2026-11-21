import AppKit
import SwiftUI
import Testing
import OustCore
import OustModel
@testable import FeatureOverview

@Suite(.serialized) @MainActor struct StorageChartQualificationTests {
    private func render(_ qualified: Bool, _ observed: [StorageCategory: Int64]) throws -> NSBitmapImageRep {
        let capacity = Capacity(total: 1000, available: 200, availableForImportantUsage: 250)
        let chart = StorageChart(parts: StorageBreakdown(observed: observed).parts(capacity: capacity),
            capacity: capacity, classificationDate: nil, hasClassification: qualified)
            .frame(width: 600, height: 200, alignment: .top)
        let renderer = ImageRenderer(content: chart)
        return NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
    }
    @Test func unpublishedClassificationStaysNeutral() throws {
        let a = try render(false, [.applications: 800])
        let b = try render(false, [.audio: 800])
        #expect(a.tiffRepresentation == b.tiffRepresentation)
        let qualified = try render(true, [.applications: 800])
        #expect(a.tiffRepresentation != qualified.tiffRepresentation)
    }
    @Test func fullBreakdownFitsWithoutDroppingCategories() {
        let parts = StorageBreakdown(observed: [.applications: 200, .documents: 150, .images: 100,
            .videos: 90, .audio: 80, .development: 70, .archives: 60, .other: 50])
            .parts(capacity: Capacity(total: 2000, available: 500, availableForImportantUsage: 600))
        #expect(parts.count > 4)
        let view = NSHostingView(rootView: StorageBreakdownDetails(parts: parts, classificationDate: nil))
        #expect(view.fittingSize.width == 480)
        #expect(view.fittingSize.height <= 500)
    }
}
