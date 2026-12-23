# VoiKoo

Lokale Sprach-Diktiersoftware für macOS als Menu-Bar-App.

**Aktuelle Version:** 2.5.2

- **Diktat-Modus**: Sprache → Parakeet oder Whisper → Text in Zwischenablage (oder direkt einfügen)
- **Überarbeitungs-Modus**: Sprache → Parakeet oder Whisper → Apple Intelligence verfeinert → Text in Zwischenablage (oder direkt einfügen)
- **Auto-Paste**: Text wird direkt in das zuletzt fokussierte Eingabefeld eingefügt — kein manuelles ⌘V nötig
- **Anpassbare Prompts**: Die KI-Anweisungen für jeden Überarbeitungs-Stil sind direkt in der App editierbar
- **System-Setup**: Mikrofon, Bedienungshilfen, Auto-Paste und Apple Intelligence an einem Ort prüfen
- Vollständig offline nach dem ersten Modell-Download
- Kein Cloud-Dienst, keine Datenübertragung

---

## Voraussetzungen

| Anforderung | Version |
|---|---|
| macOS | **26 (Tahoe)** oder neuer |
| Chip | Apple Silicon (M1 oder neuer) |
| Apple Intelligence | Aktiviert in Systemeinstellungen → Apple Intelligence |

> **Hinweis:** Apple Intelligence muss einmalig in den Systemeinstellungen aktiviert werden. Ohne Apple Intelligence ist der Überarbeitungs-Modus nicht verfügbar — der Diktat-Modus funktioniert auf jedem Apple-Silicon-Mac.

---

## Installation

### Einfach: Fertiger Download (empfohlen)

