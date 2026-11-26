#!/usr/bin/env bash
set -euo pipefail

# Export cleaned patchsets for Nura (pmaports) and Linux mainline (RFC).
#
# Optional environment variables:
#   UPSTREAM_AUTHOR_NAME   Override From/maintainer name (default: git config user.name, fallback: Tinnci)
#   UPSTREAM_AUTHOR_EMAIL  Override From/maintainer email (default: git config user.email, fallback: noreply)
#   UPSTREAM_SIGNOFF       Set to 1 to append DCO Signed-off-by trailers (requires a real email, not noreply)

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PORT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
NURA_DIR="${PORT_DIR}/upstream/nura-pmaports"
MAINLINE_DIR="${PORT_DIR}/upstream/linux-mainline"

DEFAULT_NAME="$(git -C "${PORT_DIR}" config user.name 2>/dev/null || echo "Tinnci")"
DEFAULT_EMAIL="$(git -C "${PORT_DIR}" config user.email 2>/dev/null || echo "23432137+Tinnci@users.noreply.github.com")"

UPSTREAM_AUTHOR_NAME="${UPSTREAM_AUTHOR_NAME:-${DEFAULT_NAME}}"
UPSTREAM_AUTHOR_EMAIL="${UPSTREAM_AUTHOR_EMAIL:-${DEFAULT_EMAIL}}"
UPSTREAM_SIGNOFF="${UPSTREAM_SIGNOFF:-0}"

if [ "${UPSTREAM_SIGNOFF}" = "1" ]; then
	if [[ "${UPSTREAM_AUTHOR_EMAIL}" == *@users.noreply.github.com ]]; then
		echo "Error: UPSTREAM_SIGNOFF=1 requires a real, reachable email address." >&2
		echo "Linux mainline and libcamera DCO rules forbid @users.noreply.github.com in Signed-off-by." >&2
		echo "Re-run with: UPSTREAM_AUTHOR_NAME=\"Your Name\" UPSTREAM_AUTHOR_EMAIL=\"you@example.com\" UPSTREAM_SIGNOFF=1 $0" >&2
		exit 1
	fi
fi

rm -rf "${NURA_DIR}" "${MAINLINE_DIR}"
mkdir -p "${NURA_DIR}" "${MAINLINE_DIR}"

export UPSTREAM_AUTHOR_NAME UPSTREAM_AUTHOR_EMAIL UPSTREAM_SIGNOFF

python3 - "${PORT_DIR}" "${NURA_DIR}" "${MAINLINE_DIR}" << 'PY'
import os, pathlib, re, sys

port = pathlib.Path(sys.argv[1])
nura = pathlib.Path(sys.argv[2])
mainline = pathlib.Path(sys.argv[3])

author_name = os.environ["UPSTREAM_AUTHOR_NAME"]
author_email = os.environ["UPSTREAM_AUTHOR_EMAIL"]
add_signoff = os.environ.get("UPSTREAM_SIGNOFF", "0") == "1"
author_line = f"{author_name} <{author_email}>"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
def strip_version_ifdef(text: str, target: str) -> str:
    """Resolve LINUX_VERSION_CODE guards in mtk_seninf.c / mtk_cam.c for target ('6.18' or '7.x')."""
    lines = text.splitlines()
    out = []
    i = 0
    while i < len(lines):
        if lines[i].strip() == "#include <linux/version.h>":
            i += 1
            continue
        if lines[i].strip() == "#if LINUX_VERSION_CODE >= KERNEL_VERSION(7, 0, 0)":
            if_branch = []
            else_branch = []
            in_else = False
            i += 1
            while i < len(lines) and lines[i].strip() != "#endif":
                if lines[i].strip() == "#else":
                    in_else = True
                elif in_else:
                    else_branch.append(lines[i])
                else:
                    if_branch.append(lines[i])
                i += 1
            out.extend(if_branch if target == "7.x" else else_branch)
            i += 1  # skip #endif
            continue
        out.append(lines[i])
        i += 1
    return "\n".join(out) + "\n"

