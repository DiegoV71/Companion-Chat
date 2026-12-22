#!/bin/bash
set -euo pipefail

if [[ $# -ne 0 ]]; then
    printf 'Usage: %s\n' "$0" >&2
    exit 2
fi

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd -- "$project_root"

plist="$project_root/packaging/Info.plist"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")"
bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist")"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf 'Unexpected app version: %s\n' "$version" >&2
    exit 1
fi

executable_name=CompanionChat
bundle_name="Companion Chat.app"
release_name="Companion-Chat-$version-macos-universal"
archive_name="$release_name.zip"
checksum_name="$archive_name.sha"
package_name="$release_name.pkg"
image_name="$release_name.dmg"
output_directory="$project_root/.build/release"
build_options=(--scratch-path "$project_root/.build/universal" --configuration release --arch arm64 --arch x86_64)

/usr/bin/swift build "${build_options[@]}" --product "$executable_name" >&2
binary_directory="$(/usr/bin/swift build "${build_options[@]}" --show-bin-path)"

staging_directory="$(/usr/bin/mktemp -d "$project_root/.build/release-package.XXXXXX")"
trap '/usr/bin/find "$staging_directory" -depth -delete' EXIT
payload_directory="$staging_directory/payload"
bundle="$payload_directory/$bundle_name"
executable="$bundle/Contents/MacOS/$executable_name"

/bin/mkdir -p "$bundle/Contents/MacOS" "$output_directory"
/usr/bin/install -m 755 "$binary_directory/$executable_name" "$executable"
/usr/bin/install -m 644 "$plist" "$bundle/Contents/Info.plist"
/usr/bin/ditto "$project_root/packaging/Localizations" "$bundle/Contents/Resources"
/usr/bin/install -m 644 \
    "$project_root/packaging/Brand/CompanionChat.icns" \
    "$project_root/packaging/Brand/CompanionChatMenu.png" \
    "$project_root/packaging/Brand/CompanionChatMenu@2x.png" \
    "$bundle/Contents/Resources"
/usr/bin/plutil -lint "$bundle/Contents/Info.plist" >&2
architectures="$(/usr/bin/xcrun lipo -archs "$executable")"
case "$architectures" in
    'arm64 x86_64'|'x86_64 arm64') ;;
    *)
        printf 'Expected a universal executable, found: %s\n' "$architectures" >&2
        exit 1
        ;;
esac
/usr/bin/codesign --force --sign - "$bundle"
/usr/bin/codesign --verify --strict "$bundle"

(
    cd -- "$payload_directory"
    /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$bundle_name" "$staging_directory/$archive_name"
)
(
    cd -- "$staging_directory"
    /usr/bin/unzip -tq "$archive_name" >&2
    /usr/bin/shasum -a 256 "$archive_name" > "$checksum_name"
    /usr/bin/shasum -a 256 -c "$checksum_name" >&2
)

/usr/bin/pkgbuild --root "$payload_directory" --component-plist "$project_root/packaging/InstallerComponents.plist" \
    --identifier "$bundle_id.pkg" --version "$version" --install-location /Applications \
    "$staging_directory/$package_name" >&2

/bin/ln -s /Applications "$payload_directory/Applications"
/usr/bin/hdiutil create -srcfolder "$payload_directory" -volname "Companion Chat" \
    -fs HFS+ -format UDZO "$staging_directory/$image_name" >&2
/usr/bin/hdiutil verify "$staging_directory/$image_name" >&2

for artifact in "$archive_name" "$checksum_name" "$package_name" "$image_name"; do
    /bin/mv -f "$staging_directory/$artifact" "$output_directory"
    printf '%s\n' "$output_directory/$artifact"
done
