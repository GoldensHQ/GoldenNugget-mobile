#!/usr/bin/env bash
# Compile the simpleidevice C library for iOS with xbuild.
#
# xbuild builds XcodeGen-style YAML projects and Xcode projects, not autotools
# trees, so this script writes a small xbuild project around the simpleidevice
# sources and runs `xbuild build` on it.  The product is the static archive
#   libimobiledevice-1.0.a
# which is copied to the sibling simpleidevice tree at
#   <simpleidevice>/src/.libs/libimobiledevice-1.0.a
# where simpleidevice/swift/Package.swift looks for it.
#
# Two shims work around Linux-host gaps in xbuild's native compiler path:
#   * xbuild passes -fmodules to clang; simpleidevice's backup2.c defines
#     `struct entry`, which conflicts with the module-imported <search.h>.
#     A clang wrapper drops -fmodules.
#   * xbuild archives static libraries through `swiftc -emit-library -static`,
#     which invokes Apple `libtool -static`; on Linux GNU libtool rejects it.
#     A libtool wrapper turns that call into `llvm-ar crs`.
#
# Prerequisites: run scripts/prepare-xbuild.sh first so the iPhoneOS SDK has
# libplist attached.
#
# Usage:
#   scripts/build-simpleidevice-xbuild.sh            # release build + install
#   scripts/build-simpleidevice-xbuild.sh --clean    # remove xbuild intermediates first
#   scripts/build-simpleidevice-xbuild.sh --debug    # debug configuration
#   scripts/build-simpleidevice-xbuild.sh --no-install
#
# Environment overrides:
#   SIMPLEIDEVICE_SRC    simpleidevice source tree (default: Vendor/simpleidevice)
#   XBUILD_SDK           iPhoneOS SDK path
#   OPENSSL_INCLUDE      directory containing openssl/ssl.h
#   CURL_INCLUDE         directory containing curl/curl.h
#   GLUE_INCLUDE         libimobiledevice-glue header directory
#   USBMUXD_INCLUDE      libusbmuxd header directory
#   LIBPLIST_INCLUDE     libplist header directory (default: SDK usr/include)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SID_SRC="${SIMPLEIDEVICE_SRC:-$ROOT/Vendor/simpleidevice}"
WORK="$ROOT/build/xbuild-simpleidevice"
TOOLCHAIN="$WORK/toolchain"
PROJECT_DIR="$WORK/project"
DERIVED="$PROJECT_DIR/build/xbuild-derived"

CONFIG="Release"
CLEAN=0
INSTALL=1
for arg in "$@"; do
  case "$arg" in
    --clean)      CLEAN=1 ;;
    --debug)      CONFIG="Debug" ;;
    --no-install) INSTALL=0 ;;
    *) echo "usage: $0 [--clean] [--debug] [--no-install]" >&2; exit 2 ;;
  esac
done

die() { echo "error: $*" >&2; exit 1; }
log() { echo "==> $*"; }

[[ -d "$SID_SRC/src" ]] || die "simpleidevice source not found at $SID_SRC (set SIMPLEIDEVICE_SRC)"
command -v xbuild >/dev/null 2>&1 || die "xbuild is not on PATH"

DEPLOYMENT_TARGET="$(sed -n 's/.*\.iOS("\([0-9.]*\)").*/\1/p' "$ROOT/Package.swift" | head -1)"
DEPLOYMENT_TARGET="${DEPLOYMENT_TARGET:-26.0}"

# ---------------------------------------------------------------------------
# SDK
# ---------------------------------------------------------------------------