def format_patch_identity(patch_text: str) -> str:
    """Update From: header and optionally insert Signed-off-by: before the first --- separator."""
    text = re.sub(r'^From: .*$', f"From: {author_line}", patch_text, count=1, flags=re.M)
    if not add_signoff:
        return text

    lines = text.splitlines()
    sob = f"Signed-off-by: {author_line}"
    for idx, line in enumerate(lines):
        if line == "---":
            if idx > 0 and lines[idx - 1] == sob:
                break
            insert_lines = [sob] if (idx > 0 and lines[idx - 1].startswith("Signed-off-by:")) else ["", sob]
            lines = lines[:idx] + insert_lines + lines[idx:]
            break
    return "\n".join(lines) + "\n"

def make_new_file_diff(rel_path: str, content: str) -> list[str]:
    lines = content.splitlines()
    out = [
        f"diff --git a/{rel_path} b/{rel_path}",
        "new file mode 100644",
        "--- /dev/null",
        f"+++ b/{rel_path}",
        f"@@ -0,0 +1,{len(lines)} @@",
    ]
    out.extend(f"+{line}" for line in lines)
    return out

def strip_header(patch_text: str) -> str:
    m = re.search(r'^(?:diff --git |--- a/)', patch_text, flags=re.M)
    assert m
    return patch_text[m.start():]

def split_by_file(patch_text: str) -> dict[str, str]:
    body = strip_header(patch_text)
    chunks = re.split(r'(?=^--- a/)', body, flags=re.M)
    res = {}
    for ch in chunks:
        if not ch.strip():
            continue
        m = re.match(r'^--- a/(\S+)', ch)
        assert m, f"Unexpected chunk: {ch[:80]}"
        res[m.group(1)] = ch
    return res

isp_root = port / "drivers/media/platform/mediatek/isp/isp_50"
all_isp_files = sorted(f for f in isp_root.rglob("*") if f.is_file())

# ===========================================================================
# 1. upstream/nura-pmaports (targeting linux-postmarketos-mediatek-mt81 6.18.x + temp/libcamera)
# ===========================================================================
for name in [
    "0001-media-uapi-add-mtk-isp50-formats.patch",
    "0002-media-mediatek-wire-isp50.patch",
    "0003-arm64-dts-mediatek-mt8183-krane-cameras.patch",
]:
    (nura / name).write_text(format_patch_identity((port / "patches" / name).read_text()))

# Clean 0004 for Linux 6.18 (no LINUX_VERSION_CODE ifdefs)
nura_0004 = [
    f"From: {author_line}",
    "Subject: [PATCH] media: mediatek: add MT8183 ISP50 Pass 1 and SENINF drivers",
    "",
    "Add the MediaTek MT8183 ISP50 SENINF CSI-2 receiver (mtk_seninf) and",
    "Pass 1 raw/metadata ISP driver (mtk-cam-isp) backed by the SCP",
    "composer firmware.",
    "",
    "Provenance: Forward-ported from MediaTek's chromeos-5.10 isp_50 stack",
    "(Copyright (c) 2019 MediaTek Inc.; mtk_seninf originally authored by",
    "Louis Kuo <louis.kuo@mediatek.com>) onto Linux 6.18 with version guards",
    "stripped for Nura (postmarketOS) linux-postmarketos-mediatek-mt81.",
    "---",
]
for f in all_isp_files:
    rel = f.relative_to(port).as_posix()
    text = f.read_text()
    if f.name in ("mtk_seninf.c", "mtk_cam.c"):
        text = strip_version_ifdef(text, "6.18")
    nura_0004.extend(make_new_file_diff(rel, text))
(nura / "0004-media-mediatek-add-isp50-isp-pass1-seninf.patch").write_text(
    format_patch_identity("\n".join(nura_0004) + "\n")
)

# Clean Kconfig fragment (strip sandbox-only overrides)
cfg_lines = []
for line in (port / "config/krane-camera.config").read_text().splitlines():
    if "Standalone build-sandbox overrides" in line:
        break
    cfg_lines.append(line)
