#!/bin/bash
set -euo pipefail

# Uses AzimsTech's fork of the downloader (routes HTTP through curl to
# bypass the site's Cloudflare fingerprinting of Node/Bun fetch).
REPO="AzimsTech/apkmirror-downloader"

# Tags come from the github.com release Atom feed instead of the REST API: no
# quota, and the asset lives on the release CDN.
if ! feed=$(curl -fsSL --connect-timeout 10 --max-time 60 --retry 3 --retry-delay 2 \
    "https://github.com/${REPO}/releases.atom"); then
  echo "❌ Could not read the release feed for ${REPO}" >&2
  exit 1
fi

tags=$(grep -o "/${REPO}/releases/tag/[^\"]*" <<<"$feed" \
  | sed 's|.*/releases/tag/||' \
  | awk '!seen[$0]++' || true)

# Pick the newest tag that actually carries the apkmd binary, not merely the
# newest tag.
latest_tag=""
download_url=""

while IFS= read -r candidate; do
  [ -n "$candidate" ] || continue
  url="https://github.com/${REPO}/releases/download/${candidate}/apkmd"
  if curl -fsSIL --connect-timeout 10 --max-time 60 --retry 3 --retry-delay 2 \
      "$url" >/dev/null 2>&1; then
    latest_tag="$candidate"
    download_url="$url"
    break
  fi
done <<<"$tags"

[ -n "$download_url" ] || { echo "❌ No apkmd release found in ${REPO}" >&2; exit 1; }

# Version-only flag
if [[ "${1:-}" == "--version-only" ]]; then
  echo "apkmd version: ${latest_tag#v}" >&2 # log to console
  echo "${latest_tag#v}"
  exit 0
fi

echo "Downloading: $download_url" >&2
curl -fsSL --connect-timeout 10 --max-time 60 --retry 3 --retry-delay 2 \
  "$download_url" -o apkmd
chmod +x apkmd
echo "✅ Saved apkmd" >&2

# Print version without "v"
echo "${latest_tag#v}"
