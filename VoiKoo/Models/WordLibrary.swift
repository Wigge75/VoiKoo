// WordLibrary.swift
// Wörterbuch für Eigennamen und Fachbegriffe: Datenmodell und reine Textlogik.
// Bewusst nur Foundation, damit die Logik ohne Xcode geprüft werden kann
// (siehe scripts/wordlibrary-check).

import Foundation

// MARK: - WordEntry

struct WordEntry: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    /// Gewünschte Schreibweise.
    var term: String
    /// Varianten, als die der Begriff oft gehört wird. Werden durch `term` ersetzt.
    var aliases: [String]

    init(id: UUID = UUID(), term: String, aliases: [String] = []) {
        self.id      = id
        self.term    = term
        self.aliases = aliases
    }
}

// MARK: - WordLibrary

/// Die Reihenfolge der Einträge ist ihre Priorität (oberster Eintrag zuerst).
enum WordLibrary {

    /// Token-Budget für den Hinweis an Whisper. WhisperKit erlaubt höchstens 111,
    /// Hinweis und Ausgabe teilen sich aber den Platz je 30-Sekunden-Abschnitt.
    static let promptTokenBudget = 60

    /// Maximale Anzahl Begriffe, die an Apple Intelligence mitgegeben werden.
    static let protectedTermLimit = 20

    // MARK: - Eingaben

    /// Entfernt Randzeichen und vereinheitlicht die Unicode-Form (wichtig für Umlaute).
    static func normalized(_ string: String) -> String {
        string.precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Zerlegt die kommagetrennte Eingabe „Oft gehört als“.
    static func parseAliases(_ input: String) -> [String] {
        unique(input.components(separatedBy: ","))
    }

    /// Gibt es den Begriff schon in einem anderen Eintrag? Groß/Klein wird ignoriert.
    static func containsTerm(_ term: String, in entries: [WordEntry], excluding id: UUID? = nil) -> Bool {
        let key = normalized(term).lowercased()
        return entries.contains { $0.id != id && normalized($0.term).lowercased() == key }
    }

    // MARK: - Bearbeiten

    enum EditResult: Equatable {
        /// Nichts zu speichern.
        case unchanged
        /// Die neue Liste mit der übernommenen Eingabe.
        case changed([WordEntry])
        case missingTerm
        case duplicate
    }

    /// Übernimmt die Eingabefelder in die Liste.
    /// - Parameter id: Der bearbeitete Eintrag, `nil` für einen neuen.
    static func applyEdit(
        term: String,
        aliases: String,
        to id: UUID?,
        in entries: [WordEntry]
    ) -> EditResult {
        let term = normalized(term)
        let aliases = parseAliases(aliases)
        let index = entries.firstIndex { $0.id == id }

        if let index {
            guard entries[index].term != term || entries[index].aliases != aliases else { return .unchanged }
        } else {
            // Ein inzwischen gelöschter Eintrag oder leere Felder ergeben nichts Neues.
            guard id == nil, !term.isEmpty || !aliases.isEmpty else { return .unchanged }
        }
        guard !term.isEmpty else { return .missingTerm }
        guard !containsTerm(term, in: entries, excluding: id) else { return .duplicate }

        var updated = entries
        if let index {
            updated[index].term = term
            updated[index].aliases = aliases
        } else {
            updated.append(WordEntry(term: term, aliases: aliases))
        }
        return .changed(updated)
    }

    // MARK: - Hinweis an Whisper

    /// Baut die Prompt-Tokens aus so vielen Begriffen, wie ins Budget passen.
    /// Der wichtigste Begriff steht am Ende, weil WhisperKit beim Kürzen vorne abschneidet.
    /// - Parameter encode: Tokenizer des geladenen Modells, ohne Spezialtokens.
    /// - Returns: `nil`, wenn kein Begriff passt oder keiner vorhanden ist.
    static func promptTokens(
        terms: [String],
        budget: Int = promptTokenBudget,
        encode: (String) -> [Int]
    ) -> [Int]? {
        var chosen: [String] = []
        var tokens: [Int] = []

        for term in unique(terms) {
            let candidate = chosen + [term]
            let encoded = encode(" " + candidate.reversed().joined(separator: ", ") + ".")
            // Ein zu langer Begriff wird übersprungen, kürzere danach dürfen noch hinein.
            guard encoded.count <= budget else { continue }
            chosen = candidate
            tokens = encoded
        }

        return tokens.isEmpty ? nil : tokens
    }

    /// Wurde ein 30-Sekunden-Abschnitt mitten im Text abgebrochen? Vollständige Abschnitte
    /// enden mit einer Zeitmarke, abgebrochene mit Text.
    /// - Parameters:
    ///   - windowTokens: Alle Tokens des Abschnitts in Ausgabereihenfolge.
    ///   - specialTokenBegin: Ab diesem Wert sind Tokens keine Wörter.
    ///   - timeTokenBegin: Ab diesem Wert sind Tokens Zeitmarken.
    static func isCutOff(windowTokens: [Int], specialTokenBegin: Int, timeTokenBegin: Int) -> Bool {
        // Steuerzeichen wie das Ende-Token zählen nicht, Zeitmarken schon.
        let last = windowTokens.last { $0 < specialTokenBegin || $0 >= timeTokenBegin }
        guard let last else { return false }
        return last < specialTokenBegin
    }

    // MARK: - Ersetzungsregeln

    private struct Rule {
        let pattern: String
        let length: Int
        /// `nil` = richtige Schreibweise, die unangetastet bleibt.
        let replacement: String?
    }

    private static let wordCharacter = #"[\p{L}\p{M}\p{N}_]"#
    private static let hyphen        = #"[-‐‑]"#
    private static let separator     = #"(?:[\t  ]+|[-‐‑])"#

    /// Ersetzt die Varianten aller Einträge durch den jeweiligen Begriff.
    /// Nur ganze Wörter (Bindestrich-Zusammensetzungen zählen als ein Wort),
    /// Groß/Klein egal, längste Variante zuerst, genau ein Durchlauf.
    static func applyReplacements(to text: String, entries: [WordEntry]) -> String {
        var rules: [Rule] = []
        var seen = Set<String>()

        func addRule(for phrase: String, replacement: String?) {
            let phrase = normalized(phrase)
            guard let pattern = phrasePattern(phrase),
                  seen.insert(pattern.lowercased()).inserted else { return }
            rules.append(Rule(pattern: pattern, length: phrase.count, replacement: replacement))
        }

        // Reihenfolge zählt: Varianten vor Begriffen, obere Einträge vor unteren.
        for entry in entries {
            let term = normalized(entry.term)
            guard !term.isEmpty else { continue }
            for alias in entry.aliases {
                addRule(for: alias, replacement: term)
            }
        }
        guard !rules.isEmpty else { return text }

        // Richtige Begriffe als „so lassen“-Regel: verhindert z. B., dass die Variante
        // „Meier“ aus „Hans Meier“ ein „Hans Hans Meier“ macht.
        for entry in entries {
            addRule(for: entry.term, replacement: nil)
        }

        let ordered = rules.enumerated()
            .sorted { ($1.element.length, $0.offset) < ($0.element.length, $1.offset) }
            .map(\.element)

        let leftBoundary  = "(?<!\(wordCharacter))(?<!\(wordCharacter)\(hyphen))"
        let rightBoundary = "(?!\(wordCharacter))(?!\(hyphen)\(wordCharacter))"
        let alternatives  = ordered.map { "(\($0.pattern))" }.joined(separator: "|")
        let pattern = leftBoundary + "(?:" + alternatives + ")" + rightBoundary

        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return text
        }

        let source = text.precomposedStringWithCanonicalMapping
        let result = NSMutableString(string: source)
        let matches = regex.matches(in: source, range: NSRange(location: 0, length: result.length))

        // Von hinten ersetzen, damit die früheren Positionen gültig bleiben.
        for match in matches.reversed() {
            guard let index = ordered.indices.first(where: { match.range(at: $0 + 1).location != NSNotFound }),
                  let replacement = ordered[index].replacement else { continue }
            result.replaceCharacters(in: match.range, with: replacement)
        }

        return result as String
    }