while cfg_lines and not cfg_lines[-1].strip():
    cfg_lines.pop()
(nura / "config-mt8183-camera.fragment").write_text("\n".join(cfg_lines) + "\n")

libcam_patch = port / "packaging/libcamera/0005-libcamera-simple-Enable-softISP-for-mtk-cam-p1.patch"
if libcam_patch.is_file():
    (nura / libcam_patch.name).write_text(format_patch_identity(libcam_patch.read_text()))

(nura / "README.md").write_text("""# Local Nura / postmarketOS Build Patchset

> **AI Assistance & Submission Policy Notice**
>
> This port and packaging patchset was developed with generative AI assistance.
> **Do NOT submit these patches to Nura (`gitlab.nura.eco/nura/pmaports`) or
> `libcamera` (`libcamera-devel`)**—both projects strictly prohibit
> contributions created in full or in part with generative AI
> (see <https://docs.nura.eco/policies-and-processes/development/ai-policy.html>).
>
> Use this directory solely for **local / personal Nura or postmarketOS APK builds**.

---

## Contents
- `0001-media-uapi-add-mtk-isp50-formats.patch` — MTISP Bayer/Full-G pixel & metadata formats + `v4l2-ioctl.c` descriptions
- `0002-media-mediatek-wire-isp50.patch` — Wire `isp/isp_50` into `drivers/media/platform/mediatek/{Kconfig,Makefile}`
- `0003-arm64-dts-mediatek-mt8183-krane-cameras.patch` — `camisp`/`seninf` in `mt8183.dtsi`, pins in `mt8183-kukui.dtsi`, OV8856+DW9768 & OV02A10 on `mt8183-kukui-krane.dtsi`
- `0004-media-mediatek-add-isp50-isp-pass1-seninf.patch` — Clean Linux 6.18 `mtk_seninf` + `mtk-cam-isp` drivers (no `LINUX_VERSION_CODE` ifdefs)
- `config-mt8183-camera.fragment` — Kconfig options to merge into `config-postmarketos-mediatek-mt81.aarch64`
- `0005-libcamera-simple-Enable-softISP-for-mtk-cam-p1.patch` — Local `libcamera` SoftISP enablement patch matching Nura's `0001`–`0004` pattern

---

## Local Build Usage: `linux-postmarketos-mediatek-mt81`
1. Copy `0001`–`0004` into your local `device/community/linux-postmarketos-mediatek-mt81/` package directory (or use the standalone builder in `scripts/build-apk-container.sh`).
2. Add the 4 patch filenames to `source="..."` in `APKBUILD` (keeping `pkgver` and bumping `pkgrel`).
3. Merge `config-mt8183-camera.fragment` into `config-postmarketos-mediatek-mt81.aarch64` (using `./scripts/kconfig/merge_config.sh` + `pmbootstrap kconfig edit linux-postmarketos-mediatek-mt81`).
4. Update checksums and build locally:
   ```sh
   pmbootstrap checksum linux-postmarketos-mediatek-mt81
   pmbootstrap build linux-postmarketos-mediatek-mt81 --arch=aarch64 --force
   ```
5. Runtime firmware note: Lenovo Chromebook Duet (`google-kukui`) already loads `kukui_scp` firmware from `firmware-google-kukui` / linux-firmware SCP path; verify `mtk-scp` boots before opening `/dev/video*`.

---

## Local Build Usage: `libcamera` SoftISP
1. Copy `0005-libcamera-simple-Enable-softISP-for-mtk-cam-p1.patch` into your local `temp/libcamera/` package directory (after Nura's existing `0001`–`0004` SoftISP patches).
2. Add it to `source="..."` in `temp/libcamera/APKBUILD` and bump `pkgrel`.
3. Update checksums and build locally:
   ```sh
   pmbootstrap checksum libcamera
   pmbootstrap build libcamera --arch=aarch64 --force
   ```

---

## Hardware Verification Notes
- **Hardware verified (`google-kukui` / `mt8183-kukui-krane-sku0`)**:
  - `cam -l` discovers both `ov8856` (rear) and `ov02a10` (front)
  - Live `libcamera` SoftISP captures: `ov8856` `3276x2464-ABGR8888/sRGB` (~37.5 fps) and `ov02a10` `1596x1200-ABGR8888/sRGB` (~30 fps)
  - PipeWire (`libspa-libcamera`) / WirePlumber / GNOME Snapshot expose both cameras automatically
""")

