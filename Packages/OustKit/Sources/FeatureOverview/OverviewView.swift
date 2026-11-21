import SwiftUI
import OustCore
import OustDesignSystem
import OustLocalization
import OustModel

/// La vue d'ensemble : où est passé l'espace, ce qu'on peut rendre, d'un coup d'œil.
public struct OverviewView: View {
    @Bindable var model: AppModel
    @State private var review: AnalysisReview?
    @State private var showsCategories = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        // Pas de bouton « Analyser » dans l'en-tête : il doublait celui de la carte
        // principale (remarque de Romain, 18/10/2026).
        SectionScaffold(.overview, subtitle: "overview.subtitle") {
            if model.fullDiskAccess == false { AccessBanner(model: model) }
            // Le disque analysé se choisit ici, en haut : un disque externe
            // s'analyse comme le disque de démarrage (Romain, 18/10/2026), au
            // lieu d'attendre tout en bas avec un simple « Explorer ».
            if let volume = model.analyzedVolume {
                HeroCard(model: model, volume: volume) { review = model.analysisReview(for: volume) }
                let phase = model.analysisPhase(for: volume)
                if phase.hasRun || phase.isRunning {
                    DisclosureGroup(isExpanded: $showsCategories) {
                        CategoryGrid(model: model, volume: volume)
                    } label: { Text("overview.categories", bundle: .oust).font(Typography.headline) }
                    .foregroundStyle(Palette.onGradient)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: showsCategories)
                }
                // La mesure APFS des snapshots est indépendante du purgeable du volume.
                if volume.isBoot, model.snapshotEstimate > 1_000_000_000, !model.deletableSnapshots.isEmpty {
                    SnapshotCard(model: model)
                }
            }
        }
        .task(id: model.analyzedVolume?.id) { model.requestOverviewAnalysis() }
        .sheet(item: $review) { AnalysisReviewView(model: model, review: $0) }
    }
}

/// « Analyser » / « Analyse en cours… ».
public struct AnalyzeButton: View {
    let model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        Button {
            Task { await model.analyzeOverview() }
        } label: {
            HStack(spacing: Spacing.small) {
                if model.analysis.isRunning { ProgressView().controlSize(.small).tint(.white) }
                Text(model.analysis.isRunning ? "overview.analyzing" : (model.currentAnalysis.hasRun ? "overview.reanalyze" : "overview.analyze"),
                     bundle: .oust)
            }
        }
        .buttonStyle(OnGradientButtonStyle())
        .disabled(model.analysis.isRunning)
        .keyboardShortcut("r", modifiers: .command)
    }
}

private struct HeroCard: View {
    let model: AppModel
    let volume: VolumeDescriptor
    let showReview: () -> Void

    @State private var classification: StorageClassificationSnapshot?
    @State private var classificationVolumeID: String?
    @State private var animatesClassificationReveal = false
    @State private var showsStorageDetails = false
    @State private var showsBreakdown = false
    @State private var opensSystemAfterBreakdown = false

    private var displayedClassification: StorageClassificationSnapshot? {
        classificationVolumeID == volume.id ? classification : nil
    }
    private var breakdown: StorageBreakdown { displayedClassification?.breakdown ?? StorageBreakdown() }
    private var parts: [StoragePart] { breakdown.parts(capacity: volume.capacity) }

