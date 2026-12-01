// DictionaryTab.swift
// Einstellungs-Tab zum Pflegen des Wörterbuchs (Eigennamen und Fachbegriffe).

import SwiftUI

struct DictionaryTab: View {

    @State private var entries: [WordEntry] = []
    @State private var selection: UUID?
    @State private var term = ""
    @State private var aliases = ""
    @State private var loadFailed = false
    @State private var errorMessage: String?
    /// Letzter Speichervorgang; neue warten darauf, damit die Reihenfolge stimmt.
    @State private var saveTask: Task<Void, Never>?

    private var trimmedTerm: String {
        WordLibrary.normalized(term)
    }

    private var isDuplicate: Bool {
        WordLibrary.containsTerm(trimmedTerm, in: entries, excluding: selection)
    }

    private var selectedEntry: WordEntry? {
        entries.first { $0.id == selection }
    }

    private var hasChanges: Bool {
        guard let entry = selectedEntry else { return !trimmedTerm.isEmpty }
        return trimmedTerm != entry.term || WordLibrary.parseAliases(aliases) != entry.aliases
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Namen und Fachbegriffe in der gewünschten Schreibweise. Obere Einträge haben Vorrang (zum Verschieben ziehen). Bei der Erkennung berücksichtigt Whisper nur eine begrenzte Zahl; Ersetzungen gelten für alle.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            List(selection: $selection) {
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.term)
                        if !entry.aliases.isEmpty {
                            Text("Oft gehört als: " + entry.aliases.joined(separator: ", "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .tag(entry.id)
                }
                .onMove(perform: move)
            }
            .frame(minHeight: 140)
            .overlay {
                if entries.isEmpty && !loadFailed {
                    Text("Noch keine Einträge")
                        .foregroundStyle(.secondary)
                }
            }

            TextField("Schreibweise", text: $term)
                .onSubmit(save)
            TextField("Oft gehört als (durch Komma getrennt, optional)", text: $aliases)
                .onSubmit(save)

            Text("Eine Variante wird überall durch die Schreibweise ersetzt. Trage deshalb keine Alltagswörter ein.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                } else if isDuplicate {
                    Label("Diesen Begriff gibt es schon.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                Spacer()

                Button("Neu", action: startNewEntry)
                Button("Löschen", action: delete)
                    .disabled(selectedEntry == nil)
                Button("Speichern", action: save)
                    .disabled(trimmedTerm.isEmpty || isDuplicate || !hasChanges)
            }
        }
        .padding()
        .disabled(loadFailed)
        .task { await load() }
        .onChange(of: selection) { _, _ in fillFields() }
    }

    // MARK: - Aktionen

    private func load() async {
        // Erst laufende Speichervorgänge abwarten, sonst wird ein alter Stand gelesen.
        await saveTask?.value
        do {
            entries = try await WordLibraryService.shared.load()
            loadFailed = false
            errorMessage = nil
        } catch {
            loadFailed = true
            errorMessage = "Wörterbuch-Datei nicht lesbar. Sie wird nicht überschrieben."
        }
    }

    private func fillFields() {
        term = selectedEntry?.term ?? ""
        aliases = selectedEntry?.aliases.joined(separator: ", ") ?? ""
    }

    private func startNewEntry() {
        selection = nil
        fillFields()
    }

    private func save() {
        guard !trimmedTerm.isEmpty, !isDuplicate, hasChanges else { return }
        let parsed = WordLibrary.parseAliases(aliases)

        if let index = entries.firstIndex(where: { $0.id == selection }) {
            entries[index].term = trimmedTerm
            entries[index].aliases = parsed
            fillFields()
        } else {
            entries.append(WordEntry(term: trimmedTerm, aliases: parsed))
            // Felder leeren, damit direkt der nächste Begriff eingegeben werden kann.
            term = ""
            aliases = ""
        }
        persist()
    }

    private func delete() {
        entries.removeAll { $0.id == selection }
        startNewEntry()
        persist()
    }

    private func move(from source: IndexSet, to destination: Int) {
        entries.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    private func persist() {
        let snapshot = entries
        let previous = saveTask
        saveTask = Task {
            await previous?.value
            do {
                try await WordLibraryService.shared.save(snapshot)
                errorMessage = nil
            } catch {
                errorMessage = "Speichern fehlgeschlagen: \(error.localizedDescription)"
            }
        }
    }
}
