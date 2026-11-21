import AppKit
import SwiftUI
import OustDesignSystem
import OustLocalization
import OustModel
import OustWatch

struct BatteryMenuPanel: View {
    private struct DeviceSample: Equatable {
        let presented: Bool
        let requestedAt: ContinuousClock.Instant?
    }

    private struct PowerSample: Equatable {
        let source: BatteryReading.State?
        let presented: Bool
        let cycle: Int
    }

    let watch: WatchModel
    let navigation: MenuBarNavigation
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsCharger = false
    @State private var showsDetails = false
    @State private var devicesRead = false
    @State private var diagnosticsRead = false
    @State private var manualDevicesReadAt: ContinuousClock.Instant?

    private var presented: Bool { navigation.presented }
    private var diagnostics: BatteryDiagnostics? {
        guard let read = navigation.batteryDiagnosticsReadAt, ContinuousClock.now - read <= .seconds(10),
              navigation.batteryDiagnosticsCycle == watch.batteryAlertCycle,
              let sample = navigation.batteryDiagnostics, sample.source == watch.battery?.state else { return nil }
        return sample
    }

    var body: some View {
        MenuPanelViewport(maximumHeight: navigation.height - 40) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                if let battery = watch.battery {
                    charge(battery)
                } else {
                    Label { Text("menubar.battery_unavailable", bundle: .oust) } icon: {
                        Image(systemName: "batteryblock.slash")
                    }
                    .foregroundStyle(.secondary)
                    .batteryCard()
                }
                peripherals
                if let battery = watch.battery {
                    section("menubar.battery_energy", symbol: "bolt.fill", tint: .blue) { energy(battery) }
                    section("menubar.battery_health", symbol: "heart.fill", tint: .pink) { healthDetails }
                    if let diagnostics, diagnostics.batteryVoltage != nil || diagnostics.batteryMilliamps != nil
                        || diagnostics.macWatts != nil || diagnostics.fullMilliampHours != nil
                        || diagnostics.designMilliampHours != nil {
                        detailedReadings(diagnostics)
                    }
                }
            }
        }
        .task(id: presented) {
            guard presented else { return }
            if let read = navigation.batteryHealthReadAt, ContinuousClock.now - read < .seconds(300) { return }
            let current = await BatterySummary.read()
            guard !Task.isCancelled else { return }
            navigation.batteryHealth = current
            navigation.batteryHealthReadAt = current == nil ? nil : .now
        }
        .task(id: DeviceSample(presented: presented, requestedAt: manualDevicesReadAt)) {
            devicesRead = false
            guard presented else { return }
            while !Task.isCancelled {
                await watch.refreshBatteryDevices(since: max(manualDevicesReadAt ?? navigation.batteryPresentedAt, navigation.batteryPresentedAt), requestBluetoothPermission: true)
                guard !Task.isCancelled else { return }
                devicesRead = true
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
            }
        }
        .task(id: PowerSample(source: watch.battery?.state, presented: presented, cycle: watch.batteryAlertCycle)) {
            diagnosticsRead = false
            guard presented, watch.battery != nil else { return }
            repeat {
                let cycle = watch.batteryAlertCycle
                let readings = await BatteryDiagnostics.read()
                guard !Task.isCancelled, cycle == watch.batteryAlertCycle else { return }
                navigation.batteryDiagnostics = readings
                navigation.batteryDiagnosticsReadAt = readings == nil ? nil : .now
                navigation.batteryDiagnosticsCycle = cycle
                diagnosticsRead = true
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
            } while !Task.isCancelled
        }
    }

    private func charge(_ battery: BatteryReading) -> some View {
        let color = levelColor(battery.level)
        let stateSymbol = switch battery.state {
        case .charging: "bolt.fill"
        case .charged: "checkmark"
        case .onAC: "powerplug.fill"
        case .onBattery: battery.symbol
        }
        return VStack(alignment: .leading, spacing: Spacing.tight + 2) {
            HStack(alignment: .center, spacing: Spacing.medium) {
                VStack(alignment: .leading, spacing: Spacing.hair) {
                    Text("menubar.battery_current_charge", bundle: .oust)
                        .font(Typography.caption)
                        .foregroundStyle(.secondary)
                    percentage(battery.level)
                        .font(.system(size: 37, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(levelTextColor(battery.level))
                }
                Spacer(minLength: Spacing.tight)
                VStack(alignment: .trailing, spacing: Spacing.tight) {
                    Label {
                        Text(LocalizedStringKey(battery.state.localizationKey), bundle: .oust)
                    } icon: {
                        Image(systemName: stateSymbol).accessibilityHidden(true)
                    }
                    .font(Typography.caption.weight(.semibold))
                    .foregroundStyle(levelTextColor(battery.level))
                    .padding(.horizontal, Spacing.small)
                    .padding(.vertical, Spacing.tight)
                    .background(color.opacity(0.12), in: Capsule())
                    if let minutes = battery.minutes {
                        let key = battery.state == .charging ? "menubar.battery_until_full" : "menubar.battery_remaining"
                        Text(verbatim: L10n.string(key, Formatters.count(minutes)))
                            .font(Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.trailing)
            }
            BatteryLevelBar(level: battery.level, color: levelColor(battery.level),
                            shimmering: presented && battery.state != .onBattery && !reduceMotion, height: 8)
                .accessibilityHidden(true)
        }
        .batteryCard(tint: color, inset: Spacing.medium)
        .accessibilityElement(children: .combine)
    }

    private var peripherals: some View {
        let fresh = watch.hasFreshBatteryDevices(since: navigation.batteryPresentedAt)
        let readings = watch.orderedLastKnownBatteryDevices
        let devices = Array(readings.filter { watch.batteryPreference(for: $0.id).shown }.prefix(BatteryDevicePreference.maximumShown))
        return VStack(alignment: .leading, spacing: Spacing.tight) {
            HStack(spacing: Spacing.small) {
                heading("menubar.battery_devices", symbol: "personalhotspot", tint: .teal)
                Spacer(minLength: 0)
                if let date = watch.batteryDevicesObservedAt {
                    Text(verbatim: "· " + L10n.string("menubar.battery_devices_timestamp", date.formatted(date: .omitted, time: .shortened)))
                        .font(.system(size: 10, weight: .light)).foregroundStyle(.secondary)
                        .help(Text("menubar.battery_last_reading", bundle: .oust))
                }
                Button { manualDevicesReadAt = .now } label: {
                    Image(systemName: "arrow.counterclockwise").foregroundStyle(.teal)
                }
                .buttonStyle(.plain)
                .disabled(!devicesRead)
                .accessibilityLabel(Text("menubar.battery_devices_refresh", bundle: .oust))
                .help(Text("menubar.battery_devices_refresh", bundle: .oust))
            }
            if devices.isEmpty {
                Text(devicesRead || fresh ? "menubar.battery_devices_unavailable" : "menubar.battery_refreshing", bundle: .oust)
                    .font(Typography.caption)
                    .foregroundStyle(.secondary)
                    .batteryCard()
            } else {
                deviceGrid(devices)
            }
        }
    }

    private func deviceGrid(_ devices: [BatteryDevice]) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: Spacing.tight + 2), count: min(3, max(1, devices.count)))
        return LazyVGrid(columns: columns, spacing: Spacing.tight + 2) {
            ForEach(devices) { device in
                let alias = watch.batteryPreference(for: device.id).alias
                let name = alias.isEmpty ? device.name : alias
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text(verbatim: name)
                        .font(Typography.caption.weight(.semibold))
                        .lineLimit(1).truncationMode(.tail)
                        .help(name)
                    if let relay = device.watchRelay {
                        relayLevel(relay)
                    } else if !device.connected {
                        DisconnectedBatteryStatus()
                    } else if let parts = device.components {
                        HStack(alignment: .top, spacing: 3) {
                            componentLevel(parts.chargingCase, symbol: "airpods.chargingcase", marker: nil, label: "menubar.battery_case")
                            componentLevel(parts.left, symbol: "earbud.left", marker: "L", label: "menubar.battery_left")
                            componentLevel(parts.right, symbol: "earbud.right", marker: "R", label: "menubar.battery_right")
                        }
                    } else if let level = device.level {
                        percentage(level)
                            .font(Typography.headline.monospacedDigit())
                            .foregroundStyle(levelTextColor(level))
                            .help(deviceHelp(device))
                        BatteryLevelBar(level: level, color: levelColor(level), shimmering: presented && device.connected, height: 4)
                            .accessibilityHidden(true)
                    } else {
                        Text("menubar.battery_device_level_unknown", bundle: .oust)
                            .font(Typography.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 52, maxHeight: 52, alignment: .topLeading)
                .batteryCard()
                .saturation(device.connected || device.watchRelay != nil ? 1 : 0)
                .help(deviceHelp(device))
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private func relayLevel(_ reading: WatchRelayReading) -> some View {
        if presented {
            TimelineView(.periodic(from: .now, by: 10)) { context in
                relayContent(reading, at: context.date)
            }
        } else {
            relayContent(reading, at: Date())
        }
    }

    private func relayContent(_ reading: WatchRelayReading, at date: Date) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if reading.isRecent(at: date) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    percentage(reading.level).font(Typography.headline.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text("menubar.battery_relay_via_phone", bundle: .oust)
                        .font(.system(size: 8)).foregroundStyle(.teal).lineLimit(1).minimumScaleFactor(0.8)
                }
                BatteryLevelBar(level: reading.level, color: .teal, shimmering: false, height: 4)
                    .accessibilityHidden(true)
            } else {
                Text("menubar.battery_relay_expired", bundle: .oust)
                    .font(Typography.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func componentLevel(_ level: Int?, symbol: String, marker: String?, label: String) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 1) {
                Image(systemName: symbol)
                    .resizable()
                    .frame(width: marker == nil ? 19 : 11, height: 12)
                if let marker { Text(verbatim: marker).font(.system(size: 8, weight: .semibold)) }
            }
            .foregroundStyle(level.map(levelTextColor) ?? .secondary)
            .frame(height: 12)
            Text(verbatim: level.map { L10n.string("menubar.battery_percent", Formatters.count($0)) } ?? "—")
                .font(.system(size: 9, weight: .medium).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(level.map(levelTextColor) ?? .secondary)
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: level)
            if let level {
                BatteryLevelBar(level: level, color: levelColor(level), shimmering: presented, height: 3)
            } else {
                Capsule().fill(.quaternary).frame(height: 3)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(LocalizedStringKey(label), bundle: .oust))
        .accessibilityValue(Text(verbatim: level.map { L10n.string("menubar.battery_percent", Formatters.count($0)) }
                                 ?? L10n.string("menubar.battery_device_level_unknown")))
    }

    private func deviceHelp(_ device: BatteryDevice) -> String {
        if let relay = device.watchRelay {
            return L10n.string("menubar.battery_relay_help", relay.receivedAt.formatted(date: .omitted, time: .shortened))
        }
        guard device.connected, let parts = device.components else {
            return L10n.string(device.levelSource == .bluetooth ? "menubar.battery_device_bluetooth_help" : "menubar.battery_devices")
        }
        func value(_ level: Int?) -> String {
            level.map { L10n.string("menubar.battery_percent", Formatters.count($0)) }
                ?? L10n.string("menubar.battery_device_level_unknown")
        }
        return L10n.string("menubar.battery_device_components", value(parts.left), value(parts.right), value(parts.chargingCase))
    }

    private func percentage(_ level: Int) -> Text {
        Text(verbatim: L10n.string("menubar.battery_percent", Formatters.count(level)))
    }

    private func levelColor(_ level: Int) -> Color {
        switch level {
        case ...10: .red
        case ...20: .orange
        case ...40: .yellow
        default: .green
        }
    }

    private func levelTextColor(_ level: Int) -> Color {
        switch level {
        case ...10: colorScheme == .dark ? Color(hex: 0xFF8076) : Color(hex: 0x9D2C24)
        case ...20: colorScheme == .dark ? Color(hex: 0xFFB362) : Color(hex: 0x8E4A08)
        case ...40: colorScheme == .dark ? Color(hex: 0xF3D76E) : Color(hex: 0x775D00)
        default: colorScheme == .dark ? Color(hex: 0x50E495) : Color(hex: 0x17683E)
        }
    }

    private func heading(_ label: String, symbol: String, tint: Color) -> some View {
        Label { Text(LocalizedStringKey(label), bundle: .oust) } icon: {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
        }
        .font(Typography.body.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
    }

    private func section<Content: View>(_ label: String, symbol: String, tint: Color,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            heading(label, symbol: symbol, tint: tint)
            content()
        }
    }

    private var healthDetails: some View {
        HStack(alignment: .top, spacing: Spacing.tight + 2) {
            metric("menubar.battery_capacity_short",
                   value: navigation.batteryHealth?.maximumCapacity.map {
                       L10n.string("menubar.battery_percent", Formatters.count($0))
                   }, symbol: "battery.100percent", tint: capacityTint, valueTint: capacityTint)
                .help(Text("menubar.battery_capacity_color_help", bundle: .oust))
            metric("menubar.battery_cycles_short",
                   value: navigation.batteryHealth?.cycleCount.map { Formatters.count($0) }, symbol: "arrow.clockwise", tint: .indigo)
            metric("menubar.battery_temperature_short", value: diagnostics?.temperature.map {
                let fahrenheit = watch.settings.batteryTemperatureUnit == .fahrenheit
                return L10n.string(fahrenheit ? "menubar.battery_degrees_f" : "menubar.battery_degrees",
                                   decimal(fahrenheit ? $0 * 9 / 5 + 32 : $0))
            }, symbol: "thermometer.medium", tint: temperatureTint, valueTint: temperatureTint)
            .help(L10n.string("menubar.mac_thermal_state", thermalState) + "\n" + L10n.string("menubar.battery_temperature_color_help"))
        }
    }

    private func detailedReadings(_ readings: BatteryDiagnostics) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Button {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { showsDetails.toggle() }
            } label: {
                HStack {
                    Image(systemName: "chevron.right")
                        .rotationEffect(.degrees(showsDetails ? 90 : 0))
                    Text("menubar.battery_details", bundle: .oust)
                    Spacer(minLength: 0)
                }
                .font(Typography.body.weight(.semibold))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(showsDetails ? "group.show_less" : "group.show_more", bundle: .oust))
            if showsDetails {
            VStack(spacing: Spacing.tight + 2) {
                if let voltage = readings.batteryVoltage {
                    detailLine("menubar.battery_voltage", value: L10n.string("menubar.battery_volts", voltage.formatted(.number.precision(.fractionLength(2)))))
                }
                if let current = readings.batteryMilliamps {
                    detailLine("menubar.battery_current",
                               value: L10n.string("menubar.battery_milliamps", Formatters.count(current)))
                }
                if let watts = readings.macWatts {
                    detailLine("menubar.battery_mac_draw",
                               value: L10n.string("menubar.battery_watts", decimal(watts)))
                }
                if let capacity = readings.remainingMilliampHours {
                    detailLine("menubar.battery_remaining_mah",
                               value: L10n.string("menubar.battery_mah", Formatters.count(capacity)))
                }
                if let capacity = readings.fullMilliampHours {
                    detailLine("menubar.battery_full_mah",
                               value: L10n.string("menubar.battery_mah", Formatters.count(capacity)))
                }
                if let capacity = readings.designMilliampHours {
                    detailLine("menubar.battery_design_mah",
                               value: L10n.string("menubar.battery_mah", Formatters.count(capacity)))
                }
            }
            .padding(.top, Spacing.tight)
            }
        }
        .batteryCard()
    }

    private func detailLine(_ key: String, value: String) -> some View {
        HStack(spacing: Spacing.small) {
            Text(LocalizedStringKey(key), bundle: .oust).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(verbatim: value).monospacedDigit()
        }
        .font(Typography.caption)
        .accessibilityElement(children: .combine)
    }

    // Colors are visual scales, not hardware safety thresholds. In particular,
    // Apple's ambient-temperature limits do not apply to this internal sensor.
    private var capacityTint: Color {
        guard let capacity = navigation.batteryHealth?.maximumCapacity else { return .secondary }
        let fraction = min(1, max(0, Double(capacity - 70) / 30))
        return Color(hue: fraction / 3, saturation: 0.8, brightness: colorScheme == .dark ? 0.95 : 0.55)
    }

    private var temperatureTint: Color {
        guard let temperature = diagnostics?.temperature else { return .secondary }
        let warmth = min(1, max(0, (temperature - 25) / 35))
        return Color(hue: (1 - warmth) * 0.4, saturation: 0.8, brightness: colorScheme == .dark ? 0.95 : 0.55)
    }

    private func metric(_ label: String, value: String?, symbol: String, tint: Color, valueTint: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            HStack(spacing: Spacing.tight) {
                Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
                Text(LocalizedStringKey(label), bundle: .oust)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            .font(.system(size: 11)).foregroundStyle(.secondary)
            .frame(height: 16, alignment: .leading)
            Text(verbatim: value ?? L10n.string("menubar.metric_unknown"))
                .font(value == nil ? Typography.caption : .system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(value == nil ? Color.secondary : (valueTint ?? .primary))
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .center)
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: value)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: 39, alignment: .topLeading)
        .batteryCard()
        .accessibilityElement(children: .combine)
    }

    private func energy(_ battery: BatteryReading) -> some View {
        HStack(alignment: .center, spacing: Spacing.small) {
            Group {
                if battery.state == .onBattery {
                    Image(systemName: battery.symbol)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("menubar.battery_state.onBattery", bundle: .oust))
                } else if let nominal = diagnostics?.nominalWatts {
                    chargerButton(nominal).controlSize(.small)
                } else {
                    Image(systemName: "powerplug.fill")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("menubar.battery_charger_unknown", bundle: .oust))
                }
            }
            VStack(spacing: Spacing.tight) {
                powerReading(battery).frame(maxWidth: .infinity)
                flowArrow.frame(height: 5)
            }
            .frame(maxWidth: .infinity)
            Image(systemName: "laptopcomputer")
                .font(.system(size: 29, weight: .medium)).foregroundStyle(.blue)
                .frame(minWidth: 44, minHeight: 32)
                .accessibilityLabel(Text("menubar.battery_mac_short", bundle: .oust))
        }
        .batteryCard()
    }

    private var flowArrow: some View {
        Capsule().fill(Color.blue.opacity(0.45))
            .overlay { MenuSheen(active: presented && hasEnergyFlow) }
            .clipShape(Capsule())
            .frame(height: 5)
            .accessibilityHidden(true)
    }

    private var hasEnergyFlow: Bool {
        switch diagnostics?.inputPower {
        case .measured(let watts), .estimated(let watts): watts > 0
        case nil: (diagnostics?.batteryWatts ?? 0) > 0
        }
    }

    @ViewBuilder private func powerReading(_ battery: BatteryReading) -> some View {
        if battery.state == .onBattery, let watts = diagnostics?.batteryWatts {
            powerValue(watts, caption: "menubar.battery_battery_estimate_short")
        } else if case let .measured(watts)? = diagnostics?.inputPower {
            powerValue(watts, caption: "menubar.battery_input_caption")
        } else if case let .estimated(watts)? = diagnostics?.inputPower {
            powerValue(watts, caption: "menubar.battery_input_estimated_short")
        } else {
            Text(!diagnosticsRead ? "menubar.battery_refreshing" : battery.state == .onBattery
                 ? "menubar.battery_energy_on_battery" : "menubar.battery_input_unknown", bundle: .oust)
                .font(Typography.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func powerValue(_ watts: Double, caption: String) -> some View {
        VStack(spacing: Spacing.tight) {
            Text(verbatim: L10n.string("menubar.battery_watts", decimal(watts)))
                .font(.system(size: 23, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.blue)
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: watts)
                .fixedSize()
            if caption != "menubar.battery_input_caption" {
                Text(LocalizedStringKey(caption), bundle: .oust)
                    .font(Typography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: L10n.string(caption) + " · " + L10n.string("menubar.battery_watts", decimal(watts))))
    }

    private func chargerButton(_ nominal: Int) -> some View {
        Button { showsCharger.toggle() } label: {
            Label {
                Text(verbatim: L10n.string("menubar.battery_watts", Formatters.count(nominal)))
            } icon: { Image(systemName: "powerplug.fill").font(.system(size: 21, weight: .medium)) }
        }
        .foregroundStyle(.purple)
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .accessibilityLabel(Text(verbatim: L10n.string("menubar.battery_charger", Formatters.count(nominal))))
        .popover(isPresented: $showsCharger) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                if let nominal = diagnostics?.nominalWatts {
                    Text(verbatim: L10n.string("menubar.battery_charger_nominal", Formatters.count(nominal)))
                }
                if let watts = diagnostics?.macWatts {
                    Text(verbatim: L10n.string("menubar.battery_mac_power", decimal(watts)))
                }
                if watch.battery?.state == .charging, let watts = diagnostics?.batteryWatts {
                    Text(verbatim: L10n.string("menubar.battery_net_charge_estimate", decimal(watts)))
                }
            }
            .font(Typography.caption)
            .padding(Spacing.medium)
        }
    }

    private func decimal(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }

    private var thermalState: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: L10n.string("menubar.mac_thermal_nominal")
        case .fair: L10n.string("menubar.mac_thermal_fair")
        case .serious: L10n.string("menubar.mac_thermal_serious")
        case .critical: L10n.string("menubar.mac_thermal_critical")
        @unknown default: L10n.string("menubar.mac_thermal_unknown")
        }
    }
}

