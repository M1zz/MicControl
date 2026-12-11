// AudioModel.swift
// Hardware controls of the chosen mic and headphone devices, kept in sync with the device.

import Foundation
import CoreAudio

struct AudioDevice: Identifiable, Hashable {
    let id: AudioDeviceID
    let name: String
    let uid: String
}

/// One hardware fader: a volume-like property on the master element or on each channel.
struct Fader {
    let device: AudioDeviceID
    let selector: AudioObjectPropertySelector
    let scope: AudioObjectPropertyScope
    let elements: [UInt32]
    let range: ClosedRange<Float>
    let isDecibels: Bool
    private(set) var values: [Float]

    /// Volume in dB when the device reports it, else the plain 0–1 scalar.
    static func volume(_ device: AudioDeviceID, _ scope: AudioObjectPropertyScope) -> Fader? {
        Fader(device, kAudioDevicePropertyVolumeDecibels, scope, rangeSelector: kAudioDevicePropertyVolumeRangeDecibels)
            ?? Fader(device, kAudioDevicePropertyVolumeScalar, scope)
    }

    init?(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope,
          rangeSelector: AudioObjectPropertySelector? = nil) {
        let elements = HAL.controlElements(device, selector, scope)
        guard let first = elements.first else { return nil }
        if let rangeSelector {
            guard let r = HAL.get(device, rangeSelector, scope, first, as: AudioValueRange.self),
                  r.mMaximum > r.mMinimum else { return nil }
            range = Float(r.mMinimum)...Float(r.mMaximum)
        } else {
            range = 0...1
        }
        self.device = device
        self.selector = selector
        self.scope = scope
        self.elements = elements
        self.isDecibels = rangeSelector != nil
        values = elements.map { HAL.get(device, selector, scope, $0, as: Float32.self) ?? 0 }
    }

    var isStereo: Bool { elements.count > 1 }

    func channelName(_ index: Int) -> String {
        elements.count == 2 ? (index == 0 ? "L" : "R") : "Ch \(elements[index])"
    }

    func format(_ value: Float) -> String {
        isDecibels ? String(format: "%+.1f dB", value) : "\(Int((value * 100).rounded()))%"
    }

    /// Writes to one channel, or to all when `channel` is nil.
    mutating func set(_ value: Float, channel: Int?) {
        let value = min(max(value, range.lowerBound), range.upperBound)
        for (i, element) in elements.enumerated() where channel == nil || channel == i {
            HAL.set(device, selector, scope, element, Float32(value))
            values[i] = value
        }
    }
}

final class AudioModel: ObservableObject {
    @Published private(set) var inputs: [AudioDevice] = []
    @Published private(set) var outputs: [AudioDevice] = []
    @Published private(set) var inputID: AudioDeviceID = 0
    @Published private(set) var outputID: AudioDeviceID = 0
    @Published private(set) var defaultInput: AudioDeviceID = 0
    @Published private(set) var defaultOutput: AudioDeviceID = 0

    @Published var micGain: Fader?
    @Published private(set) var micMuted: Bool?
    @Published private(set) var monitorOn: Bool?
    @Published var monitorLevel: Fader?
    @Published var headphoneVolume: Fader?
    @Published private(set) var headphoneMuted: Bool?

    @Published private(set) var sampleRate: Double = 0
    @Published private(set) var sampleRates: [Double] = []
    @Published private(set) var formatSummary = ""
    @Published private(set) var latencyMs: Double?

    @Published var linked = UserDefaults.standard.object(forKey: "linked") as? Bool ?? true {
        didSet { UserDefaults.standard.set(linked, forKey: "linked") }
    }

    /// True while a slider is being dragged; device echoes are ignored until it ends.
    var isEditing = false

    private var deviceListeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var pendingReload: DispatchWorkItem?

    init() {
        refreshDevices()
        for selector in [kAudioHardwarePropertyDevices,
                         kAudioHardwarePropertyDefaultInputDevice,
                         kAudioHardwarePropertyDefaultOutputDevice] {
            var addr = HAL.address(selector)
            AudioObjectAddPropertyListenerBlock(HAL.system, &addr, .main) { [weak self] _, _ in
                self?.refreshDevices()
            }
        }
    }

    // MARK: Devices

    func refreshDevices() {
        let all = HAL.devices().map {
            AudioDevice(id: $0,
                        name: HAL.string($0, kAudioObjectPropertyName) ?? "Unknown",
                        uid: HAL.string($0, kAudioDevicePropertyDeviceUID) ?? "")
        }
        inputs = all.filter { HAL.channelCount($0.id, HAL.input) > 0 }
        outputs = all.filter { HAL.channelCount($0.id, HAL.output) > 0 }
        defaultInput = HAL.defaultDevice(input: true)
        defaultOutput = HAL.defaultDevice(input: false)

        let newInput = pick(inputs, current: inputID, rememberedKey: "inputUID", fallback: defaultInput)
        let newOutput = pick(outputs, current: outputID, rememberedKey: "outputUID", fallback: defaultOutput)
        if newInput != inputID || newOutput != outputID {
            inputID = newInput
            outputID = newOutput
            listenToDevices()
        }
        reloadControls()
    }

