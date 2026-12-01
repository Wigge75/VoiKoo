// WordLibraryService.swift
// Speichert das Wörterbuch als JSON-Datei auf der Festplatte.
// Speicherort: ~/Library/Application Support/VoiKoo/dictionary.json

import Foundation

actor WordLibraryService {
    static let shared = WordLibraryService()

    private let fileURL: URL

    /// - Parameter fileURL: Nur für Prüfungen abweichend; sonst der Standard-Speicherort.
    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("VoiKoo")
            .appendingPathComponent("dictionary.json")
    }

    /// Fehlende Datei ergibt eine leere Liste. Eine unlesbare Datei wirft dagegen
    /// einen Fehler, damit die Einträge nicht unbemerkt als „leer“ gelten.
    func load() throws -> [WordEntry] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode([WordEntry].self, from: data)
    }

    func save(_ entries: [WordEntry]) throws {
        // Eine vorhandene, aber unlesbare Datei wird nie überschrieben.
        _ = try load()

        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(entries).write(to: fileURL, options: .atomic)
    }
}
