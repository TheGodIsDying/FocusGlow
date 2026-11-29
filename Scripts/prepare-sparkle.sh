#!/bin/bash
set -euo pipefail
dest=$1
archive="$dest.tar.xz"
mkdir -p "$(dirname "$dest")"
if [[ ! -f "$archive" ]]; then
    tmp=$(mktemp "$archive.XXXXXX")
    trap 'rm -f "$tmp"' EXIT
    curl --fail --location --retry 3 -o "$tmp" https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-2.10.1.tar.xz
    echo "1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27  $tmp" | shasum -a 256 -c -
    mv "$tmp" "$archive"
fi
echo "1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27  $archive" | shasum -a 256 -c -
mkdir -p "$dest"
tar -xf "$archive" -C "$dest" ./Sparkle.framework ./bin/generate_appcast ./bin/sign_update ./LICENSE
