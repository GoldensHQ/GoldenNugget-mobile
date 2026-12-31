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
# Dependencies: clone (shallow) and build everything for iOS
# ---------------------------------------------------------------------------

DEPS="$ROOT/build/xbuild-deps"
mkdir -p "$DEPS"

cclone() { # url dir
  if [[ ! -d "$2/.git" ]]; then
    rm -rf "$2"
    git clone --depth 1 "$1" "$2"
  fi
}

LD64=""
for c in "/home/awesomenull/xcode27.3/Xcode.app/Contents/toolset/bin/ld64.lld" \
         "$HOME/.swiftpm/swift-sdks/darwin.artifactbundle/toolset/bin/ld64.lld" \
         "$HOME/.local/bin/ld64.lld" \
         "$HOME/.local/share/xbuild/bin/ld64.lld" \
         "$ROOT/build/xbuild-prep/bin/ld64.lld" \
         "/usr/local/bin/ld64.lld" \
         "/usr/bin/ld64.lld"; do
  [[ -x "$c" ]] && { LD64="$c"; break; }
done
[[ -n "$LD64" ]] || die "ld64.lld not found"

# OpenSSL
if [[ ! -f "$DEPS/openssl/lib/libssl.a" ]]; then
  log "cloning OpenSSL"
  cclone https://github.com/openssl/openssl.git "$DEPS/openssl-src"
  log "building OpenSSL for iOS"
  (
    cd "$DEPS/openssl-src"
    ./Configure ios64-cross no-shared no-tests --prefix="$DEPS/openssl" >/dev/null 2>&1 || true
    make clean >/dev/null 2>&1 || true
    make CC="clang --target=arm64-apple-ios$DEPLOYMENT_TARGET -isysroot $SDK" \
         CNF_CFLAGS="-fno-common" \
         CFLAGS="-O2 -fPIC -I. -Iinclude" \
         build_libs -j"$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)" >/dev/null 2>&1
    make install_dev >/dev/null 2>&1
  )
  [[ -f "$DEPS/openssl/lib/libssl.a" ]] || die "OpenSSL build failed"
fi

# curl
if [[ ! -f "$DEPS/curl/lib/libcurl.a" ]]; then
  log "cloning curl"
  cclone https://github.com/curl/curl.git "$DEPS/curl-src"
  log "building curl for iOS"
  OSSL="$DEPS/openssl"
  rm -rf "$DEPS/curl-src/build"
  cmake -S "$DEPS/curl-src" -B "$DEPS/curl-src/build" \
    -DCMAKE_SYSTEM_NAME=Darwin -DCMAKE_SYSTEM_PROCESSOR=arm64 \
    -DCMAKE_C_COMPILER=clang \
    -DCMAKE_C_COMPILER_TARGET="arm64-apple-ios$DEPLOYMENT_TARGET" \
    -DCMAKE_SYSROOT="$SDK" \
    -DCMAKE_INSTALL_PREFIX="$DEPS/curl" \
    -DBUILD_SHARED_LIBS=OFF \
    -DCURL_USE_OPENSSL=ON -DOPENSSL_ROOT_DIR="$OSSL" \
    -DCMAKE_C_FLAGS="-I$OSSL/include" \
    -DCMAKE_EXE_LINKER_FLAGS="-fuse-ld=$LD64 -Xlinker -arch -Xlinker arm64 -Xlinker -platform_version -Xlinker ios -Xlinker $DEPLOYMENT_TARGET -Xlinker $DEPLOYMENT_TARGET" \
    -DCURL_ZLIB=OFF -DCURL_ZSTD=OFF -DCURL_USE_LIBPSL=OFF -DCURL_USE_LIBSSH2=OFF \
    -DUSE_NGHTTP2=OFF -DCURL_BROTLI=OFF -DUSE_LIBIDN2=OFF \
    -DCURL_DISABLE_LDAP=ON -DCURL_DISABLE_TELNET=ON -DCURL_DISABLE_DICT=ON \
    -DCURL_DISABLE_TFTP=ON -DCURL_DISABLE_RTSP=ON -DCURL_DISABLE_POP3=ON \
    -DCURL_DISABLE_IMAP=ON -DCURL_DISABLE_SMTP=ON -DCURL_DISABLE_GOPHER=ON \
    -DCURL_DISABLE_MQTT=ON >/dev/null 2>&1
  sed -i 's/ -I\/usr\/include//g' "$DEPS/curl-src/build/lib/CMakeFiles/libcurl_static.dir/flags.make" 2>/dev/null || true
  cmake --build "$DEPS/curl-src/build" --target install >/dev/null 2>&1
  [[ -f "$DEPS/curl/lib/libcurl.a" ]] || die "curl build failed"
