#!/bin/bash
set -euo pipefail

VARIANT="${VARIANT:-morphe}"
. "$(dirname "$0")/variants/${VARIANT}.env"

CHANNEL="${RELEASE_CHANNEL:-dev}"

# Upstream publishes the CLI as a release asset only, so the tag has to come
# from the repository itself. The release Atom feed on github.com lists the
# newest releases (prereleases included) and is not the REST API, so there is
# no token and no 60/hour API quota involved.
if ! feed=$(curl -fsSL --connect-timeout 10 --max-time 60 --retry 3 --retry-delay 2 \
    "https://github.com/${CLI_REPO}/releases.atom"); then
  echo "❌ Could not read the release feed for ${CLI_REPO}" >&2
  exit 1
fi

tags=$(grep -o "/${CLI_REPO}/releases/tag/[^\"]*" <<<"$feed" \
  | sed 's|.*/releases/tag/||' \
  | awk '!seen[$0]++' || true)

# A tag-only release (notes without a jar, or a failed asset upload) must not
# block builds until the next release, so pick the newest tag that actually
# carries the jar. HEAD only touches the asset CDN, not the API.
tag=""
version=""
jar_url=""
filename=""

while IFS= read -r candidate; do
  [ -n "$candidate" ] || continue
  # Stable must skip prereleases, which upstream marks with a "-suffix".
  if [[ "$CHANNEL" == "stable" && "${candidate#v}" == *-* ]]; then
    continue
  fi
  # The jar is published as <repo>-<version>-all.jar; the legacy morphe-cli
  # prefix stays as a second candidate in case it comes back.
  for prefix in "${CLI_REPO##*/}" "morphe-cli"; do
    url="https://github.com/${CLI_REPO}/releases/download/${candidate}/${prefix}-${candidate#v}-all.jar"
    if curl -fsSIL --connect-timeout 10 --max-time 60 --retry 3 --retry-delay 2 \
        "$url" >/dev/null 2>&1; then
      tag="$candidate"
      jar_url="$url"
      filename="${url##*/}"
      version=$(echo "$filename" | sed -E "$CLI_VERSION_SED")
      break 2
    fi
  done
done <<<"$tags"

[ -n "$jar_url" ] || {
  echo "❌ No downloadable CLI jar found (variant: $VARIANT, channel: $CHANNEL)" >&2
  exit 1
}

echo "Using ${CHANNEL} CLI release: $tag" >&2

# Version-only mode
if [[ "${1:-}" == "--version-only" ]]; then
  echo "$BRAND CLI $CHANNEL version: $version" >&2
  echo "$version"
  exit 0
fi

echo "Downloading: $jar_url" >&2
curl -fsSL --connect-timeout 10 --max-time 60 --retry 3 --retry-delay 2 \
  "$jar_url" -o "$filename"

echo "✅ Saved as $filename" >&2
echo "$version"
