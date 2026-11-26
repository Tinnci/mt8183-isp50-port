# Nura (`pmaports`) Contribution Package: `linux-postmarketos-mediatek-mt81`

This directory contains the clean patchset and Kconfig fragment exported for
**Nura** (formerly postmarketOS) targeting
`device/community/linux-postmarketos-mediatek-mt81` on `https://gitlab.nura.eco/nura/pmaports`.

## Contents
- `0001-media-uapi-add-mtk-isp50-formats.patch` — MTISP Bayer/Full-G pixel & metadata formats + `v4l2-ioctl.c` descriptions
- `0002-media-mediatek-wire-isp50.patch` — Wire `isp/isp_50` into `drivers/media/platform/mediatek/{Kconfig,Makefile}`
- `0003-arm64-dts-mediatek-mt8183-krane-cameras.patch` — `camisp`/`seninf` in `mt8183.dtsi`, pins in `mt8183-kukui.dtsi`, OV8856+DW9768 & OV02A10 on `mt8183-kukui-krane.dtsi`
- `0004-media-mediatek-add-isp50-isp-pass1-seninf.patch` — Clean Linux 6.18 `mtk_seninf` + `mtk-cam-isp` drivers (no `LINUX_VERSION_CODE` ifdefs)
- `config-mt8183-camera.fragment` — Kconfig options to merge into `config-postmarketos-mediatek-mt81.aarch64`

## Merging into `pmaports` (`gitlab.nura.eco/nura/pmaports`)
1. Copy `0001`–`0004` into `device/community/linux-postmarketos-mediatek-mt81/`.
2. Add the 4 patch filenames to `source="..."` in `device/community/linux-postmarketos-mediatek-mt81/APKBUILD` (keeping Nura's `pkgver` and bumping `pkgrel`).
3. Merge `config-mt8183-camera.fragment` into `config-postmarketos-mediatek-mt81.aarch64` (using `./scripts/kconfig/merge_config.sh` + `pmbootstrap kconfig edit linux-postmarketos-mediatek-mt81`).
4. Update checksums and validate:
   ```sh
   pmbootstrap checksum linux-postmarketos-mediatek-mt81
   pmbootstrap build linux-postmarketos-mediatek-mt81 --arch=aarch64 --force
   pmbootstrap lint linux-postmarketos-mediatek-mt81
   ```
5. Note on runtime firmware: Lenovo Chromebook Duet (`google-kukui`) already loads `kukui_scp` firmware from `firmware-google-kukui` / linux-firmware SCP path; verify `mtk-scp` boots before opening `/dev/video*`.
