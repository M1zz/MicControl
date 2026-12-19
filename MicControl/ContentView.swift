// ContentView.swift
// The menu bar panel.

import SwiftUI
import CoreAudio

struct ContentView: View {
    @EnvironmentObject private var model: AudioModel
    @ObservedObject var meter: LevelMeter

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            microphone
            if model.monitorOn != nil { monitor }
            headphones
            advanced
            HStack {
                TipMenu().fixedSize()
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 340)
        .onAppear { meter.start(model.inputID) }
        .onDisappear { meter.stop() }
        .onReceive(model.$inputID.removeDuplicates().dropFirst()) { meter.start($0) }
    }

    // MARK: Sections

    private var microphone: some View {
        Panel("Microphone", icon: "mic") {
            devicePicker(model.inputs, selection: model.inputID, select: model.selectInput)

            if let gain = model.micGain {
                FaderRow(title: "Gain", fader: gain, linked: model.linked, editing: editing) {
                    model.micGain?.set($0, channel: $1)
                }
            } else {
                Note("This mic has no gain control in software.")
            }

            MeterView(meter: meter)

            HStack {
                if let muted = model.micMuted {
                    Toggle("Mute", isOn: Binding(get: { muted }, set: model.setMicMuted))
                }
                Spacer()
                if model.micGain?.isStereo == true || model.headphoneVolume?.isStereo == true {
                    Toggle("Link L/R", isOn: $model.linked)
                }
            }
        }
    }

    private var monitor: some View {
        Panel("Direct monitor", icon: "ear") {
            Toggle("Hear the mic in headphones", isOn: Binding(get: { model.monitorOn ?? false },
                                                               set: model.setMonitorOn))
            if let level = model.monitorLevel {
                FaderRow(title: "Level", fader: level, linked: model.linked, editing: editing) {
                    model.monitorLevel?.set($0, channel: $1)
                }
                .disabled(model.monitorOn != true)
            }
            Note("Done in the mic itself: no delay.")
        }
    }

    private var headphones: some View {
        Panel("Headphones", icon: "headphones") {
            devicePicker(model.outputs, selection: model.outputID, select: model.selectOutput)
            if let volume = model.headphoneVolume {
                FaderRow(title: "Volume", fader: volume, linked: model.linked, editing: editing) {
                    model.headphoneVolume?.set($0, channel: $1)
                }
            } else {
                Note("This output has no volume control in software.")
            }
            if let muted = model.headphoneMuted {
                Toggle("Mute", isOn: Binding(get: { muted }, set: model.setHeadphoneMuted))
            }
        }
    }

    private var advanced: some View {
        DisclosureGroup("Advanced") {
            VStack(alignment: .leading, spacing: 8) {
                if model.sampleRates.count > 1 {
                    Picker("Sample rate", selection: Binding(get: { model.sampleRate }, set: model.setSampleRate)) {
                        ForEach(model.sampleRates, id: \.self) { Text(Self.kHz($0)).tag($0) }
                    }
                }
                info("Format", [Self.kHz(model.sampleRate), model.formatSummary].filter { !$0.isEmpty }.joined(separator: " · "))
                if let latency = model.latencyMs {
                    info("Hardware latency", String(format: "%.1f ms", latency))
                }
                defaultRow("Mic for all apps", isDefault: model.inputID == model.defaultInput) { model.makeDefault(input: true) }
                defaultRow("Headphones for all apps", isDefault: model.outputID == model.defaultOutput) { model.makeDefault(input: false) }
            }
            .padding(.top, 6)
        }
    }

    // MARK: Pieces

    private func editing(_ active: Bool) {
        model.isEditing = active
        if !active { model.scheduleReload() }
    }

    private func devicePicker(_ devices: [AudioDevice], selection: AudioDeviceID,
                              select: @escaping (AudioDeviceID) -> Void) -> some View {
        Picker("Device", selection: Binding(get: { selection }, set: select)) {
            ForEach(devices) { Text($0.name).tag($0.id) }
        }
        .labelsHidden()
    }

    private func info(_ title: LocalizedStringKey, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(verbatim: value).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    private func defaultRow(_ title: LocalizedStringKey, isDefault: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            Text(title)
            Spacer()
            if isDefault {
                Image(systemName: "checkmark").foregroundStyle(.secondary)
            } else {
                Button("Use", action: action)
            }
        }
    }

    private static func kHz(_ rate: Double) -> String {
        rate > 0 ? String(format: rate.truncatingRemainder(dividingBy: 1000) == 0 ? "%.0f kHz" : "%.1f kHz", rate / 1000) : ""
    }
}

// MARK: - Building blocks

private struct Panel<Content: View>: View {
    let title: LocalizedStringKey
    let icon: String
    @ViewBuilder let content: Content

    init(_ title: LocalizedStringKey, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.headline)
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct Note: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View { Text(text).font(.caption).foregroundStyle(.secondary) }
}

private struct FaderRow: View {
    let title: LocalizedStringKey
    let fader: Fader
    let linked: Bool
    let editing: (Bool) -> Void
    let set: (Float, Int?) -> Void

    var body: some View {
        if linked || !fader.isStereo {
            row(Text(title), index: 0, channel: nil)
        } else {
            ForEach(fader.elements.indices, id: \.self) { i in
                row(Text(title) + Text(verbatim: " \(fader.channelName(i))"), index: i, channel: i)
            }
        }
    }

    private func row(_ label: Text, index: Int, channel: Int?) -> some View {
        VStack(spacing: 2) {
            HStack {
                label
                Spacer()
                Text(fader.format(fader.values[index])).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { fader.values[index] }, set: { set($0, channel) }),
                   in: fader.range, onEditingChanged: editing)
        }
    }
}

private struct MeterView: View {
    @ObservedObject var meter: LevelMeter

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if meter.accessDenied {
                Note("Allow microphone access in System Settings to see levels.")
            }
            ForEach(meter.levels.indices, id: \.self) { i in
                HStack(spacing: 6) {
                    bar(level: meter.levels[i], hold: meter.holds[i])
                    Text(meter.holds[i] <= LevelMeter.floor ? "–∞" : String(format: "%.0f", meter.holds[i]))
                        .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                        .frame(width: 26, alignment: .trailing)
                }
            }
            if meter.clipped {
                Button { meter.resetClip() } label: {
                    Label("Clipped: lower the gain", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .help("Click to reset")
            }
        }
    }

    private func bar(level: Float, hold: Float) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                LinearGradient(stops: [.init(color: .green, location: 0),
                                       .init(color: .green, location: 0.7),   // -18 dBFS
                                       .init(color: .yellow, location: 0.85), // -9 dBFS
                                       .init(color: .red, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: w * Self.fraction(level))
                    }
                    .clipShape(Capsule())
                Rectangle().fill(.primary.opacity(0.7))
                    .frame(width: 2)
                    .offset(x: max(w * Self.fraction(hold) - 2, 0))
                    .opacity(hold > LevelMeter.floor ? 1 : 0)
            }
        }
        .frame(height: 6)
    }

    private static func fraction(_ db: Float) -> CGFloat {
        CGFloat(min(max((db - LevelMeter.floor) / -LevelMeter.floor, 0), 1))
    }
}
