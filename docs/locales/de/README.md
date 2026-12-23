<img src="../../../packaging/Brand/companion-chat-icon.svg" width="104" alt="">

# Companion Chat

**Das Begleitfenster von ChatGPT Classic ist zurück**

[English](../../../README.md) · [Русский](../ru/README.md) · **Deutsch** · [Français](../fr/README.md) · [简体中文](../zh-Hans/README.md)

Drücke in einer beliebigen Mac-App `⌥Space`, um ChatGPT zu öffnen und direkt loszuschreiben. Das Chatfenster bleibt über deiner aktuellen App sichtbar. Drückst du das Kürzel bei aktivem Chatfenster erneut, wird es ausgeblendet und der Fokus kehrt zur vorherigen App zurück.

<img src="../../media/chat-window-dark.png" width="400" alt="Schwebendes ChatGPT-Fenster in Companion Chat im dunklen Design.">

## Schnellstart

Öffne Companion Chat und melde dich im Chatfenster an. Danach erreichst du den Chat per Tastaturkurzbefehl oder über das Symbol von Companion Chat in der macOS-Menüleiste.

| Standard | Aktion |
| --- | --- |
| `⌥Space` | ChatGPT öffnen |
| `⌥⇧Space` | Codex im Web öffnen |

ChatGPT und Codex behalten jeweils ihre geöffnete Seite und verwenden dieselbe Anmeldesitzung. Die Tastaturkurzbefehle lassen sich in den Einstellungen ändern.

## Funktionen

- Das Chatfenster öffnet sich auf einem festgelegten Bildschirm oder auf dem Bildschirm mit dem Mauszeiger. Größe und Position lassen sich einstellen und nach manuellen Änderungen speichern.
- Die Platzierung der Schaltflächenleiste, der Effekt beim Einblenden und die Dauer beim Ausblenden sind separat einstellbar. Das Erscheinungsbild kann macOS folgen oder auf Hell oder Dunkel eingestellt werden.
- Die Oberfläche ist auf Russisch, Englisch, Deutsch, Französisch und vereinfachtem Chinesisch verfügbar. Bei Auswahl der Systemsprache verwendet die App eine passende Sprache aus den macOS-Einstellungen.

<img src="../../media/settings-window-dark-de.png" width="680" alt="Der Bereich „Fenster“ in den Einstellungen von Companion Chat. Platzierung, Größe, Fensteranimation und Chat im dunklen Design.">

## Installation und Build

Companion Chat benötigt macOS 13 oder neuer. Der universelle Build enthält Programmcode für Apple Silicon und Intel.

Wähle unter [Releases](https://github.com/DiegoV71/Companion-Chat/releases) ZIP, PKG oder DMG. Entpacke die ZIP-Datei oder öffne das DMG und ziehe `Companion Chat.app` in den Ordner „Programme“. Das PKG installiert die App in `/Applications`.

Für den Build aus dem Quellcode brauchst du Xcode oder die Command Line Tools mit Swift 5.9 oder neuer. Führe die Befehle im Stammverzeichnis des Repositorys aus.

```bash
./scripts/build-app.sh
open ".build/Companion Chat.app"
```

[Universelles Archiv erstellen und ein Release vorbereiten](releasing.md)

## So funktioniert die Anmeldung

Companion Chat öffnet `chatgpt.com` im systemeigenen WebKit. Du meldest dich auf der ChatGPT-Seite an. Die Sitzung bleibt im persistenten WebKit-Speicher der App erhalten. Für die übliche Nutzung genügen Companion Chat und ein ChatGPT-Konto. Die Funktion zum Öffnen einer Unterhaltung in der ChatGPT-Desktop-App verwendet die installierte App, sofern sie verfügbar ist.

Welche Funktionen und Anmeldemethoden verfügbar sind, hängt von ChatGPT und dem gewählten Anbieter ab. Die Anmeldung mit einem Passkey als einziger Anmeldemethode steht noch zur Überprüfung aus.

Companion Chat ist ein unabhängiges Projekt von Pavel Kuznetsov. ChatGPT und Codex sind Produkte von OpenAI.

[Verhaltensspezifikation](../../../openspec/specs/companion-chat/spec.md)
