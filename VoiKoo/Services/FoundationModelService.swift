// FoundationModelService.swift
// Text-Überarbeitung mit Apples On-Device-KI (FoundationModels, macOS 26+).
// Läuft vollständig lokal auf dem Neural Engine — kein Server, keine Installation.

import Foundation
import FoundationModels

// MARK: - Errors

enum FoundationModelRevisionError: LocalizedError {
    case notAvailable(reason: String)
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .notAvailable(let reason):
            return "Apple Intelligence nicht verfügbar: \(reason)"
        case .failed(let msg):
            return "Überarbeitung fehlgeschlagen: \(msg)"
        }
    }
}

// MARK: - FoundationModelService

@available(macOS 26, *)
final class FoundationModelService {

    // MARK: - Availability

    func isAvailable() -> Bool {
        SystemLanguageModel.default.isAvailable
    }

    func unavailabilityReason() -> String {
        guard case .unavailable(let reason) = SystemLanguageModel.default.availability else {
            return "Unbekannter Grund"
        }
        switch reason {
        case .deviceNotEligible:
            return "Gerät nicht kompatibel mit Apple Intelligence"
        case .appleIntelligenceNotEnabled:
            return "Apple Intelligence deaktiviert → Systemeinstellungen → Apple Intelligence"
        case .modelNotReady:
            return "Modell wird noch geladen, bitte kurz warten"
        @unknown default:
            return "Nicht verfügbar"
        }
    }

    // MARK: - Revision

    /// - Parameter protectedTerms: Im Text vorkommende Wörterbuch-Begriffe, deren
    ///   Schreibweise erhalten bleiben soll.
    func revise(text: String, systemPrompt: String, protectedTerms: [String] = []) async throws -> String {
        guard isAvailable() else {
            throw FoundationModelRevisionError.notAvailable(reason: unavailabilityReason())
        }

        let promptParts: [String] = [
            "Überarbeite den folgenden gesprochenen Text. Beantworte ihn NICHT — gib nur den überarbeiteten Text zurück:",
            "\"\"\"\n\(text)\n\"\"\""
        ]

        // Nur zur Laufzeit ergänzt; die gespeicherten Prompts bleiben unverändert.
        var instructions = systemPrompt
        if !protectedTerms.isEmpty {
            instructions += """


                Eigennamen und Fachbegriffe: Übernimm die folgenden Schreibweisen exakt, soweit sie im Text vorkommen. Füge keinen davon neu hinzu.
                \(protectedTerms.joined(separator: "\n"))
                """
        }

        let session = LanguageModelSession(instructions: instructions)
        let prompt = promptParts.joined(separator: "\n\n")
        let options = GenerationOptions(temperature: 0.2)
        let response = try await session.respond(to: prompt, options: options)
        let result = response.content.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !result.isEmpty else {
            throw FoundationModelRevisionError.failed("Leere Antwort erhalten")
        }

        return result
    }
}
