# Ein Release von Companion Chat vorbereiten

[English](../../releasing.md) · [Русский](../ru/releasing.md) · **Deutsch** · [Français](../fr/releasing.md) · [简体中文](../zh-Hans/releasing.md)

## Build erstellen und prüfen

Führe die Befehle unter macOS im Stammverzeichnis des Repositorys aus.

```bash
./scripts/build-app.sh
OPENSPEC_TELEMETRY=0 pnpm dlx @fission-ai/openspec@2.4.1 validate companion-chat --type spec --strict --no-interactive
./scripts/package-release.sh
```

`scripts/package-release.sh` prüft die Architekturen `arm64` und `x86_64`, signiert die App ad hoc und legt vier Dateien in `.build/release/` ab. Die Versionsnummer stammt aus `CFBundleShortVersionString` in [Info.plist](../../../packaging/Info.plist).

- Das universelle Programm steckt in der `.zip`-Datei. Die `.zip.sha` enthält deren SHA-256-Prüfsumme.
- Die `.pkg` installiert die App in `/Applications`. In der `.dmg` kannst du die App auf die Verknüpfung zum Ordner „Programme“ ziehen.

Prüfe die Prüfsumme im Ausgabeverzeichnis. Für Version 1.0.0 verwendest du die folgenden Befehle.

```bash
cd .build/release
shasum -a 256 -c Companion-Chat-1.0.0-macos-universal.zip.sha
```

Teste in der erstellten App beide globalen Tastaturkurzbefehle, den Wechsel von Erscheinungsbild und Sprache unter „Allgemein“, die Aufzeichnung neuer Kurzbefehle und deren Verhalten bei Konflikten. Verwende für den Anmeldetest ein Testkonto. Verwende in öffentlichen Unterlagen Screenshots mit Testdaten.

## Einen Release-Entwurf auf GitHub erstellen

Bei Pushes nach `main`, bei Pull Requests und bei manuellen Workflow-Läufen werden alle vier Dateien erstellt und als GitHub-Actions-Artefakt gespeichert. Wenn du einen Versions-Tag wie `v1.0.0` pushst, erstellt oder aktualisiert der Workflow zusätzlich einen Release-Entwurf. Der Tag muss mit der Version in `Info.plist` übereinstimmen.

Wähle für einen manuellen Lauf den Branch `main`. Standardmäßig läuft der Workflow auf `macos-26-intel`. Beim manuellen Start kannst du `macos-26` auswählen. Gib optional einen vorhandenen Tag wie `v1.0.0` in `release_tag` ein, um den Commit dieses Tags zu bauen.

Prüfe den Entwurf und die Versionshinweise vor der Veröffentlichung. Die App ist ad hoc signiert. Das PKG hat keine Developer-ID-Signatur, und die Dateien sind nicht notarisiert.
