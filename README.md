# MT8183 ISP50 & Krane Camera Forward-Port

Self-contained kernel patch series and driver forward-port bringing MediaTek's out-of-tree `chromeos-5.10` **MT8183 ISP50 P1 + SENINF** stack (`mtk_seninf`, `mtk-cam-isp`) and **Lenovo Chromebook Duet (`google,krane-sku0`) front/rear camera Devicetree nodes** onto modern mainline Linux.

The **exact same 4-patch series** applies cleanly and has been compile-verified on both:

1. **postmarketOS `mt81` kernel (`linux-6.18.36`)** using the live device config (`config/base-mt81.config` copied from `/boot/config`), allowing smooth upgrading/switching without maintaining two branches.
2. **Latest mainline (`linux-7.4-rc4`)** (`v7.4-rc4`).

---

## Hardware & Devicetree Notes (Krane `mt8183-kukui-krane`)

On the Lenovo Chromebook Duet (`mt8183-kukui-krane-sku0`), mainline `6.18.36` / `7.4-rc4` already boots and runs `mt8183-kukui-krane-sku0.dtb` upstream (including `camsys`, `larb3`, `larb6`, `scp`, `mt6358` camera regulators `vcamio`/`vcamd`/`vcn18`/`vcama1`/`vcama2`, and `eeprom@50` / `eeprom@58`). What was missing upstream is the ISP50/SENINF SoC nodes, sensor nodes, and ISP50 P1 + SENINF drivers:

- **Rear Camera**: `ovti,ov8856` on `&i2c2` (`0x10`), 4 MIPI lanes (`<1 2 3 4>`), clock `CLK_TOP_MUX_CAMTG` -> `CLK_TOP_UNIVP_192M_D8` (`CMMCLK0` / GPIO99), reset GPIO111, autofocus VCM `dongwoon,dw9768` (`0x0c`), connected to `seninf` `port@0`.
- **Front Camera**: `ovti,ov02a10` on `&i2c4` (`0x3d`), 1 MIPI lane (`<1>`), clock `CLK_TOP_MUX_CAMTG2` -> `CLK_TOP_UNIVP_192M_D8` (`CMMCLK1` / GPIO100), `rotation = <180>`, powerdown GPIO107, reset GPIO109, connected to `seninf` `port@1`.
- **Mainline DT Schema Alignment**: Upstream `ovti,ov8856.yaml` and `ovti,ov02a10.yaml` restrict `clocks` to `maxItems: 1` (`"xvclk"` and `"eclk"`), unlike `chromeos-5.10`'s 2-clock `freq_mux` binding. `patches/0003-arm64-dts-mediatek-mt8183-krane-cameras.patch` conforms to mainline's single-clock binding while preserving `assigned-clock-parents` on `CLK_TOP_UNIVP_192M_D8`.
- **Mainline SCP Compatibility**: Upstream `include/linux/remoteproc/mtk_scp.h` in both `6.18.36` and `7.4-rc4` already includes `SCP_IPI_DIP`, `SCP_IPI_ISP_CMD`, `SCP_IPI_ISP_FRAME`, and the required `scp_ipi_*` / `scp_mapping_dm_addr` APIs, so no `remoteproc` patch is needed.

---

## Forward-Ported API Updates (`chromeos-5.10` -> `6.18.36` / `7.4-rc4`)

Key changes applied in `drivers/media/platform/mediatek/isp/isp_50/`:

- `v4l2_async_subdev_nf_init()` + `v4l2_async_connection` + `v4l2_async_nf_add_fwnode_remote()` + `v4l2_async_nf_register()` (replacing removed `v4l2_async_notifier_*` / `v4l2_async_subdev`).
- `v4l2_subdev_internal_ops.init_state` + `v4l2_subdev_state_get_format()` + `v4l2_subdev_lock_and_get_active_state()` (`init_cfg` and `v4l2_subdev_get_try_format` removed in mainline).
- Dual-version `seninf_set_fmt()` guarded by `#if LINUX_VERSION_CODE >= KERNEL_VERSION(7, 0, 0)` for the `const struct v4l2_subdev_client_info *ci` parameter added after `6.18`.
- `media_pipeline_start(&node->vdev_pad, ...)` / `media_pipeline_stop(&node->vdev_pad)`, `cam->pipeline.start_count`, and `media_entity_is_streaming()` (replacing removed `entity->stream_count`, `pipeline.streaming_count`, and entity-based `media_pipeline_*`).
- `vb2_ops` updated to remove `.wait_prepare` / `.wait_finish` and set `vbq->min_queued_buffers = 0`.
- `platform_driver.remove` returning `void`, modern `DEFINE_RUNTIME_DEV_PM_OPS` / `SYSTEM_SLEEP_PM_OPS` + `pm_ptr()`, `dma_map_resource()` / `dma_unmap_resource()`, `snprintf(sd->name, sizeof(sd->name), ...)`, and non-legacy workqueue format specifier in `alloc_workqueue`.

---

## Repository Layout

