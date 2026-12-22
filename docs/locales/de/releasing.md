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

## Ein Release auf GitHub veröffentlichen

In CI ermittelt GitVersion die Version aus dem vollständigen Git-Verlauf und den Tags. Der Workflow schreibt die Version vor dem Build in `Info.plist`. Die lokale Paketierung verwendet die Version aus `Info.plist`.

Starte zur Veröffentlichung **Build Companion Chat** auf `main` mit aktiviertem `publish_release`. Sobald der Workflow die vier Dateien geprüft hat, erstellt er den Tag `vX.Y.Z` für den gebauten Commit und veröffentlicht das Release mit diesen Dateien. Auch ein Push mit einem gültigen Tag für eine stabile Version veröffentlicht ein Release. CI ergänzt die von GitHub generierten Versionshinweise um eine Liste der Commits seit dem vorherigen stabilen Tag.

Bei Pushes nach `main`, bei Pull Requests und bei manuellen Läufen mit deaktiviertem `publish_release` werden die Dateien nur als GitHub-Actions-Artefakt gespeichert. Bei einem manuellen Build kannst du zwischen `macos-26-intel` (Standard) und `macos-26` wählen. Gib einen vorhandenen Tag wie `v1.0.0` in `release_tag` ein, um den Commit dieses Tags zu bauen.

Die App ist ad hoc signiert. Das PKG hat keine Developer-ID-Signatur, und die Dateien sind nicht notarisiert.
