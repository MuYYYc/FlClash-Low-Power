#!/usr/bin/env bash
set -euo pipefail

app_name="${APP_NAME:-FlClash}"
app_path="${1:-build/macos/Build/Products/Release/$app_name.app}"

if [[ ! -d "$app_path/Contents" ]]; then
  echo "macOS app bundle not found: $app_path" >&2
  exit 1
fi

while IFS= read -r -d '' binary; do
  archs="$(lipo -archs "$binary" 2>/dev/null || true)"
  if [[ -z "$archs" || "$archs" != *arm64* || "$archs" != *x86_64* ]]; then
    continue
  fi

  if [[ "${binary##*/}" == libconcord_tsnet.dylib ]]; then
    echo "Rebuild Concord for arm64; its Tailscale library must not change." >&2
    exit 1
  fi

  temp_path="${binary}.arm64"
  lipo "$binary" -thin arm64 -output "$temp_path"
  mv "$temp_path" "$binary"
  echo "Thinned x86_64 slice: $binary"
done < <(find "$app_path/Contents" -type f -print0)