# ===========================================================================
# 2. upstream/linux-mainline (targeting Linux 7.x RFC on linux-media/mediatek)
# ===========================================================================

# 0000-cover-letter.txt
(mainline / "0000-cover-letter.txt").write_text("""Subject: [RFC PATCH 0/6] media: mediatek: add MT8183 ISP50 Pass 1 + SENINF and kukui-krane cameras

This RFC series introduces the MediaTek MT8183 ISP50 MIPI CSI-2 receiver
(SENINF) and Pass 1 raw/metadata ISP driver (camisp), device tree bindings,
and board enablement for the Lenovo Chromebook Duet (mt8183-kukui-krane-sku0).

Provenance & attribution:
  The isp_50 driver stack originates from MediaTek's chromeos-5.10 kernel
  (Copyright (c) 2019 MediaTek Inc.; mtk_seninf authored by Louis Kuo
  <louis.kuo@mediatek.com>) and has been forward-ported to modern mainline
  V4L2/Media-Controller APIs. Before emailing this RFC to linux-media,
  preserve original MediaTek From:/Co-developed-by:/Signed-off-by: trailers
  and add your own real-name DCO Signed-off-by:.

Summary of patches:
  1/6  media: uapi: add MediaTek ISP50 pixel and metadata formats
  2/6  dt-bindings: media: add MT8183 camisp and seninf schemas
  3/6  media: mediatek: add MT8183 SENINF CSI-2 receiver driver
  4/6  media: mediatek: add MT8183 ISP50 Pass 1 driver
  5/6  arm64: dts: mediatek: mt8183: add camisp and seninf nodes
  6/6  arm64: dts: mediatek: mt8183-kukui-krane: enable rear and front cameras

Hardware verification (Lenovo Chromebook Duet / mt8183-kukui-krane-sku0):
  - Rear camera: ov8856 (2-0010, 4-lane D-PHY) + dw9768 VCM (2-000c)
    streaming via V4L2 Request API (MT_SYSIRQ 255) and via non-request
    8-bit Bayer capture through libcamera SimplePipeline + SoftwareIsp
    (3276x2464 ABGR8888 at ~37.5 fps).
  - Front camera: ov02a10 (4-003d, 1-lane D-PHY) streaming via V4L2
    Request API and via libcamera SimplePipeline + SoftwareIsp
    (1596x1200 ABGR8888 at ~30.0 fps).
  - Verified runtime PM / CAMSYS clock gating balance across repeated streams.

Pre-submission checklist (before emailing linux-media / linux-mediatek):
  1. Re-export with your real name and reachable email (no noreply address):
       UPSTREAM_AUTHOR_NAME="Your Real Name" \\
       UPSTREAM_AUTHOR_EMAIL="you@example.com" \\
       UPSTREAM_SIGNOFF=1 ./scripts/export-upstream.sh
     and restore/preserve original MediaTek commit trailers (From / Co-developed-by / Signed-off-by).
  2. Document V4L2_PIX_FMT_MTISP_* and V4L2_META_FMT_MTISP_* formats under
     Documentation/userspace-api/media/v4l/.
  3. Validate DT schemas with `make dt_binding_check`, add a MAINTAINERS
     entry, and re-test compilation against linux-next / media/next.
  4. Follow Documentation/process/coding-assistants.rst: only a human may
     certify DCO Signed-off-by:, and the submitter must personally review,
     understand, and take full responsibility for every line and review
     iteration (note: Nura and libcamera prohibit AI-assisted submissions
     outright, so do not forward these patches there).
""")

