# Nura (`pmaports`) Contribution Package

This directory contains the cleaned patchsets and Kconfig fragment exported for
**Nura** (formerly postmarketOS) on `https://gitlab.nura.eco/nura/pmaports`.
Split submissions into **two focused Merge Requests**:

1. **`device/community/linux-postmarketos-mediatek-mt81`** — MT8183 ISP50 + Krane camera kernel support
2. **`temp/libcamera`** — Enable `SimplePipelineHandler` + `SoftwareIsp` for `mtk-cam-p1`

---

## Contents
- `0001-media-uapi-add-mtk-isp50-formats.patch` — MTISP Bayer/Full-G pixel & metadata formats + `v4l2-ioctl.c` descriptions
- `0002-media-mediatek-wire-isp50.patch` — Wire `isp/isp_50` into `drivers/media/platform/mediatek/{Kconfig,Makefile}`
- `0003-arm64-dts-mediatek-mt8183-krane-cameras.patch` — `camisp`/`seninf` in `mt8183.dtsi`, pins in `mt8183-kukui.dtsi`, OV8856+DW9768 & OV02A10 on `mt8183-kukui-krane.dtsi`
- `0004-media-mediatek-add-isp50-isp-pass1-seninf.patch` — Clean Linux 6.18 `mtk_seninf` + `mtk-cam-isp` drivers (no `LINUX_VERSION_CODE` ifdefs)
- `config-mt8183-camera.fragment` — Kconfig options to merge into `config-postmarketos-mediatek-mt81.aarch64`
- `0005-libcamera-simple-Enable-softISP-for-mtk-cam-p1.patch` — `temp/libcamera` SoftISP enablement patch matching Nura's `0001`–`0004` pattern

---

## MR 1: `device/community/linux-postmarketos-mediatek-mt81`
1. Copy `0001`–`0004` into `device/community/linux-postmarketos-mediatek-mt81/`.
2. Add the 4 patch filenames to `source="..."` in `device/community/linux-postmarketos-mediatek-mt81/APKBUILD` (keeping Nura's `pkgver` and bumping `pkgrel`).
3. Merge `config-mt8183-camera.fragment` into `config-postmarketos-mediatek-mt81.aarch64` (using `./scripts/kconfig/merge_config.sh` + `pmbootstrap kconfig edit linux-postmarketos-mediatek-mt81`).
4. Update checksums and validate:
   ```sh
   pmbootstrap checksum linux-postmarketos-mediatek-mt81
   pmbootstrap build linux-postmarketos-mediatek-mt81 --arch=aarch64 --force
   pmbootstrap lint linux-postmarketos-mediatek-mt81
   ```
5. Runtime firmware note: Lenovo Chromebook Duet (`google-kukui`) already loads `kukui_scp` firmware from `firmware-google-kukui` / linux-firmware SCP path; verify `mtk-scp` boots before opening `/dev/video*`.

---

## MR 2: `temp/libcamera`
1. Copy `0005-libcamera-simple-Enable-softISP-for-mtk-cam-p1.patch` into `temp/libcamera/` (after Nura's existing `0001`–`0004` SoftISP patches).
2. Add it to `source="..."` in `temp/libcamera/APKBUILD` and bump `pkgrel`.
3. Update checksums and validate:
   ```sh
   pmbootstrap checksum libcamera
   pmbootstrap build libcamera --arch=aarch64 --force
   pmbootstrap lint libcamera
   ```

---

## Hardware Verification & Submission Notes
- **Hardware verified (`google-kukui` / `mt8183-kukui-krane-sku0`)**:
  - `cam -l` discovers both `ov8856` (rear) and `ov02a10` (front)
  - Live `libcamera` SoftISP captures: `ov8856` `3276x2464-ABGR8888/sRGB` (~37.5 fps) and `ov02a10` `1596x1200-ABGR8888/sRGB` (~30 fps)
  - PipeWire (`libspa-libcamera`) / WirePlumber / GNOME Snapshot expose both cameras automatically
- **Account & policy**: Submit via a registered `https://gitlab.nura.eco` account (manual approval), and follow Nura's community contribution guidelines (including disclosing any AI-assisted work alongside your hardware test details).
