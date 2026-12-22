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

In CI ermittelt GitVersion die Version aus dem Git-Verlauf und den Tags. GitHub Actions übernimmt die Buildnummer aus dem Workflowlauf. Pushe den passenden Tag `vX.Y.Z` oder starte **Build Companion Chat** auf `main` mit aktiviertem `publish_release` und leerem `release_tag`. Der Workflow veröffentlicht das stabile Release, sobald die vier Build-Dateien und die signierte Datei `appcast.xml` hochgeladen sind. Die App ruft diese Datei aus dem neuesten stabilen Release ab. CI ergänzt die von GitHub generierten Versionshinweise um eine Liste der Commits seit dem vorherigen stabilen Tag.

Bei Pushes nach `main`, Pull Requests und manuellen Läufen ohne `publish_release` werden die vier Dateien als GitHub-Actions-Artefakt gespeichert. Bei einem manuellen Build kannst du zwischen `macos-26-intel` (Standard) und `macos-26` wählen. Gib einen vorhandenen Tag in `release_tag` ein, um den Commit dieses Tags zu bauen.

## Updates signieren und prüfen

Erzeuge mit `generate_keys` aus Sparkle 2.11 ein EdDSA-Schlüsselpaar und exportiere den privaten Schlüssel mit `generate_keys -x <private-key-file>` in eine geschützte Datei. Hinterlege den öffentlichen Schlüssel in der GitHub-Actions-Repositoryvariablen `SPARKLE_PUBLIC_ED_KEY` und den exportierten Base64-Text im Secret `SPARKLE_PRIVATE_ED_KEY`. Verwende dasselbe Schlüsselpaar für weitere Releases und bewahre eine sichere Kopie auf. [Sparkle-Dokumentation](https://sparkle-project.org/documentation/)

Übergib für die lokale Paketierung mit Updatefunktion `SPARKLE_PUBLIC_ED_KEY` und `SPARKLE_PRIVATE_ED_KEY` an `scripts/package-release.sh`. Ohne öffentlichen Schlüssel ist die Updatefunktion deaktiviert. Die App ist ad hoc signiert. Sparkle-Updates erhalten eine separate EdDSA-Signatur. Das PKG hat keine Developer-ID-Signatur, und die Dateien sind nicht notarisiert.

Installiere das erste Release mit Sparkle von Hand, wenn deine aktuelle Version keine Updatefunktion enthält. Öffne in einer älteren Version mit Sparkle **Einstellungen → Über → Updates** und klicke auf **Nach Updates suchen …**. Dort kannst du auch die automatische Suche und Installation ein- oder ausschalten. Prüfe, ob das im Hintergrund geladene Update beim Beenden installiert wird und ob Einstellungen und die ChatGPT-Sitzung nach dem Neustart erhalten bleiben.
