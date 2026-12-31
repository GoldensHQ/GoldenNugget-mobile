#!/usr/bin/env bash
# Prepare the machine for building GoldenNuggetMobile with xbuild.
#
# Two things are set up:
#
#   1. LLVM's ld64.lld linker.  xbuild links the iOS app with the newest
#      ld64.lld it can find (XBUILD_LD64, then the Darwin SDK bundle's
#      toolset/bin/ld64.lld, then /usr/bin/ld64.lld).  This script builds
#      ld64.lld from LLVM and installs it into the SDK bundle's toolset, so
#      plain `xbuild build .` picks it up.
#
#   2. libplist for the iPhoneOS SDK.  A local checkout is used when present;
#      otherwise the upstream release tarball is downloaded and cached under
#      build/xbuild-prep/libplist-$LIBPLIST_TAG.  libplist is built for arm64
#      iOS and its headers and static archive are copied into the SDK:
#        $SDK/usr/include/plist/*
#        $SDK/usr/lib/libplist-2.0.a
#      So `-lplist-2.0` and <plist/plist.h> resolve with only `-isysroot $SDK`.
#
# Usage:
#   scripts/prepare-xbuild.sh                # build/install both
#   scripts/prepare-xbuild.sh --skip-llvm    # only libplist
#   scripts/prepare-xbuild.sh --skip-libplist
#   scripts/prepare-xbuild.sh --force-llvm     # rebuild ld64.lld even if stamped
#   scripts/prepare-xbuild.sh --force-libplist # re-download/rebuild libplist
#   scripts/prepare-xbuild.sh --check        # verify without building
#
# Environment overrides:
#   XBUILD_SDK           iPhoneOS SDK path
#   LLVM_TAG             LLVM tag to build (default: llvmorg-23.1.8)
#   LLVM_SRC, LLVM_BUILD source/build directories
#   LIBPLIST_SRC         libplist source tree (default: ../libplist if present,
#                        otherwise download upstream release into build/xbuild-prep)
#   LIBPLIST_TAG         upstream libplist release (default: 2.9.1)
#   LIBPLIST_URL         override the release tarball URL
#   IOS_DEPLOYMENT_TARGET (default: 26.0)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

PREP="$ROOT/build/xbuild-prep"
BACKUP="$ROOT/.backups/xbuild-prep"
LLVM_TAG="${LLVM_TAG:-llvmorg-23.1.8}"
LLVM_SRC="${LLVM_SRC:-$PREP/llvm-project}"
LLVM_BUILD="${LLVM_BUILD:-$PREP/llvm-build}"
LIBPLIST_TAG="${LIBPLIST_TAG:-2.9.1}"
LIBPLIST_URL="${LIBPLIST_URL:-https://github.com/libimobiledevice/libplist/releases/download/$LIBPLIST_TAG/libplist-$LIBPLIST_TAG.tar.bz2}"
# Prefer an explicit LIBPLIST_SRC, then the historical sibling checkout, then
# a cached/downloaded upstream release under build/xbuild-prep.
if [[ -n "${LIBPLIST_SRC:-}" ]]; then
  :
elif [[ -d "$ROOT/../libplist" ]]; then
  LIBPLIST_SRC="$ROOT/../libplist"
else
  LIBPLIST_SRC="$PREP/libplist-$LIBPLIST_TAG"
fi
LIBPLIST_MANAGED=0
[[ "$LIBPLIST_SRC" == "$PREP/libplist-$LIBPLIST_TAG" ]] && LIBPLIST_MANAGED=1
DEPLOYMENT_TARGET="${IOS_DEPLOYMENT_TARGET:-26.0}"
JOBS="$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)"

CHECK=0
SKIP_LLVM=0
SKIP_LIBPLIST=0
FORCE_LLVM=0
FORCE_LIBPLIST=0
for arg in "$@"; do
  case "$arg" in
    --check)          CHECK=1 ;;
    --skip-llvm)      SKIP_LLVM=1 ;;
    --skip-libplist)  SKIP_LIBPLIST=1 ;;
    --force-llvm)     FORCE_LLVM=1 ;;
    --force-libplist) FORCE_LIBPLIST=1 ;;
    *) echo "usage: $0 [--check] [--skip-llvm] [--skip-libplist] [--force-llvm] [--force-libplist]" >&2; exit 2 ;;
  esac
