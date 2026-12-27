#!/bin/bash
set -euo pipefail

if [[ $# -ne 0 ]]; then
    printf 'Usage: %s\n' "$0" >&2
    exit 2
fi

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd -- "$project_root"
source "$project_root/scripts/app-bundle.sh"

private_key="${SPARKLE_PRIVATE_ED_KEY:-}"
unset SPARKLE_PRIVATE_ED_KEY
public_key="${SPARKLE_PUBLIC_ED_KEY:-}"
if [[ ( -n "$private_key" && -z "$public_key" ) || ( -z "$private_key" && -n "$public_key" ) ]]; then
    printf 'Set both SPARKLE_PUBLIC_ED_KEY and SPARKLE_PRIVATE_ED_KEY to package a signed update.\n' >&2
    exit 1
fi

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
scratch_path="$project_root/.build/universal"
sparkle_artifact="$scratch_path/artifacts/sparkle/Sparkle"
build_options=(--scratch-path "$scratch_path" --configuration release --arch arm64 --arch x86_64)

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
    "$project_root/packaging/Brand/companion-chat-loader.json" \
    "$bundle/Contents/Resources"
embed_sparkle "$binary_directory" "$bundle" "$sparkle_artifact"
embed_lottie "$binary_directory" "$bundle" "$scratch_path/checkouts/lottie-spm"
embed_page_script_resources "$binary_directory" "$bundle"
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
/usr/bin/codesign --verify --deep --strict "$bundle"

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

artifacts=("$archive_name" "$checksum_name" "$package_name" "$image_name")
if [[ -n "$private_key" ]]; then
    sparkle_tools="$sparkle_artifact/bin"
    appcast="$staging_directory/appcast.xml"
    read -r zip_digest _ < "$staging_directory/$checksum_name"
    cat > "$appcast" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
    <channel>
        <title>Companion Chat</title>
        <!-- zip-sha256: $zip_digest -->
    </channel>
</rss>
EOF
    printf '%s\n' "$private_key" | "$sparkle_tools/generate_appcast" --ed-key-file - \
        --maximum-deltas 0 --download-url-prefix "$github_releases_url/download/v$version/" \
        --link "$github_releases_url/tag/v$version" "$staging_directory" >&2
    zip_signature="$(/usr/bin/xmllint --xpath 'string(/rss/channel/item/enclosure/@*[local-name()="edSignature"])' "$appcast")"
    if [[ -z "$zip_signature" ]]; then
        printf 'Sparkle could not sign the ZIP. Check that the release keys match.\n' >&2
        exit 1
    fi
    printf '%s\n' "$private_key" | "$sparkle_tools/sign_update" --ed-key-file - --verify \
        "$staging_directory/$archive_name" "$zip_signature" >&2
    printf '%s\n' "$private_key" | "$sparkle_tools/sign_update" --ed-key-file - --verify "$appcast" >&2
    unset private_key
    artifacts+=(appcast.xml)
fi

/usr/bin/pkgbuild --root "$payload_directory" --component-plist "$project_root/packaging/InstallerComponents.plist" \
    --identifier "$bundle_id.pkg" --version "$version" --install-location /Applications \
    "$staging_directory/$package_name" >&2

/bin/ln -s /Applications "$payload_directory/Applications"
/usr/bin/hdiutil create -srcfolder "$payload_directory" -volname "Companion Chat" \
    -fs HFS+ -format UDZO "$staging_directory/$image_name" >&2
/usr/bin/hdiutil verify "$staging_directory/$image_name" >&2

if [[ ! -f "$staging_directory/appcast.xml" ]]; then
    /bin/rm -f "$output_directory/appcast.xml"
fi
for artifact in "${artifacts[@]}"; do
    /bin/mv -f "$staging_directory/$artifact" "$output_directory"
    printf '%s\n' "$output_directory/$artifact"
done
