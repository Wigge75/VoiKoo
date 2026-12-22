// InputDevices.swift
// Listet Mikrofone auf und wählt das passende für die Aufnahme.
// Bluetooth-Kopfhörer schalten in den dünnen Telefonie-Klang, sobald ihr Mikrofon benutzt wird.
// „Automatisch“ weicht deshalb auf das eingebaute Mikrofon aus.

import CoreAudio
import Foundation

struct InputDevice: Identifiable, Hashable {
    /// Bleibt über Neustarts gleich, anders als die CoreAudio-Nummer.
    let uid: String
    let name: String
    let transport: UInt32

    var id: String { uid }
    var isBuiltIn: Bool { transport == kAudioDeviceTransportTypeBuiltIn }
    var isBluetooth: Bool {
        transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }
}

enum InputDevices {

    /// Gespeicherter Wert für die automatische Wahl.
    static let automatic = "auto"

    static func all() -> [InputDevice] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = propertyAddress(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        let stride = MemoryLayout<AudioObjectID>.stride
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / stride)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.prefix(Int(size) / stride).filter(hasInput).compactMap(device)
    }

    /// UID des Mikrofons für die nächste Aufnahme. nil heißt: das in macOS eingestellte.
    static func uidForRecording(setting: String) -> String? {
        let devices = all()
        if setting != automatic {
            // Ist das gewählte Mikrofon nicht angeschlossen, gilt die Automatik.
            if devices.contains(where: { $0.uid == setting }) { return setting }
        }
        guard let current = systemDefault(), current.isBluetooth else { return nil }
        return devices.first(where: \.isBuiltIn)?.uid
    }

    // MARK: - CoreAudio

    private static func systemDefault() -> InputDevice? {
        var address = propertyAddress(kAudioHardwarePropertyDefaultInputDevice)
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return device(id)
    }

    private static func device(_ id: AudioObjectID) -> InputDevice? {
        guard let uid = string(kAudioDevicePropertyDeviceUID, of: id),
              let name = string(kAudioObjectPropertyName, of: id) else { return nil }
        var address = propertyAddress(kAudioDevicePropertyTransportType)
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(id, &address, 0, nil, &size, &transport)
        // Virtuelle Sammelgeräte (z. B. von Ton-Mitschnitten) sind keine Mikrofone.
        guard transport != kAudioDeviceTransportTypeAggregate else { return nil }
        return InputDevice(uid: uid, name: name, transport: transport)
    }

    private static func hasInput(_ id: AudioObjectID) -> Bool {
        var address = propertyAddress(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func string(_ selector: AudioObjectPropertySelector, of id: AudioObjectID) -> String? {
        var address = propertyAddress(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    private static func propertyAddress(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}
