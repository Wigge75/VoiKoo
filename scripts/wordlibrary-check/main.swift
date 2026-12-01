// Prüft die Wörterbuch-Logik ohne Xcode. Aufruf aus dem Projektordner:
//
//   swiftc -o "$TMPDIR/wlcheck" VoiKoo/Models/WordLibrary.swift \
//     VoiKoo/Services/WordLibraryService.swift scripts/wordlibrary-check/main.swift \
//     && "$TMPDIR/wlcheck"

import Foundation

var failures = 0
var checks = 0

func check<T: Equatable>(_ actual: T, _ expected: T, _ name: String) {
    checks += 1
    if actual != expected {
        failures += 1
        print("FEHLER  \(name)\n        erwartet: \(expected)\n        erhalten: \(actual)")
    }
}

func replace(_ text: String, _ entries: [WordEntry]) -> String {
    WordLibrary.applyReplacements(to: text, entries: entries)
}

// MARK: - Ersetzungen

let meier = [WordEntry(term: "Meyer", aliases: ["Meier"])]
check(replace("Herr Meier kommt.", meier), "Herr Meyer kommt.", "ganzes Wort")
check(replace("MEIER, meier und Meier's Auto", meier), "Meyer, Meyer und Meyer's Auto", "Groß/Klein, Satzzeichen")
check(replace("Die Meiers und Obermeier", meier), "Die Meiers und Obermeier", "nicht im Wortinneren")
check(replace("Karl-Meier und Meier-Schmidt", meier), "Karl-Meier und Meier-Schmidt", "nicht in Zusammensetzungen")
check(replace("Meier - und dann", meier), "Meyer - und dann", "Gedankenstrich ist keine Zusammensetzung")

let mail = [WordEntry(term: "Post", aliases: ["Mail"])]
check(replace("Eine E-Mail kam.", mail), "Eine E-Mail kam.", "E-Mail bleibt")

let umlaut = [WordEntry(term: "Öztürk", aliases: ["Ötztürk"]),
              WordEntry(term: "Straße Süd", aliases: ["strasse süd"])]
check(replace("ötztürk wohnt hier", umlaut), "Öztürk wohnt hier", "Umlaut am Wortanfang")
check(replace("Frau Ötztürk".decomposedStringWithCanonicalMapping, umlaut), "Frau Öztürk", "zerlegte Umlaute (NFD)")
check(replace("Ecke Strasse Süd.", umlaut), "Ecke Straße Süd.", "Mehrwort mit Umlaut am Ende")

let kit = [WordEntry(term: "WhisperKit", aliases: ["Wisper Kit"])]
check(replace("Das wisper kit läuft", kit), "Das WhisperKit läuft", "Mehrwort")
check(replace("Das Wisper-Kit läuft", kit), "Das WhisperKit läuft", "Bindestrich statt Leerzeichen")
check(replace("Wisper\nKit", kit), "Wisper\nKit", "nicht über Zeilenumbruch")
check(replace("Wisper. Kit", kit), "Wisper. Kit", "nicht über Satzzeichen")

let chain = [WordEntry(term: "Beta", aliases: ["Alpha"]),
             WordEntry(term: "Gamma", aliases: ["Beta"])]
check(replace("Alpha Beta", chain), "Beta Gamma", "keine Kettenersetzung")

let longest = [WordEntry(term: "Kurz", aliases: ["Voi"]),
               WordEntry(term: "VoiKoo", aliases: ["Voi Kuh"])]
check(replace("Voi Kuh und Voi", longest), "VoiKoo und Kurz", "längste Variante zuerst")

let hans = [WordEntry(term: "Hans Meier", aliases: ["Meier"])]
check(replace("Hans Meier und Meier", hans), "Hans Meier und Hans Meier", "richtiger Begriff bleibt")

let recase = [WordEntry(term: "VoiKoo", aliases: ["voikoo"])]
check(replace("voikoo und VOIKOO", recase), "VoiKoo und VoiKoo", "Schreibweise korrigieren")

let duplicate = [WordEntry(term: "Erster", aliases: ["Wort"]),
                 WordEntry(term: "Zweiter", aliases: ["Wort"])]
check(replace("Wort", duplicate), "Erster", "oberer Eintrag gewinnt")