private struct BatteryLevelBar: View {
    let level: Int
    let color: Color
    let shimmering: Bool
    var height: CGFloat = 7

    var body: some View {
        GeometryReader { proxy in
            let fill = proxy.size.width * Double(min(100, max(0, level))) / 100
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(color)
                    .overlay {
                        if shimmering, fill > 0 {
                            MenuSheen(active: true).clipShape(Capsule())
                        }
                    }
                    .frame(width: fill)
            }
        }
        .frame(height: height)
    }
}

extension View {
    func batteryCard(tint: Color? = nil, inset: CGFloat = Spacing.small) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.medium)
        return self.padding(inset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint?.opacity(0.08) ?? Color.primary.opacity(0.038), in: shape)
            .overlay {
                shape.fill(LinearGradient(colors: [.white.opacity(0.045), .clear], startPoint: .top, endPoint: .bottom))
                    .allowsHitTesting(false)
            }
            .overlay { shape.strokeBorder(tint?.opacity(0.22) ?? Color.primary.opacity(0.09)).allowsHitTesting(false) }
            .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
    }
}

/// Le statut reste lisible : seule la décoration de la carte est désaturée.
struct DisconnectedBatteryStatus: View {
    var body: some View {
        Text("settings.battery.offline", bundle: .oust)
            .font(Typography.caption).foregroundStyle(Color.white.opacity(0.85))
    }
}