find_sdk() {
  local candidate=""
  if [[ -n "${XBUILD_SDK:-}" && -d "${XBUILD_SDK:-}" ]]; then
    echo "$XBUILD_SDK"; return 0
  fi
  candidate="$(xbuild settings get sdk.ios 2>/dev/null || true)"
  [[ -d "$candidate" ]] && { echo "$candidate"; return 0; }
  for candidate in \
    "$HOME/.swiftpm/swift-sdks/darwin.artifactbundle/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk" \
    "$HOME/.local/share/xbuild/sdks/iPhoneOS.sdk"; do
    [[ -d "$candidate" ]] && { echo "$candidate"; return 0; }
  done
  return 1
}
SDK="$(find_sdk || true)"
[[ -n "$SDK" && -d "$SDK" ]] || die "no iPhoneOS SDK found (set XBUILD_SDK or run 'xbuild sdk install')"
SDK="$(cd "$SDK" && pwd -P)"
if [[ -L "$SDK" ]]; then SDK="$(readlink -f "$SDK")"; fi
echo "SDK:        $SDK"

# ---------------------------------------------------------------------------
# Headers
# ---------------------------------------------------------------------------

first_dir() { # var description probe-file dir...
  local var="$1" desc="$2" probe="$3"; shift 3
  local current="${!var:-}" dir
  if [[ -n "$current" && -f "$current/$probe" ]]; then return 0; fi
  for dir in "$@"; do
    if [[ -n "$dir" && -f "$dir/$probe" ]]; then
      printf -v "$var" '%s' "$dir"
      return 0
    fi
  done
  die "$desc not found (looked for $probe in: ${*:-no candidate}; set the matching *_INCLUDE variable)"
}

LIBPLIST_INCLUDE="${LIBPLIST_INCLUDE:-}"
first_dir LIBPLIST_INCLUDE "libplist headers" "plist/plist.h" \
  "$SDK/usr/include" "$SID_SRC/../libplist/include"
GLUE_INCLUDE="${GLUE_INCLUDE:-}"
first_dir GLUE_INCLUDE "libimobiledevice-glue headers" "libimobiledevice-glue/glue.h" \
  "$SID_SRC/../libimobiledevice-glue/include"
USBMUXD_INCLUDE="${USBMUXD_INCLUDE:-}"
first_dir USBMUXD_INCLUDE "libusbmuxd headers" "usbmuxd.h" \
  "$SID_SRC/../libusbmuxd/include" "$SID_SRC/../libusbmuxd/inc"
OPENSSL_INCLUDE="${OPENSSL_INCLUDE:-}"
first_dir OPENSSL_INCLUDE "OpenSSL headers" "openssl/ssl.h" \
  "$SID_SRC/../openssl/include" "$ROOT/build/xbuild-prep/openssl/include" \
  "$SDK/usr/include" "/tmp/openssl-ios/include" "/tmp/openssl_inc"
CURL_INCLUDE="${CURL_INCLUDE:-}"
first_dir CURL_INCLUDE "curl headers" "curl/curl.h" \
  "$SID_SRC/../curl/include" "$ROOT/build/xbuild-prep/curl/include" \
  "/tmp/curl_inc" "/usr/include"

echo "libplist:   $LIBPLIST_INCLUDE"
echo "openssl:    $OPENSSL_INCLUDE"
echo "curl:       $CURL_INCLUDE"

# ---------------------------------------------------------------------------
# toolchain shims (clang: drop -fmodules, libtool: create archive with llvm-ar)
# ---------------------------------------------------------------------------

if [[ $CLEAN -eq 1 ]]; then
  log "cleaning $DERIVED"
  rm -rf "$DERIVED"
fi
mkdir -p "$TOOLCHAIN" "$PROJECT_DIR"

REAL_CLANG="${CLANG:-$(command -v clang || true)}"
[[ -n "$REAL_CLANG" ]] || die "no clang on PATH"
REAL_CLANG="$(cd "$(dirname "$REAL_CLANG")" && pwd)/$(basename "$REAL_CLANG")"

REAL_AR=""
for candidate in /usr/bin/llvm-ar /usr/bin/ar "$(command -v llvm-ar 2>/dev/null || true)" "$(command -v ar 2>/dev/null || true)"; do
  if [[ -n "$candidate" && -x "$candidate" ]]; then REAL_AR="$candidate"; break; fi
done
[[ -n "$REAL_AR" ]] || die "no llvm-ar/ar found"

cat > "$TOOLCHAIN/clang" <<EOF
#!/usr/bin/env bash
args=()
for a in "\$@"; do
  [[ "\$a" == "-fmodules" ]] && continue
  args+=("\$a")