# 0001-media-uapi-add-mtk-isp50-formats.patch
(mainline / "0001-media-uapi-add-mtk-isp50-formats.patch").write_text(
    format_patch_identity((port / "patches/0001-media-uapi-add-mtk-isp50-formats.patch").read_text())
)

# 0002-dt-bindings-media-add-mt8183-camisp-and-seninf-schemas.patch
camisp_yaml = f"""# SPDX-License-Identifier: (GPL-2.0-only OR BSD-2-Clause)
%YAML 1.2
---
$id: http://devicetree.org/schemas/media/mediatek,mt8183-camisp.yaml#
$schema: http://devicetree.org/meta-schemas/core.yaml#

title: MediaTek MT8183 ISP50 Pass 1 Camera Controller

maintainers:
  - {author_line}

description:
  MediaTek MT8183 ISP50 Pass 1 (camisp) unit receiving Bayer frames from
  SENINF over MIPI CSI-2 and outputting raw image frames and 3A/AF/LCS/LMV
  statistics via SCP composer firmware.

properties:
  compatible:
    const: mediatek,mt8183-camisp

  reg:
    maxItems: 5

  reg-names:
    items:
      - const: cam_sys
      - const: cam_uni
      - const: cam_a
      - const: cam_b
      - const: cam_c

  interrupts:
    maxItems: 4

  interrupt-names:
    items:
      - const: cam_uni
      - const: cam_a
      - const: cam_b
      - const: cam_c

  clocks:
    maxItems: 2

  clock-names:
    items:
      - const: camsys_cam_cgpdn
      - const: camsys_camtg_cgpdn

  iommus:
    maxItems: 1

  mediatek,larb:
    $ref: /schemas/types.yaml#/definitions/phandle-array
    items:
      - maxItems: 1
      - maxItems: 1
    description: Phandles to the SMI local arbiters serving CAMSYS (larb3, larb6).

  power-domains:
    maxItems: 1

  mediatek,scp:
    $ref: /schemas/types.yaml#/definitions/phandle
    description: Phandle to the MediaTek SCP remoteproc node.

  port:
    $ref: /schemas/graph.yaml#/$defs/port-base
    description: Input port connected to the SENINF subdevice output port.

required:
  - compatible
  - reg
  - reg-names
  - interrupts
  - interrupt-names
  - clocks
  - clock-names
  - iommus
  - mediatek,larb
  - power-domains
  - mediatek,scp
  - port

additionalProperties: false

examples:
  - |
    #include <dt-bindings/clock/mt8183-clk.h>
    #include <dt-bindings/interrupt-controller/arm-gic.h>
    #include <dt-bindings/memory/mt8183-larb-port.h>
    #include <dt-bindings/power/mt8183-power.h>

    camisp@1a000000 {{
        compatible = "mediatek,mt8183-camisp";
        reg = <0x1a000000 0x1000>,
              <0x1a003000 0x1000>,
              <0x1a004000 0x2000>,
              <0x1a006000 0x2000>,
              <0x1a008000 0x2000>;
        reg-names = "cam_sys", "cam_uni", "cam_a", "cam_b", "cam_c";
        interrupts = <GIC_SPI 253 IRQ_TYPE_LEVEL_LOW>,
                     <GIC_SPI 254 IRQ_TYPE_LEVEL_LOW>,
                     <GIC_SPI 255 IRQ_TYPE_LEVEL_LOW>,
                     <GIC_SPI 256 IRQ_TYPE_LEVEL_LOW>;
        interrupt-names = "cam_uni", "cam_a", "cam_b", "cam_c";
        iommus = <&iommu M4U_PORT_CAM_IMGO>;
        clocks = <&camsys CLK_CAM_CAM>, <&camsys CLK_CAM_CAMTG>;
        clock-names = "camsys_cam_cgpdn", "camsys_camtg_cgpdn";
        mediatek,larb = <&larb3>, <&larb6>;
        power-domains = <&spm MT8183_POWER_DOMAIN_CAM>;
        mediatek,scp = <&scp>;

        port {{
            endpoint {{
                remote-endpoint = <&seninf_camisp_endpoint>;
            }};
        }};
    }};
"""