fi

# libimobiledevice-glue
if [[ ! -f "$DEPS/glue/lib/libimobiledevice-glue-1.0.a" ]]; then
  log "cloning libimobiledevice-glue"
  cclone https://github.com/libimobiledevice/libimobiledevice-glue.git "$DEPS/libimobiledevice-glue"
  log "building libimobiledevice-glue for iOS"
  mkdir -p "$DEPS/glue/lib"
  objs=()
  for f in "$DEPS/libimobiledevice-glue"/src/*.c; do
    o="$DEPS/glue/$(basename "$f" .c).o"
    clang --target="arm64-apple-ios$DEPLOYMENT_TARGET" -isysroot "$SDK" \
      -I "$DEPS/libimobiledevice-glue/include" -I "$SDK/usr/include" \
      -DHAVE_GETIFADDRS=1 -DHAVE_NET_IF_DL_H=1 -D__APPLE__=1 \
      -DPACKAGE_VERSION='"1.0.0"' \
      -c "$f" -o "$o" >/dev/null 2>&1 || die "glue compile failed: $f"
    objs+=("$o")
  done
  llvm-ar crs "$DEPS/glue/lib/libimobiledevice-glue-1.0.a" "${objs[@]}"
  [[ -f "$DEPS/glue/lib/libimobiledevice-glue-1.0.a" ]] || die "glue archive failed"
fi

# libusbmuxd
if [[ ! -f "$DEPS/usbmuxd/lib/libusbmuxd-2.0.a" ]]; then
  log "cloning libusbmuxd"
  cclone https://github.com/libimobiledevice/libusbmuxd.git "$DEPS/libusbmuxd"
  log "building libusbmuxd for iOS"
  mkdir -p "$DEPS/usbmuxd/lib"
  clang --target="arm64-apple-ios$DEPLOYMENT_TARGET" -isysroot "$SDK" \
    -I "$DEPS/libusbmuxd/include" -I "$DEPS/libimobiledevice-glue/include" \
    -I "$SDK/usr/include" \
    -DHAVE_STPNCPY=1 -DPACKAGE_VERSION='"2.0.2"' \
    -c "$DEPS/libusbmuxd/src/libusbmuxd.c" \
    -o "$DEPS/usbmuxd/libusbmuxd.o" >/dev/null 2>&1 || die "usbmuxd compile failed"
  llvm-ar crs "$DEPS/usbmuxd/lib/libusbmuxd-2.0.a" "$DEPS/usbmuxd/libusbmuxd.o"
  [[ -f "$DEPS/usbmuxd/lib/libusbmuxd-2.0.a" ]] || die "usbmuxd archive failed"
fi

# Point header search at the freshly built dependencies.
LIBPLIST_INCLUDE="${LIBPLIST_INCLUDE:-$SDK/usr/include}"
GLUE_INCLUDE="$DEPS/libimobiledevice-glue/include"
USBMUXD_INCLUDE="$DEPS/libusbmuxd/include"
OPENSSL_INCLUDE="$DEPS/openssl/include"
CURL_INCLUDE="$DEPS/curl/include"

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
  "$SID_SRC/../libimobiledevice-glue/include" \
  "$ROOT/Vendor/libimobiledevice.xcframework/ios-arm64/Headers"
USBMUXD_INCLUDE="${USBMUXD_INCLUDE:-}"
first_dir USBMUXD_INCLUDE "libusbmuxd headers" "usbmuxd.h" \
  "$SID_SRC/../libusbmuxd/include" "$SID_SRC/../libusbmuxd/inc" \
  "$ROOT/Vendor/libimobiledevice.xcframework/ios-arm64/Headers"
OPENSSL_INCLUDE="${OPENSSL_INCLUDE:-}"
first_dir OPENSSL_INCLUDE "OpenSSL headers" "openssl/ssl.h" \
  "$SID_SRC/../openssl/include" "$ROOT/build/xbuild-prep/openssl/include" \
  "$SDK/usr/include" "/tmp/openssl-ios/include" "/tmp/openssl_inc" \
  "/usr/include"
CURL_INCLUDE="${CURL_INCLUDE:-}"
first_dir CURL_INCLUDE "curl headers" "curl/curl.h" \
  "$SID_SRC/../curl/include" "$ROOT/build/xbuild-prep/curl/include" \
  "/tmp/curl_inc" "/usr/include" "/usr/include/x86_64-linux-gnu"

# Host include directories such as /usr/include also contain libc headers that
# must not shadow the iPhoneOS SDK's own headers.  Re-root openssl/curl under a
# private directory that exposes only those subdirectories.
if [[ -f "$OPENSSL_INCLUDE/openssl/ssl.h" ]]; then
  mkdir -p "$WORK/openssl-include/openssl"
  rm -rf "$WORK/openssl-include/openssl"
  mkdir -p "$WORK/openssl-include/openssl"
  cp -a "$OPENSSL_INCLUDE/openssl/." "$WORK/openssl-include/openssl/"
  if [[ -d /usr/include/x86_64-linux-gnu/openssl ]]; then
    cp -a /usr/include/x86_64-linux-gnu/openssl/. "$WORK/openssl-include/openssl/"
  fi
  OPENSSL_INCLUDE="$WORK/openssl-include"
fi
if [[ -f "$CURL_INCLUDE/curl/curl.h" ]]; then
  mkdir -p "$WORK/curl-include"
  rm -rf "$WORK/curl-include/curl"
  ln -sfn "$CURL_INCLUDE/curl" "$WORK/curl-include/curl"
  CURL_INCLUDE="$WORK/curl-include"
fi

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
exec "$REAL_CLANG" -m64 "\${args[@]}"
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
  CONFIG_INCLUDE="$WORK/config"
  mkdir -p "$CONFIG_INCLUDE"
  python3 - "$SID_SRC/config.h" "$CONFIG_INCLUDE/config.h" <<'PY'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
s = open(src).read()
s = s.replace('#define SID_KEYRING_BACKEND "libsecret"', '#define SID_KEYRING_BACKEND "keychain"')
s = s.replace('#define SID_KEYRING_LIBSECRET 1', '/* #undef SID_KEYRING_LIBSECRET */')
s = s.replace('/* #undef SID_KEYRING_KEYCHAIN */', '#define SID_KEYRING_KEYCHAIN 1')
open(dst, 'w').write(s)
PY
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
  # Copy dependency archives so the Swift package can resolve them.
  cp "$DEPS/openssl/lib/libcrypto.a" "$SID_SRC/src/.libs/libcrypto.a" 2>/dev/null || true
  cp "$DEPS/openssl/lib/libssl.a" "$SID_SRC/src/.libs/libssl.a" 2>/dev/null || true
  cp "$DEPS/curl/lib/libcurl.a" "$SID_SRC/src/.libs/libcurl.a" 2>/dev/null || true
  cp "$DEPS/glue/lib/libimobiledevice-glue-1.0.a" "$SID_SRC/src/.libs/libimobiledevice-glue-1.0.a" 2>/dev/null || true
  cp "$DEPS/usbmuxd/lib/libusbmuxd-2.0.a" "$SID_SRC/src/.libs/libusbmuxd-2.0.a" 2>/dev/null || true
  cp "$SDK/usr/lib/libplist-2.0.a" "$SID_SRC/src/.libs/libplist-2.0.a" 2>/dev/null || true
  log "installed $DEST"
else
  echo "not installed; archive left at $BUILT"
fi