done
exec "$REAL_CLANG" "\${args[@]}"
EOF
chmod +x "$TOOLCHAIN/clang"

cat > "$TOOLCHAIN/libtool" <<EOF
#!/usr/bin/env bash
# Apple libtool shim for swiftc -emit-library -static on Linux.
out=""
inputs=()
while [ \$# -gt 0 ]; do
  case "\$1" in
    -o) out="\$2"; shift 2 ;;
    -static|-no_warning_for_no_symbols) shift ;;
    -*) shift ;;
    *) inputs+=("\$1"); shift ;;
  esac
done
[[ -n "\$out" ]] || { echo "libtool shim: no -o argument" >&2; exit 2; }
rm -f "\$out"
exec "$REAL_AR" crs "\$out" "\${inputs[@]}"
EOF
chmod +x "$TOOLCHAIN/libtool"

# ---------------------------------------------------------------------------
# config.h: use simpleidevice's configured header, or write an iOS fallback
# ---------------------------------------------------------------------------

if [[ -f "$SID_SRC/config.h" ]]; then
  CONFIG_INCLUDE="$SID_SRC"
else
  CONFIG_INCLUDE="$WORK/config"
  mkdir -p "$CONFIG_INCLUDE"
  cat > "$CONFIG_INCLUDE/config.h" <<'EOF'
#define HAVE_ASPRINTF 1
#define HAVE_DIRENT_D_TYPE 1
#define HAVE_DLFCN_H 1
#define HAVE_GETIFADDRS 1
#define HAVE_GETTIMEOFDAY 1
#define HAVE_INTTYPES_H 1
#define HAVE_LOCALTIME_R 1
#define HAVE_OPENSSL 1
#define HAVE_PLIST_JSON 1
#define HAVE_PLIST_UNIX_DATE 1
#define HAVE_STDINT_H 1
#define HAVE_STDIO_H 1
#define HAVE_STDLIB_H 1
#define HAVE_STPCPY 1
#define HAVE_STRCASECMP 1
#define HAVE_STRDUP 1
#define HAVE_STRERROR 1
#define HAVE_STRINGS_H 1
#define HAVE_STRING_H 1
#define HAVE_STRNDUP 1
#define HAVE_SYS_STAT_H 1
#define HAVE_SYS_TIME_H 1
#define HAVE_SYS_TYPES_H 1
#define HAVE_UNISTD_H 1
#define HAVE_VASPRINTF 1
#define HAVE_WIRELESS_PAIRING 1
#define PACKAGE "libimobiledevice"
#define PACKAGE_VERSION "1.4.0"
#define VERSION "1.4.0"
#define SID_KEYRING_BACKEND "keychain"
#define SID_KEYRING_KEYCHAIN 1
#define SIMPLEIDEVICE_GIT_COMMIT "unknown"
#define STDC_HEADERS 1
#define STRIP_DEBUG_CODE 1
#define __BIG_ENDIAN 4321
#define __BYTE_ORDER 1234
#define __LITTLE_ENDIAN 1234
EOF
fi

# ---------------------------------------------------------------------------
# Generate the xbuild project
# ---------------------------------------------------------------------------

SPEC="$PROJECT_DIR/xbuild.yml"
python3 - "$SID_SRC" "$SPEC" "$DEPLOYMENT_TARGET" "$CONFIG_INCLUDE" \
  "$LIBPLIST_INCLUDE" "$GLUE_INCLUDE" "$USBMUXD_INCLUDE" \
  "$OPENSSL_INCLUDE" "$CURL_INCLUDE" <<'PY'
import sys
from pathlib import Path

(sid, spec, target, config_inc, plist_inc, glue_inc, usbmuxd_inc,
 openssl_inc, curl_inc) = sys.argv[1:10]