    // MARK: - Vorkommende Begriffe

    /// Begriffe, die im Text vorkommen, in Prioritätsreihenfolge. Großzügiger als die
    /// Ersetzung (auch in Zusammensetzungen und mit Genitiv-s), weil es hier nur darum
    /// geht, die Schreibweise zu schützen.
    static func terms(
        occurringIn text: String,
        entries: [WordEntry],
        limit: Int = protectedTermLimit
    ) -> [String] {
        let source = text.precomposedStringWithCanonicalMapping
        let range = NSRange(location: 0, length: (source as NSString).length)

        let found = unique(entries.map(\.term)).filter { term in
            guard let phrase = phrasePattern(term) else { return false }
            let pattern = "(?<!\(wordCharacter))" + phrase + "(?:s|'|’)?(?!\(wordCharacter))"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
                return false
            }
            return regex.firstMatch(in: source, range: range) != nil
        }

        return Array(found.prefix(limit))
    }

    // MARK: - Private

    /// Regex für eine Wortfolge. Leerzeichen und Bindestriche sind austauschbar.
    private static func phrasePattern(_ phrase: String) -> String? {
        let pieces = phrase
            .components(separatedBy: CharacterSet.whitespacesAndNewlines
                .union(CharacterSet(charactersIn: "-\u{2010}\u{2011}")))
            .filter { !$0.isEmpty }
        guard !pieces.isEmpty else { return nil }
        return pieces.map(NSRegularExpression.escapedPattern(for:)).joined(separator: separator)
    }

    /// Normalisiert, entfernt Leeres und Doppeltes (Groß/Klein egal), behält die Reihenfolge.
    private static func unique(_ strings: [String]) -> [String] {
        var seen = Set<String>()
        return strings
            .map(normalized)
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
}