seninf_yaml = f"""# SPDX-License-Identifier: (GPL-2.0-only OR BSD-2-Clause)
%YAML 1.2
---
$id: http://devicetree.org/schemas/media/mediatek,mt8183-seninf.yaml#
$schema: http://devicetree.org/meta-schemas/core.yaml#

title: MediaTek MT8183 MIPI CSI-2 SENINF Receiver

maintainers:
  - {author_line}

description:
  MediaTek MT8183 Sensor Interface (SENINF) MIPI CSI-2 D-PHY receiver and
  crossbar mux routing camera sensor streams to camisp.

properties:
  compatible:
    const: mediatek,mt8183-seninf

  reg:
    maxItems: 2

  reg-names:
    items:
      - const: base_reg
      - const: rx_reg

  interrupts:
    maxItems: 1

  clocks:
    maxItems: 2

  clock-names:
    items:
      - const: CLK_CAM_SENINF
      - const: CLK_TOP_MUX_SENINF

  power-domains:
    maxItems: 1

  ports:
    $ref: /schemas/graph.yaml#/properties/ports

required:
  - compatible
  - reg
  - reg-names
  - interrupts
  - clocks
  - clock-names
  - power-domains
  - ports

additionalProperties: false

examples:
  - |
    #include <dt-bindings/clock/mt8183-clk.h>
    #include <dt-bindings/interrupt-controller/arm-gic.h>
    #include <dt-bindings/power/mt8183-power.h>

    seninf@1a040000 {{
        compatible = "mediatek,mt8183-seninf";
        reg = <0x1a040000 0x8000>, <0x11c80000 0x6000>;
        reg-names = "base_reg", "rx_reg";
        interrupts = <GIC_SPI 251 IRQ_TYPE_LEVEL_LOW>;
        power-domains = <&spm MT8183_POWER_DOMAIN_CAM>;
        clocks = <&camsys CLK_CAM_SENINF>, <&topckgen CLK_TOP_MUX_SENINF>;
        clock-names = "CLK_CAM_SENINF", "CLK_TOP_MUX_SENINF";

        ports {{
            #address-cells = <1>;
            #size-cells = <0>;

            port@4 {{
                reg = <4>;
                endpoint {{
                    remote-endpoint = <&camisp_endpoint>;
                }};
            }};
        }};
    }};
"""

ml_0002 = [
    f"From: {author_line}",
    "Subject: [RFC PATCH 2/6] dt-bindings: media: add MT8183 camisp and seninf schemas",
    "",
    "Document the device tree bindings for the MediaTek MT8183 ISP50 Pass 1",
    "camera controller (mediatek,mt8183-camisp) and MIPI CSI-2 SENINF",
    "receiver (mediatek,mt8183-seninf).",
    "---",
]
ml_0002.extend(make_new_file_diff("Documentation/devicetree/bindings/media/mediatek,mt8183-camisp.yaml", camisp_yaml))
ml_0002.extend(make_new_file_diff("Documentation/devicetree/bindings/media/mediatek,mt8183-seninf.yaml", seninf_yaml))
(mainline / "0002-dt-bindings-media-add-mt8183-camisp-and-seninf-schemas.patch").write_text(
    format_patch_identity("\n".join(ml_0002) + "\n")
)

# 0003-media-mediatek-add-mt8183-seninf-driver.patch (pure Linux 7.x seninf)
ml_0003 = [
    f"From: {author_line}",
    "Subject: [RFC PATCH 3/6] media: mediatek: add MT8183 SENINF CSI-2 receiver driver",
    "",
    "Add the MediaTek MT8183 SENINF MIPI CSI-2 receiver subdevice driver",
    "targeting mainline V4L2 subdev pad operations.",
    "",
    "Provenance: Forward-ported from MediaTek's chromeos-5.10 driver",
    "(originally authored by Louis Kuo <louis.kuo@mediatek.com>;",
    "Copyright (c) 2019 MediaTek Inc.). Preserve original MediaTek",
    "authorship/trailers when preparing final mailing-list patches.",
    "---",
]
for f in sorted((isp_root / "seninf").glob("*")):
    if not f.is_file():
        continue
    rel = f.relative_to(port).as_posix()
    text = f.read_text()
    if f.name == "mtk_seninf.c":
        text = strip_version_ifdef(text, "7.x")
    ml_0003.extend(make_new_file_diff(rel, text))