done

die() { echo "error: $*" >&2; exit 1; }
log() { echo "==> $*"; }

# ---------------------------------------------------------------------------
# Locate the iPhoneOS SDK (same order as xbuild: XBUILD_SDK, settings, bundle)
# ---------------------------------------------------------------------------

find_sdk() {
  local candidate=""
  if [[ -n "${XBUILD_SDK:-}" && -d "${XBUILD_SDK:-}" ]]; then
    echo "$XBUILD_SDK"; return 0
  fi
  if command -v xbuild >/dev/null 2>&1; then
    candidate="$(xbuild settings get sdk.ios 2>/dev/null || true)"
    [[ -d "$candidate" ]] && { echo "$candidate"; return 0; }
  fi
  for candidate in \
    "$HOME/.swiftpm/swift-sdks/darwin.artifactbundle/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk" \
    "$HOME/.local/share/xbuild/sdks/iPhoneOS.sdk"; do
    [[ -d "$candidate" ]] && { echo "$candidate"; return 0; }
  done
  if command -v xcrun >/dev/null 2>&1; then
    candidate="$(xcrun --sdk iphoneos --show-sdk-path 2>/dev/null || true)"
    [[ -d "$candidate" ]] && { echo "$candidate"; return 0; }
  fi
  return 1
}

SDK="$(find_sdk || true)"
[[ -n "$SDK" && -d "$SDK" ]] || die "no iPhoneOS SDK found (set XBUILD_SDK or run 'xbuild sdk install')"
SDK="$(cd "$SDK" && pwd -P)"
# The Darwin SDK bundle owns toolset/bin/ld64.lld (read by xbuild).
SDK_BUNDLE="${SDK%%/Developer/Platforms/*}"
[[ "$SDK_BUNDLE" != "$SDK" ]] || SDK_BUNDLE=""

echo "SDK:        $SDK"
echo "SDK bundle: ${SDK_BUNDLE:-(none)}"

# ---------------------------------------------------------------------------
# Tool lookup
# ---------------------------------------------------------------------------

find_llvm_tool() { # name
  local name="$1"
  if [[ -x "/usr/bin/$name" ]]; then echo "/usr/bin/$name"; return 0; fi
  if command -v "$name" >/dev/null 2>&1; then command -v "$name"; return 0; fi
  if command -v swift >/dev/null 2>&1; then
    local usr
    usr="$(swift -print-target-info 2>/dev/null |
      python3 -c 'import json,sys; p=json.load(sys.stdin)["paths"]["runtimeLibraryPaths"][0]; print(p.split("/lib/swift/")[0])' 2>/dev/null || true)"
    [[ -n "$usr" && -x "$usr/bin/$name" ]] && { echo "$usr/bin/$name"; return 0; }
  fi
  return 1
}

CLANG="$(command -v clang 2>/dev/null || true)"
[[ -n "$CLANG" ]] || CLANG="$(find_llvm_tool clang || true)"
[[ -n "$CLANG" ]] || die "no clang found"
LLVM_AR="$(find_llvm_tool llvm-ar || true)"
LLVM_RANLIB="$(find_llvm_tool llvm-ranlib || true)"
LLVM_NM="$(find_llvm_tool llvm-nm || command -v nm || true)"
[[ -n "$LLVM_AR" ]] || die "no llvm-ar/ar found"
[[ -n "$LLVM_RANLIB" ]] || die "no llvm-ranlib/ranlib found"

# ---------------------------------------------------------------------------
# 1. LLVM ld64.lld
# ---------------------------------------------------------------------------

