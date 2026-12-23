// RecordingViewModel.swift
// Central orchestrator for the recording pipeline.
// Owns all services, manages the floating panel lifecycle,
// registers the global keyboard shortcut, and drives all UI state.

import Foundation
import AVFoundation
import AppKit
import Combine
import KeyboardShortcuts
import UniformTypeIdentifiers

// MARK: - Recording State

enum RecordingState {
    case idle
    case recording
    case transcribing
    case revising
    case done(preview: String)
    case error(String)
}

// MARK: - PasteTarget

private struct PasteTarget {
    let processIdentifier: pid_t
    let application: NSRunningApplication
}

// MARK: - Import Errors

private enum ImportError: LocalizedError {
    case audioExtractionFailed

    var errorDescription: String? {
        "Audiospur konnte nicht aus der Datei extrahiert werden"
    }
}

// MARK: - RecordingViewModel

@MainActor
final class RecordingViewModel: ObservableObject {

    // Published state drives all UI
    @Published var state: RecordingState = .idle
    @Published var audioLevel: AudioLevel = AudioLevel(averageDB: -160, peakDB: -160)
    @Published var recentHistory: [HistoryEntry] = []
    /// Erklärung unter der Statuszeile des Aufnahmefensters, z. B. bei fehlender Freigabe.
    @Published var panelHint: String?

    // Services — all created once and reused
    let audioRecorder  = AudioRecorder()
    let whisperService = WhisperService()
    let parakeetService = ParakeetService()
    let hud            = HUDController()
    private let mediaPause = MediaPauseService()

    private var settings: AppSettings { AppSettings.shared }
    private var panelController = PanelController()
    private var audioCancellable: AnyCancellable?
    private var currentTask: Task<Void, Never>?

