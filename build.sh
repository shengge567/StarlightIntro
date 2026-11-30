#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")" && pwd)"
source_dir="$project_dir/Sources"
app="$project_dir/build/Starlight Intro.app"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/chatgpt-starlight.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
bundle="$scratch/Starlight Intro.app"
resources="$bundle/Contents/Resources"
mkdir -p "$resources" "$bundle/Contents/MacOS"

swiftc_path="${BOOT_SWIFTC:-$(xcrun --find swiftc)}"
module_cache="${BOOT_MODULE_CACHE:-$scratch/cache}"
sdk="$(xcrun --show-sdk-path)"
toolchain="$(cd "$(dirname "$swiftc_path")/.." && pwd -P)"
bridging="$toolchain/include/swift"
if [[ -f "$bridging/bridging.modulemap" && -f "$bridging/module.modulemap" ]] &&
        grep -q 'module SwiftBridging' "$bridging/module.modulemap"; then
    # Certain CLT installations have two definitions of the same Clang module.
    # Build with a private compiler layout so the system toolchain stays intact.
    local_chain="$scratch/toolchain"
    mkdir -p "$local_chain/bin" "$local_chain/lib" "$local_chain/include/swift"
    cp -c "$toolchain/bin/swift-frontend" "$local_chain/bin/swift-frontend"
    ln -s swift-frontend "$local_chain/bin/swiftc"
    ln -s "$toolchain/bin/clang" "$local_chain/bin/clang"
    ln -s "$toolchain/bin/ld" "$local_chain/bin/ld"
    ln -s "$toolchain/lib/swift" "$local_chain/lib/swift"
    ln -s "$toolchain/lib/clang" "$local_chain/lib/clang"
    cp "$bridging/bridging" "$bridging/bridging.modulemap" "$local_chain/include/swift/"
    swiftc_path="$local_chain/bin/swiftc"
fi

"$swiftc_path" -sdk "$sdk" -module-cache-path "$module_cache" \
    -target "$(uname -m)-apple-macos13.0" -O "$source_dir/Boot.swift" \
    -o "$bundle/Contents/MacOS/ChatGPTStarlight"
cp "$source_dir/Info.plist" "$bundle/Contents/Info.plist"

cp -R "$project_dir/Resources/." "$resources/"
codesign --force --sign - "$bundle"
codesign --verify --deep --strict "$bundle"
mkdir -p "$project_dir/build" "$project_dir/Downloads"
if [[ -e "$app" ]]; then mv "$app" "$scratch/previous.app"; fi
mv "$bundle" "$app"
ditto -c -k --norsrc --noextattr --keepParent "$app" "$scratch/package.zip"
mv "$scratch/package.zip" "$project_dir/Downloads/StarlightIntro-$(uname -m).zip"