ld64_installed_path() {
  if [[ -n "$SDK_BUNDLE" && -f "$SDK_BUNDLE/toolset/bin/orig/ld64.lld" ]]; then
    echo "$SDK_BUNDLE/toolset/bin/orig/ld64.lld"
  elif [[ -n "$SDK_BUNDLE" && -f "$SDK_BUNDLE/toolset/bin/ld64.lld" ]]; then
    echo "$SDK_BUNDLE/toolset/bin/ld64.lld"
  elif [[ -f "$HOME/.local/bin/ld64.lld" ]]; then
    echo "$HOME/.local/bin/ld64.lld"
  elif [[ -f "$HOME/.local/share/xbuild/bin/ld64.lld" ]]; then
    echo "$HOME/.local/share/xbuild/bin/ld64.lld"
  elif [[ -f "$PREP/bin/ld64.lld" ]]; then
    echo "$PREP/bin/ld64.lld"
  fi
}

ld64_version() {
  local bin="$1"
  "$bin" --version 2>/dev/null | head -1 || true
}

check_llvm() {
  local bin ver
  bin="$(ld64_installed_path)"
  [[ -n "$bin" && -x "$bin" ]] || { echo "  ✗ ld64.lld is not installed"; return 1; }
  ver="$(ld64_version "$bin")"
  [[ "$ver" == *LLD* ]] || { echo "  ✗ $bin is not a working ld64.lld ($ver)"; return 1; }
  echo "  ✓ ld64.lld: $bin ($ver)"
}

build_llvm() {
  local installed stamp dest built
  installed="$(ld64_installed_path)"
  stamp="$PREP/.ld64-$LLVM_TAG"
  if [[ $FORCE_LLVM -eq 0 && -f "$stamp" && -n "$installed" && -x "$installed" ]]; then
    log "ld64.lld $LLVM_TAG already built: $installed ($(ld64_version "$installed"))"
    return 0
  fi

  command -v git >/dev/null 2>&1 || die "git is required to fetch LLVM"
  command -v cmake >/dev/null 2>&1 || die "cmake is required to build LLVM"
  command -v ninja >/dev/null 2>&1 || die "ninja is required to build LLVM"
  mkdir -p "$PREP" "$PREP/bin" "$BACKUP"

  if [[ -n "${XBUILD_LD64:-}" && -x "${XBUILD_LD64:-}" ]]; then
    installed="${XBUILD_LD64}"
    if "$installed" --version 2>/dev/null | head -1 | grep -q LLD; then
      log "using XBUILD_LD64: $installed ($(ld64_version "$installed"))"
      touch "$stamp"
      return 0
    fi
  fi

  if [[ ! -d "$LLVM_SRC/.git" ]]; then
    log "cloning LLVM $LLVM_TAG (sparse: llvm, lld, libc, libunwind, cmake, third-party)"
    rm -rf "$LLVM_SRC"
    git clone --depth 1 --branch "$LLVM_TAG" --filter=blob:none --sparse \
      https://github.com/llvm/llvm-project.git "$LLVM_SRC"
    git -C "$LLVM_SRC" sparse-checkout set llvm lld libc libunwind cmake third-party
  else
    if [[ ! -d "$LLVM_SRC/libc" || ! -d "$LLVM_SRC/libunwind" || ! -d "$LLVM_SRC/third-party/siphash" ]]; then
      git -C "$LLVM_SRC" sparse-checkout add libc libunwind third-party
    fi
    if [[ ! -d "$LLVM_SRC/llvm" ]]; then
      log "llvm directory missing in existing checkout; re-materializing llvm and lld"
      git -C "$LLVM_SRC" sparse-checkout set llvm lld libc libunwind cmake third-party
    fi
    log "using existing LLVM source: $LLVM_SRC"
  fi

  log "configuring LLVM lld ($LLVM_TAG)"
  cmake -S "$LLVM_SRC/llvm" -B "$LLVM_BUILD" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DLLVM_ENABLE_PROJECTS=lld \
    -DLLVM_TARGETS_TO_BUILD=AArch64 \
    -DLLVM_INCLUDE_TESTS=OFF \
    -DLLVM_INCLUDE_EXAMPLES=OFF \
    -DLLVM_INCLUDE_BENCHMARKS=OFF \
    -DLLVM_INCLUDE_DOCS=OFF \
    -DLLVM_ENABLE_ASSERTIONS=OFF \
    -DLLVM_ENABLE_TERMINFO=OFF \
    -DLLVM_ENABLE_ZLIB=OFF \
    -DLLVM_ENABLE_ZSTD=OFF

  log "building ld64.lld with $JOBS jobs"
  cmake --build "$LLVM_BUILD" --target lld --parallel "$JOBS"

  built="$LLVM_BUILD/bin/ld64.lld"
  if [[ ! -e "$built" ]]; then
    built="$LLVM_BUILD/bin/lld"
  fi
  [[ -e "$built" ]] || die "LLVM build finished but no bin/ld64.lld or bin/lld under $LLVM_BUILD"
  # Resolve a symlink: the multicall binary picks the Mach-O driver from argv[0],
  # so the installed copy must be named ld64.lld.
  cp -L "$built" "$PREP/bin/ld64.lld"
  chmod +x "$PREP/bin/ld64.lld"
  "$PREP/bin/ld64.lld" --version >/dev/null 2>&1 || die "$PREP/bin/ld64.lld does not run"

  dest=""
  if [[ -n "$SDK_BUNDLE" && -d "$SDK_BUNDLE/toolset/bin/orig" ]]; then
    dest="$SDK_BUNDLE/toolset/bin/orig/ld64.lld"
  elif [[ -n "$SDK_BUNDLE" && -d "$SDK_BUNDLE/toolset/bin" ]]; then
    dest="$SDK_BUNDLE/toolset/bin/ld64.lld"
  fi
  if [[ -n "$dest" ]]; then
    if [[ -e "$dest" && ! -f "$BACKUP/ld64.lld" ]]; then
      mkdir -p "$BACKUP"
      cp -p "$dest" "$BACKUP/ld64.lld"
      echo "    previous ld64.lld backed up to $BACKUP/ld64.lld"
    fi
    rm -f "$dest"
    cp "$PREP/bin/ld64.lld" "$dest"
    chmod +x "$dest"
    installed="$dest"
    echo "    installed to $dest"
  else
    # No Darwin SDK bundle toolset: install into a user-local directory that
    # xbuild also searches, so plain `xbuild build .` picks it up.
    mkdir -p "$HOME/.local/bin"
    cp "$PREP/bin/ld64.lld" "$HOME/.local/bin/ld64.lld"
    chmod +x "$HOME/.local/bin/ld64.lld"
    installed="$HOME/.local/bin/ld64.lld"
    echo "    installed to $installed"
  fi

  touch "$stamp"
  log "ld64.lld ready: $(ld64_version "$installed")"
}