    private static let concealedPasteboardType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    /// Schreibt `text` als "concealed" auf die Zwischenablage, damit Clipboard-Manager
    /// (Alfred, Raycast, …) den Inhalt überspringen. Von der Live-Pipeline und vom
    /// Verlauf-Kopieren genutzt.
    private func copyToConcealedPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.declareTypes([.string, Self.concealedPasteboardType], owner: nil)
        NSPasteboard.general.setString(text, forType: .string)
        NSPasteboard.general.setString("", forType: Self.concealedPasteboardType)
    }

    private var pendingRecordingURL: URL?
    private var recordingStartTime: Date? = nil
    private var pasteTarget: PasteTarget?
    private var isHotkeyHeld = false

    // MARK: - Init

    init() {
        audioCancellable = audioRecorder.$audioLevel
            .receive(on: RunLoop.main)
            .sink { [weak self] level in
                self?.audioLevel = level
            }

        KeyboardShortcuts.onKeyDown(for: .toggleRecording) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isHotkeyHeld = true
                guard case .idle = self.state else { return }
                self.pasteTarget = self.captureFrontmostApp()
                self.startRecording(fromHotkey: true)
            }
        }
        KeyboardShortcuts.onKeyUp(for: .toggleRecording) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isHotkeyHeld = false
                guard case .recording = self.state else { return }
                self.stopAndProcess()
            }
        }

        KeyboardShortcuts.onKeyDown(for: .toggleMode) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let newMode: RecordingMode = AppSettings.shared.mode == .dictation ? .revision : .dictation
                AppSettings.shared.mode = newMode
                let icon = newMode == .dictation ? "mic.fill" : "doc.on.clipboard.fill"
                hud.show(icon: icon)
            }
        }

        KeyboardShortcuts.onKeyDown(for: .selectStyleBeruflich) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                AppSettings.shared.revisionStyle = .beruflich
                AppSettings.shared.mode = .revision
                hud.show(icon: RevisionStyle.beruflich.sfSymbol)
            }
        }

        KeyboardShortcuts.onKeyDown(for: .selectStyleLocker) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                AppSettings.shared.revisionStyle = .locker
                AppSettings.shared.mode = .revision
                hud.show(icon: RevisionStyle.locker.sfSymbol)
            }
        }

        KeyboardShortcuts.onKeyDown(for: .selectStyleMitEmojis) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                AppSettings.shared.revisionStyle = .mitEmojis
                AppSettings.shared.mode = .revision
                hud.show(icon: RevisionStyle.mitEmojis.sfSymbol)
            }
        }

        Task {
            await loadActiveModel()
            let history = await HistoryService.shared.load()
            recentHistory = Array(history.prefix(10))
        }
    }

    // MARK: - Public Interface

    var isRecording: Bool {
        if case .recording = state { return true }
        return false
    }

    var canImport: Bool {
        if case .idle = state { return true }
        return false
    }

    var statusSummary: String {
        switch state {
        case .idle:              return "Halten für Aufnahme (⌥Space)"
        case .recording:         return "Aufnahme läuft…"
        case .transcribing:      return "Transkribiere…"
        case .revising:          return "KI überarbeitet…"
        case .done(let preview): return "Fertig: \"\(preview)\""
        case .error(let msg):    return "Fehler: \(msg)"
        }
    }

    var menuBarIconName: String {
        switch state {
        case .recording:               return "waveform.circle.fill"
        case .transcribing, .revising: return "ellipsis.circle"
        case .error:                   return "exclamationmark.circle"
        default:                       return "waveform.circle"
        }
    }

    func toggleRecording() {
        switch state {
        case .recording:
            stopAndProcess()
        case .idle, .done, .error:
            pasteTarget = captureFrontmostApp()
            startRecording()
        case .transcribing, .revising:
            forceAbort()
        }
    }

    func forceAbort() {
        recordingStartTime = nil
        currentTask?.cancel()
        currentTask = nil
        panelController.hide()
        state = .idle
    }

    /// Lädt das Modell der gewählten Spracherkennung (nach Wechsel in den Einstellungen).
    func reloadTranscriptionModel() {
        Task { await loadActiveModel() }
    }

    private func loadActiveModel() async {
        switch settings.engine {
        case .parakeet: await parakeetService.loadModel()
        case .whisper:  await whisperService.loadModel(settings.whisperModel.rawValue)
        }
    }

    private func transcribe(audioPath: String, language: String?, terms: [String]) async throws -> String {
        switch settings.engine {
        case .parakeet:
            // Nach einem Wechsel in den Einstellungen kann das Laden noch ausstehen.
            await parakeetService.loadModel()
            return try await parakeetService.transcribe(audioPath: audioPath, language: language, terms: terms)
        case .whisper:
            return try await whisperService.transcribe(audioPath: audioPath, language: language, terms: terms)
        }
    }

    /// Kopiert das Ergebnis eines früheren Verlauf-Eintrags erneut in die Zwischenablage.
    /// Bewusst kein Auto-Paste — nur Kopieren.
    func copyHistoryEntryToClipboard(_ entry: HistoryEntry) {
        copyToConcealedPasteboard(entry.result)
    }

    // MARK: - Import

    /// Opens a file picker for an existing audio or video (e.g. screen recording) file
    /// and runs it through the same transcription/revision pipeline used for
    /// live recordings. Unlike live recordings, the source file is never deleted.
    func importAudioFile() {
        guard canImport else { return }

        // Merkt sich die zuvor aktive App, damit Auto-Paste nach der Verarbeitung
        // wie bei Live-Aufnahmen dorthin einfügt (sonst bleibt pasteTarget nil).
        pasteTarget = captureFrontmostApp()

        let panel = NSOpenPanel()
        panel.title = "Audiodatei importieren"
        panel.allowedContentTypes = [.audio, .mpeg4Movie, .quickTimeMovie]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        guard panel.runModal() == .OK, let url = panel.url else {
            pasteTarget = nil
            return
        }

        panelController.show(viewModel: self)
        panelController.resize(to: 160)
        currentTask = Task {
            await runImportPipeline(sourceURL: url)
        }
    }

    /// WhisperKit liest Audio über AVAudioFile, das reine Video-Container (.mov/.mp4)
    /// nicht öffnen kann. Enthält die importierte Datei eine Videospur, wird die
    /// Audiospur zuerst in eine temporäre .m4a-Datei extrahiert.
    private func runImportPipeline(sourceURL: URL) async {
        do {
            let audioURL = try await extractedAudioURL(from: sourceURL)
            let isTemporary = audioURL != sourceURL
            defer {
                if isTemporary {
                    try? FileManager.default.removeItem(at: audioURL)
                }
            }
            await pipeline(fileURL: audioURL, cleanupAfter: false)
        } catch {
            state = .error(error.localizedDescription)
            panelController.resize(to: 160)
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            panelController.hide()
            state = .idle
        }
    }

    /// Gibt `sourceURL` unverändert zurück, wenn die Datei keine Videospur enthält.
    /// Andernfalls wird die Audiospur nach .m4a exportiert und die temporäre URL
    /// zurückgegeben (vom Aufrufer nach Gebrauch zu löschen).
    private func extractedAudioURL(from sourceURL: URL) async throws -> URL {
        let asset = AVURLAsset(url: sourceURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard !videoTracks.isEmpty else { return sourceURL }

        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw ImportError.audioExtractionFailed
        }
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("m4a")
        export.outputURL = tempURL
        export.outputFileType = .m4a

        try await export.export()
        guard export.status == .completed else {
            throw export.error ?? ImportError.audioExtractionFailed
        }
        return tempURL
    }

    // MARK: - Recording

    private func startRecording(fromHotkey: Bool = false) {
        panelHint = nil
        currentTask = Task {
            let isFirstRequest = AVAudioApplication.shared.recordPermission == .undetermined
            let granted = await audioRecorder.requestPermission()
            guard granted else {
                await showStartError(
                    "Kein Mikrofon-Zugriff",
                    hint: "Bitte erlauben unter Systemeinstellungen → Datenschutz & Sicherheit → Mikrofon."
                )
                return
            }
            // Wurde die Taste schon losgelassen (etwa um die Mikrofon-Frage zu beantworten),
            // würde niemand die Aufnahme beenden.
            if fromHotkey && (isFirstRequest || !isHotkeyHeld) {
                pasteTarget = nil
                return
            }
            if settings.pauseMedia { mediaPause.pauseIfPlaying() }
            do {
                let fileURL = try audioRecorder.startRecording(microphone: settings.microphone)
                state = .recording
                recordingStartTime = Date()
                NSSound(named: .init("Tink"))?.play()
                panelController.show(viewModel: self)
                panelController.resize(to: 195)
                pendingRecordingURL = fileURL
            } catch {
                mediaPause.resumeIfPaused()
                await showStartError(error.localizedDescription)
            }
        }
    }

    /// Zeigt kurz, warum die Aufnahme nicht startet. Danach muss der Zustand wieder `.idle`
    /// sein, sonst reagiert das Tastenkürzel nicht mehr.
    private func showStartError(_ message: String, hint: String? = nil) async {
        pasteTarget = nil
        panelHint = hint
        state = .error(message)
        panelController.show(viewModel: self)
        panelController.resize(to: 160)
        try? await Task.sleep(nanoseconds: 4_000_000_000)
        // Inzwischen kann über das Menü eine neue Aufnahme laufen.
        guard case .error = state else { return }
        panelController.hide()
        panelHint = nil
        state = .idle
    }

    private func stopAndProcess() {
        recordingStartTime = nil
        currentTask?.cancel()
        currentTask = nil

        NSSound(named: .init("Pop"))?.play()
        let fileURL = audioRecorder.stopRecording() ?? pendingRecordingURL
        mediaPause.resumeIfPaused()
        pendingRecordingURL = nil

        guard let url = fileURL else {
            state = .error("Aufnahme fehlgeschlagen")
            panelController.hide()
            return
        }

        currentTask = Task {
            await pipeline(fileURL: url)
        }
    }

    // MARK: - Pipeline

    private func pipeline(fileURL: URL, cleanupAfter: Bool = true) async {
        defer {
            if cleanupAfter {
                audioRecorder.cleanupTempFile(at: fileURL)
            }
        }

        do {
            if let duration = await getAudioDuration(url: fileURL), duration < 0.5 {
                state = .idle
                panelController.hide()
                return
            }

            state = .transcribing
            panelController.resize(to: 160)
            let language = settings.language == "auto" ? nil : settings.language
            // Ein unlesbares Wörterbuch darf das Diktieren nicht blockieren.
            let dictionary = (try? await WordLibraryService.shared.load()) ?? []
            let heard = try await transcribe(
                audioPath: fileURL.path,
                language:  language,
                terms:     dictionary.map(\.term)
            )
            // Ein Abbruch wirkt nur, wenn er hier geprüft wird: die Spracherkennung kann trotzdem
            // noch ein Ergebnis liefern.
            try Task.checkCancellation()

            guard !heard.isEmpty else {
                state = .idle
                panelController.hide()
                return
            }

            let transcribed = WordLibrary.applyReplacements(to: heard, entries: dictionary)

            let capturedMode  = settings.mode
            let capturedStyle = settings.revisionStyle

            var finalText = transcribed
            var revisionFailure: String?

            if capturedMode == .revision {
                state = .revising
                panelController.resize(to: 160)
                if #available(macOS 26, *) {
                    let result = await performRevision(
                        of: transcribed,
                        protectedTerms: WordLibrary.terms(occurringIn: transcribed, entries: dictionary)
                    )
                    finalText = result.revised
                    revisionFailure = result.failure
                } else {
                    revisionFailure = "Die Überarbeitung benötigt macOS 26 oder neuer."
                }
            }

            // performRevision liefert auch bei Abbruch einen Text. Der darf weder
            // eingefügt noch in den Verlauf übernommen werden.
            try Task.checkCancellation()

            copyToConcealedPasteboard(finalText)

            let isPasteBlocked = settings.autoPaste && !AXIsProcessTrusted()
            if isPasteBlocked {
                panelHint = "Nicht eingefügt, die Freigabe fehlt. Jetzt mit ⌘V einfügen oder unter Einstellungen → System erlauben."
            } else if settings.autoPaste {
                pasteAtCursor(target: pasteTarget)
            }
            if let revisionFailure, !isPasteBlocked {
                panelHint = "\(revisionFailure) Der Originaltext wurde übernommen."
            }
            pasteTarget = nil

            Task {
                let entry = HistoryEntry(
                    mode:       capturedMode,
                    style:      capturedMode == .revision ? capturedStyle : nil,
                    // Rohe Ausgabe der Spracherkennung: zeigt, welche Varianten ins Wörterbuch gehören.
                    transcript: heard,
                    result:     finalText
                )
                await HistoryService.shared.append(entry)
                recentHistory = Array(await HistoryService.shared.load().prefix(10))
            }

            let previewBase = String(finalText.prefix(40))
            let preview = revisionFailure == nil ? previewBase : "⚠ Nicht überarbeitet — \(previewBase)"

            var delay: UInt64 = capturedMode == .dictation ? 1_000_000_000 : 1_500_000_000
            if isPasteBlocked || revisionFailure != nil { delay = 3_000_000_000 }  // Zeit zum Lesen des Hinweises
            state = .done(preview: preview)
            try? await Task.sleep(nanoseconds: delay)
            panelController.hide()
            panelHint = nil
            state = .idle

        } catch where error is CancellationError || Task.isCancelled {
            // Vom Nutzer abgebrochen; forceAbort() hat bereits aufgeräumt.
        } catch {
            state = .error(error.localizedDescription)
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            panelController.hide()
            if case .error = state { state = .idle }
        }
    }

    // MARK: - Revision

    @available(macOS 26, *)
    private func performRevision(
        of text: String,
        protectedTerms: [String]
    ) async -> (revised: String, failure: String?) {
        let service = FoundationModelService()
        guard service.isAvailable() else {
            let reason = service.unavailabilityReason()
            print("[VoiKoo] Apple Intelligence nicht verfügbar: \(reason)")
            return (text, "\(reason).")
        }
        do {
            let result = try await service.revise(
                text: text,
                systemPrompt: settings.prompt(for: settings.revisionStyle),
                protectedTerms: protectedTerms
            )
            return (result, nil)
        } catch {
            print("[VoiKoo] Apple Intelligence Fehler: \(error)")
            return (text, service.userMessage(for: error))
        }
    }

    // MARK: - Auto-Paste

    private func captureFrontmostApp() -> PasteTarget? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let ownPid = NSRunningApplication.current.processIdentifier
        guard app.processIdentifier != ownPid else { return nil }
        return PasteTarget(processIdentifier: app.processIdentifier, application: app)
    }

    private func pasteAtCursor(target: PasteTarget?) {
        guard AXIsProcessTrusted() else { return }
        guard let target else { return }
        attemptPaste(target: target, attemptsRemaining: 22)
    }

    private func attemptPaste(target: PasteTarget, attemptsRemaining: Int) {
        let frontmostPid = NSWorkspace.shared.frontmostApplication?.processIdentifier

        if frontmostPid == target.processIdentifier {
            performPaste()
            return
        }

        target.application.activate(options: [])

        guard attemptsRemaining > 0 else { return }

        let delay: TimeInterval
        switch attemptsRemaining {
        case 16...: delay = 0.015
        case 8...15: delay = 0.025
        default:     delay = 0.04
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.attemptPaste(target: target, attemptsRemaining: attemptsRemaining - 1)
        }
    }

    private func performPaste() {
        let source  = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true)
        let keyUp   = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false)
        keyDown?.flags = .maskCommand
        keyUp?.flags   = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    // MARK: - Helpers

    private func getAudioDuration(url: URL) async -> Double? {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration) else { return nil }
        guard duration.isValid, !duration.isIndefinite else { return nil }
        return duration.seconds
    }
}
