#!/usr/bin/env bash
set -euo pipefail

# Safely apply the MT8183 ISP50 + Krane camera patches to an isolated Linux
# kernel source tree (verified on linux-6.18.36 and linux-7.4-rc4) and
# compile-verify the camera modules and Krane SKU0 DTB without touching /boot
# or /lib/modules.

if [ "$#" -lt 1 ]; then
    echo "Usage: $0 <kernel-source-dir> [cross_compile_prefix]" >&2
    exit 1
fi

KERNEL_DIR="$(cd "$1" && pwd)"
CROSS="${2:-}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PORT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

if [ ! -f "${KERNEL_DIR}/Makefile" ] || [ ! -d "${KERNEL_DIR}/drivers/media/platform/mediatek" ]; then
    echo "Error: ${KERNEL_DIR} does not look like a Linux kernel source tree." >&2
    exit 1
fi

echo "==> Port dir:   ${PORT_DIR}"
echo "==> Kernel dir: ${KERNEL_DIR}"

cd "${KERNEL_DIR}"

for p in "${PORT_DIR}"/patches/000[1234]-*.patch; do
    echo "==> Dry-run $(basename "$p")"
    patch -p1 --dry-run < "$p"
done

for p in "${PORT_DIR}"/patches/000[1234]-*.patch; do
    echo "==> Applying $(basename "$p")"
    patch -p1 < "$p"
done

echo "==> Merging config/base-mt81.config + config/krane-camera.config"
MAKE_ARGS=(-j"$(nproc)")
if [ -n "${CROSS}" ]; then
    MAKE_ARGS+=(ARCH=arm64 CROSS_COMPILE="${CROSS}")
elif [ "$(uname -m)" != "aarch64" ]; then
    MAKE_ARGS+=(ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-)
fi

./scripts/kconfig/merge_config.sh -m "${PORT_DIR}/config/base-mt81.config" "${PORT_DIR}/config/krane-camera.config"
make "${MAKE_ARGS[@]}" olddefconfig

echo "==> Preparing modules & building ISP50 + sensor modules + krane-sku0 DTB"
make "${MAKE_ARGS[@]}" modules_prepare
make "${MAKE_ARGS[@]}" KBUILD_MODPOST_WARN=1 M=drivers/media/platform/mediatek/isp/isp_50/seninf modules
make "${MAKE_ARGS[@]}" KBUILD_MODPOST_WARN=1 M=drivers/media/platform/mediatek/isp/isp_50/cam modules
make "${MAKE_ARGS[@]}" KBUILD_MODPOST_WARN=1 M=drivers/media/i2c ov8856.ko ov02a10.ko dw9768.ko
make "${MAKE_ARGS[@]}" mediatek/mt8183-kukui-krane-sku0.dtb

echo "==> Build succeeded! Outputs in ${KERNEL_DIR}:"
ls -lh \
    drivers/media/platform/mediatek/isp/isp_50/seninf/mtk_seninf.ko \
    drivers/media/platform/mediatek/isp/isp_50/cam/mtk-cam-isp.ko \
    drivers/media/i2c/ov8856.ko \
    drivers/media/i2c/ov02a10.ko \
    drivers/media/i2c/dw9768.ko \
    arch/arm64/boot/dts/mediatek/mt8183-kukui-krane-sku0.dtb
