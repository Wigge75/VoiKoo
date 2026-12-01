// WhisperService.swift
// Wraps WhisperKit for local speech-to-text transcription.
// The model is downloaded once (to ~/Library/Application Support/) and reused across sessions.
// Supports German and other languages via the multilingual Whisper models.

import Foundation
import WhisperKit

// MARK: - Load State

enum WhisperLoadState: Equatable {
    case idle
    case downloading(progress: Double)   // 0.0–1.0, HuggingFace-Download
    case compiling                       // CoreML-Spezialisierung (kein Fortschritt verfügbar)
    case ready
    case failed(String)
}

// MARK: - Errors

enum WhisperError: LocalizedError {
    case notLoaded
    case emptyResult

    var errorDescription: String? {
        switch self {
        case .notLoaded:    return "Whisper-Modell ist noch nicht geladen"
        case .emptyResult:  return "Transkription ergab keinen Text"
        }
    }
}

// MARK: - WhisperService

@MainActor
final class WhisperService: ObservableObject {

    @Published var loadState: WhisperLoadState = .idle

    private var whisperKit: WhisperKit?
    private var loadedModelName = ""
    /// Laufender Ladevorgang. Eine Transkription kurz nach dem App-Start wartet darauf.
    private var loadTask: Task<Void, Never>?

    // MARK: - Model Management

    /// Loads (or reloads) the Whisper model with the given name.
    /// Safe to call multiple times — skips loading if the same model is already ready.
    func loadModel(_ modelName: String) async {
        guard loadState != .ready || loadedModelName != modelName else { return }

        loadState = .downloading(progress: 0)
        loadedModelName = modelName

        let task = Task { await performLoad(modelName) }
        loadTask = task
        await task.value
    }

    /// Lädt herunter und in den Speicher. Wurde währenddessen ein anderes Modell
    /// gewählt, wird das Ergebnis verworfen.
    private func performLoad(_ modelName: String) async {
        do {
            // downloadBase leitet den HuggingFace-Download in den Sandbox-eigenen
            // Application-Support-Ordner um. Ohne diese Angabe würde WhisperKit nach
            // ~/Documents/huggingface/ schreiben, das in der Sandbox nicht erreichbar ist.
            // Bewusst NICHT .cachesDirectory: der Cache-Ordner darf vom System jederzeit
            // geleert werden, was das kompilierte Modell entfernt hätte und eine erneute
            // CoreML-Spezialisierung (den täglichen Kompilier-Bug) ausgelöst hat.
            let appSupport = FileManager.default
                .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            try FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
            let config = WhisperKitConfig(model: modelName, downloadBase: appSupport)

            let wk = try await WhisperKit(config)

            guard loadedModelName == modelName else { return }

            // Explizit laden: WhisperKit würde das sonst erst beim ersten Diktat tun.
            loadState = .compiling
            try await wk.loadModels()
            guard loadedModelName == modelName else { return }

            whisperKit = wk
            loadState = .ready
        } catch {
            guard loadedModelName == modelName else { return }
            loadState = .failed(error.localizedDescription)
            whisperKit = nil
        }
    }

    // MARK: - Transcription

    /// Transcribes an audio file and returns the cleaned text.
    /// - Parameters:
    ///   - audioPath: Full path to a WAV/M4A/MP3 file.
    ///   - language: ISO 639-1 language code (e.g. "de", "en"), or nil for auto-detect.
    func transcribe(audioPath: String, language: String? = nil) async throws -> String {
        if whisperKit == nil {
            await loadTask?.value
            try Task.checkCancellation()
        }
        guard let wk = whisperKit else {
            throw WhisperError.notLoaded
        }

        let options = DecodingOptions(
            language:          language,
            // Ohne diese Angabe nimmt WhisperKit bei „Automatisch“ Englisch an.
            detectLanguage:    language == nil,
            withoutTimestamps: true    // wird ohnehin entfernt; sauberere Ausgabe
        )

        let results = try await wk.transcribe(audioPath: audioPath, decodeOptions: options)

        guard let text = results.first?.text, !text.isEmpty else {
            throw WhisperError.emptyResult
        }

        return cleanTranscription(text)
    }

    // MARK: - Private

    /// Strips Whisper timing tags like "[00:00.000 --> 00:02.000]" that
    /// WhisperKit sometimes includes in segment-level output.
    private func cleanTranscription(_ raw: String) -> String {
        let timestampPattern = #"\[\d{2}:\d{2}\.\d{3} --> \d{2}:\d{2}\.\d{3}\]\s*"#
        let text = raw.replacingOccurrences(of: timestampPattern, with: "",
                                            options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
