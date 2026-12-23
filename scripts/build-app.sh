#!/bin/bash
set -euo pipefail

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd -- "$project_root"
source "$project_root/scripts/app-bundle.sh"

configuration="${1:-release}"
if [[ $# -gt 1 || ( "$configuration" != release && "$configuration" != debug ) ]]; then
    printf 'Usage: %s [release|debug]\n' "$0" >&2
    exit 2
fi

executable_name=CompanionChat
bundle_name="Companion Chat.app"
bundle_path="$project_root/.build/$bundle_name"

/usr/bin/swift build --configuration "$configuration" --product "$executable_name" >&2
binary_directory="$(/usr/bin/swift build --configuration "$configuration" --show-bin-path)"

staging_directory="$(/usr/bin/mktemp -d "$project_root/.build/package.XXXXXX")"
trap '/usr/bin/find "$staging_directory" -depth -delete' EXIT

staged_bundle="$staging_directory/$bundle_name"
mkdir -p -- "$staged_bundle/Contents/MacOS"
/usr/bin/install -m 755 "$binary_directory/$executable_name" "$staged_bundle/Contents/MacOS/$executable_name"
/usr/bin/install -m 644 "$project_root/packaging/Info.plist" "$staged_bundle/Contents/Info.plist"
/usr/bin/ditto "$project_root/packaging/Localizations" "$staged_bundle/Contents/Resources"
/usr/bin/install -m 644 \
    "$project_root/packaging/Brand/CompanionChat.icns" \
    "$project_root/packaging/Brand/CompanionChatMenu.png" \
    "$project_root/packaging/Brand/CompanionChatMenu@2x.png" \
    "$project_root/packaging/Brand/companion-chat-loader.json" \
    "$staged_bundle/Contents/Resources"

embed_sparkle "$binary_directory" "$staged_bundle" "$project_root/.build/artifacts/sparkle/Sparkle"
embed_lottie "$binary_directory" "$staged_bundle" "$project_root/.build/checkouts/lottie-spm"
/usr/bin/plutil -lint "$staged_bundle/Contents/Info.plist" >&2
/usr/bin/codesign --force --sign - "$staged_bundle"
/usr/bin/codesign --verify --deep --strict "$staged_bundle"

previous_bundle="$staging_directory/previous.app"
if [[ -e "$bundle_path" || -L "$bundle_path" ]]; then
    mv -- "$bundle_path" "$previous_bundle"
fi
if ! mv -- "$staged_bundle" "$bundle_path"; then
    if [[ -e "$previous_bundle" || -L "$previous_bundle" ]]; then
        mv -- "$previous_bundle" "$bundle_path"
    fi
    exit 1
fi
printf '%s\n' "$bundle_path"
