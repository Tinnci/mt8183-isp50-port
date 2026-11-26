#!/usr/bin/env bash
set -euo pipefail

# Build linux-postmarketos-mediatek-mt81 APK locally on macOS Apple Silicon
# using Apple's `container` CLI (without extracting Linux kernel sources onto
# the case-insensitive macOS APFS volume).
#
# Usage:
#   ./scripts/build-apk-container.sh [--sign-on <ssh-host>]
#
# Optional environment variables:
#   ALPINE_MIRROR  Override https://dl-cdn.alpinelinux.org/alpine inside the container
#   KERNEL_MIRROR  Override https://cdn.kernel.org/pub/linux/kernel in /work/pkg/APKBUILD

SIGN_HOST=""
ALPINE_MIRROR="${ALPINE_MIRROR:-}"
ALPINE_MIRROR="${ALPINE_MIRROR%/}"
KERNEL_MIRROR="${KERNEL_MIRROR:-}"
KERNEL_MIRROR="${KERNEL_MIRROR%/}"
while [ "$#" -gt 0 ]; do
	case "$1" in
		--sign-on)
			SIGN_HOST="${2:?missing ssh host for --sign-on}"
			shift 2
			;;
		*)
			echo "Usage: $0 [--sign-on <ssh-host>]" >&2
			exit 2
			;;
	esac
done

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PORT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
DIST_DIR="${PORT_DIR}/dist"
mkdir -p "${DIST_DIR}"

PKGVER=$(sed -n 's/^pkgver=//p' "${PORT_DIR}/packaging/linux-postmarketos-mediatek-mt81/APKBUILD")
PKGREL=$(sed -n 's/^pkgrel=//p' "${PORT_DIR}/packaging/linux-postmarketos-mediatek-mt81/APKBUILD")
APK_NAME="linux-postmarketos-mediatek-mt81-${PKGVER}-r${PKGREL}.apk"

container system start --enable-kernel-install >/dev/null

T_START=$(date +%s)
container run --rm --arch arm64 -c 10 -m 8G \
	--mount "type=bind,source=${PORT_DIR},target=/port,readonly" \
	--mount "type=bind,source=${DIST_DIR},target=/out" \
	alpine:latest sh -c '
set -e
if [ -n "'"${ALPINE_MIRROR}"'" ]; then
	sed -i "s|https://dl-cdn.alpinelinux.org/alpine|'"${ALPINE_MIRROR}"'|g" /etc/apk/repositories
fi
apk add --no-cache abuild build-base flex bison openssl-dev perl bc findutils zstd xz curl bash sudo
adduser -D builder
addgroup builder abuild
echo "builder ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/builder
mkdir -p /work/pkg /work/packages
cp /port/packaging/linux-postmarketos-mediatek-mt81/* \
   /port/patches/*.patch \
   /port/config/*.config \
   /work/pkg/
if [ -n "'"${KERNEL_MIRROR}"'" ]; then
	sed -i "s|https://cdn.kernel.org/pub/linux/kernel|'"${KERNEL_MIRROR}"'|g" /work/pkg/APKBUILD
fi
chown -R builder:abuild /work
su - builder -c "
  set -e
  abuild-keygen -a -n
  cd /work/pkg
  JOBS=10 abuild -d -P /work/packages -s /work/pkg fetch unpack prepare build rootpkg
"
APK_FILE=$(find /work/packages -name "'"${APK_NAME}"'" | head -n 1)
cp -f "$APK_FILE" "/out/'"${APK_NAME}"'"
'
T_END=$(date +%s)
echo "Built ${DIST_DIR}/${APK_NAME} in $((T_END - T_START))s"

if [ -n "${SIGN_HOST}" ]; then
	scp -q "${DIST_DIR}/${APK_NAME}" "${SIGN_HOST}:/home/user/packages/user/aarch64/${APK_NAME}"
	ssh "${SIGN_HOST}" "set -e
		mkdir -p /home/user/apk-resign
		python3 - << 'PY'
import pathlib, zlib
raw = pathlib.Path('/home/user/packages/user/aarch64/${APK_NAME}').read_bytes()
streams = []
buf = raw
while buf:
    d = zlib.decompressobj(16 + zlib.MAX_WBITS)
    d.decompress(buf)
    used = len(buf) - len(d.unused_data)
    streams.append(buf[:used])
    buf = d.unused_data
assert len(streams) >= 2
pathlib.Path('/home/user/apk-resign/control.tar.gz').write_bytes(streams[-2])
pathlib.Path('/home/user/apk-resign/data.tar.gz').write_bytes(streams[-1])
PY
		chown -R user:user /home/user/apk-resign
		chown user:root /home/user/packages/user/aarch64/${APK_NAME}
		su - user -c 'set -e
			abuild-sign -k /home/user/.abuild/*.rsa /home/user/apk-resign/control.tar.gz
			cat /home/user/apk-resign/control.tar.gz /home/user/apk-resign/data.tar.gz > /home/user/packages/user/aarch64/${APK_NAME}
			apk index -o /home/user/packages/user/aarch64/APKINDEX.tar.gz /home/user/packages/user/aarch64/*.apk
			abuild-sign -k /home/user/.abuild/*.rsa /home/user/packages/user/aarch64/APKINDEX.tar.gz'
		rm -rf /home/user/apk-resign
		apk verify /home/user/packages/user/aarch64/${APK_NAME}"
	scp -q "${SIGN_HOST}:/home/user/packages/user/aarch64/${APK_NAME}" "${DIST_DIR}/${APK_NAME}"
	echo "Re-signed ${APK_NAME} with ${SIGN_HOST} key and synced to ${DIST_DIR}/"
fi
