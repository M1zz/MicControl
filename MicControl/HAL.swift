// HAL.swift
// Thin, typed access to Core Audio device properties.

import CoreAudio

enum HAL {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static let main = kAudioObjectPropertyElementMain
    static let global = kAudioObjectPropertyScopeGlobal
    static let input = kAudioDevicePropertyScopeInput
    static let output = kAudioDevicePropertyScopeOutput

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = global,
                        _ element: AudioObjectPropertyElement = main) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    // MARK: Generic get / set

    static func has(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                    _ scope: AudioObjectPropertyScope = global, _ element: UInt32 = main) -> Bool {
        var addr = address(selector, scope, element)
        return AudioObjectHasProperty(object, &addr)
    }

    static func isSettable(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                           _ scope: AudioObjectPropertyScope = global, _ element: UInt32 = main) -> Bool {
        var addr = address(selector, scope, element)
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(object, &addr)
            && AudioObjectIsPropertySettable(object, &addr, &settable) == noErr
            && settable.boolValue
    }

    static func get<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                       _ scope: AudioObjectPropertyScope = global, _ element: UInt32 = main,
                       as type: T.Type) -> T? {
        var addr = address(selector, scope, element)
        guard AudioObjectHasProperty(object, &addr) else { return nil }
        var size = UInt32(MemoryLayout<T>.size)
        let value = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { value.deallocate() }
        guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, value) == noErr else { return nil }
        return value.pointee
    }

    @discardableResult
    static func set<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                       _ scope: AudioObjectPropertyScope = global, _ element: UInt32 = main,
                       _ value: T) -> Bool {
        var addr = address(selector, scope, element)
        var value = value
        return AudioObjectSetPropertyData(object, &addr, 0, nil, UInt32(MemoryLayout<T>.size), &value) == noErr
    }

    static func array<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                         _ scope: AudioObjectPropertyScope = global, as type: T.Type) -> [T] {
        var addr = address(selector, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<T>.stride
        return [T](unsafeUninitializedCapacity: count) { buffer, initialized in
            let ok = AudioObjectGetPropertyData(object, &addr, 0, nil, &size, buffer.baseAddress!) == noErr
            initialized = ok ? Int(size) / MemoryLayout<T>.stride : 0
        }
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = address(selector)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    // MARK: Devices

    static func devices() -> [AudioDeviceID] {
        array(system, kAudioHardwarePropertyDevices, as: AudioDeviceID.self)
    }

    static func channelCount(_ device: AudioDeviceID, _ scope: AudioObjectPropertyScope) -> Int {
        var addr = address(kAudioDevicePropertyStreamConfiguration, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    static func defaultDevice(input: Bool) -> AudioDeviceID {
        get(system, input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
            as: AudioDeviceID.self) ?? 0
    }

    static func setDefaultDevice(_ device: AudioDeviceID, input: Bool) {
        set(system, input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
            global, main, device)
    }

    /// Elements carrying a settable control: the master element if it has one, else each channel.
    static func controlElements(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope) -> [UInt32] {
        if isSettable(device, selector, scope, main) { return [main] }
        let channels = max(channelCount(device, scope), 1)
        return (1...channels).map(UInt32.init).filter { isSettable(device, selector, scope, $0) }
    }

    // MARK: On/off switches (mute, play-through)

    static func switchValue(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector,
                            _ scope: AudioObjectPropertyScope) -> Bool? {
        guard let element = controlElements(device, selector, scope).first else { return nil }
        return get(device, selector, scope, element, as: UInt32.self).map { $0 != 0 }
    }

    static func setSwitch(_ on: Bool, _ device: AudioDeviceID, _ selector: AudioObjectPropertySelector,
                          _ scope: AudioObjectPropertyScope) {
        for element in controlElements(device, selector, scope) {
            set(device, selector, scope, element, UInt32(on ? 1 : 0))
        }
    }
}
