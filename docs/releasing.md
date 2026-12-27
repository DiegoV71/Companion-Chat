# Releasing Companion Chat

**English** · [Русский](locales/ru/releasing.md) · [Deutsch](locales/de/releasing.md) · [Français](locales/fr/releasing.md) · [简体中文](locales/zh-Hans/releasing.md)

## Release from `main`

Pushing a release branch such as `release/1.2.0` does not start the workflow. To check the intended commit, open a pull request or run **Build Companion Chat** manually on that branch with `publish_release` off. Check the version calculated by GitVersion and review the [release notes](release-notes/1.2.0.md) (Russian).

After the checks pass, merge into `main`. Confirm that the successful build on `main` reports the expected version. Once approved, run **Build Companion Chat** on that same commit with `publish_release` enabled and `release_tag` empty. CI creates the tag (for example, `v1.2.0`) and publishes the release.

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

Verify the ZIP against the manifest for the version in `Info.plist`.

```bash
app_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' packaging/Info.plist)"
(
  cd .build/release
  shasum -a 256 -c "Companion-Chat-${app_version}-macos-universal.zip.sha"
)
```

For a debug build, run `./scripts/build-app.sh debug`. Both local configurations write `.build/Companion Chat.app`. To test macOS permissions with the same signing identity across rebuilds, set `COMPANION_CHAT_DEV_SIGNING_IDENTITY` or the local Git setting `companionChat.devSigningIdentity`. With no configured identity, the local build is signed ad hoc. Use a test account for sign-in and sample data in public screenshots.

## Publish a GitHub release

GitVersion calculates the version from Git history and tags. GitHub Actions uses the workflow run number as the build number. When publication is approved, run **Build Companion Chat** from `main` with `publish_release` enabled and `release_tag` empty. A push of a matching `vX.Y.Z` tag can also trigger publication. CI uploads the four build files and signed `appcast.xml`, then publishes a stable release. The app reads that file from the latest stable release. CI supplements the GitHub-generated notes with commits since the previous stable tag.

Merging a pull request into `main` runs the normal build without publishing a release. Pushes to `main`, pull requests and manual runs with `publish_release` disabled save the four files as a GitHub Actions artifact. For a manual run, choose `macos-26-intel` (the default) or `macos-26`. To build an existing tag, enter it in `release_tag`.

## Sign and verify updates

Generate an EdDSA keypair with Sparkle 2.11’s `generate_keys` and export the private key to a protected file with `generate_keys -x <private-key-file>`. Set the public key in the GitHub Actions repository variable `SPARKLE_PUBLIC_ED_KEY`. Store the exported Base64 text in the repository secret `SPARKLE_PRIVATE_ED_KEY`. Retain the same keypair for subsequent releases and keep a secure backup. [Sparkle signing documentation](https://sparkle-project.org/documentation/)

For a local release build with update support, pass `SPARKLE_PUBLIC_ED_KEY` and `SPARKLE_PRIVATE_ED_KEY` to `scripts/package-release.sh`. Local builds without a public key have the updater disabled. The app bundle is signed ad hoc. The signature Sparkle uses to verify updates is produced separately with the EdDSA key. The installer package has no Developer ID signature, and the artifacts are not notarized.

Install the first release with Sparkle manually when upgrading from a build that has no updater. Test each update from an older Sparkle-enabled installation. Open **Settings → About → Updates** and click **Check for Updates…**. Use the same section to control automatic checks and installation. Confirm that a background download installs on quit and that settings and the ChatGPT session survive the restart.
