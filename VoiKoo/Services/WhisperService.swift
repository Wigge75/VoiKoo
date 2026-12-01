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

    /// Lädt das Modell in den Speicher, zuerst von der Festplatte, sonst mit Download.
    /// Wurde währenddessen ein anderes Modell gewählt, wird das Ergebnis verworfen.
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

            // Ein vorhandenes Modell direkt laden. WhisperKit fragt vor jedem Download
            // die Dateiliste online ab, ohne Netz schlüge sonst schon der Start fehl.
            var wk: WhisperKit?
            if let folder = localModelFolder(for: modelName, in: appSupport) {
                loadState = .compiling
                do {
                    wk = try await makeWhisperKit(WhisperKitConfig(
                        model: modelName, downloadBase: appSupport,
                        modelFolder: folder.path, download: false))
                } catch {
                    guard loadedModelName == modelName else { return }
                    // Z. B. nach abgebrochenem Download: Der Weg unten ergänzt Fehlendes.
                    print("[VoiKoo] Lokales Modell nicht ladbar, prüfe Download: \(error)")
                    loadState = .downloading(progress: 0)
                }
            }

            if wk == nil, loadedModelName == modelName {
                wk = try await makeWhisperKit(WhisperKitConfig(model: modelName, downloadBase: appSupport))
            }

            guard loadedModelName == modelName, let wk else { return }
            whisperKit = wk
            loadState = .ready
        } catch {
            guard loadedModelName == modelName else { return }
            loadState = .failed(error.localizedDescription)
            whisperKit = nil
        }
    }

    /// Ordner eines bereits heruntergeladenen Modells (Ablage von WhisperKit), sonst `nil`.
    private func localModelFolder(for modelName: String, in downloadBase: URL) -> URL? {
        let folder = downloadBase.appendingPathComponent(
            "models/argmaxinc/whisperkit-coreml/openai_whisper-\(modelName)", isDirectory: true)
        return FileManager.default.fileExists(atPath: folder.path) ? folder : nil
    }

    /// Erzeugt WhisperKit (lädt bei Bedarf herunter) und lädt das Modell vollständig.
    /// - Returns: `nil`, wenn inzwischen ein anderes Modell gewählt wurde.
    private func makeWhisperKit(_ config: WhisperKitConfig) async throws -> WhisperKit? {
        // Selbst laden statt über die Konfiguration, damit der Status mitgeführt wird.
        config.load = false
        let wk = try await WhisperKit(config)
        guard loadedModelName == config.model else { return nil }

        // Explizit laden: WhisperKit würde das sonst erst beim ersten Diktat tun.
        loadState = .compiling
        try await wk.loadModels()
        return wk
    }

    // MARK: - Transcription

    /// Transcribes an audio file and returns the cleaned text.
    /// - Parameters:
    ///   - audioPath: Full path to a WAV/M4A/MP3 file.
    ///   - language: ISO 639-1 language code (e.g. "de", "en"), or nil for auto-detect.
    ///   - terms: Begriffe aus dem Wörterbuch (wichtigste zuerst), die Whisper als Hinweis erhält.
    func transcribe(audioPath: String, language: String? = nil, terms: [String] = []) async throws -> String {
        if whisperKit == nil {
            await loadTask?.value
            try Task.checkCancellation()
        }
        guard let wk = whisperKit else {
            throw WhisperError.notLoaded
        }

        var options = DecodingOptions(
            language:          language,
            // Ohne diese Angabe nimmt WhisperKit bei „Automatisch“ Englisch an.
            detectLanguage:    language == nil,
            // Zeitmarken müssen erzeugt werden: Nur damit setzt Whisper nach 30 Sekunden
            // am letzten Satzende fort. Ohne sie gehen Wörter verloren, mit
            // Wörterbuch-Hinweis ganze Passagen.
            skipSpecialTokens: true,   // hält die Zeitmarken aus dem Text heraus
            withoutTimestamps: false
        )

        if let tokenizer = wk.tokenizer {
            options.promptTokens = WordLibrary.promptTokens(terms: terms) { hint in
                tokenizer.encode(text: hint).filter { $0 < tokenizer.specialTokens.specialTokenBegin }
            }
        }

        var result = try await decode(audioPath: audioPath, options: options, using: wk)

        // Der Hinweis belegt Platz, der je Abschnitt für den Text fehlt. Läuft einer voll,
        // überspringt WhisperKit seinen Rest. Dann (oder wenn gar nichts herauskommt)
        // einmal ohne Hinweis wiederholen.
        if options.promptTokens != nil, result.text.isEmpty || result.isCutOff {
            try Task.checkCancellation()
            print("[VoiKoo] Wiederhole Transkription ohne Wörterbuch-Hinweis")
            options.promptTokens = nil
            let retry = try await decode(audioPath: audioPath, options: options, using: wk)
            if !retry.text.isEmpty {
                result = retry
            }
        }

        guard !result.text.isEmpty else {
            throw WhisperError.emptyResult
        }

        return result.text
    }

    // MARK: - Private

    /// Ein Durchlauf: bereinigter Text und ob ein Abschnitt abgeschnitten wurde.
    private func decode(
        audioPath: String,
        options: DecodingOptions,
        using wk: WhisperKit
    ) async throws -> (text: String, isCutOff: Bool) {
        let results = try await wk.transcribe(audioPath: audioPath, decodeOptions: options)
        guard let result = results.first else { return ("", false) }

        var isCutOff = false
        if let special = wk.tokenizer?.specialTokens {
            // Je 30-Sekunden-Abschnitt (gleicher Startpunkt) die Tokens zusammenfassen.
            let windows = Dictionary(grouping: result.segments, by: \.seek).values
            isCutOff = windows.contains { segments in
                WordLibrary.isCutOff(
                    windowTokens:      segments.sorted { $0.id < $1.id }.flatMap(\.tokens),
                    specialTokenBegin: special.specialTokenBegin,
                    timeTokenBegin:    special.timeTokenBegin
                )
            }
        }

        return (cleanTranscription(result.text), isCutOff)
    }

    /// Strips Whisper timing tags like "[00:00.000 --> 00:02.000]" that
    /// WhisperKit sometimes includes in segment-level output.
    private func cleanTranscription(_ raw: String) -> String {
        let timestampPattern = #"\[\d{2}:\d{2}\.\d{3} --> \d{2}:\d{2}\.\d{3}\]\s*"#
        let text = raw.replacingOccurrences(of: timestampPattern, with: "",
                                            options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
