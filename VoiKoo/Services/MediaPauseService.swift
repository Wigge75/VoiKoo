// MediaPauseService.swift
// Pausiert laufende Musik während der Aufnahme, indem die Play/Pause-Taste (F8) simuliert wird.
// Die Taste schaltet nur um. Deshalb wird vorher geprüft, ob überhaupt eine App Ton ausgibt,
// und nur fortgesetzt, was VoiKoo selbst pausiert hat.
//
// Spielt Spotify auf einer Box (Spotify Connect), gibt der Mac keinen Ton aus. Dafür wird
// Spotifys öffentliche Meldung über Start und Pause mitgelesen. Sie braucht keine Freigabe.

import AppKit
import CoreAudio

@MainActor
final class MediaPauseService: NSObject {

    private var didPause = false
    /// Letzte Meldung von Spotify. nil, solange noch keine kam.
    private var spotifyIsPlaying: Bool?
    /// Spotify hat die Pause durch VoiKoo bestätigt.
    private var spotifyConfirmedPause = false
    private var terminationObserver: NSObjectProtocol?

    /// Benutzen das Mikrofon, ohne dass ein Gespräch läuft: Siri lauscht dauerhaft,
    /// und die Ton-Einstellungen zeigen den Eingangspegel an.
    private static let ignoredInputBundleIDs: Set<String> = [
        "com.apple.CoreSpeech", "com.apple.Sound-Settings.extension"
    ]
    /// Hinweistöne des Systems sind keine Musik.
    private static let ignoredOutputBundleIDs: Set<String> = ["systemsoundserverd"]
    private static let spotifyBundleID = "com.spotify.client"

    override init() {
        super.init()

        // `deliverImmediately` ist nötig: Sonst hält macOS die Meldungen zurück, solange VoiKoo
        // im Hintergrund ist, also fast immer.
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(spotifyStateChanged),
            name: Notification.Name("com.spotify.client.PlaybackStateChanged"),
            object: nil,
            suspensionBehavior: .deliverImmediately
        )

        // Wird VoiKoo während einer Aufnahme beendet, soll die Musik nicht pausiert bleiben.
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.resumeIfPaused() }
        }
    }

    @objc private func spotifyStateChanged(_ notification: Notification) {
        guard let state = notification.userInfo?["Player State"] as? String else { return }
        let isPlaying = state == "Playing"
        spotifyIsPlaying = isPlaying

        // Startet der Nutzer Spotify während der Aufnahme selbst wieder, würde die Taste
        // am Ende pausieren statt fortsetzen. „Playing“ zählt erst nach der bestätigten Pause,
        // weil auch ein Titelwechsel diese Meldung auslöst.
        guard didPause else { return }
        if !isPlaying {
            spotifyConfirmedPause = true
        } else if spotifyConfirmedPause {
            didPause = false
        }
    }

    /// Pausiert, wenn eine andere App Ton ausgibt oder Spotify auf einer Box spielt und keine andere App das Mikrofon nutzt
    /// (sonst läuft vermutlich ein Gespräch, und die Taste könnte Musik starten).
    func pauseIfPlaying() {
        // Ohne Bedienungshilfen verwirft macOS den Tastendruck.
        guard !didPause, AXIsProcessTrusted() else { return }

        let processes = Self.otherAudioProcesses()
        if NSRunningApplication.runningApplications(withBundleIdentifier: Self.spotifyBundleID).isEmpty {
            spotifyIsPlaying = nil
        }
        let isPlaying = spotifyIsPlaying == true || processes.contains {
            guard $0.isRunningOutput, !Self.ignoredOutputBundleIDs.contains($0.bundleID) else { return false }
            // Direkt nach einer Pause hält Spotify die Tonausgabe noch kurz offen. Die Meldung ist genauer.
            return !($0.bundleID == Self.spotifyBundleID && spotifyIsPlaying == false)
        }
        let isInCall = processes.contains {
            $0.isRunningInput && !Self.ignoredInputBundleIDs.contains($0.bundleID)
        }
        guard isPlaying, !isInCall else { return }

        spotifyConfirmedPause = false
        didPause = true
        Self.pressPlayPauseKey()
    }

    /// Setzt nur fort, was `pauseIfPlaying()` pausiert hat.
    /// Bewusst ohne erneute Prüfung: Browser melden nach der Pause noch einige Sekunden Ton.
    func resumeIfPaused() {
        guard didPause else { return }
        didPause = false
        Self.pressPlayPauseKey()
    }

    // MARK: - Play/Pause-Taste

    private static func pressPlayPauseKey() {
        let playPauseKey = 16          // NX_KEYTYPE_PLAY
        let auxControlSubtype: Int16 = 8 // NX_SUBTYPE_AUX_CONTROL_BUTTONS

        for keyState in [0xA, 0xB] {   // gedrückt, losgelassen
            NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(keyState << 8)),
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: auxControlSubtype,
                data1: (playPauseKey << 16) | (keyState << 8),
                data2: -1
            )?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    // MARK: - CoreAudio

    private struct AudioProcess {
        let bundleID: String
        let isRunningInput: Bool
        let isRunningOutput: Bool
    }

    /// Alle bei CoreAudio angemeldeten Prozesse außer VoiKoo. Leer, wenn macOS die Auskunft verweigert.
    private static func otherAudioProcesses() -> [AudioProcess] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = propertyAddress(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }

        let stride = MemoryLayout<AudioObjectID>.stride
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / stride)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }

        let ownPID = UInt32(ProcessInfo.processInfo.processIdentifier)
        return ids.prefix(Int(size) / stride).compactMap { id in
            guard let pid = uint32(kAudioProcessPropertyPID, of: id), pid != ownPID else { return nil }
            return AudioProcess(
                bundleID: bundleID(of: id),
                isRunningInput: uint32(kAudioProcessPropertyIsRunningInput, of: id) == 1,
                isRunningOutput: uint32(kAudioProcessPropertyIsRunningOutput, of: id) == 1
            )
        }
    }

    private static func propertyAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func uint32(_ selector: AudioObjectPropertySelector, of id: AudioObjectID) -> UInt32? {
        var address = propertyAddress(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private static func bundleID(of id: AudioObjectID) -> String {
        var address = propertyAddress(kAudioProcessPropertyBundleID)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return "" }
        return value?.takeRetainedValue() as String? ?? ""
    }
}
