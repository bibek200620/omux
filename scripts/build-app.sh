#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
configuration="${1:-debug}"
case "$configuration" in
    debug|release) ;;
    *) printf 'Usage: %s [debug|release]\n' "$0" >&2; exit 2 ;;
esac

mkdir -p .build/module-cache
export CLANG_MODULE_CACHE_PATH="$PWD/.build/module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"

swift_args=(
    --build-system native
    --cache-path "$PWD/.build/cache"
    --config-path "$PWD/.build/config"
    --security-path "$PWD/.build/security"
    -c "$configuration"
)
if [[ "${OMUX_SWIFTPM_NO_SANDBOX:-0}" == 1 ]]; then
    swift_args+=(--disable-sandbox)
fi
swift build "${swift_args[@]}"
bin_dir="$(swift build "${swift_args[@]}" --show-bin-path)"

output_directory="${OMUX_BUILD_OUTPUT:-$PWD/dist}"
mkdir -p "$output_directory"
output_directory="$(cd "$output_directory" && pwd)"
destination="$output_directory/omux.app"
staging="$(mktemp -d "$output_directory/.omux.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
app="$staging/omux.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers"
install -m 755 "$bin_dir/omux" "$app/Contents/MacOS/omux"
install -m 755 "$bin_dir/omux-pty" "$app/Contents/Helpers/omux-pty"
install -m 755 "$bin_dir/omuxctl" "$app/Contents/Helpers/omuxctl"
install -m 644 scripts/Info.plist "$app/Contents/Info.plist"
install -m 644 scripts/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
if [[ -d "$bin_dir/SwiftTerm_SwiftTerm.bundle" ]]; then
    cp -R "$bin_dir/SwiftTerm_SwiftTerm.bundle" "$app/Contents/Resources/"
fi
install -m 644 Sources/OmuxSessions/Resources/OmnixAccount.json "$app/Contents/Resources/OmnixAccount.json"
signing_identity="${OMUX_CODESIGN_IDENTITY:--}"
codesign --force --sign "$signing_identity" "$app/Contents/Helpers/omux-pty"
codesign --force --sign "$signing_identity" "$app/Contents/Helpers/omuxctl"
codesign --force --sign "$signing_identity" "$app"
if [[ -d "$destination" ]]; then
    mv "$destination" "$staging/previous.app"
fi
if ! mv "$app" "$destination"; then
    if [[ -d "$staging/previous.app" ]]; then mv "$staging/previous.app" "$destination"; fi
    exit 1
fi
printf '%s\n' "$destination"
