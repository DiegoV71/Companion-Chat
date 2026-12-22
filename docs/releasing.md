# Releasing Companion Chat

**English** · [Русский](locales/ru/releasing.md) · [Deutsch](locales/de/releasing.md) · [Français](locales/fr/releasing.md) · [简体中文](locales/zh-Hans/releasing.md)

## Build and verify

Run these commands from the repository root on macOS.

```bash
./scripts/build-app.sh
OPENSPEC_TELEMETRY=0 pnpm dlx @fission-ai/openspec@2.4.1 validate companion-chat --type spec --strict --no-interactive
./scripts/package-release.sh
```

The packaging script verifies the `arm64` and `x86_64` architectures, applies an ad hoc signature to the app, and writes four artifacts to `.build/release/`. It reads the version from `CFBundleShortVersionString` in [Info.plist](../packaging/Info.plist).

- `.zip` contains the universal app. Verify it against the SHA-256 manifest in `.zip.sha`.
- `.pkg` installs the app in `/Applications`. The `.dmg` contains the app and an Applications shortcut for drag-and-drop installation.

Verify the ZIP against the manifest in the output directory. For version 1.0.0, run the following.

```bash
cd .build/release
shasum -a 256 -c Companion-Chat-1.0.0-macos-universal.zip.sha
```

In the built app, check both global shortcuts, language and appearance under General, shortcut recording, and conflict handling. Use a test account to check sign-in and sample data in public screenshots.

## Publish a GitHub release

In CI, GitVersion calculates the version from the full Git history and its tags. The workflow writes the version to `Info.plist` before building. Local packaging reads the version already present in `Info.plist`.

To publish, run **Build Companion Chat** from `main` with `publish_release` enabled. After verifying the four files, the workflow creates the `vX.Y.Z` tag for the built commit and publishes the release with those files. Pushing a valid stable version tag also publishes a release.

Pushes to `main`, pull requests, and manual runs with `publish_release` disabled upload the files only as a GitHub Actions artifact. For a manual build, select `macos-26-intel` (the default) or `macos-26`. To build the commit of an existing tag, enter the tag, such as `v1.0.0`, in `release_tag`.

The app uses an ad hoc signature. The installer package has no Developer ID signature, and the artifacts are not notarized.
