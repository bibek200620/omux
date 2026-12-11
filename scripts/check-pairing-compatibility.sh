#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "Usage: $0 /path/to/Omnix-App" >&2
    exit 2
fi

omux_root=$(cd "$(dirname "$0")/.." && pwd)
app_root=$(cd "$1" && pwd)
harness="$omux_root/scripts/pairing-compatibility"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
for role in host apple; do
    mkdir "$scratch/$role"
    cp -R "$harness/Package.swift" "$harness/Swift" "$scratch/$role/"
done

PAIRING_PACKAGE_PATH="$omux_root" swift run --package-path "$scratch/host" \
    PairingCompatibility generate > "$scratch/links.tsv"
PAIRING_PACKAGE_PATH="$app_root/src-tauri/gen/apple/OmuxSessions" \
    swift run --package-path "$scratch/apple" PairingCompatibility verify \
    < "$scratch/links.tsv"

pairing_source=app/src/main/java/app/omux/android/Pairing.java
for android in "$omux_root/Android" "$app_root/src-tauri/gen/android"; do
    javac --release 17 -d "$scratch/java" "$android/$pairing_source" "$harness/PairingCompatibility.java"
    java -cp "$scratch/java" app.omux.android.PairingCompatibility < "$scratch/links.tsv"
done

echo "Omux pairing links passed the iOS and Android compatibility checks."
