// ParakeetService.swift
// Lokale Spracherkennung mit Parakeet Ultra (NVIDIA Parakeet TDT 0.6B v3, nachtrainiert
// von Moondream) über FluidAudio. 25 europäische Sprachen, läuft auf der Neural Engine.
// Das Modell (~630 MB) wird einmal nach ~/Library/Application Support/FluidAudio/ geladen.

import Foundation
import FluidAudio

@MainActor
final class ParakeetService: ObservableObject {

    /// Parakeet Ultra: gleiche Architektur und Sprachen wie v3, laut FluidAudio in allen
    /// gemessenen Sprachen genauer bei gleicher Geschwindigkeit.
    static let modelVersion: AsrModelVersion = .ultra

    @Published var loadState: WhisperLoadState = .idle

    private var manager: AsrManager?
    /// Laufender Ladevorgang. Eine Transkription kurz nach dem App-Start wartet darauf.
    private var loadTask: Task<Void, Never>?

    // MARK: - Model Management

    /// Lädt das Modell, ohne Netz direkt von der Festplatte, sonst mit Download.
    /// Mehrfacher Aufruf ist unbedenklich.
    func loadModel() async {
        if let loadTask {
            await loadTask.value
            if loadState == .ready { return }
        }
        guard loadState != .ready else { return }

        let task = Task { await performLoad() }
        loadTask = task
        await task.value
        loadTask = nil
    }

    private func performLoad() async {
        let version = Self.modelVersion
        let cacheDir = AsrModels.defaultCacheDirectory(for: version)
        let isOnDisk = AsrModels.modelsExist(at: cacheDir, version: version)
        loadState = isOnDisk ? .compiling : .downloading(progress: 0)

        // Der Handler kommt von einem beliebigen Thread.
        let progressHandler: ProgressHandler = { [weak self] progress in
            Task { @MainActor [weak self] in
                guard let self, self.loadState != .ready else { return }
                switch progress.phase {
                case .listing, .downloading:
                    self.loadState = .downloading(progress: progress.fractionCompleted)
                case .compiling:
                    self.loadState = .compiling
                }
            }
        }

        do {
            let models: AsrModels
            if isOnDisk {
                // Vorhandenes Modell ohne Online-Abfrage laden, damit der Start ohne Netz klappt.
                do {
                    models = try await AsrModels.load(from: cacheDir, version: version,
                                                      progressHandler: progressHandler)
                } catch {
                    // Z. B. nach abgebrochenem Download: der Download ergänzt Fehlendes.
                    print("[VoiKoo] Lokales Parakeet-Modell nicht ladbar, prüfe Download: \(error)")
                    loadState = .downloading(progress: 0)
                    models = try await AsrModels.downloadAndLoad(version: version,
                                                                 progressHandler: progressHandler)
                }
            } else {
                models = try await AsrModels.downloadAndLoad(version: version,
                                                             progressHandler: progressHandler)
            }

            let asr = AsrManager(config: .default)
            try await asr.loadModels(models)
            manager = asr
            loadState = .ready
        } catch {
            manager = nil
            loadState = .failed(error.localizedDescription)
        }
    }

    // MARK: - Transcription

    /// Transkribiert eine Audiodatei.
    /// - Parameters:
    ///   - audioPath: Pfad zu einer WAV/M4A/MP3-Datei.
    ///   - language: ISO-639-1-Code oder `nil`. Parakeet erkennt die Sprache selbst;
    ///     der Hinweis filtert nur Zeichen fremder Schriften.
    ///   - terms: Begriffe aus dem Wörterbuch, die beim Dekodieren bevorzugt werden.
    func transcribe(audioPath: String, language: String? = nil, terms: [String] = []) async throws -> String {
        if manager == nil {
            await loadTask?.value
            try Task.checkCancellation()
        }
        guard let manager else {
            throw WhisperError.notLoaded
        }

        // Kürzere Begriffe als drei Buchstaben ignoriert FluidAudio ohnehin.
        await manager.setCustomVocabulary(terms.map { CustomVocabularyTerm(text: $0) })

        var decoderState = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        let result = try await manager.transcribe(
            URL(fileURLWithPath: audioPath),
            decoderState: &decoderState,
            language: language.flatMap(Language.init(rawValue:))
        )

        let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw WhisperError.emptyResult
        }
        return text
    }
}
