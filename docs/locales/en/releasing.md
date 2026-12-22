# Releasing Companion Chat

[Русский](../../releasing.md) · **English** · [Deutsch](../de/releasing.md) · [Français](../fr/releasing.md) · [简体中文](../zh-Hans/releasing.md)

## Build and verify

Run these commands from the repository root on macOS.

```bash
./scripts/build-app.sh
OPENSPEC_TELEMETRY=0 pnpm dlx @fission-ai/openspec@2.4.1 validate companion-chat --type spec --strict --no-interactive
./scripts/package-release.sh
```

The packaging script verifies the `arm64` and `x86_64` architectures, applies an ad hoc signature to the app, and writes four artifacts to `.build/release/`. It reads the version from `CFBundleShortVersionString` in [Info.plist](../../../packaging/Info.plist).

- `.zip` contains the universal app. Verify it against the SHA-256 manifest in `.zip.sha`.
- `.pkg` installs the app in `/Applications`. The `.dmg` contains the app and an Applications shortcut for drag-and-drop installation.

Verify the ZIP against the manifest in the output directory. For version 1.0.0, run the following.

```bash
cd .build/release
shasum -a 256 -c Companion-Chat-1.0.0-macos-universal.zip.sha
```

In the built app, check both global shortcuts, language and appearance under General, shortcut recording, and conflict handling. Use a test account to check sign-in and sample data in public screenshots.

## GitHub release draft

Pull requests and manual workflow runs build and upload all four files as a GitHub Actions artifact. Pushing a version tag such as `v1.0.0` also creates or updates a release draft. The tag must match the version in `Info.plist`.

Review the draft and release notes before making the release public. The app uses an ad hoc signature. The installer package has no Developer ID signature, and the artifacts are not notarized.
