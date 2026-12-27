#!/bin/bash

github_releases_url="https://github.com/${GITHUB_REPOSITORY:-DiegoV71/Companion-Chat}/releases"

embed_page_script_resources() {
    local binary_directory="$1"
    local bundle="$2"
    local resource_bundle="CompanionChat_CompanionChat.bundle"

    /usr/bin/ditto "$binary_directory/$resource_bundle" "$bundle/Contents/Resources/$resource_bundle"
}

# SwiftPM links Sparkle, but this project's app bundles are assembled outside Xcode.
embed_sparkle() {
    local binary_directory="$1"
    local bundle="$2"
    local sparkle_artifact="$3"
    local plist="$bundle/Contents/Info.plist"
    local public_key="${SPARKLE_PUBLIC_ED_KEY:-}"

    /bin/mkdir -p "$bundle/Contents/Frameworks"
    /usr/bin/ditto "$binary_directory/Sparkle.framework" "$bundle/Contents/Frameworks/Sparkle.framework"
    /usr/bin/install -m 644 "$sparkle_artifact/LICENSE" "$bundle/Contents/Resources/Sparkle-LICENSE.txt"

    if [[ -z "$public_key" ]]; then
        return
    fi
    if [[ ! "$public_key" =~ ^[A-Za-z0-9+/]{43}=$ ]]; then
        printf 'SPARKLE_PUBLIC_ED_KEY must be the public key printed by Sparkle generate_keys.\n' >&2
        return 1
    fi

    /usr/libexec/PlistBuddy \
        -c "Add :SUFeedURL string $github_releases_url/latest/download/appcast.xml" \
        -c "Add :SUPublicEDKey string $public_key" \
        -c 'Add :SUEnableAutomaticChecks bool true' \
        -c 'Add :SUAutomaticallyUpdate bool true' \
        -c 'Add :SUVerifyUpdateBeforeExtraction bool true' \
        -c 'Add :SURequireSignedFeed bool true' \
        -c 'Add :SURequireFeedBundleIdentifier bool true' \
        -c 'Add :SUSignedFeedFailureExpirationInterval integer 0' \
        -c 'Add :SUAllowsPackageUpdates bool false' \
        "$plist"
}

embed_lottie() {
    local binary_directory="$1"
    local bundle="$2"
    local checkout="$3"
    local resources="$bundle/Contents/Resources"

    /usr/bin/ditto "$binary_directory/Lottie.framework" "$bundle/Contents/Frameworks/Lottie.framework"
    /usr/bin/codesign --force --sign - "$bundle/Contents/Frameworks/Lottie.framework"
    /usr/bin/install -m 644 "$checkout/LICENSE" "$resources/Lottie-LICENSE.txt"
}