    var body: some View {
        let phase = model.analysisPhase(for: volume)
        let selected = model.cartTotal(on: volume)
        GlassCard(padding: Spacing.large) {
            VStack(alignment: .leading, spacing: Spacing.medium) {
                HStack(spacing: Spacing.small) {
                    Label { Text(verbatim: volume.name) } icon: { Image(systemName: volume.symbol) }
                        .font(Typography.headline).lineLimit(1)
                    Spacer(minLength: Spacing.small)
                    Text(verbatim: L10n.string("disks.available", Formatters.compactBytes(volume.capacity.availableForImportantUsage)))
                        .font(Typography.headline.monospacedDigit())
                    Button { model.refreshStorageClassification(for: volume) } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("storage.refresh_classification", bundle: .oust))
                    .help(Text("storage.refresh_classification", bundle: .oust))
                    .disabled(!model.canRefreshStorageClassification(for: volume))
                    ContextHelpButton(text: L10n.string("storage.explanation") + "\n\n" + L10n.string("overview.auto_help"))
                }
                if case let .done(date) = phase {
                    Text(verbatim: L10n.string("overview.rules_collected", Formatters.timestamp(date)))
                        .font(Typography.caption).foregroundStyle(Palette.onGradientSecondary)
                }
                StorageChart(parts: parts, capacity: volume.capacity,
                             classificationDate: displayedClassification?.date,
                             hasClassification: displayedClassification?.hasClassification == true,
                             isLoadingClassification: displayedClassification == nil,
                             isRefreshingClassification: model.isRefreshingStorageClassification(for: volume),
                             showSystemDetails: { showsStorageDetails = true }, compact: true,
                             animatesInitialReveal: animatesClassificationReveal)
                    .id(volume.id)
                HStack(spacing: Spacing.medium) {
                    Button { showsBreakdown = true } label: {
                        Label { Text("storage.breakdown.open", bundle: .oust) } icon: { Image(systemName: "chart.pie") }
                    }
                    .buttonStyle(.plain).font(Typography.caption.weight(.semibold))
                    .disabled(displayedClassification?.hasClassification != true)
                    if phase.isRunning {
                        ProgressView().controlSize(.small).tint(.white)
                        Text("overview.analyzing", bundle: .oust).font(Typography.caption)
                    }
                    Spacer(minLength: Spacing.small)
                    if model.cartCount(on: volume) > 0 {
                        Button { model.section = .cart } label: {
                            Group {
                                if selected > 0 {
                                    Text(verbatim: L10n.string("overview.go_clean", Formatters.compactBytes(selected)))
                                } else { Text("overview.open_selection", bundle: .oust) }
                            }
                            .font(Typography.caption.monospacedDigit())
                        }
                        .buttonStyle(OnGradientButtonStyle())
                    }
                    if model.analysisReview(for: volume) != nil {
                        Button(action: showReview) { Text("analysis_review.open", bundle: .oust) }
                            .buttonStyle(OnGradientButtonStyle())
                    }
                    if model.canStopOverviewAnalysis(on: volume) {
                        Button { model.stopOverviewAnalysis(on: volume) } label: {
                            Text(model.overviewAnalysisStopping ? "overview.stopping_analysis" : "overview.stop_analysis", bundle: .oust)
                        }
                        .buttonStyle(OnGradientButtonStyle())
                        .disabled(model.overviewAnalysisStopping)
                    } else {
                        Button { Task { await model.analyzeOverview() } } label: {
                            Text(volume.isBoot && model.overviewAnalysisInterrupted ? "overview.retry_analysis"
                                 : (phase.hasRun ? "overview.reanalyze" : "overview.analyze"), bundle: .oust)
                        }
                        .buttonStyle(OnGradientButtonStyle()).disabled(model.analysis.isRunning)
                    }
                }
            }
            .foregroundStyle(Palette.onGradient)
        }
        .task(id: StorageChartKey(volume: volume.id, tree: model.storageTreeIdentifier(for: volume),
                                 date: model.storageClassificationDate(for: volume))) {
            let tree = model.analyzedTree(for: volume)
            let value = await model.storageClassification(for: volume)
            guard !Task.isCancelled, model.analyzedTree(for: volume) === tree else { return }
            animatesClassificationReveal = value.hasClassification && tree.map {
                model.claimStorageReveal(for: volume, tree: $0)
            } == true
            classification = value
            classificationVolumeID = volume.id
        }
        .sheet(isPresented: $showsBreakdown, onDismiss: {
            if opensSystemAfterBreakdown {
                opensSystemAfterBreakdown = false
                showsStorageDetails = true
            }
        }) {
            StorageBreakdownDetails(parts: displayedClassification?.hasClassification == true ? parts : [],
                                    classificationDate: displayedClassification?.date,
                                    showSystemDetails: { opensSystemAfterBreakdown = true })
        }
        .sheet(isPresented: $showsStorageDetails) {
            StorageDetailsView(model: model, volume: volume, breakdown: breakdown,
                               classificationDate: displayedClassification?.date,
                               hasClassification: displayedClassification?.hasClassification == true)
        }
    }
}

private struct StorageChartKey: Hashable {
    let volume: String
    let tree: ObjectIdentifier?
    let date: Date?
}

/// Une tuile par grande famille, qui mène à sa section.
private struct CategoryGrid: View {
    let model: AppModel
    let volume: VolumeDescriptor
    @State private var hovered: AppSection?
    @State private var availableWidth: CGFloat = 800
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let bootTiles: [(ItemCategory, AppSection)] = [
        (.aiAgents, .developer), (.projectArtifacts, .developer), (.simulators, .developer),
        (.xcode, .developer), (.packageCaches, .developer), (.aiModels, .developer), (.toolVersions, .developer),
        (.compressibleProjects, .developer), (.downloads, .system), (.appCaches, .system), (.creative, .system),
        (.games, .system), (.cloudFiles, .system),
        (.attachments, .system), (.trash, .system), (.iosBackups, .system), (.virtualMachines, .system),
        (.browsers, .browsers), (.duplicates, .duplicates),
    ]