# ---------------------------------------------------------------------------
# 2. libplist for iOS, copied into the iPhoneOS SDK
# ---------------------------------------------------------------------------

check_libplist() {
  local ok=0
  if [[ -f "$SDK/usr/include/plist/plist.h" ]]; then
    echo "  ✓ SDK headers: $SDK/usr/include/plist/plist.h"
    if echo '#include <plist/plist.h>' |
         "$CLANG" -target "arm64-apple-ios$DEPLOYMENT_TARGET" -isysroot "$SDK" \
                  -x c -fsyntax-only - >/dev/null 2>&1; then
      echo "  ✓ plist/plist.h compiles against the SDK"
    else
      echo "  ✗ plist/plist.h does not compile against the SDK"; ok=1
    fi
  else
    echo "  ✗ SDK lacks $SDK/usr/include/plist/plist.h"; ok=1
  fi
  if [[ -f "$SDK/usr/lib/libplist-2.0.a" ]]; then
    echo "  ✓ SDK archive: $SDK/usr/lib/libplist-2.0.a"
  else
    echo "  ✗ SDK lacks $SDK/usr/lib/libplist-2.0.a"; ok=1
  fi
  return $ok
}

# Upstream release tarballs ship a generated ./configure, so no host
# autotools/autogen.sh is needed.  The extracted tree is cached under $PREP.
download_libplist() { # dest
  local dest="$1" tmp archive archive_name
  tmp="$dest.tmp"
  archive_name="${LIBPLIST_URL##*/}"
  [[ "$archive_name" == *tar* ]] || archive_name="libplist-$LIBPLIST_TAG.tar.bz2"
  archive="$PREP/$archive_name"
  mkdir -p "$PREP" "$tmp"
  log "downloading libplist $LIBPLIST_TAG from $LIBPLIST_URL"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --retry 3 --connect-timeout 15 -o "$archive" "$LIBPLIST_URL" ||
      die "failed to download libplist from $LIBPLIST_URL (set LIBPLIST_SRC to use a local checkout)"
  elif command -v wget >/dev/null 2>&1; then
    wget -q -O "$archive" "$LIBPLIST_URL" ||
      die "failed to download libplist from $LIBPLIST_URL (set LIBPLIST_SRC to use a local checkout)"
  else
    die "curl or wget is required to download libplist (set LIBPLIST_SRC to use a local checkout)"
  fi
  tar -xf "$archive" -C "$tmp" --strip-components=1 ||
    die "failed to extract $archive (set LIBPLIST_SRC or LIBPLIST_TAG)"
  [[ -f "$tmp/configure" && -f "$tmp/include/plist/plist.h" ]] ||
    die "downloaded libplist archive has no generated ./configure (set LIBPLIST_SRC or LIBPLIST_TAG)"
  rm -f "$archive"
  rm -rf "$dest"
  mv "$tmp" "$dest"
  log "libplist $LIBPLIST_TAG source ready: $dest"
}

