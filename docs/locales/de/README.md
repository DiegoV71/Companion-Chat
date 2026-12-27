<img src="../../../packaging/Brand/companion-chat-icon.svg" width="104" alt="">

# Companion Chat

**Das Begleitfenster von ChatGPT Classic ist zurück**

[English](../../../README.md) · [Русский](../ru/README.md) · **Deutsch** · [Français](../fr/README.md) · [简体中文](../zh-Hans/README.md)

> Dieser Branch dokumentiert die kommende Version 1.2.0. Die bereits veröffentlichten Versionen sind auf der [Release-Seite](https://github.com/DiegoV71/Companion-Chat/releases) verfügbar.
>
> [Entwurf der Versionshinweise](../../release-notes/1.2.0.md) (Russisch)

Drücke in einer beliebigen Mac-App `⌥Space`, um ChatGPT zu öffnen und direkt loszuschreiben. Das Chatfenster bleibt über deiner aktuellen App sichtbar. Drückst du das Kürzel bei aktivem Chatfenster erneut, wird es ausgeblendet und der Fokus kehrt zur vorherigen App zurück.

<img src="../../media/chat-window-dark.png" width="400" alt="Schwebendes ChatGPT-Fenster in Companion Chat im dunklen Design.">

## Schnellstart

Öffne Companion Chat und melde dich im Chatfenster an. Danach erreichst du den Chat per Tastaturkurzbefehl oder über das Symbol von Companion Chat in der macOS-Menüleiste.

| Standard | Aktion |
| --- | --- |
| `⌥Space` | ChatGPT öffnen |
| `⌥⇧Space` | Codex im Web öffnen |
| `⌃⇧D` | Diktat im aktiven ChatGPT-Fenster starten |

ChatGPT und Codex behalten jeweils ihre geöffnete Seite und verwenden dieselbe Anmeldesitzung. Die globalen Tastaturkurzbefehle lassen sich in den Einstellungen ändern. Verwende zum Diktieren unabhängig vom Tastaturlayout die physische Taste `D` mit Ctrl und Umschalt. Erlaube ChatGPT beim ersten Diktat den Zugriff auf das Mikrofon und bestätige bei Bedarf die macOS-Abfrage. Unter **Einstellungen → Allgemein → Mikrofon** lässt sich die Echounterdrückung beim Diktieren einschalten. Sie ist standardmäßig aus und kann den Aufnahmebeginn verzögern.

Für die automatische Texteingabe wähle unter **Einstellungen → Allgemein** zuerst **Zugriff erlauben …** und erteile Companion Chat in macOS die Bedienungshilfen-Berechtigung. Ab macOS 27.3 kannst du die App über **+** in der Liste der zuletzt angefragten Apps auswählen. Aktiviere anschließend **Auswahl beim Öffnen einfügen**. Die Funktion ist standardmäßig aus.

Markiere in einer unterstützten App Text und drücke `⌥Space`. Der Text wird ohne Formatierung mit seinen Zeilenumbrüchen in das zuletzt verwendete ChatGPT-Fenster eingefügt. Falls es bereits einen Entwurf gibt, beginnt die Einfügung am Ende in einer neuen Zeile. Du kannst den Text vor dem Senden bearbeiten. Die Zwischenablage bleibt unverändert. Wenn die App den ausgewählten Text nicht über die Bedienungshilfen bereitstellt, bleibt der Entwurf unverändert.

## Funktionen

- Das Chatfenster öffnet sich auf einem festgelegten Bildschirm oder auf dem Bildschirm mit dem Mauszeiger. Größe und Position lassen sich einstellen und nach manuellen Änderungen speichern.
- Zusätzliche Chatfenster können an den Ecken, in der Bildschirmmitte oder an benachbarten Fenstern einrasten. Eine Kontur zeigt die Zielposition. Halte beim Ziehen `⌥` gedrückt, um das Fenster frei zu platzieren.
- Ein Rechtsklick auf **Neue Instanz** öffnet einen temporären ChatGPT-Chat in einem neuen Fenster mit Glaseffekt. Der Inhalt hat eine Deckkraft von 80 %.
- Wenn der sichtbare Chat ganz nach unten gescrollt ist, folgt er der laufenden Antwort auch bei der Arbeit in einer anderen App. Scrolle nach oben, um das Folgen zu pausieren, und zurück nach unten, um es fortzusetzen.
- Wenn Companion Chat die Bildansicht von ChatGPT erkennt, vergrößert es das aktuelle Chatfenster und zentriert es auf dem Bildschirm. Nach dem Schließen der Bildansicht hat das Fenster wieder seine vorherige Größe und Position.
- Die Platzierung der Schaltflächenleiste, der Effekt beim Einblenden und die Dauer beim Ausblenden sind separat einstellbar. Das Erscheinungsbild kann macOS folgen oder auf Hell oder Dunkel eingestellt werden.
- Die Oberfläche ist auf Russisch, Englisch, Deutsch, Französisch und vereinfachtem Chinesisch verfügbar. Bei Auswahl der Systemsprache verwendet die App eine passende Sprache aus den macOS-Einstellungen.

<img src="../../media/settings-window-dark-de.png" width="680" alt="Der Bereich „Fenster“ in den Einstellungen von Companion Chat. Platzierung, Größe, Fensteranimation und Chat im dunklen Design.">

## Seitenskripte

Unter **Einstellungen → Seitenskripte** kannst du das Eingabefeld und den Chat kompakter machen, zum Anfang einer Antwort springen oder die ChatGPT-Seitenleiste ausblenden. Das integrierte Skript **Eingabefeld bis zum Fensterrand** ist standardmäßig aktiviert. Auf der Startseite und in Chats reicht das Eingabefeld damit bis an die Seitenränder und den unteren Fensterrand.

Wähle **Skript hinzufügen …**, öffne eine vertrauenswürdige `.js`-Datei und aktiviere sie. Eigene Skripte sind standardmäßig deaktiviert. Über **…** kannst du den Skriptordner öffnen oder die Liste nach manuellen Änderungen aktualisieren.

[API und Beispiele für Seitenskripte](../../page-scripts.md)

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