(mainline / "0003-media-mediatek-add-mt8183-seninf-driver.patch").write_text(
    format_patch_identity("\n".join(ml_0003) + "\n")
)

# 0004-media-mediatek-add-mt8183-isp50-pass1-driver.patch (cam + Kconfig/Makefile + mediatek wiring)
ml_0004 = [
    f"From: {author_line}",
    "Subject: [RFC PATCH 4/6] media: mediatek: add MT8183 ISP50 Pass 1 driver",
    "",
    "Add the MediaTek MT8183 ISP50 Pass 1 (mtk-cam-isp) raw/metadata capture",
    "driver backed by the SCP composer firmware, and wire isp/isp_50 into",
    "drivers/media/platform/mediatek/{Kconfig,Makefile}.",
    "",
    "Provenance: Forward-ported from MediaTek's chromeos-5.10 isp_50 driver",
    "(Copyright (c) 2019 MediaTek Inc.). Preserve original MediaTek",
    "authorship/trailers when preparing final mailing-list patches.",
    "---",
]
for f in [isp_root / "Kconfig", isp_root / "Makefile"] + sorted((isp_root / "cam").glob("*")):
    if f.is_file():
        text = f.read_text()
        if f.name == "mtk_cam.c":
            text = strip_version_ifdef(text, "7.x")
        ml_0004.extend(make_new_file_diff(f.relative_to(port).as_posix(), text))
wire_body = strip_header((port / "patches/0002-media-mediatek-wire-isp50.patch").read_text())
(mainline / "0004-media-mediatek-add-mt8183-isp50-pass1-driver.patch").write_text(
    format_patch_identity("\n".join(ml_0004) + "\n" + wire_body)
)

# 0005 and 0006 split from 0003-arm64-dts-mediatek-mt8183-krane-cameras.patch
dts_chunks = split_by_file((port / "patches/0003-arm64-dts-mediatek-mt8183-krane-cameras.patch").read_text())

ml_0005_hdr = (
    f"From: {author_line}\n"
    "Subject: [RFC PATCH 5/6] arm64: dts: mediatek: mt8183: add camisp and seninf nodes\n\n"
    "Add the camisp Pass 1 and seninf MIPI CSI-2 receiver nodes to mt8183.dtsi\n"
    "and shared camera pinctrl groups to mt8183-kukui.dtsi.\n"
    "---\n"
)
(mainline / "0005-arm64-dts-mediatek-mt8183-add-camisp-and-seninf.patch").write_text(
    format_patch_identity(
        ml_0005_hdr
        + dts_chunks["arch/arm64/boot/dts/mediatek/mt8183.dtsi"]
        + dts_chunks["arch/arm64/boot/dts/mediatek/mt8183-kukui.dtsi"]
    )
)

ml_0006_hdr = (
    f"From: {author_line}\n"
    "Subject: [RFC PATCH 6/6] arm64: dts: mediatek: mt8183-kukui-krane: enable rear and front cameras\n\n"
    "Wire the rear OV8856 + DW9768 VCM (i2c2) and front OV02A10 (i2c4) sensors\n"
    "to seninf on mt8183-kukui-krane.dtsi.\n"
    "---\n"
)
(mainline / "0006-arm64-dts-mediatek-mt8183-kukui-krane-enable-cameras.patch").write_text(
    format_patch_identity(
        ml_0006_hdr + dts_chunks["arch/arm64/boot/dts/mediatek/mt8183-kukui-krane.dtsi"]
    )
)

print("Exported Nura and Linux Mainline patch trees successfully.")
PY
