#!/usr/bin/env bash
# Sync GoldenNugget Mobile into the GoldensHQ AltStore source (goldenshq.github.io).
# Usage: scripts/sync-altsource-from-release.sh [tag]
set -euo pipefail

REPO="${GN_RELEASE_REPO:-GoldensHQ/GoldenNugget-mobile}"
BUNDLE_ID="${GN_BUNDLE_ID:-com.awesomenull.goldennugget}"
ASSET_NAME="${GN_IPA_ASSET:-GoldenNuggetMobile.ipa}"
MAX_VERSIONS="${GN_ALTSOURCE_MAX_VERSIONS:-5}"
MIN_OS="${GN_MIN_OS:-26.0}"
TAG="${1:-}"
PAGES_REPO="${GN_PAGES_REPO:-GoldensHQ/goldenshq.github.io}"

need() { command -v "$1" >/dev/null || { echo "need $1" >&2; exit 1; }; }
need gh; need python3; need unzip

if [[ -z "$TAG" ]]; then
  TAG="$(gh release view --repo "$REPO" --json tagName -q .tagName)"
fi
echo "==> release $REPO@$TAG"

ASSET_API="$(gh api "repos/$REPO/releases/tags/$TAG" --jq ".assets[] | select(.name==\"$ASSET_NAME\") | .browser_download_url")"
ASSET_SIZE="$(gh api "repos/$REPO/releases/tags/$TAG" --jq ".assets[] | select(.name==\"$ASSET_NAME\") | .size")"
PUBLISHED="$(gh api "repos/$REPO/releases/tags/$TAG" --jq -r .published_at)"
BODY="$(gh api "repos/$REPO/releases/tags/$TAG" --jq -r '.body // empty')"
RELEASE_NAME="$(gh api "repos/$REPO/releases/tags/$TAG" --jq -r '.name // .tag_name')"

[[ -n "$ASSET_API" && "$ASSET_API" != "null" ]] || { echo "No $ASSET_NAME on $REPO@$TAG" >&2; exit 1; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
gh release download "$TAG" --repo "$REPO" --pattern "$ASSET_NAME" --dir "$TMP"
IPA="$TMP/$ASSET_NAME"
unzip -q "$IPA" -d "$TMP/ipa"
APP_PLIST="$(echo "$TMP"/ipa/Payload/*.app/Info.plist)"
eval "$(
  APP_PLIST="$APP_PLIST" python3 - <<'PY'
import os, plistlib
with open(os.environ["APP_PLIST"], "rb") as f:
    p = plistlib.load(f)
def sh(k, v):
    v = str(v).replace("'", "'\\''")
    print(f"{k}='{v}'")
sh("VERSION", p["CFBundleShortVersionString"])
sh("BUILD", p["CFBundleVersion"])
sh("IPA_BID", p["CFBundleIdentifier"])
min_os = p.get("MinimumOSVersion") or p.get("LSMinimumSystemVersion") or ""
sh("IPA_MIN_OS", min_os)
PY
)"
DATE="${PUBLISHED%%T*}"
[[ "$IPA_BID" == "$BUNDLE_ID" ]] || { echo "IPA bid $IPA_BID != $BUNDLE_ID" >&2; exit 1; }
[[ -n "$IPA_MIN_OS" ]] && MIN_OS="$IPA_MIN_OS"

DESC="$(
  VERSION="$VERSION" RELEASE_NAME="$RELEASE_NAME" TAG="$TAG" BODY="$BODY" python3 - <<'PY'
import os, re
body = os.environ.get("BODY") or ""
name = os.environ.get("RELEASE_NAME") or ""
tag = os.environ.get("TAG") or ""
version = os.environ.get("VERSION") or ""
lines = [ln.strip() for ln in body.replace("\r", "").split("\n")]
lines = [ln for ln in lines if ln and not ln.startswith("#")]
text = lines[0] if lines else (name or tag)
text = re.sub(r"\s+", " ", text).strip()
print((text[:280] if text else f"GoldenNugget Mobile {version}"))
PY
)"
SIZE="${ASSET_SIZE}"
[[ -z "$SIZE" || "$SIZE" == "null" ]] && SIZE="$(stat -f%z "$IPA" 2>/dev/null || stat -c%s "$IPA")"

echo "==> $VERSION ($BUILD) $DATE size=$SIZE minOS=$MIN_OS"
echo "    $ASSET_API"

# Clone pages and merge version into apps.json + altstore.json
PAGES_URL="https://github.com/${PAGES_REPO}.git"
[[ -n "${GH_TOKEN:-}" ]] && PAGES_URL="https://x-access-token:${GH_TOKEN}@github.com/${PAGES_REPO}.git"
git -c init.templateDir= clone --depth 1 "$PAGES_URL" "$TMP/pages"

VERSION="$VERSION" BUILD="$BUILD" DATE="$DATE" DESC="$DESC" ASSET_API="$ASSET_API" \
SIZE="$SIZE" BUNDLE_ID="$BUNDLE_ID" MAX_VERSIONS="$MAX_VERSIONS" MIN_OS="$MIN_OS" \
PAGES="$TMP/pages" python3 - <<'PY'
import json, os
from pathlib import Path
pages = Path(os.environ["PAGES"])
version, build = os.environ["VERSION"], str(os.environ["BUILD"])
new = {
    "version": version,
    "buildVersion": build,
    "date": os.environ["DATE"],
    "localizedDescription": os.environ["DESC"],
    "downloadURL": os.environ["ASSET_API"],
    "size": int(os.environ["SIZE"]),
    "minOSVersion": os.environ["MIN_OS"],
}
bundle = os.environ["BUNDLE_ID"]
max_v = int(os.environ["MAX_VERSIONS"])

def update(path: Path) -> None:
    data = json.loads(path.read_text())
    target = next((a for a in data["apps"] if a.get("bundleIdentifier") == bundle), None)
    if target is None:
        raise SystemExit(f"{path}: no app {bundle}")
    versions = [
        v for v in (target.get("versions") or [])
        if not (str(v.get("version")) == version and str(v.get("buildVersion")) == build)
    ]
    versions.insert(0, new)
    target["versions"] = versions[:max_v]
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    print(f"updated {path.name}")

for name in ("apps.json", "altstore.json"):
    p = pages / name
    if p.exists():
        update(p)
PY

cd "$TMP/pages"
git add apps.json altstore.json
if git diff --cached --quiet; then
  echo "Nothing to publish — already up to date."
  exit 0
fi
export GIT_AUTHOR_NAME="${GIT_AUTHOR_NAME:-kik4311}"
export GIT_AUTHOR_EMAIL="${GIT_AUTHOR_EMAIL:-310088924+kik4311@users.noreply.github.com}"
export GIT_COMMITTER_NAME="${GIT_COMMITTER_NAME:-$GIT_AUTHOR_NAME}"
export GIT_COMMITTER_EMAIL="${GIT_COMMITTER_EMAIL:-$GIT_AUTHOR_EMAIL}"
git commit -m "Sync GoldenNugget Mobile AltStore source to ${TAG}."
git push origin HEAD:main
echo "Published https://goldenshq.github.io/apps.json"
