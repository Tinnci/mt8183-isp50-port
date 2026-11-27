# MT8183 ISP50 & Krane Camera Forward-Port

Self-contained kernel patch series, driver forward-port, and `libcamera` SoftISP enablement bringing MediaTek's out-of-tree `chromeos-5.10` **MT8183 ISP50 P1 + SENINF** stack (`mtk_seninf`, `mtk-cam-isp`) and **Lenovo Chromebook Duet (`google,krane-sku0`) front/rear cameras** onto modern mainline Linux and **Nura** (formerly postmarketOS).

> **AI Assistance & Upstream Policy Notice**
>
> This forward-port, packaging setup, and documentation were developed with **generative AI assistance**.
> - **Do NOT submit these patches to Nura (`gitlab.nura.eco/nura/pmaports`) or `libcamera` (`libcamera-devel`)**: both projects strictly prohibit contributions created in full or in part with generative AI (see Nura's [AI Policy](https://docs.nura.eco/policies-and-processes/development/ai-policy.html)).
> - Patches exported in `upstream/nura-pmaports/` are provided for **local / personal APK builds only**.
> - Linux mainline (`Documentation/process/coding-assistants.rst`) permits AI-assisted code only when a human submitter personally reviews, understands, tests, certifies real-name DCO `Signed-off-by:`, and takes full responsibility for maintainer review.

### Verified Hardware Status (Lenovo Chromebook Duet / `mt8183-kukui-krane-sku0`)

- **Nura / postmarketOS `mt81` kernel (`linux-6.18.36-mt81` `r9`) + `libcamera` SoftISP + PipeWire + Dual-Core VP6 APU**:
  - **Rear camera (`ov8856` 2-0010 + `dw9768` VCM 2-000c)**: Verified end-to-end live capture via `libcamera` `SimplePipeline` + `SoftwareIsp` (`3276x2464-ABGR8888/sRGB` at **~37.5 fps**), PipeWire (`libspa-libcamera`), WirePlumber, and GNOME Snapshot.
  - **Front camera (`ov02a10` 4-003d)**: Verified end-to-end live capture via `libcamera` `SimplePipeline` + `SoftwareIsp` (`1596x1200-ABGR8888/sRGB` at **~30.0 fps**), PipeWire, and GNOME Snapshot.
  - **Raw V4L2 Request API & non-request 8-bit Bayer capture**: Verified `mtk_seninf` -> `mtk-cam-p1` with `V4L2_CAP_IO_MC` media-bus format filtering, 10-bit sensor -> 8-bit hardware Bayer conversion, and internal non-request `VIDIOC_QBUF` jobs alongside the existing Request API path.
  - **Dual-Core Vision P6 NPU/APU (`19180000.apu`, `19280000.apu`, `/dev/dri/renderD129`)**: Added `mtk_apu_rproc`, forward-ported `drm/apu` (`apu-drm` with shared M4U IOMMU pool `0x70000000..0x7effffff`), DT nodes (`0008`), `vpu_top` ISP/CAM cross-domain bridge `BUS_PROT_WR_IGN` fix (`0009`), and `rproc_disable_iommu()` guard (`0005`). Companion open-source Xtensa VP6 firmware, `libmtk_apu.so`, Python bindings, and CNN+MLP benchmarks live in [`Tinnci/mt8183-apu`](https://github.com/Tinnci/mt8183-apu).
- **Latest mainline (`linux-7.4-rc4`)**:
  - Initial `0001`–`0004` patchset compile-verified on `v7.4-rc4`; the later `r6` non-request 8-bit Bayer SoftISP additions in `mtk_cam.c` are verified on `6.18.36` and queued for `linux-next` re-test.

---

## Hardware & Devicetree Notes (Krane `mt8183-kukui-krane`)

On the Lenovo Chromebook Duet (`mt8183-kukui-krane-sku0`), mainline `6.18.36` / `7.4-rc4` already boots and runs `mt8183-kukui-krane-sku0.dtb` upstream (including `camsys`, `larb3`, `larb6`, `scp`, `mt6358` camera regulators `vcamio`/`vcamd`/`vcn18`/`vcama1`/`vcama2`, and `eeprom@50` / `eeprom@58`). This port adds the missing ISP50/SENINF SoC nodes, sensor nodes, and ISP50 P1 + SENINF drivers:

- **Rear Camera**: `ovti,ov8856` on `&i2c2` (`0x10`), 4 MIPI lanes (`<1 2 3 4>`), clock `CLK_TOP_MUX_CAMTG` -> `CLK_TOP_UNIVP_192M_D8` (`CMMCLK0` / GPIO99), reset GPIO111, autofocus VCM `dongwoon,dw9768` (`0x0c`), connected to `seninf` `port@0`.
- **Front Camera**: `ovti,ov02a10` on `&i2c4` (`0x3d`), 1 MIPI lane (`<1>`), clock `CLK_TOP_MUX_CAMTG2` -> `CLK_TOP_UNIVP_192M_D8` (`CMMCLK1` / GPIO100), `rotation = <180>`, powerdown GPIO107, reset GPIO109, connected to `seninf` `port@1`.
- **Mainline DT Schema Alignment**: Upstream `ovti,ov8856.yaml` and `ovti,ov02a10.yaml` restrict `clocks` to `maxItems: 1` (`"xvclk"` and `"eclk"`), unlike `chromeos-5.10`'s 2-clock `freq_mux` binding. `patches/0003-arm64-dts-mediatek-mt8183-krane-cameras.patch` conforms to mainline's single-clock binding while preserving `assigned-clock-parents` on `CLK_TOP_UNIVP_192M_D8`.
- **Mainline SCP Compatibility**: Upstream `include/linux/remoteproc/mtk_scp.h` in both `6.18.36` and `7.4-rc4` already includes `SCP_IPI_DIP`, `SCP_IPI_ISP_CMD`, `SCP_IPI_ISP_FRAME`, and the required `scp_ipi_*` / `scp_mapping_dm_addr` APIs, so no `remoteproc` patch is needed.

---

## Forward-Ported API Updates (`chromeos-5.10` -> `6.18.36` / `7.4-rc4`)

Key changes applied in `drivers/media/platform/mediatek/isp/isp_50/`:

- `v4l2_async_subdev_nf_init()` + `v4l2_async_connection` + `v4l2_async_nf_add_fwnode_remote()` + `v4l2_async_nf_register()` (replacing removed `v4l2_async_notifier_*` / `v4l2_async_subdev`).
- `v4l2_subdev_internal_ops.init_state` + `v4l2_subdev_state_get_format()` + `v4l2_subdev_lock_and_get_active_state()` (`init_cfg` and `v4l2_subdev_get_try_format` removed in mainline).
- Dual-version guards using `#if LINUX_VERSION_CODE >= KERNEL_VERSION(7, 0, 0)` for `seninf_set_fmt()` (`const struct v4l2_subdev_client_info *ci`) and `mtk_cam.c` (`vb2_ops` / `media_entity_is_streaming`) where post-6.18 APIs changed; `scripts/export-upstream.sh` strips those `#if` blocks automatically per target.
- `media_pipeline_start(&node->vdev_pad, ...)` / `media_pipeline_stop(&node->vdev_pad)`, `cam->pipeline.start_count`, and `media_entity_is_streaming()` (replacing removed `entity->stream_count`, `pipeline.streaming_count`, and entity-based `media_pipeline_*`).
- `vb2_ops` updated to remove `.wait_prepare` / `.wait_finish` and set `vbq->min_queued_buffers = 0`.
- Non-request `VIDIOC_QBUF` internal job path (`req->is_internal` + `refcount_t`), `mtk_seninf` sink->pad4 format propagation, `mtk-cam-p1` pass-through subdev `.pad` / `.internal_ops` (`10-bit` sink -> `8-bit` source), hardware 8-bit Bayer `BA81` capture, and `V4L2_CAP_IO_MC` + `f->mbus_code` enumeration filtering for `libcamera` `SimplePipeline`.
- `platform_driver.remove` returning `void`, modern `DEFINE_RUNTIME_DEV_PM_OPS` / `SYSTEM_SLEEP_PM_OPS` + `pm_ptr()`, `dma_map_resource()` / `dma_unmap_resource()`, `snprintf(sd->name, sizeof(sd->name), ...)`, and non-legacy workqueue format specifier in `alloc_workqueue`.

---

## Repository Layout

- `LICENSE` — GNU General Public License v2.0 (`GPL-2.0-only`).
- `patches/0001-media-uapi-add-mtk-isp50-formats.patch` — `V4L2_PIX_FMT_MTISP_*` & `V4L2_META_FMT_MTISP_*` FourCCs in `include/uapi/linux/videodev2.h` + `v4l2-ioctl.c` descriptions.
- `patches/0002-media-mediatek-wire-isp50.patch` — Kconfig & Makefile wiring in `drivers/media/platform/mediatek/`.
- `patches/0003-arm64-dts-mediatek-mt8183-krane-cameras.patch` — `camisp`, `seninf`, pinmux, `ov8856`, `dw9768`, and `ov02a10` DTS nodes across `mt8183.dtsi`, `mt8183-kukui.dtsi`, and `mt8183-kukui-krane.dtsi`.
- `patches/0004-media-mediatek-add-isp50-isp-pass1-seninf.patch` — Complete ISP50 SENINF + Pass-1 driver tree (`drivers/media/platform/mediatek/isp/isp_50/`).
- `patches/0005-remoteproc-core-guard-rproc-disable-iommu.patch` — Guard `rproc_disable_iommu()` when `!rproc->has_iommu`.
- `patches/0006-remoteproc-add-mtk-apu-rproc.patch` — `mtk_apu_rproc` remoteproc driver for MT8183 dual VP6 cores.
- `patches/0007-drm-apu-add-apu-drm-and-mtk-vp6-driver.patch` — Forward-ported `drivers/gpu/drm/apu` (`apu-drm`) and `mtk_apu` RPMsg glue for Linux 6.18.
- `patches/0008-arm64-dts-mediatek-mt8183-krane-apu.patch` — `vpu0`, `vpu1`, `vpu0_mem`/`vpu1_mem`, and `apu_drm` DT nodes in `mt8183.dtsi` and `mt8183-kukui.dtsi`.
- `patches/0009-pmdomain-mediatek-mt8183-vpu-top-bus-prot-ign.patch` — Split cross-domain ISP/CAM `BUS_PROT_WR_IGN` bits on `MT8183_POWER_DOMAIN_VPU_TOP`.
- `drivers/media/platform/mediatek/isp/isp_50/` — Unpacked driver source matching patch `0004`.
- `config/base-mt81.config` — Base Nura/postmarketOS `mt81` config snapshot (`/boot/config` from `6.18.36-mt81`).
- `config/krane-camera.config` — Kconfig fragment enabling `VIDEO_MEDIATEK_SENINF`, `VIDEO_MEDIATEK_ISP_PASS1`, `VIDEO_OV8856`, `VIDEO_OV02A10`, `VIDEO_DW9768`, and VB2 DMA-contig/vmalloc.
- `config/krane-apu.config` — Kconfig fragment enabling `REMOTEPROC`, `MTK_APU`, and `DRM_APU` (`r9`).
- `packaging/linux-postmarketos-mediatek-mt81/` — Reproducible Alpine/Nura `APKBUILD` + `pkg-build.config` + `mt8183-fix-bluetooth.patch` + `mtk-pmdomain.patch`.
- `packaging/libcamera/0005-libcamera-simple-Enable-softISP-for-mtk-cam-p1.patch` — `libcamera` `SimplePipeline` + `SoftwareIsp` enablement patch for `mtk-cam-p1`.
- `upstream/nura-pmaports/` — Cleaned 6.18 kernel patchset (`0001`–`0004`), Kconfig fragment, and `libcamera` SoftISP patch (`0005`) exported for local Nura/postmarketOS APK builds (not for upstream Nura MR submission; see the AI policy notice above).
- `upstream/linux-mainline/` — Cleaned Linux 7.x RFC patch series (`0000`–`0006`) + DT binding YAML schemas exported for `linux-media` / `linux-mediatek`.
- `scripts/apply-and-build.sh` — Applies `0001`–`0004` to a clean kernel source tree and builds the 5 modules + `mt8183-kukui-krane-sku0.dtb`.
- `scripts/build-apk-container.sh` — Builds the signed Nura/postmarketOS kernel APK locally on macOS Apple Silicon using Apple's `container` CLI (`--sign-on <ssh-host>` to re-sign with your tablet's `abuild` key).
- `scripts/export-upstream.sh` — Regenerates `upstream/nura-pmaports/` and `upstream/linux-mainline/` from the tracked sources and patches.

---

## Usage (Isolated Build Test)

Extract `linux-6.18.36` or `linux-7.4-rc4` into a case-sensitive Linux filesystem (do **not** extract full Linux kernel trees onto macOS APFS), then run:

```bash
./scripts/apply-and-build.sh /path/to/linux-6.18.36
```

This builds `mtk_seninf.ko`, `mtk-cam-isp.ko`, `ov8856.ko`, `ov02a10.ko`, `dw9768.ko`, and `arch/arm64/boot/dts/mediatek/mt8183-kukui-krane-sku0.dtb` cleanly without modifying `/boot` or `/lib/modules`.

> **Userspace note**: ChromeOS's proprietary `cros-camera-hal-mt8183` 3A HAL binaries only target glibc/Android HAL3/Mojo, whereas Nura/postmarketOS musl targets `libcamera` (`SimplePipeline` + `SoftwareIsp`) consuming 8-bit Bayer frames captured via `mtk_seninf` + `mtk-cam-isp`.

---

## Full Nura / postmarketOS Kernel + `libcamera` APK Build

A reproducible package definition lives in `packaging/linux-postmarketos-mediatek-mt81/` alongside `packaging/libcamera/0005-libcamera-simple-Enable-softISP-for-mtk-cam-p1.patch`.

To build `linux-postmarketos-mediatek-mt81-6.18.36-r9.apk` locally on Apple Silicon macOS via Apple's `container` CLI:

```bash
./scripts/build-apk-container.sh
```

Optional environment overrides:
- `ALPINE_MIRROR="https://mirrors.example.org/alpine"` — override `https://dl-cdn.alpinelinux.org/alpine` inside the build container.
- `KERNEL_MIRROR="https://mirrors.example.org/linux/kernel"` — override `https://cdn.kernel.org/pub/linux/kernel` for fetching `linux-6.18.36.tar.xz`.
- `--sign-on <ssh-host>` — re-sign the built APK with your own `abuild` private key stored on `<ssh-host>` (`/home/user/.abuild/*.rsa`, matching the trusted `.rsa.pub` installed under `/etc/apk/keys/`).

### Installing or Rolling Back on the Tablet

To install locally built, `abuild`-signed APKs and regenerate `initramfs` + Depthcharge `vmlinuz.kpart`:

```sh
sudo apk add /home/user/packages/user/aarch64/linux-postmarketos-mediatek-mt81-6.18.36-r6.apk
sudo apk add /home/user/packages/user/aarch64/libcamera-*.apk
sudo postmarketos-mkinitfs
```

To roll back to the stock distro packages:

```sh
sudo apk add linux-postmarketos-mediatek-mt81=6.18.36-r1
sudo postmarketos-mkinitfs
```

---

## Upstreaming & Policy Notes

1. **Nura (`gitlab.nura.eco/nura/pmaports`) & `libcamera` (`libcamera-devel`) — Local Use Only**:
   - Both Nura ([AI Policy](https://docs.nura.eco/policies-and-processes/development/ai-policy.html)) and `libcamera` ban contributions created in full or in part using generative AI tools.
   - Because this repository was developed with AI assistance, **do not** submit these patches to Nura Merge Requests or `libcamera-devel`. Use `upstream/nura-pmaports/` and `packaging/` strictly for local self-built packages, or re-implement independently from scratch without AI tools if targeting upstream Nura/`libcamera`.
2. **Linux Mainline (`linux-media@vger.kernel.org` / `linux-mediatek@lists.infradead.org`)**:
   - Linux mainline (`Documentation/process/coding-assistants.rst`) allows AI-assisted code only when a human submitter takes complete responsibility for reviewing, understanding, testing, and maintaining it.
   - Before sending `upstream/linux-mainline/` as an `[RFC PATCH 0/6]` series via `git send-email` or `b4`:
     - Regenerate patches with your real name and reachable email (Linux DCO rules forbid `@users.noreply.github.com`, and AI tools must never add `Signed-off-by:`):
       ```bash
       UPSTREAM_AUTHOR_NAME="Your Real Name" \
       UPSTREAM_AUTHOR_EMAIL="you@example.com" \
       UPSTREAM_SIGNOFF=1 ./scripts/export-upstream.sh
       ```
     - Restore/preserve original MediaTek commit authorship and trailers (`From:` / `Co-developed-by:` / `Signed-off-by:`) on ported `isp_50` patches, keeping your own reviewed `Signed-off-by:` at the bottom.
     - Add V4L2 UAPI format documentation under `Documentation/userspace-api/media/v4l/`, pass `make dt_binding_check`, add a `MAINTAINERS` entry, and rebase/compile-test onto `linux-next` (`media/next`).

---

## License, Provenance & Credits

- **License**: `GPL-2.0-only` (see [`LICENSE`](LICENSE)); devicetree schema templates in `upstream/linux-mainline/` use `(GPL-2.0-only OR BSD-2-Clause)`.
- **Original driver & hardware support**: MediaTek Inc. (`Copyright (c) 2019 MediaTek Inc.`, including `mtk_seninf` by `Louis Kuo <louis.kuo@mediatek.com>`) from ChromiumOS `chromeos-5.10`.
- **Distribution packaging base**: Nura / postmarketOS `linux-postmarketos-mediatek-mt81` and `temp/libcamera` packaging.
