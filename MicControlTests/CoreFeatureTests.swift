// CoreFeatureTests.swift
// The core features in docs/core-features.json, checked on a real USB mic (such as a Blue Yeti).
// Every test puts the device back the way it found it.

import XCTest
import CoreAudio
@testable import MicDial

/// Shared setup: an AudioModel pointed at the first plugged-in mic that has the control under test.
class HardwareTestCase: XCTestCase {
    var model: AudioModel!
    private var savedDefaults: [String: Any] = [:]

    override func setUp() {
        super.setUp()
        for key in ["inputUID", "outputUID", "linked"] {
            if let value = UserDefaults.standard.object(forKey: key) { savedDefaults[key] = value }
        }
        model = AudioModel()
    }

    override func tearDown() {
        for key in ["inputUID", "outputUID", "linked"] {
            UserDefaults.standard.set(savedDefaults[key], forKey: key)
        }
        model = nil
        super.tearDown()
    }

    /// Selects the first input device for which `has` is true. With none plugged in the test fails:
    /// a core feature is not checked until it ran on real hardware.
    func selectInput(where has: (AudioDeviceID) -> Bool, _ what: String) throws {
        let device = try XCTUnwrap(model.inputs.first(where: { has($0.id) }),
                                   "No plugged-in mic offers \(what): plug in the USB mic to check this feature")
        model.selectInput(device.id)
        XCTAssertEqual(model.inputID, device.id)
    }
}

/// mic-gain: moving the gain changes the mic's hardware level.
final class MicGainTests: HardwareTestCase {
    func testGainChangesHardwareLevel() throws {
        try selectInput(where: { !HAL.controlElements($0, kAudioDevicePropertyVolumeDecibels, HAL.input).isEmpty },
                        "gain in dB")
        let original = try XCTUnwrap(model.micGain)
        defer { for (i, v) in original.values.enumerated() { model.micGain?.set(v, channel: i) } }

        // A point well away from where the gain sits now, so the change is real.
        let range = original.range
        let low = range.lowerBound + (range.upperBound - range.lowerBound) * 0.25
        let high = range.lowerBound + (range.upperBound - range.lowerBound) * 0.75
        let target = abs(original.values[0] - low) > abs(original.values[0] - high) ? low : high
        model.micGain?.set(target, channel: nil)

        let reread = try XCTUnwrap(Fader.volume(model.inputID, HAL.input))
        for value in reread.values { XCTAssertEqual(value, target, accuracy: 1.0) }
    }
}

/// level-meter: the meter reads live input while open and lets go of the mic when closed.
final class LevelMeterTests: HardwareTestCase {
    func testMeterReadsInputAndStops() throws {
        // The USB mic (it has direct monitoring), not the Mac's built-in one.
        try selectInput(where: { !HAL.controlElements($0, kAudioDevicePropertyPlayThru, HAL.input).isEmpty },
                        "audio input")
        let meter = LevelMeter()
        meter.start(model.inputID)

        let deadline = Date().addingTimeInterval(5)
        while meter.levels.isEmpty && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertFalse(meter.accessDenied, "Microphone access is off for MicDial")
        XCTAssertEqual(meter.levels.count, HAL.channelCount(model.inputID, HAL.input), "meter got no audio")
        XCTAssertTrue(meter.levels.allSatisfy { $0 >= LevelMeter.floor && $0 <= 0 })

        meter.stop()
        XCTAssertTrue(meter.levels.isEmpty, "meter kept running after it was closed")
    }
}

/// direct-monitor: turning direct monitoring on and off, and its level, reach the mic.
final class DirectMonitorTests: HardwareTestCase {
    func testMonitorSwitchAndLevel() throws {
        try selectInput(where: { !HAL.controlElements($0, kAudioDevicePropertyPlayThru, HAL.input).isEmpty },
                        "direct monitoring")
        let wasOn = try XCTUnwrap(model.monitorOn)
        let level = try XCTUnwrap(model.monitorLevel)
        defer {
            for (i, v) in level.values.enumerated() { model.monitorLevel?.set(v, channel: i) }
            model.setMonitorOn(wasOn)
        }

        model.setMonitorOn(!wasOn)
        XCTAssertEqual(HAL.switchValue(model.inputID, kAudioDevicePropertyPlayThru, HAL.input), !wasOn)
        model.setMonitorOn(wasOn)
        XCTAssertEqual(HAL.switchValue(model.inputID, kAudioDevicePropertyPlayThru, HAL.input), wasOn)

        let span = level.range.upperBound - level.range.lowerBound
        let low = level.range.lowerBound + span * 0.3, high = level.range.lowerBound + span * 0.8
        let target = abs(level.values[0] - low) > abs(level.values[0] - high) ? low : high
        model.monitorLevel?.set(target, channel: nil)
        let reread = try XCTUnwrap(Fader(model.inputID, level.selector, HAL.input,
                                         rangeSelector: level.isDecibels ? kAudioDevicePropertyPlayThruVolumeRangeDecibels : nil))
        let step = (level.range.upperBound - level.range.lowerBound) * 0.06
        for value in reread.values { XCTAssertEqual(value, target, accuracy: step) }
    }
}

/// mute: muting reaches the mic and the menu bar mark changes.
final class MuteTests: HardwareTestCase {
    func testMuteReachesMicAndIcon() throws {
        try selectInput(where: { !HAL.controlElements($0, kAudioDevicePropertyMute, HAL.input).isEmpty }, "mute")
        let wasMuted = try XCTUnwrap(model.micMuted)
        defer { model.setMicMuted(wasMuted) }

        model.setMicMuted(true)
        XCTAssertEqual(HAL.switchValue(model.inputID, kAudioDevicePropertyMute, HAL.input), true)
        model.setMicMuted(false)
        XCTAssertEqual(HAL.switchValue(model.inputID, kAudioDevicePropertyMute, HAL.input), false)

        XCTAssertNotEqual(MenuBarIcon.muted.tiffRepresentation, MenuBarIcon.normal.tiffRepresentation)
    }
}