ensure_libplist_src() {
  if [[ -f "$LIBPLIST_SRC/configure" && -f "$LIBPLIST_SRC/include/plist/plist.h" ]]; then
    if [[ $LIBPLIST_MANAGED -eq 0 || $FORCE_LIBPLIST -eq 0 ]]; then
      return 0
    fi
    log "forcing libplist $LIBPLIST_TAG re-download"
    rm -rf "$LIBPLIST_SRC"
  fi
  [[ $LIBPLIST_MANAGED -eq 1 ]] ||
    die "libplist source not found at $LIBPLIST_SRC (set LIBPLIST_SRC, or unset it to download upstream $LIBPLIST_TAG)"
  download_libplist "$LIBPLIST_SRC"
}

build_libplist() {
  local build prefix lib src src_copy
  ensure_libplist_src
  [[ -d "$LIBPLIST_SRC" ]] || die "libplist source not found at $LIBPLIST_SRC (set LIBPLIST_SRC)"
  [[ -f "$LIBPLIST_SRC/configure" ]] || die "libplist at $LIBPLIST_SRC has no ./configure (checkout a release or run autogen.sh)"
  [[ -f "$LIBPLIST_SRC/include/plist/plist.h" ]] || die "libplist at $LIBPLIST_SRC has no include/plist/plist.h"

  build="$PREP/libplist-build"
  prefix="$PREP/libplist-prefix"
  src_copy="$PREP/libplist-build-src"
  mkdir -p "$build"

  if [[ $FORCE_LIBPLIST -eq 1 ]]; then
    rm -f "$src_copy/.copied"
    rm -rf "$build"
    mkdir -p "$build"
  fi

  if [[ $LIBPLIST_MANAGED -eq 1 ]]; then
    # A downloaded release tarball is pristine; configure runs out of tree in $build.
    src="$LIBPLIST_SRC"
  else
    src="$src_copy"
    # Copy the source to a clean tree: autotools refuses an out-of-tree build
    # when the source directory itself is already configured (as the sibling
    # checkout may be), and keeping the user's checkout untouched avoids clashing
    # with an in-tree build there.
    if [[ ! -f "$src_copy/.copied" || "$LIBPLIST_SRC/configure.ac" -nt "$src_copy/.copied" ]]; then
      log "copying libplist source to $src_copy"
      rm -rf "$src_copy"
      mkdir -p "$src_copy"
      (cd "$LIBPLIST_SRC" && tar --exclude=.git --exclude=autom4te.cache -cf - .) |
        (cd "$src_copy" && tar -xf -)
      if [[ -f "$src_copy/Makefile" ]]; then
        (cd "$src_copy" && make distclean >/dev/null 2>&1 || true)
      fi
      touch "$src_copy/.copied"
      rm -rf "$build"
      mkdir -p "$build"
    fi
  fi

  log "building libplist for iOS (arm64, $DEPLOYMENT_TARGET) from $LIBPLIST_SRC"
  (
    cd "$build"
    export CC="$CLANG --target=arm64-apple-ios$DEPLOYMENT_TARGET -isysroot $SDK"
    export CXX="$(find_llvm_tool clang++ || echo "$CLANG") --target=arm64-apple-ios$DEPLOYMENT_TARGET -isysroot $SDK"
    export AR="$LLVM_AR"
    export RANLIB="$LLVM_RANLIB"
    export CFLAGS="${CFLAGS:-} -O2 -fPIC"
    export CXXFLAGS="${CXXFLAGS:-} -O2 -fPIC"
    local ld64
    ld64="$(ld64_installed_path || true)"
    if [[ -z "$ld64" && -x /usr/bin/ld64.lld ]]; then ld64=/usr/bin/ld64.lld; fi
    if [[ -n "$ld64" ]]; then
      export LDFLAGS="${LDFLAGS:-} -fuse-ld=$ld64 -Xlinker -arch -Xlinker arm64 -Xlinker -platform_version -Xlinker ios -Xlinker $DEPLOYMENT_TARGET -Xlinker $DEPLOYMENT_TARGET"
    fi
    if [[ ! -f Makefile ]]; then
      "$src/configure" \
        --host=aarch64-apple-darwin \
        --prefix="$prefix" \
        --disable-shared --enable-static \
        --disable-dependency-tracking \
        --without-cython \
        --without-tools --without-tests
    fi
    make -j "$JOBS"
  )

  lib="$build/src/.libs/libplist-2.0.a"
  [[ -f "$lib" ]] || die "libplist build produced no $lib"

  if [[ -d "$SDK_BUNDLE" || -d "$SDK" ]]; then
    local hdr_backup="$BACKUP/sdk-libplist"
    mkdir -p "$SDK/usr/include" "$SDK/usr/lib"
    # Keep the first copy of whatever the SDK shipped next to the backups.
    if [[ -d "$SDK/usr/include/plist" && ! -d "$hdr_backup/include-plist" ]]; then
      mkdir -p "$hdr_backup"
      cp -a "$SDK/usr/include/plist" "$hdr_backup/include-plist"
    fi
    if [[ -f "$SDK/usr/lib/libplist-2.0.a" && ! -f "$hdr_backup/libplist-2.0.a" ]]; then
      mkdir -p "$hdr_backup"
      cp -p "$SDK/usr/lib/libplist-2.0.a" "$hdr_backup/libplist-2.0.a"
    fi

    rm -rf "$SDK/usr/include/plist"
    cp -R "$src/include/plist" "$SDK/usr/include/plist"
    cp "$lib" "$SDK/usr/lib/libplist-2.0.a"
    log "installed libplist into SDK: $SDK/usr/include/plist and $SDK/usr/lib/libplist-2.0.a"
  fi
}

# ---------------------------------------------------------------------------
# Run
# ---------------------------------------------------------------------------

if [[ $CHECK -eq 1 ]]; then
  status=0
  echo "checking xbuild preparation:"
  check_llvm || status=1
  check_libplist || status=1
  if [[ $status -eq 0 ]]; then echo "xbuild preparation OK"; else echo "xbuild preparation incomplete"; fi
  exit $status
fi

if [[ $SKIP_LLVM -eq 0 ]]; then
  build_llvm
fi
if [[ $SKIP_LIBPLIST -eq 0 ]]; then
  build_libplist
fi

if [[ $SKIP_LLVM -eq 0 || $SKIP_LIBPLIST -eq 0 ]]; then
  echo
  echo "verifying:"
  [[ $SKIP_LLVM -eq 0 ]] && { check_llvm || die "ld64.lld verification failed"; }
  [[ $SKIP_LIBPLIST -eq 0 ]] && { check_libplist || die "libplist SDK installation verification failed"; }
fi

echo "done: xbuild preparation complete"