1. [Neueste Version herunterladen](https://github.com/Wigge75/VoiKoo/releases/latest) → **VoiKoo.zip**
2. ZIP entpacken → `VoiKoo.app` in den Ordner `/Programme` ziehen
3. VoiKoo per Doppelklick starten. macOS blockiert den ersten Start, die Meldung schließen.
4. **Systemeinstellungen → Datenschutz & Sicherheit** öffnen, nach unten scrollen und **„Dennoch öffnen“** klicken. Der Knopf erscheint nur etwa eine Stunde lang nach dem Startversuch.

> **Warum die Sicherheitswarnung?** VoiKoo ist nicht von Apple geprüft (beglaubigt), dafür wäre ein kostenpflichtiges Entwicklerkonto nötig. Rechtsklick → Öffnen hilft seit macOS 15 nicht mehr. VoiKoo läuft vollständig lokal — keine Daten verlassen deinen Mac.

### Update

1. VoiKoo beenden, neue Version laden und die alte `VoiKoo.app` in `/Programme` ersetzen
2. Beim ersten Start wieder **„Dennoch öffnen“** wählen (siehe oben)

Einstellungen und Modelle bleiben erhalten.

**Einmalig beim Wechsel von Version 2.5.0 oder älter:** Diese Versionen hatten keine feste Signatur, deshalb erkennt macOS die alten Freigaben nicht wieder. VoiKoo in den Systemeinstellungen unter **Bedienungshilfen** (Name je nach macOS-Version, siehe unten) mit „–“ entfernen, mit „+“ neu hinzufügen und VoiKoo neu starten. Bei späteren Updates bleiben die Freigaben bestehen.

### Aus dem Quellcode bauen

```bash
git clone https://github.com/Wigge75/VoiKoo.git
cd VoiKoo
open VoiKoo.xcodeproj
```

In Xcode: **Signing & Capabilities** → Team auswählen → **Cmd+R**

---

## Berechtigungen beim ersten Start

| Berechtigung | Wann | Warum |
|---|---|---|
| **Mikrofon** | Beim ersten Drücken des Tastenkürzel | Aufnahme |
| **Bedienungshilfen** | Beim Aktivieren von Auto-Paste im Tab **System** | Text direkt in andere Apps einfügen |

Beide Berechtigungen bleiben auch bei Updates gespeichert (ab Version 2.5.1, siehe [Update](#update)). Ohne Bedienungshilfen funktionieren Diktat und Überarbeitung trotzdem, der Text wird dann mit ⌘V eingefügt.

Die Freigabe für Bedienungshilfen heißt je nach macOS-Version anders:

| macOS | Name unter Datenschutz & Sicherheit |
|---|---|
| 26 | Bedienungshilfen |
| 27.0 bis 27.2 | Gerätesteuerung und Datenzugriff |
| ab 27.3 | Umgehen von Schutzfunktionen für System und Apps |

Den aktuellen Status findest du in **Einstellungen (⌘,) → System**.

---

## Verwendung

### Tastenkürzel

| Aktion | Standard-Kürzel |
|---|---|
| Aufnahme starten/stoppen | **⌥Space** |
| Modus wechseln (Diktat ↔ Überarbeiten) | **⌥0** |
| Stil: Beruflich | **⌥1** |
| Stil: Locker | **⌥2** |
| Stil: Mit Emojis | **⌥3** |
| Einstellungen öffnen | **⌘,** |

Alle Tastenkürzel sind in den Einstellungen frei konfigurierbar.  
Die Stil-Shortcuts (⌥1/⌥2/⌥3) wechseln automatisch in den Überarbeitungs-Modus.

### Ablauf

**Diktat:**
1. In das gewünschte Textfeld klicken (z.B. WhatsApp, Mail, Notes)
2. **⌥Space** halten → Panel erscheint, Aufnahme startet
3. Sprechen
4. **⌥Space** loslassen → Transkription startet
5. Text landet in der Zwischenablage — bei aktiviertem Auto-Paste direkt im Textfeld

**Überarbeitung:**
1. In das gewünschte Textfeld klicken
2. **⌥Space** halten → Panel erscheint, Aufnahme startet
3. Sprechen
4. **⌥Space** loslassen → Spracherkennung transkribiert, Apple Intelligence verfeinert
5. Text landet in der Zwischenablage — bei aktiviertem Auto-Paste direkt im Textfeld

### Auto-Paste

Mit aktiviertem Auto-Paste entfällt das manuelle ⌘V:

1. **Einstellungen (⌘,) → System → „Text automatisch einfügen"** aktivieren
2. Beim ersten Aktivieren öffnen sich die Systemeinstellungen → VoiKoo unter **Bedienungshilfen** freigeben
3. Ab sofort wird der transkribierte Text direkt in das zuletzt fokussierte Eingabefeld eingefügt

> **Datenschutz:** VoiKoo markiert den Clipboard-Inhalt mit dem `org.nspasteboard.ConcealedType`-Flag — Clipboard-Manager wie Alfred oder Raycast überspringen den Inhalt automatisch.

### Modus wechseln

- **Tastenkürzel**: ⌥0 togglet zwischen Diktat und Überarbeiten
- **Menüleiste**: VoiKoo-Icon klicken → Modus auswählen
- **Einstellungen**: ⌘, → Tab „Allgemein"

Bei jedem Wechsel per Tastenkürzel erscheint kurz ein Icon-Overlay zur Bestätigung.

---

## KI-Überarbeitung (Überarbeitungs-Modus)

VoiKoo nutzt **Apple Intelligence** für die Textüberarbeitung — vollständig lokal auf dem Neural Engine, kein Server, keine Installation.

**Voraussetzung:** Apple Intelligence muss in Systemeinstellungen → Apple Intelligence aktiviert sein.

### Überarbeitungs-Stile

| Stil | Kürzel | Beschreibung |
|---|---|---|
| **Beruflich** | ⌥1 | Klares, strukturiertes Schriftdeutsch für Teams, E-Mails, Berichte |
| **Locker** | ⌥2 | Natürliche Textnachricht, informell und direkt |
| **Mit Emojis** | ⌥3 | Locker mit passenden Emojis |

### Prompts anpassen

Die KI-Anweisungen (System-Prompts) für jeden Stil sind in den Einstellungen editierbar:

1. **⌘, → Tab „Prompts"** öffnen
2. Stil oben auswählen (Beruflich / Locker / Mit Emojis)
3. Prompt im Textfeld bearbeiten
4. **„Speichern"** klicken — der Button ist nur aktiv, wenn es ungespeicherte Änderungen gibt

Die Prompts werden dauerhaft gespeichert und beim nächsten Start wiederhergestellt. Ein leerer Prompt kann nicht gespeichert werden.

---

## Einstellungen

| Einstellung | Tab | Beschreibung |
|---|---|---|
| Mikrofon-Freigabe | System | Status prüfen oder macOS-Datenschutzeinstellungen öffnen |
| Bedienungshilfen | System | Erforderlich für Auto-Paste |
| Text automatisch einfügen | System | Auto-Paste nach Transkription |
| Mikrofon | Allgemein | Automatisch (bei Bluetooth-Kopfhörern das eingebaute) oder ein festes Gerät |
| Musik während der Aufnahme pausieren | Allgemein | Pausiert laufende Musik und setzt sie nach der Aufnahme fort (benötigt Bedienungshilfen) |
| Apple Intelligence | System | Hinweis zur lokalen KI-Überarbeitung |
| Tastenkürzel | Allgemein | Globales Hotkey für Aufnahme + Stil/Modus-Shortcuts |
| Modus | Allgemein | Diktat oder Überarbeiten |
| Standard-Stil | Allgemein | Beruflich / Locker / Mit Emojis |
| Sprache | Allgemein | Deutsch / Englisch / Auto-Erkennung usw. |
| Spracherkennung | Allgemein | Parakeet Ultra (Standard) oder Whisper in drei Größen |
| System-Prompts | Prompts | KI-Anweisungen pro Überarbeitungs-Stil frei editierbar |
| Wörterbuch | Wörterbuch | Eigennamen und Fachbegriffe samt Ersetzungsregeln |

---

## Wörterbuch

Unter **Einstellungen → Wörterbuch** trägst du Namen und Fachbegriffe in der gewünschten Schreibweise ein.

- **Hinweis an die Spracherkennung:** Parakeet bevorzugt alle Begriffe ab drei Buchstaben beim Erkennen. Whisper bekommt nur die obersten mit (begrenzter Platz, grob 15–25 Namen). Das erhöht die Trefferchance, ohne Garantie. Reihenfolge per Ziehen ändern.
- **Oft gehört als:** Optionale Varianten, durch Komma getrennt. Sie werden nach der Erkennung immer durch die Schreibweise ersetzt (nur ganze Wörter, Groß-/Kleinschreibung egal). In Zusammensetzungen mit Bindestrich wird nicht ersetzt; trage z. B. „Voiko-App“ als eigene Variante ein. Keine Alltagswörter verwenden.
- **Überarbeitungs-Modus:** Vorkommende Begriffe gehen mit der Bitte an Apple Intelligence, die Schreibweise beizubehalten.

Tipp: Wie die Spracherkennung ein Wort gehört hat, steht im Verlauf (`history.json`, Feld `transcript`).

Die Einträge bleiben lokal unter `Application Support/VoiKoo/dictionary.json`.

---

## Spracherkennung

| Modell | Größe | Empfehlung |
|---|---|---|
| **Parakeet Ultra** (Standard) | ~630 MB | Schnell und sehr genau, erfindet bei Pausen keinen Text. 25 europäische Sprachen, erkennt die Sprache selbst |
| Whisper Schnell | ~150 MB | Sehr schnell, ausreichend für einfache Texte |
| Whisper Ausgewogen | ~216 MB | Kleiner Download, rund 100 Sprachen |
| Whisper Beste Qualität | ~632 MB | Für Sprachen außerhalb Europas, Sprache fest einstellbar |

Parakeet Ultra ist NVIDIA Parakeet TDT 0.6B v3, nachtrainiert von Moondream, ausgeführt über FluidAudio. Wer vor Version 2.3 bewusst ein Whisper-Modell gewählt hatte, behält es.

Das Modell wird beim ersten Start automatisch heruntergeladen (Internetverbindung nötig).  
Den Fortschritt siehst du in **Einstellungen → Allgemein → Spracherkennung**:
- **Lädt herunter… X%** — einmaliger Download
- **Modell wird kompiliert…** — einmalige CoreML-Spezialisierung für deinen Chip (~2 Min.)

Danach vollständig offline.

---

## Fehlerbehebung

### „Nicht überarbeitet“
Der Grund steht im Aufnahmefenster. Der Originaltext wird trotzdem übernommen.  
→ Apple Intelligence ist nicht aktiviert: **Systemeinstellungen → Apple Intelligence → aktivieren**  
→ Oder: Dein Gerät ist nicht kompatibel (Intel-Mac oder Apple Silicon vor M1)  
→ Oder: Apples Sicherheitsfilter hat den Text blockiert. Anders formulieren oder in kürzeren Teilen diktieren.

### Auto-Paste funktioniert nicht
→ Die Freigabe für Bedienungshilfen fehlt: **VoiKoo-Einstellungen → System → Bedienungshilfen → „Einstellungen öffnen“** und VoiKoo dort aktivieren  
→ VoiKoo ist schon aktiviert? Mit „–“ entfernen, mit „+“ neu hinzufügen und VoiKoo neu starten.

### Modell lädt nicht
→ Internetverbindung beim ersten Start erforderlich. Danach vollständig offline.  
→ Fortschritt in **Einstellungen (⌘,) → Allgemein → Spracherkennung** sichtbar.

### App erscheint nicht in der Menüleiste
→ App neu starten.

---

## Deinstallation

1. VoiKoo beenden (Menüleiste → „VoiKoo beenden")
2. `VoiKoo.app` in den Papierkorb
3. Optional Modelle löschen: `rm -rf ~/Library/Containers/com.stefanwiggeshoff.VoiKoo/Data/Library/Application\ Support/{models,FluidAudio}`
4. Optional Einstellungen löschen: `defaults delete com.stefanwiggeshoff.VoiKoo`

---

## Technologie

- **Swift** / **SwiftUI** / **AppKit**
- **FluidAudio** — lokale Spracherkennung mit Parakeet Ultra via Apple Neural Engine (Core ML)
- **WhisperKit** — lokale Spracherkennung mit Whisper via Apple Neural Engine (Core ML)
- **FoundationModels** — Apple Intelligence on-device KI (macOS 26+)
- **AVFoundation** — Mikrofon-Aufnahme
- **KeyboardShortcuts** — globale Tastenkürzel
- Kein Cloud-Dienst, keine Telemetrie, alle Daten bleiben lokal

## Drittanbieter und Lizenzen

| Komponente | Urheber | Lizenz |
|---|---|---|
| Parakeet TDT 0.6B v3 (Modell) | NVIDIA | CC BY 4.0 |
| Parakeet Ultra (nachtrainiertes Modell) | Moondream | CC BY 4.0 |
| FluidAudio | FluidInference | Apache 2.0 |
| Whisper (Modelle) | OpenAI | MIT |
| WhisperKit | Argmax | MIT |
| KeyboardShortcuts | Sindre Sorhus | MIT |
