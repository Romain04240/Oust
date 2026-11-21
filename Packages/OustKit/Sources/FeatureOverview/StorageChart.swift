import SwiftUI
import OustCore
import OustDesignSystem
import OustLocalization
import OustModel

/// Les mêmes couleurs pour la barre, sa légende et la jauge compacte.
func storageColor(_ category: StorageCategory) -> Color {
    switch category {
    case .applications: Color(hex: 0xF26B5B)
    case .documents: Color(hex: 0xF3BE50)
    case .images: Color(hex: 0xD86FE5)
    case .videos: Color(hex: 0x8078F4)
    case .audio: Color(hex: 0xF279AB)
    case .development: Color(hex: 0x4CC8DC)
    case .archives: Color(hex: 0x64BE8B)
    case .other: Color(hex: 0xA5ADBD)
    case .system: Color(hex: 0x74798C)
    case .purgeable: Color.white.opacity(0.45)
    case .free: Color.white.opacity(0.13)
    }
}

struct StorageChart: View {
    let parts: [StoragePart]
    let capacity: Capacity
    let classificationDate: Date?
    let hasClassification: Bool
    var isLoadingClassification = false
    var isRefreshingClassification = false
    var showSystemDetails: (() -> Void)?
    var compact = false
    var animatesInitialReveal = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.13))
                    HStack(spacing: 0) {
                        ForEach(parts) { part in
                            Rectangle().fill(storageColor(part.category))
                                .frame(width: proxy.size.width * Double(part.bytes) / Double(max(1, capacity.total)))
                                .help(Text(verbatim: L10n.string(part.category.localizationKey) + " · " + Formatters.compactBytes(part.bytes)))
                        }
                    }
                    .overlay(alignment: .top) {
                        LinearGradient(colors: [.white.opacity(0.16), .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: 10).allowsHitTesting(false)
                    }
                    .clipShape(Capsule())
                    .mask(alignment: .leading) {
                        Rectangle().scaleEffect(x: hasClassification && (revealed || reduceMotion) ? 1 : 0, y: 1, anchor: .leading)
                    }
                    .animation(reduceMotion || !animatesInitialReveal ? nil : .easeOut(duration: 0.55), value: revealed)
                    .animation(reduceMotion || !revealed ? nil : .easeInOut(duration: 0.3), value: parts.map(\.bytes))
                }
            }
            .frame(height: 26)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), alignment: .leading)], alignment: .leading,
                      spacing: Spacing.small) {
                ForEach(hasClassification ? (compact ? Array(parts.prefix(4)) : parts) : []) { part in
                    Group {
                        if part.category == .system, let showSystemDetails {
                            Button(action: showSystemDetails) { legend(part) }
                                .buttonStyle(.plain)
                        } else { legend(part) }
                    }
                    .font(Typography.caption).foregroundStyle(Palette.onGradient)
                    .help(Text(verbatim: L10n.string(part.category.localizationKey) + " · " + Formatters.bytes(part.bytes)))
                }
            }
            if isLoadingClassification {
                Text("storage.classification_loading", bundle: .oust)
                    .font(Typography.caption).foregroundStyle(Palette.onGradientSecondary)
            } else if hasClassification, let classificationDate {
                Text(verbatim: L10n.string("storage.based_on_scan", Formatters.timestamp(classificationDate)))
                    .font(Typography.caption).foregroundStyle(Palette.onGradientSecondary)
            } else if hasClassification {
                Text("storage.classification_date_unknown", bundle: .oust)
                    .font(Typography.caption).foregroundStyle(Palette.onGradientSecondary)
            } else {
                Text("storage.needs_scan", bundle: .oust)
                    .font(Typography.caption).foregroundStyle(Palette.onGradientSecondary)
            }
            if isRefreshingClassification {
                HStack(spacing: Spacing.small) {
                    ProgressView().controlSize(.small).tint(.white)
                    Text("storage.classification_refreshing", bundle: .oust).font(Typography.caption)
                }
            }
        }
        .onAppear {
            // Une classification déjà présente se montre sans rejouer l’analyse.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { revealed = hasClassification }
        }
        .onChange(of: hasClassification) { _, qualified in revealed = qualified }
        .onDisappear { revealed = false }
    }

    private func legend(_ part: StoragePart) -> some View {
        HStack(spacing: Spacing.tight) {
            Circle().fill(storageColor(part.category)).frame(width: 7, height: 7)
            Text(verbatim: L10n.string(part.category.localizationKey)).lineLimit(1)
            Spacer(minLength: 2)
            Text(verbatim: Formatters.compactBytes(part.bytes)).monospacedDigit().fontWeight(.semibold)
            if part.category == .system { Image(systemName: "info.circle").imageScale(.small) }
        }
    }
}

/// Toutes les catégories restent consultables, indépendamment du détail APFS.
struct StorageBreakdownDetails: View {
    let parts: [StoragePart]
    let classificationDate: Date?
    var showSystemDetails: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            HStack {
                Text("storage.breakdown.open", bundle: .oust).font(Typography.headline)
                Spacer()
                Button { dismiss() } label: { Text("common.ok", bundle: .oust) }
                    .keyboardShortcut(.cancelAction)
            }
            if let classificationDate {
                Text(verbatim: L10n.string("storage.based_on_scan", Formatters.timestamp(classificationDate)))
                    .font(Typography.caption)
            }
            ScrollView {
                VStack(spacing: Spacing.medium) {
                    ForEach(parts) { part in
                        HStack {
                            Circle().fill(storageColor(part.category)).frame(width: 9, height: 9)
                            Text(verbatim: L10n.string(part.category.localizationKey))
                            Spacer()
                            Text(verbatim: Formatters.bytes(part.bytes)).monospacedDigit()
                        }
                        .accessibilityElement(children: .combine)
                    }
                }.padding(Spacing.small)
            }.frame(maxHeight: 380)
            if let showSystemDetails {
                Button {
                    showSystemDetails()
                    dismiss()
                } label: { Text("storage.details.open", bundle: .oust) }
            }
        }.padding(Spacing.large).frame(width: 480)
    }
}
