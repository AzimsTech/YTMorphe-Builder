#!/bin/bash
set -euo pipefail

# Resolve the variant page URL for a YouTube version by delegating to apkmd,
# so URL resolution shares apkmd's version/variant selection and Cloudflare
# handling instead of duplicating them here.
#
# Prints the URL on stdout; logs go to stderr. Never fails the caller: if
# apkmd is missing, too old for the `url` command, or resolution fails, it
# falls back to the release page, whose slug is derived from the version
# (same construction as apkmd's makeVariantsUrl()).
#
# Usage: get-apk-url.sh 21.43.523
# Env:   ARCH           arch apkmd was asked for   (default: universal)
#        FALLBACK_ARCH  apkmd's fallbackArch       (default: arm64-v8a)
#        APKMD          apkmd executable           (default: ./apkmd)

VERSION="${1:-}"
[ -n "$VERSION" ] || { echo "❌ Usage: $0 <version>" >&2; exit 1; }

version_dash="${VERSION//./-}"
release_url="https://www.apkmirror.com/apk/google-inc/youtube/youtube-${version_dash}-release/"
APKMD="${APKMD:-./apkmd}"

url=""
if [ -x "$APKMD" ] || command -v "$APKMD" >/dev/null 2>&1; then
  url="$(
    "$APKMD" url google-inc youtube \
      --version "$VERSION" \
      --arch "${ARCH:-universal}" \
      --fallbackarch "${FALLBACK_ARCH:-arm64-v8a}" 2>/dev/null || true
  )"
fi

# Never emit anything but a plausible source link.
case "$url" in
  https://www.apkmirror.com/apk/*) ;;
  *) url="$release_url" ;;
esac

echo "$url"
