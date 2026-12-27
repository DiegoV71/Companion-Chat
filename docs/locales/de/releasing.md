# Ein Release von Companion Chat vorbereiten

[English](../../releasing.md) · [Русский](../ru/releasing.md) · **Deutsch** · [Français](../fr/releasing.md) · [简体中文](../zh-Hans/releasing.md)

## Veröffentlichung aus `main`

Ein Push auf einen Release-Branch wie `release/1.2.0` startet den Workflow nicht automatisch. Öffne zur Prüfung des vorgesehenen Commits einen Pull Request oder starte **Build Companion Chat** manuell auf diesem Branch mit deaktiviertem `publish_release`. Prüfe die von GitVersion ermittelte Version und die [Versionshinweise](../../release-notes/1.2.0.md) (Russisch).

Führe den Branch nach bestandenen Prüfungen mit `main` zusammen. Prüfe, ob der erfolgreiche Build auf `main` die erwartete Version meldet. Starte nach Freigabe **Build Companion Chat** für denselben Commit mit aktiviertem `publish_release` und leerem `release_tag`. Die CI erstellt den Tag (z. B. `v1.2.0`) und veröffentlicht das Release.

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

Prüfe die ZIP-Prüfsumme anhand des Manifests für die Version aus `Info.plist`.

```bash
app_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' packaging/Info.plist)"
(
  cd .build/release
  shasum -a 256 -c "Companion-Chat-${app_version}-macos-universal.zip.sha"
)
```

Für einen Debug-Build verwende `./scripts/build-app.sh debug`. Beide lokalen Konfigurationen erstellen `.build/Companion Chat.app`. Um macOS-Berechtigungen mit derselben Signaturidentität zu testen, setze `COMPANION_CHAT_DEV_SIGNING_IDENTITY` oder lokal in Git `companionChat.devSigningIdentity`. Ohne konfigurierte Identität wird die lokale App ad hoc signiert. Verwende für den Anmeldetest ein Testkonto und für öffentliche Screenshots Testdaten.

## Ein Release auf GitHub veröffentlichen

GitVersion ermittelt die Version aus dem Git-Verlauf und den Tags. GitHub Actions übernimmt die Buildnummer aus dem Workflowlauf. Starte nach Freigabe der Veröffentlichung **Build Companion Chat** auf `main` mit aktiviertem `publish_release` und leerem `release_tag`. Auch der Push eines passenden Tags `vX.Y.Z` kann die Veröffentlichung auslösen. CI lädt die vier Build-Dateien und die signierte Datei `appcast.xml` hoch und veröffentlicht das stabile Release. Die App ruft diese Datei aus dem neuesten stabilen Release ab. CI ergänzt die von GitHub generierten Versionshinweise um die Commits seit dem vorherigen stabilen Tag.

Beim Zusammenführen eines Pull Requests in `main` startet der reguläre Build ohne Veröffentlichung. Bei Pushes nach `main`, Pull Requests und manuellen Läufen ohne `publish_release` werden die vier Dateien als GitHub-Actions-Artefakt gespeichert. Bei einem manuellen Build kannst du zwischen `macos-26-intel` (Standard) und `macos-26` wählen. Gib einen vorhandenen Tag in `release_tag` ein, um den Commit dieses Tags zu bauen.

## Updates signieren und prüfen

Erzeuge mit `generate_keys` aus Sparkle 2.11 ein EdDSA-Schlüsselpaar und exportiere den privaten Schlüssel mit `generate_keys -x <private-key-file>` in eine geschützte Datei. Hinterlege den öffentlichen Schlüssel in der GitHub-Actions-Repositoryvariablen `SPARKLE_PUBLIC_ED_KEY` und den exportierten Base64-Text im Secret `SPARKLE_PRIVATE_ED_KEY`. Verwende dasselbe Schlüsselpaar für weitere Releases und bewahre eine sichere Kopie auf. [Sparkle-Dokumentation](https://sparkle-project.org/documentation/)

Übergib für die lokale Paketierung mit Updatefunktion `SPARKLE_PUBLIC_ED_KEY` und `SPARKLE_PRIVATE_ED_KEY` an `scripts/package-release.sh`. Ohne öffentlichen Schlüssel ist die Updatefunktion deaktiviert. Die App ist ad hoc signiert. Sparkle-Updates erhalten eine separate EdDSA-Signatur. Das PKG hat keine Developer-ID-Signatur, und die Dateien sind nicht notarisiert.

Installiere das erste Release mit Sparkle von Hand, wenn deine aktuelle Version keine Updatefunktion enthält. Öffne in einer älteren Version mit Sparkle **Einstellungen → Über → Updates** und klicke auf **Nach Updates suchen …**. Dort kannst du auch die automatische Suche und Installation ein- oder ausschalten. Prüfe, ob das im Hintergrund geladene Update beim Beenden installiert wird und ob Einstellungen und die ChatGPT-Sitzung nach dem Neustart erhalten bleiben.
