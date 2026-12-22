// SettingsView.swift
// Settings window opened via Cmd+, or from the menu bar dropdown.
// Four tabs: System, General, Prompts, and Dictionary.

import SwiftUI
import AVFoundation
import KeyboardShortcuts

struct SettingsView: View {

    @EnvironmentObject var settings:   AppSettings
    @EnvironmentObject var viewModel:  RecordingViewModel

    var body: some View {
        TabView {
            SystemTab()
                .tabItem { Label("System", systemImage: "checklist") }
                .environmentObject(settings)

            GeneralTab()
                .tabItem { Label("Allgemein", systemImage: "gear") }
                .environmentObject(settings)
                .environmentObject(viewModel)

            PromptsTab()
                .tabItem { Label("Prompts", systemImage: "text.bubble") }
                .environmentObject(settings)

            DictionaryTab()
                .tabItem { Label("Wörterbuch", systemImage: "character.book.closed") }
        }
        .padding()
    }
}

// MARK: - System Tab

private struct SystemTab: View {

    @EnvironmentObject var settings: AppSettings
    @State private var accessibilityTrusted = AXIsProcessTrusted()
    @State private var microphoneStatus = AVCaptureDevice.authorizationStatus(for: .audio)

    var body: some View {
        Form {
            Section("VoiKoo einrichten") {
                Text("Für die beste Nutzung braucht VoiKoo Mikrofon-Zugriff. Automatisches Einfügen benötigt zusätzlich Bedienungshilfen.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Freigaben") {
                SetupStatusRow(
                    title: "Mikrofon",
                    detail: microphoneDetail,
                    isReady: microphoneStatus == .authorized,
                    actionTitle: microphoneActionTitle,
                    action: handleMicrophoneAction
                )

                SetupStatusRow(
                    title: "Bedienungshilfen",
                    detail: "Erlaubt VoiKoo, den transkribierten Text per Cmd+V in das zuletzt fokussierte Textfeld einzufügen.",
                    isReady: accessibilityTrusted,
                    actionTitle: "Einstellungen öffnen",
                    action: openAccessibilitySettings
                )
            }

            Section("Automatisch einfügen") {
                Toggle("Text automatisch einfügen", isOn: $settings.autoPaste)
                    .onChange(of: settings.autoPaste) { _, newValue in
                        if newValue && !AXIsProcessTrusted() {
                            requestAccessibilityPermission()
                        }
                        refreshPermissionState()
                    }

                Text("Wenn aktiviert, landet der Text nach der Aufnahme direkt im aktuellen Eingabefeld. Ohne diese Option bleibt der Text in der Zwischenablage und kann manuell mit Cmd+V eingefügt werden.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Apple Intelligence") {
                Label("Überarbeitung läuft lokal auf dem Gerät", systemImage: "apple.intelligence")
                    .foregroundStyle(.primary)

                Text("Der Überarbeitungs-Modus nutzt Apple Intelligence. Dafür muss Apple Intelligence in den Systemeinstellungen aktiviert und auf diesem Mac verfügbar sein.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refreshPermissionState)
        // Nach der Rückkehr aus den Systemeinstellungen den neuen Stand zeigen.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshPermissionState()
        }
    }

    private var microphoneDetail: String {
        switch microphoneStatus {
        case .authorized:
            return "VoiKoo darf dein Mikrofon für Aufnahmen verwenden."
        case .denied, .restricted:
            return "Der Mikrofon-Zugriff ist gesperrt. Bitte in den Systemeinstellungen erlauben."
        case .notDetermined:
            return "VoiKoo fragt beim ersten Aufnehmen nach Mikrofon-Zugriff."
        @unknown default:
            return "Der aktuelle Mikrofon-Status konnte nicht eindeutig gelesen werden."
        }
    }

    private var microphoneActionTitle: String {
        microphoneStatus == .notDetermined ? "Freigabe anfragen" : "Einstellungen öffnen"
    }

    private func handleMicrophoneAction() {
        if microphoneStatus == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in
                DispatchQueue.main.async {
                    refreshPermissionState()
                }
            }
        } else {
            openPrivacySettings(anchor: "Privacy_Microphone")
        }
    }

    private func openAccessibilitySettings() {
        requestAccessibilityPermission()
        openPrivacySettings(anchor: "Privacy_Accessibility")
    }

    private func openPrivacySettings(anchor: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") else { return }
        NSWorkspace.shared.open(url)
    }

    private func refreshPermissionState() {
        accessibilityTrusted = AXIsProcessTrusted()
        microphoneStatus = AVCaptureDevice.authorizationStatus(for: .audio)
    }
}

/// Zeigt die macOS-Abfrage für Bedienungshilfen, falls die Freigabe noch fehlt.
private func requestAccessibilityPermission() {
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    AXIsProcessTrustedWithOptions(options)
}

private struct SetupStatusRow: View {
    let title: String
    let detail: String
    let isReady: Bool
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label(title, systemImage: isReady ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(isReady ? .green : .orange)

                Spacer()

                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
            }

            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - General Tab

private struct GeneralTab: View {

    @EnvironmentObject var settings:  AppSettings
    @EnvironmentObject var viewModel: RecordingViewModel
    @State private var microphones: [InputDevice] = []

    var body: some View {
        Form {
            // Keyboard Shortcut
            Section("Tastenkürzel") {
                KeyboardShortcuts.Recorder("Push-to-Talk (halten für Aufnahme):", name: .toggleRecording)
                    .help("Drücke eine Tastenkombination. Die Standard-Kombination ist ⌥Space.")
                KeyboardShortcuts.Recorder("Modus wechseln (⌥0):", name: .toggleMode)
                KeyboardShortcuts.Recorder("Stil: Beruflich (⌥1):", name: .selectStyleBeruflich)
                KeyboardShortcuts.Recorder("Stil: Locker (⌥2):", name: .selectStyleLocker)
                KeyboardShortcuts.Recorder("Stil: Mit Emojis (⌥3):", name: .selectStyleMitEmojis)

                Text("Stil-Tastenkürzel wechseln automatisch in den Überarbeitungs-Modus.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Mikrofon") {
                Picker("Aufnehmen mit", selection: $settings.microphone) {
                    Text("Automatisch").tag(InputDevices.automatic)
                    Divider()
                    ForEach(microphones) { Text($0.name).tag($0.uid) }
                    if settings.microphone != InputDevices.automatic,
                       !microphones.contains(where: { $0.uid == settings.microphone }) {
                        Text("Nicht angeschlossen").tag(settings.microphone)
                    }
                }
                .onAppear { microphones = InputDevices.all() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    microphones = InputDevices.all()
                }

                Text("Automatisch nimmt das in macOS eingestellte Mikrofon, bei Bluetooth-Kopfhörern aber das eingebaute. So behält deine Musik ihren vollen Klang.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if microphones.contains(where: { $0.uid == settings.microphone && $0.isBluetooth }) {
                    Label("Mit diesem Mikrofon klingt Musik nach der Aufnahme kurz dünner.", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Musik") {
                Toggle("Musik während der Aufnahme pausieren", isOn: $settings.pauseMedia)
                    .onChange(of: settings.pauseMedia) { _, newValue in
                        if newValue && !AXIsProcessTrusted() {
                            requestAccessibilityPermission()
                        }
                    }

                Text("Drückt für dich die Play/Pause-Taste, wenn gerade etwas läuft, und nach der Aufnahme noch einmal. Funktioniert mit Spotify, Apple Music, YouTube und den meisten anderen Diensten. Spotify pausiert auch, wenn die Musik auf einer Box spielt. Benötigt die Freigabe für Bedienungshilfen.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Default Mode
            Section("Standard-Modus") {
                Picker("Modus beim Start", selection: $settings.mode) {
                    ForEach(RecordingMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if settings.mode == .revision {
                    Picker("Standard-Stil", selection: $settings.revisionStyle) {
                        ForEach(RevisionStyle.allCases, id: \.self) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .pickerStyle(.menu)

                    Label(
                        "Überarbeitungs-Modus: Die Spracherkennung transkribiert, KI verfeinert den Text im gewählten Stil.",
                        systemImage: "info.circle"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            // Language
            Section("Sprache") {
                Picker("Transkriptions-Sprache", selection: $settings.language) {
                    Text("Automatisch erkennen").tag("auto")
                    Divider()
                    Text("Deutsch").tag("de")
                    Text("Englisch").tag("en")
                    Text("Französisch").tag("fr")
                    Text("Spanisch").tag("es")
                    Text("Italienisch").tag("it")
                    Text("Japanisch").tag("ja")
                    Text("Chinesisch").tag("zh")
                }

                Text("Bei Deutsch empfiehlt sich \"Deutsch\" statt \"Automatisch\" für bessere Genauigkeit.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Spracherkennung") {
                Picker("Modell", selection: $settings.transcriptionModel) {
                    ForEach(TranscriptionModel.allCases) { model in
                        Text(model.displayName).tag(model)
                    }
                }
                .onChange(of: settings.transcriptionModel) { _, _ in
                    viewModel.reloadTranscriptionModel()
                }

                HStack {
                    Text("Status:")
                        .foregroundStyle(.secondary)
                    switch settings.engine {
                    case .parakeet:
                        ModelStatusView(service: viewModel.parakeetService, downloadSize: "~630 MB")
                    case .whisper:
                        ModelStatusView(service: viewModel.whisperService, downloadSize: "bis ~630 MB")
                    }
                }

                Text(settings.engine == .parakeet
                     ? "Parakeet Ultra: schnell und genau, 25 europäische Sprachen. Wird beim ersten Mal heruntergeladen (~630 MB)."
                     : "Whisper: rund 100 Sprachen, Sprache fest einstellbar. Wird beim ersten Mal heruntergeladen.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Prompts Tab

private struct PromptsTab: View {

    @EnvironmentObject var settings: AppSettings
    @State private var selectedStyle: RevisionStyle = .beruflich
    @State private var editedPrompt: String = ""
    @State private var saved: Bool = false

    private var isEmpty: Bool {
        editedPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasUnsavedChanges: Bool {
        editedPrompt != settings.prompt(for: selectedStyle)
    }

    var body: some View {
        Form {
            Section("Stil") {
                Picker("Stil", selection: $selectedStyle) {
                    ForEach(RevisionStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: selectedStyle) { _, _ in
                    editedPrompt = settings.prompt(for: selectedStyle)
                    saved = false
                }
            }

            Section("System-Prompt") {
                TextEditor(text: $editedPrompt)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 260)
                    .onChange(of: editedPrompt) { _, _ in saved = false }

                HStack {
                    if isEmpty {
                        Label("Der Prompt darf nicht leer sein.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.caption)
                    } else if saved {
                        Label("Gespeichert", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.caption)
                    } else if hasUnsavedChanges {
                        Label("Ungespeicherte Änderungen", systemImage: "circle.fill")
                            .foregroundStyle(.orange)
                            .font(.caption)
                    }

                    Spacer()

                    Button("Speichern") {
                        settings.setPrompt(editedPrompt, for: selectedStyle)
                        saved = true
                    }
                    .disabled(isEmpty || !hasUnsavedChanges)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            editedPrompt = settings.prompt(for: selectedStyle)
        }
    }
}

// MARK: - Model Status View

/// Gemeinsame Schnittstelle von Whisper- und Parakeet-Dienst für die Statusanzeige.
@MainActor
protocol ModelLoadReporting: ObservableObject {
    var loadState: WhisperLoadState { get }
}

extension WhisperService: ModelLoadReporting {}
extension ParakeetService: ModelLoadReporting {}

private struct ModelStatusView<Service: ModelLoadReporting>: View {
    @ObservedObject var service: Service
    let downloadSize: String

    var body: some View {
        switch service.loadState {
        case .idle:
            Text("Nicht geladen")
                .foregroundStyle(.secondary)
        case .downloading(let progress):
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(progress > 0
                         ? "Lädt herunter… \(Int(progress * 100)) %"
                         : "Lädt herunter…")
                }
                ProgressView(value: progress > 0 ? progress : nil)
                    .frame(maxWidth: 200)
                Text("Einmalig \(downloadSize) von HuggingFace — bitte warten.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .compiling:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Modell wird kompiliert…")
                    Text("CoreML-Spezialisierung für dieses Gerät — einmalig ~2 Min.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        case .ready:
            Label("Bereit", systemImage: "checkmark.circle.fill")
                .foregroundColor(.green)
        case .failed(let msg):
            Label("Fehler: \(msg)", systemImage: "xmark.circle")
                .foregroundColor(.red)
        }
    }
}