- `patches/0001-media-uapi-add-mtk-isp50-formats.patch` — `V4L2_PIX_FMT_MTISP_*` & `V4L2_META_FMT_MTISP_*` FourCCs in `include/uapi/linux/videodev2.h`.
- `patches/0002-media-mediatek-wire-isp50.patch` — Kconfig & Makefile wiring in `drivers/media/platform/mediatek/`.
- `patches/0003-arm64-dts-mediatek-mt8183-krane-cameras.patch` — `camisp`, `seninf`, pinmux, `ov8856`, `dw9768`, and `ov02a10` DTS nodes across `mt8183.dtsi`, `mt8183-kukui.dtsi`, and `mt8183-kukui-krane.dtsi`.
- `patches/0004-media-mediatek-add-isp50-isp-pass1-seninf.patch` — Complete ISP50 SENINF + Pass-1 driver tree (`drivers/media/platform/mediatek/isp/isp_50/`).
- `drivers/media/platform/mediatek/isp/isp_50/` — Unpacked driver source matching patch `0004`.
- `config/base-mt81.config` — Base postmarketOS `mt81` config snapshot (`/boot/config` from `6.18.36-mt81`).
- `config/krane-camera.config` — Kconfig fragment enabling `VIDEO_MEDIATEK_SENINF`, `VIDEO_MEDIATEK_ISP_PASS1`, `VIDEO_OV8856`, `VIDEO_OV02A10`, `VIDEO_DW9768`, and VB2 DMA-contig/vmalloc.
- `upstream/nura-pmaports/` — Cleaned 6.18 patchset and Kconfig fragment exported for Nura (`gitlab.nura.eco/nura/pmaports`).
- `upstream/linux-mainline/` — Clean Linux 7.x RFC patch series (`0000`–`0006`) + DT binding YAML schemas exported for `linux-media` / `linux-mediatek`.
- `scripts/apply-and-build.sh` — Applies `0001`–`0004` to a clean kernel source tree and builds the 5 modules + `mt8183-kukui-krane-sku0.dtb`.
- `scripts/build-apk-container.sh` — Builds the signed postmarketOS/Nura APK natively on macOS Apple Silicon using Apple's `container` CLI (`--sign-on ha` to re-sign with the tablet's trusted key).
- `scripts/export-upstream.sh` — Regenerates `upstream/nura-pmaports/` and `upstream/linux-mainline/` from the tracked sources and patches.

---

## Usage (Isolated Build Test)

Extract `linux-6.18.36` or `linux-7.4-rc4` into a case-sensitive Linux filesystem (do **not** extract full Linux kernel trees onto macOS APFS), then run:

```bash
./scripts/apply-and-build.sh /path/to/linux-6.18.36
```

This builds `mtk_seninf.ko`, `mtk-cam-isp.ko`, `ov8856.ko`, `ov02a10.ko`, `dw9768.ko`, and `arch/arm64/boot/dts/mediatek/mt8183-kukui-krane-sku0.dtb` cleanly without modifying `/boot` or `/lib/modules`.

> **Userspace note**: ChromeOS's proprietary `cros-camera-hal-mt8183` 3A HAL binaries only target glibc/Android HAL3/Mojo, whereas postmarketOS musl targets `libcamera` (`SoftISP` / `simple` pipeline) consuming raw Bayer frames captured via `mtk_seninf` + `mtk-cam-isp`.

---

## Full postmarketOS Kernel + Modules APK Package

A reproducible postmarketOS package definition lives in `packaging/linux-postmarketos-mediatek-mt81/` (`APKBUILD`, `pkg-build.config`, and `pmaports` `v26.06` MT8183 fixes `mt8183-fix-bluetooth.patch` + `mtk-pmdomain.patch`), building a complete signed APK with `Image.gz`, full ZSTD modules (with `vmlinux` `Module.symvers`), and DTBs:

- **Built & signed kernel artifact**: `dist/linux-postmarketos-mediatek-mt81-6.18.36-r6.apk` (also staged in `/home/user/packages/user/aarch64/` on the tablet)
- **Userspace `libcamera` + `SoftwareIsp` patch**: `packaging/libcamera/0005-libcamera-simple-Enable-softISP-for-mtk-cam-p1.patch` (rebuilt Nura `v25.12` `libcamera-99990.6.0-r1` packages staged in `dist/libcamera-r1/` for `SimplePipeline` + PipeWire `libspa-libcamera` / GNOME Snapshot)
- **Trusted key**: signed by `user-6a45bdcc.rsa.pub` (`/etc/apk/keys/user-6a45bdcc.rsa.pub` is already installed; `apk verify` passes)

### Installing or Rolling Back on the Tablet (Not Executed Automatically)

To install the custom package and regenerate `initramfs` + Depthcharge `vmlinuz.kpart`:

```sh
sudo apk add /home/user/packages/user/aarch64/linux-postmarketos-mediatek-mt81-6.18.36-r6.apk
sudo postmarketos-mkinitfs
```

To roll back to the stock postmarketOS kernel package:

```sh
sudo apk add linux-postmarketos-mediatek-mt81=6.18.36-r1
sudo postmarketos-mkinitfs
```