    /// Keeps the current device; otherwise the one the user last chose, if plugged in; otherwise the system default.
    private func pick(_ devices: [AudioDevice], current: AudioDeviceID, rememberedKey: String,
                      fallback: AudioDeviceID) -> AudioDeviceID {
        if let uid = UserDefaults.standard.string(forKey: rememberedKey),
           let remembered = devices.first(where: { $0.uid == uid }) { return remembered.id }
        if devices.contains(where: { $0.id == current }) { return current }
        return fallback
    }

    func selectInput(_ id: AudioDeviceID) { select(id, in: inputs, key: "inputUID") }
    func selectOutput(_ id: AudioDeviceID) { select(id, in: outputs, key: "outputUID") }

    private func select(_ id: AudioDeviceID, in devices: [AudioDevice], key: String) {
        guard let device = devices.first(where: { $0.id == id }) else { return }
        UserDefaults.standard.set(device.uid, forKey: key)
        refreshDevices()
    }

    func makeDefault(input: Bool) {
        HAL.setDefaultDevice(input ? inputID : outputID, input: input)
    }

    // MARK: Controls

    func setMicMuted(_ on: Bool) {
        HAL.setSwitch(on, inputID, kAudioDevicePropertyMute, HAL.input)
        micMuted = on
    }

    func setMonitorOn(_ on: Bool) {
        HAL.setSwitch(on, inputID, kAudioDevicePropertyPlayThru, HAL.input)
        monitorOn = on
    }

    func setHeadphoneMuted(_ on: Bool) {
        HAL.setSwitch(on, outputID, kAudioDevicePropertyMute, HAL.output)
        headphoneMuted = on
    }

    func setSampleRate(_ rate: Double) {
        HAL.set(inputID, kAudioDevicePropertyNominalSampleRate, HAL.global, HAL.main, Float64(rate))
        scheduleReload()
    }

    func scheduleReload() {
        pendingReload?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isEditing else { return }
            self.reloadControls()
        }
        pendingReload = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func reloadControls() {
        micGain = Fader.volume(inputID, HAL.input)
        micMuted = HAL.switchValue(inputID, kAudioDevicePropertyMute, HAL.input)
        monitorOn = HAL.switchValue(inputID, kAudioDevicePropertyPlayThru, HAL.input)
        // dB first: on the Yeti the scalar control only lands on coarse steps.
        monitorLevel = Fader(inputID, kAudioDevicePropertyPlayThruVolumeDecibels, HAL.input,
                             rangeSelector: kAudioDevicePropertyPlayThruVolumeRangeDecibels)
            ?? Fader(inputID, kAudioDevicePropertyPlayThruVolumeScalar, HAL.input)
        headphoneVolume = Fader.volume(outputID, HAL.output)
        headphoneMuted = HAL.switchValue(outputID, kAudioDevicePropertyMute, HAL.output)

        let rate = HAL.get(inputID, kAudioDevicePropertyNominalSampleRate, as: Float64.self) ?? 0
        sampleRate = rate
        let ranges = HAL.array(inputID, kAudioDevicePropertyAvailableNominalSampleRates, as: AudioValueRange.self)
        sampleRates = Array(Set(ranges.flatMap { [$0.mMinimum, $0.mMaximum] })).sorted()

        formatSummary = Self.formatSummary(inputID)
        if rate > 0,
           let latency = HAL.get(inputID, kAudioDevicePropertyLatency, HAL.input, as: UInt32.self),
           let safety = HAL.get(inputID, kAudioDevicePropertySafetyOffset, HAL.input, as: UInt32.self) {
            latencyMs = Double(latency + safety) / rate * 1000
        } else {
            latencyMs = nil
        }
    }

    private static func formatSummary(_ device: AudioDeviceID) -> String {
        guard let stream = HAL.array(device, kAudioDevicePropertyStreams, HAL.input, as: AudioStreamID.self).first,
              let f = HAL.get(stream, kAudioStreamPropertyPhysicalFormat, as: AudioStreamBasicDescription.self)
        else { return "" }
        let channels = f.mChannelsPerFrame == 1 ? String(localized: "Mono")
            : f.mChannelsPerFrame == 2 ? String(localized: "Stereo")
            : String(localized: "\(Int(f.mChannelsPerFrame)) channels")
        return "\(f.mBitsPerChannel)-bit · \(channels)"
    }

    // MARK: Device change listeners (hardware knobs, other apps, System Settings)

    private func listenToDevices() {
        for (device, addr, block) in deviceListeners {
            var addr = addr
            AudioObjectRemovePropertyListenerBlock(device, &addr, .main, block)
        }
        deviceListeners = []
        for device in Set([inputID, outputID]) where device != 0 {
            var addr = HAL.address(kAudioObjectPropertySelectorWildcard,
                                   kAudioObjectPropertyScopeWildcard,
                                   kAudioObjectPropertyElementWildcard)
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.scheduleReload() }
            if AudioObjectAddPropertyListenerBlock(device, &addr, .main, block) == noErr {
                deviceListeners.append((device, addr, block))
            }
        }
    }
}