sid = Path(sid)
dirs = ["src", "common", "3rd_party/ed25519", "3rd_party/libsrp6a-sha512", "3rd_party/zsign/src"]
skip = {"iowin32.c", "zsign.cpp"}  # Windows-only minizip file; zsign CLI main
suffixes = {".c", ".cpp", ".cc", ".cxx", ".m", ".mm", ".s", ".S"}
sources = []
for d in dirs:
    for f in sorted((sid / d).rglob("*")):
        if f.is_file() and f.suffix in suffixes and f.name not in skip:
            sources.append(str(f))

def q(value):
    return '"' + str(value).replace('\\', '\\\\').replace('"', '\\"') + '"'

headers = [
    config_inc,
    str(sid / "include"),
    str(sid),
    str(sid / "3rd_party/libsrp6a-sha512"),
    str(sid / "3rd_party/ed25519"),
    str(sid / "3rd_party/zsign/src"),
    str(sid / "3rd_party/zsign/src/common"),
    str(sid / "3rd_party/zsign/src/third-party/zlib"),
    str(sid / "3rd_party/zsign/src/third-party/minizip"),
    plist_inc, glue_inc, usbmuxd_inc, openssl_inc, curl_inc,
]
defines = ["HAVE_CONFIG_H", "OPENSSL=1", "ZSIGN_VERSION=1.1.3", "SIMPLEIDEVICE_STATIC"]

lines = [
    "# Generated by scripts/build-simpleidevice-xbuild.sh -- do not edit.",
    "xbuild_version: 1",
    "name: simpleidevice",
    "options:",
    "  deploymentTarget:",
    f"    iOS: {q(target)}",
    "settings:",
    "  base:",
    '    SWIFT_VERSION: "5.0"',
    f"    IPHONEOS_DEPLOYMENT_TARGET: {q(target)}",
    "targets:",
    "  imobiledevice-1.0:",
    "    type: static-library",
    "    platform: iOS",
    "    sources:",
]
lines += [f"      - {q(str(f))}" for f in sources]
lines += [
    "    settings:",
    "      base:",
    "        PRODUCT_NAME: imobiledevice-1.0",
    "        HEADER_SEARCH_PATHS:",
]
lines += [f"          - {q(h)}" for h in headers]
lines += ["        GCC_PREPROCESSOR_DEFINITIONS:"]
lines += [f"          - {q(d)}" for d in defines]
lines += [
    "        OTHER_LDFLAGS:",
    '          - "-lplist-2.0"',
]
Path(spec).write_text("\n".join(lines) + "\n")
print(f"generated {spec}: {len(sources)} sources")
PY

# ---------------------------------------------------------------------------
# Build with xbuild
# ---------------------------------------------------------------------------

log "building simpleidevice ($CONFIG) with xbuild"
mkdir -p "$DERIVED"
BUILD_ARGS=(build "$PROJECT_DIR" --derived-data "$DERIVED")
if [[ "$CONFIG" == "Release" ]]; then
  BUILD_ARGS+=(--release)
fi
PATH="$TOOLCHAIN:$PATH" XBUILD_TOOLCHAIN="$TOOLCHAIN" \
  xbuild "${BUILD_ARGS[@]}"

BUILT="$DERIVED/Build/Products/$CONFIG-iphoneos/libimobiledevice-1.0.a"
[[ -f "$BUILT" ]] || die "xbuild finished but produced no $BUILT"
log "built $BUILT ($(du -h "$BUILT" | cut -f1))"

NM="$(command -v llvm-nm || command -v nm || true)"
if [[ -n "$NM" ]]; then
  # nm exits non-zero on archives with duplicate symbols; keep its output only.
  symbols="$("$NM" -g --defined-only "$BUILT" 2>/dev/null || true)"
  if [[ "$symbols" != *" _sid_"* ]]; then
    echo "warning: archive has no _sid_* symbols; is this the simpleidevice fork?" >&2
  fi
fi

if [[ $INSTALL -eq 1 ]]; then
  DEST="$SID_SRC/src/.libs/libimobiledevice-1.0.a"
  mkdir -p "$(dirname "$DEST")"
  cp "$BUILT" "$DEST"
  log "installed $DEST"
else
  echo "not installed; archive left at $BUILT"
fi
