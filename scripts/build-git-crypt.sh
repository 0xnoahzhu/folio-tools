#!/bin/bash
# Builds git-crypt for macOS with OpenSSL's libcrypto linked statically, so the
# binary needs nothing outside /usr/lib and /System. Folio downloads it on
# first launch when a ledger is encrypted and checks it against the sha256 its
# signed tools.lock.json pins.
#
#   scripts/build-git-crypt.sh <arm64|x64> <out-dir>
#
# Versions and source checksums come from versions.env.
set -euo pipefail

arch="$1"
out="$(mkdir -p "$2" && cd "$2" && pwd)"
here="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../versions.env
source "$here/versions.env"

case "$arch" in
  arm64) macho=arm64 ssl_target=darwin64-arm64-cc ;;
  x64) macho=x86_64 ssl_target=darwin64-x86_64-cc ;;
  *) echo "unknown arch: $arch" >&2; exit 2 ;;
esac
[ "$(uname -m)" = "$macho" ] || { echo "build $arch on a $macho runner" >&2; exit 2; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
jobs="$(sysctl -n hw.ncpu)"
export MACOSX_DEPLOYMENT_TARGET="$MACOS_MINIMUM"

fetch() { # url sha256 file
  curl -fsSL --retry 3 -o "$3" "$1"
  echo "$2  $3" | shasum -a 256 -c -
}

cd "$work"
fetch "$OPENSSL_URL" "$OPENSSL_SHA256" openssl.tar.gz
fetch "$GIT_CRYPT_URL" "$GIT_CRYPT_SHA256" git-crypt.tar.gz
tar -xzf openssl.tar.gz
tar -xzf git-crypt.tar.gz

ssl_prefix="$work/openssl-install"
(
  cd "openssl-$OPENSSL_VERSION"
  perl ./Configure "$ssl_target" no-shared no-tests no-docs no-module \
    --prefix="$ssl_prefix" --libdir=lib --openssldir=/var/empty \
    -mmacosx-version-min="$MACOS_MINIMUM"
  make -j"$jobs" build_libs
  make install_dev
)

(
  cd "git-crypt-$GIT_CRYPT_VERSION"
  make -j"$jobs" CXX=clang++ \
    CXXFLAGS="-arch $macho -mmacosx-version-min=$MACOS_MINIMUM -O2 -std=c++11 -Wall -Wno-deprecated-declarations -I$ssl_prefix/include" \
    LDFLAGS="$ssl_prefix/lib/libcrypto.a" \
    ENABLE_MAN=no
)

pkg="$work/pkg"
mkdir -p "$pkg/bin" "$pkg/share/licenses/git-crypt" "$pkg/share/licenses/openssl"
cp "git-crypt-$GIT_CRYPT_VERSION/git-crypt" "$pkg/bin/git-crypt"
chmod 755 "$pkg/bin/git-crypt"
strip -x "$pkg/bin/git-crypt"
codesign --force --sign - "$pkg/bin/git-crypt"
cp "git-crypt-$GIT_CRYPT_VERSION/COPYING" "$pkg/share/licenses/git-crypt/COPYING"
cp "openssl-$OPENSSL_VERSION/LICENSE.txt" "$pkg/share/licenses/openssl/LICENSE.txt"
cat > "$pkg/share/licenses/README" <<NOTE
git-crypt $GIT_CRYPT_VERSION (GPL-3.0-or-later), built from $GIT_CRYPT_URL
with OpenSSL $OPENSSL_VERSION (Apache-2.0) linked statically, from $OPENSSL_URL.
The build script is https://github.com/0xnoahzhu/folio-tools.
NOTE

# Checks: the right architecture, nothing linked outside the system, runs.
lipo -archs "$pkg/bin/git-crypt" | grep -qx "$macho"
foreign="$(otool -L "$pkg/bin/git-crypt" | tail -n +2 | awk '{print $1}' | grep -vE '^/(usr/lib|System)/' || true)"
[ -z "$foreign" ] || { echo "links outside the system: $foreign" >&2; exit 1; }
codesign --verify --strict "$pkg/bin/git-crypt"
"$pkg/bin/git-crypt" --version 2>&1 | grep -q "git-crypt $GIT_CRYPT_VERSION"

name="git-crypt-$GIT_CRYPT_VERSION-macos-$arch.tar.gz"
# Fixed owner, order and times, so the same build gives the same archive.
find "$pkg" -exec touch -h -t 202001010000 {} +
COPYFILE_DISABLE=1 tar --no-mac-metadata --no-xattrs --uid 0 --gid 0 --uname root --gname wheel -czf "$out/$name" -C "$pkg" bin share
shasum -a 256 "$out/$name"
