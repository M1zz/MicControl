// LevelMeter.swift
// Live peak meter for an input device, read straight from the HAL.

import Foundation
import CoreAudio
import AVFoundation

final class LevelMeter: ObservableObject {
    static let floor: Float = -60   // dBFS at the left edge of the meter

    @Published private(set) var levels: [Float] = []   // dBFS, with release
    @Published private(set) var holds: [Float] = []    // dBFS, peak hold
    @Published private(set) var clipped = false
    @Published private(set) var accessDenied = false

    private let queue = DispatchQueue(label: "LevelMeter")
    private let lock = NSLock()
    private var pending: [Float] = []                  // linear peaks since the last tick
    private var holdUntil: [Date] = []
    private var device: AudioDeviceID = 0
    private var procID: AudioDeviceIOProcID?
    private var timer: Timer?

    func start(_ device: AudioDeviceID) {
        stop()
        guard device != 0 else { return }
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async {
                self.accessDenied = !granted
                if granted { self.open(device) }
            }
        }
    }

    func stop() {
        if let procID {
            AudioDeviceStop(device, procID)
            AudioDeviceDestroyIOProcID(device, procID)
        }
        procID = nil
        timer?.invalidate()
        timer = nil
        levels = []
        holds = []
    }

    func resetClip() { clipped = false }

    private func open(_ device: AudioDeviceID) {
        guard procID == nil else { return }
        var id: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&id, device, queue) { [weak self] _, input, _, _, _ in
            self?.ingest(input)
        }
        guard status == noErr, let id else { return }
        self.device = device
        procID = id
        AudioDeviceStart(device, id)
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
    }

    /// Audio thread: keep the largest sample per channel until the UI collects it.
    private func ingest(_ input: UnsafePointer<AudioBufferList>) {
        var peaks: [Float] = []
        for buffer in UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)) {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float32.self) else { continue }
            let channels = max(Int(buffer.mNumberChannels), 1)
            let frames = Int(buffer.mDataByteSize) / MemoryLayout<Float32>.size / channels
            for c in 0..<channels {
                var peak: Float = 0
                for f in 0..<frames { peak = max(peak, abs(data[f * channels + c])) }
                peaks.append(peak)
            }
        }
        lock.lock()
        if pending.count == peaks.count {
            for i in peaks.indices { pending[i] = max(pending[i], peaks[i]) }
        } else {
            pending = peaks
        }
        lock.unlock()
    }

    /// UI thread: release at 24 dB/s, hold peaks for 1.5 s.
    private func tick() {
        lock.lock()
        let peaks = pending
        pending = pending.map { _ in 0 }
        lock.unlock()

        if levels.count != peaks.count {
            levels = peaks.map { _ in Self.floor }
            holds = levels
            holdUntil = peaks.map { _ in .distantPast }
        }
        let now = Date()
        for (i, peak) in peaks.enumerated() {
            if peak >= 0.999 { clipped = true }
            let db = max(20 * log10(max(peak, 1e-6)), Self.floor)
            levels[i] = max(db, levels[i] - 24.0 / 30)
            if db >= holds[i] || now > holdUntil[i] {
                holds[i] = db
                holdUntil[i] = now.addingTimeInterval(1.5)
            }
        }
    }
}