let special = [WordEntry(term: #"A$1\B"#, aliases: ["Sonder"]),
               WordEntry(term: "C++", aliases: ["C plus plus"]),
               WordEntry(term: "Klammer", aliases: ["(x)", " ", "-"])]
check(replace("Sonder in C plus plus", special), #"A$1\B in C++"#, "Sonderzeichen wörtlich")
check(replace("ein (x) hier", special), "ein Klammer hier", "Regex-Zeichen in Variante")

check(replace("Unverändert", []), "Unverändert", "leeres Wörterbuch")
check(replace("Unverändert", [WordEntry(term: "Nur Begriff")]), "Unverändert", "ohne Varianten")
check(replace("😀 Meier 😀", meier), "😀 Meyer 😀", "Emojis verschieben nichts")

// MARK: - Hinweis an Whisper (Test-Tokenizer: ein Token je Zeichen)

let encode: (String) -> [Int] = { $0.unicodeScalars.map { Int($0.value) } }
func decode(_ tokens: [Int]?) -> String? {
    tokens.map { String($0.compactMap { UnicodeScalar($0).map(Character.init) }) }
}

check(decode(WordLibrary.promptTokens(terms: ["Eins", "Zwei"], budget: 60, encode: encode)),
      " Zwei, Eins.", "wichtigster Begriff am Ende")
check(decode(WordLibrary.promptTokens(terms: ["Eins", "VielZuLangerBegriff", "Zwei"], budget: 14, encode: encode)),
      " Zwei, Eins.", "zu langer Begriff übersprungen")
check(decode(WordLibrary.promptTokens(terms: [" Eins ", "eins", ""], budget: 60, encode: encode)),
      " Eins.", "doppelt und leer entfernt")
check(WordLibrary.promptTokens(terms: [], encode: encode), nil, "leere Liste")
check(WordLibrary.promptTokens(terms: ["Eins"], budget: 3, encode: encode), nil, "nichts passt")
let many = (1...200).map { "Begriff\($0)" }
check((WordLibrary.promptTokens(terms: many, encode: encode)?.count ?? 0) <= WordLibrary.promptTokenBudget,
      true, "Budget eingehalten")

// MARK: - Vorkommende Begriffe

let known = [WordEntry(term: "VoiKoo"), WordEntry(term: "Meyer"), WordEntry(term: "Fehlt")]
check(WordLibrary.terms(occurringIn: "Meyers VoiKoo-App", entries: known),
      ["VoiKoo", "Meyer"], "Zusammensetzung und Genitiv, Priorität")
check(WordLibrary.terms(occurringIn: "Obermeyer", entries: known), [], "nicht im Wortinneren")
check(WordLibrary.terms(occurringIn: "VoiKoo Meyer", entries: known, limit: 1), ["VoiKoo"], "Limit")

// MARK: - Eingaben

check(WordLibrary.parseAliases(" a, b ,,A , c"), ["a", "b", "c"], "Varianten zerlegen")
check(WordLibrary.containsTerm(" meyer ", in: known), true, "Duplikat erkannt")
check(WordLibrary.containsTerm("Meyer", in: known, excluding: known[1].id), false, "eigener Eintrag zählt nicht")

// MARK: - Bearbeiten (Wechsel im Wörterbuch-Tab)

func terms(_ result: WordLibrary.EditResult) -> [String] {
    guard case .changed(let entries) = result else { return [] }
    return entries.map { "\($0.term):\($0.aliases.joined(separator: "+"))" }
}

let pair = [WordEntry(term: "Meyer", aliases: ["Meier"]), WordEntry(term: "VoiKoo")]
func edit(_ term: String, _ aliases: String, _ id: UUID?) -> WordLibrary.EditResult {
    WordLibrary.applyEdit(term: term, aliases: aliases, to: id, in: pair)
}

check(edit("Meyer", "Meier", pair[0].id), .unchanged, "ohne Änderung")
check(terms(edit("Meyer", "Meier, Maier", pair[0].id)),
      ["Meyer:Meier+Maier", "VoiKoo:"], "Variante ergänzt, Reihenfolge bleibt")
check(terms(edit(" Neu ", "neu eins", nil)),
      ["Meyer:Meier", "VoiKoo:", "Neu:neu eins"], "neuer Eintrag")
check(edit("", "", nil), .unchanged, "leere Felder")
check(edit("", "Variante", nil), .missingTerm, "nur Variante")
check(edit("  ", "Meier", pair[0].id), .missingTerm, "Schreibweise gelöscht")
check(edit("voikoo", "", nil), .duplicate, "neu, aber doppelt")
check(edit("VoiKoo", "", pair[0].id), .duplicate, "umbenannt in vorhandenen")
check(edit("Rest", "", UUID()), .unchanged, "gelöschter Eintrag kommt nicht zurück")

// MARK: - Abgeschnittene Abschnitte (ab 100 Steuerzeichen, ab 200 Zeitmarken)

func cutOff(_ tokens: [Int]) -> Bool {
    WordLibrary.isCutOff(windowTokens: tokens, specialTokenBegin: 100, timeTokenBegin: 200)
}

check(cutOff([200, 1, 2, 210]), false, "endet mit Zeitmarke")
check(cutOff([200, 1, 2, 210, 101]), false, "Zeitmarke vor Ende-Token")
check(cutOff([200, 1, 2, 101]), true, "endet mit Text vor Ende-Token")
check(cutOff([200, 1, 210, 210, 2, 3]), true, "mitten im Text abgebrochen")
check(cutOff([]), false, "leerer Abschnitt")
check(cutOff([101]), false, "nur Ende-Token")

// MARK: - Speicherung

let folder = FileManager.default.temporaryDirectory
    .appendingPathComponent("wlcheck-\(UUID().uuidString)")
let file = folder.appendingPathComponent("dictionary.json")
let service = WordLibraryService(fileURL: file)

check((try? await service.load()) ?? [WordEntry(term: "Fehler")], [], "fehlende Datei ist leer")
try await service.save(known)
check(try await service.load(), known, "speichern und laden")

try Data("kaputt".utf8).write(to: file)
check((try? await service.load()) == nil, true, "kaputte Datei wirft beim Laden")
var saveRejected = false
do { try await service.save([]) } catch { saveRejected = true }
check(saveRejected, true, "kaputte Datei wird nicht überschrieben")
check(try String(contentsOf: file, encoding: .utf8), "kaputt", "Inhalt unverändert")
try? FileManager.default.removeItem(at: folder)

print("\(checks - failures) von \(checks) Prüfungen bestanden")
exit(failures == 0 ? 0 : 1)
