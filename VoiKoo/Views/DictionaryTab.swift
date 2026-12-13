// DictionaryTab.swift
// Einstellungs-Tab zum Pflegen des Wörterbuchs (Eigennamen und Fachbegriffe).

import SwiftUI

struct DictionaryTab: View {

    @State private var entries: [WordEntry] = []
    @State private var selection: UUID?
    /// Eintrag, dessen Daten gerade in den Feldern stehen (`nil` = neuer Eintrag).
    @State private var editedID: UUID?
    @State private var term = ""
    @State private var aliases = ""
    @State private var loadFailed = false
    @State private var errorMessage: String?
    /// Hinweis, dass eine Eingabe beim Wechsel nicht übernommen werden konnte.
    @State private var rejectionMessage: String?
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
            Text("Namen und Fachbegriffe in der gewünschten Schreibweise. Obere Einträge haben Vorrang (zum Verschieben ziehen). Die Spracherkennung bevorzugt diese Begriffe (Whisper nur eine begrenzte Zahl); Ersetzungen gelten für alle.")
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
                if let message = errorMessage ?? rejectionMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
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
        .onChange(of: selection) { _, newValue in
            guard newValue != editedID else { return }
            // Offene Eingaben übernehmen, bevor die Felder neu belegt werden.
            commit()
            editedID = newValue
            fillFields()
        }
        .onDisappear {
            if commit() { fillFields() }
        }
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

    /// Übernimmt die Felder in die Liste und speichert.
    /// - Returns: `true`, wenn sich etwas geändert hat.
    @discardableResult
    private func commit() -> Bool {
        guard !loadFailed else { return false }
        rejectionMessage = nil

        switch WordLibrary.applyEdit(term: term, aliases: aliases, to: editedID, in: entries) {
        case .unchanged:
            return false
        case .changed(let updated):
            entries = updated
            persist()
            return true
        case .missingTerm:
            rejectionMessage = "Nicht gespeichert: Die Schreibweise fehlte."
        case .duplicate:
            rejectionMessage = "„\(trimmedTerm)“ nicht gespeichert: Den Begriff gibt es schon."
        }
        return false
    }

    private func startNewEntry() {
        commit()
        clearSelection()
    }

    private func clearSelection() {
        editedID = nil
        selection = nil
        fillFields()
    }

    private func save() {
        // Bei ungültiger Eingabe bleiben die Felder zum Korrigieren stehen.
        guard !trimmedTerm.isEmpty, !isDuplicate, commit() else { return }
        // Nach einem neuen Eintrag sind die Felder leer, bereit für den nächsten Begriff.
        fillFields()
    }

    private func delete() {
        entries.removeAll { $0.id == selection }
        rejectionMessage = nil
        clearSelection()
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