    /// Sur un autre disque, ce que ses propres chercheurs y trouvent. Les
    /// dernières tuiles ne paraissent que si elles ont quelque chose à montrer.
    private static let volumeTiles: [(ItemCategory, AppSection)] = [
        (.projectArtifacts, .developer), (.creative, .system), (.systemDownloads, .system), (.trash, .system),
        (.duplicates, .duplicates), (.diskTraces, .system), (.virtualMachines, .system), (.protectedOnDisk, .system),
    ]
    private static let alwaysShown: Set<ItemCategory> = [.projectArtifacts, .creative, .systemDownloads, .trash, .duplicates]

    private func duplicateMetric(_ state: OverviewDuplicateState) -> String {
        switch state {
        case .notAnalyzed: L10n.string("overview.to_analyze")
        case .running: L10n.string("overview.analyzing")
        case .completed(let count): count == 0 ? L10n.string("overview.no_results")
            : L10n.string("overview.duplicate_groups_count", Formatters.count(count))
        }
    }

    private func duplicateStatus(_ state: OverviewDuplicateState) -> LocalizedStringKey {
        switch state {
        case .notAnalyzed: "overview.on_demand"
        case .running: "overview.duplicates_searching"
        case .completed: "overview.consultation"
        }
    }

    var body: some View {
        let running = model.analysisPhase(for: volume).isRunning
        let tiles = volume.isBoot ? Self.bootTiles
            : Self.volumeTiles.filter { Self.alwaysShown.contains($0.0) || !model.items(in: [$0.0]).isEmpty }
        let sections = Array(Set(tiles.map { $0.1 })).sorted { $0.rawValue < $1.rawValue }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.medium),
                                 count: availableWidth >= 960 ? 4 : (availableWidth < 456 ? 1 : 2)),
                  spacing: Spacing.medium) {
            ForEach(sections) { section in
                let categories = Set(tiles.filter { $0.1 == section }.map { $0.0 })
                let items = model.items(in: categories)
                Button { model.section = section } label: {
                    VStack(alignment: .leading, spacing: Spacing.small) {
                        Label { Text(LocalizedStringKey(section.localizationKey), bundle: .oust) } icon: {
                            Image(systemName: section.symbol)
                        }.font(Typography.headline)
                            .lineLimit(2).frame(height: 44, alignment: .topLeading)
                        if section != .duplicates {
                            Text(verbatim: L10n.string("overview.items_count", Formatters.count(items.count)))
                                .font(Typography.body.monospacedDigit())
                        } else {
                            Text(verbatim: duplicateMetric(model.overviewDuplicateState(for: volume))).font(Typography.body)
                        }
                        Text(section == .duplicates ? duplicateStatus(model.overviewDuplicateState(for: volume)) : (running ? "overview.analyzing" : "overview.consultation"), bundle: .oust)
                            .font(Typography.caption).foregroundStyle(Palette.onGradientSecondary)
                            .lineLimit(2).frame(height: 32, alignment: .topLeading)
                    }
                    .foregroundStyle(Palette.onGradient)
                    .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                    .padding(Spacing.large)
                    .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: Radius.large))
                }
                .buttonStyle(.plain)
                .scaleEffect(!reduceMotion && hovered == section ? 1.015 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovered == section)
                .onHover { hovered = $0 ? section : nil }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
    }
}

/// L'espace « purgeable », expliqué : la leçon du 18 octobre.
private struct SnapshotCard: View {
    let model: AppModel

    var body: some View {
        GlassCard {
            HStack(spacing: Spacing.large) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Palette.onGradient)
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text(verbatim: L10n.string("overview.purgeable_title", Formatters.compactBytes(model.snapshotEstimate)))
                        .font(Typography.headline)
                        .foregroundStyle(Palette.onGradient)
                    Text(verbatim: L10n.string("overview.purgeable_detail", Formatters.count(model.snapshots.filter(\.isDeletable).count)))
                        .font(Typography.body)
                        .foregroundStyle(Palette.onGradientSecondary)
                }
                Spacer()
                Button { model.section = .timeMachine } label: { Text("overview.see_snapshots", bundle: .oust) }
                    .buttonStyle(OnGradientButtonStyle())
            }
        }
    }
}

private struct AccessBanner: View {
    let model: AppModel

    var body: some View {
        GlassCard {
            HStack(spacing: Spacing.large) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Palette.onGradient)
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text("access.title", bundle: .oust).font(Typography.headline).foregroundStyle(Palette.onGradient)
                    Text("access.detail", bundle: .oust).font(Typography.body).foregroundStyle(Palette.onGradientSecondary)
                }
                Spacer()
                Button { FullDiskAccess.openSettings() } label: { Text("access.open", bundle: .oust) }
                    .buttonStyle(OnGradientButtonStyle())
                Button { FullDiskAccess.relaunch() } label: { Text("access.relaunch", bundle: .oust) }
                    .buttonStyle(OnGradientButtonStyle())
            }
        }
    }
}
