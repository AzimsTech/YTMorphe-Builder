#!/bin/bash
set -euo pipefail

VARIANT="${VARIANT:-morphe}"
. "$(dirname "$0")/variants/${VARIANT}.env"

CHANNEL="${RELEASE_CHANNEL:-dev}"

# Upstream publishes a per-channel manifest with the version and a direct
# download URL. This is what Morphe Manager itself consumes: the static JSON
# first, the Morphe backend API as fallback. Neither is the GitHub REST API,
# so there is no token and no 60/hour quota involved.
#
# Channel -> branch/endpoint mapping mirrors upstream:
#   stable -> main branch, /v2/patches
#   dev    -> dev branch,  /v2/patches/prerelease
if [[ "$CHANNEL" == "stable" ]]; then
  SOURCES=(
    "https://raw.githubusercontent.com/${PATCHES_REPO}/main/patches-bundle.json"
    "https://api.morphe.software/v2/patches"
  )
else
  SOURCES=(
    "https://raw.githubusercontent.com/${PATCHES_REPO}/dev/patches-bundle.json"
    "https://api.morphe.software/v2/patches/prerelease"
  )
fi

fetch() {
  curl -fsSL --connect-timeout 10 --max-time 60 --retry 3 --retry-delay 2 "$1"
}

manifest=""
for url in "${SOURCES[@]}"; do
  # Unknown routes on api.morphe.software answer 200 with an HTML page, so the
  # body is validated as a manifest (not just "HTTP succeeded").
  if body=$(fetch "$url") && jq -e --arg repo "$PATCHES_REPO" '
        type == "object"
        and (.version | type == "string" and length > 0)
        and (.download_url | type == "string"
             and startswith("https://github.com/\($repo)/releases/download/"))' \
        >/dev/null 2>&1 <<<"$body"; then
    manifest="$body"
    echo "Using ${CHANNEL} manifest from: $url" >&2
    break
  fi
  echo "⚠️ ${CHANNEL} manifest unavailable or invalid: $url" >&2
done

[ -n "$manifest" ] || { echo "❌ No usable ${CHANNEL} patches manifest" >&2; exit 1; }

# Keep the "v" prefix so release tags stay v<version>-<suffix>, matching the
# tags already in this repository (the manifest itself omits the "v").
version="v$(jq -r '.version' <<<"$manifest" | sed 's/^v//')"
download_url=$(jq -r '.download_url' <<<"$manifest")

# Version-only mode
if [[ "${1:-}" == "--version-only" ]]; then
  echo "${BRAND} Patches ${CHANNEL} version: $version" >&2
  echo "$version"
  exit 0
fi

echo "Found ${CHANNEL} patches version: $version" >&2

file="${download_url##*/}"
curl -fsSL --connect-timeout 10 --max-time 120 --retry 3 --retry-delay 2 \
  "$download_url" -o "$file"

# .mpp is a zip archive; make sure the download is intact before it can be
# cached under this version. A truncated file would otherwise be reused on
# every later run until upstream cuts a new release.
verify_zip() {
  if command -v unzip >/dev/null 2>&1; then
    unzip -tq "$1" >/dev/null 2>&1
  else
    python3 -c 'import sys, zipfile; raise SystemExit(zipfile.ZipFile(sys.argv[1]).testzip() is not None)' "$1" >/dev/null 2>&1
  fi
}

if ! verify_zip "$file"; then
  echo "❌ Downloaded bundle is not a valid archive: $file" >&2
  rm -f "$file"
  exit 1
fi

echo "Downloaded: $file" >&2
echo "$version"
