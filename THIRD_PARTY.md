# Third-party components

## Scope of the MIT license

`LICENSE` is the standard MIT text and covers **this repository's own work only**: the KernelSU
modules, the probe/benchmark tools, the deployer scripts, and the documentation.

Everything listed below is somebody else's work, is **not** covered by that MIT grant, and
keeps its own license and copyright. If you only want to reuse one of those pieces, follow the
upstream link, not `LICENSE`.

---

This repository's own code is MIT (see `LICENSE`). The following third-party material is
included or referenced; each keeps its original license and copyright.

## `驱动模块/libvulkan_panfrost-mesa26.3.1-aarch64.so` and the driver inside `驱动模块/*.zip`

**Mesa / PanVK** — MIT License, Copyright (C) 2014-2026 the Mesa contributors
(Collabora, Arm, and others).

* Upstream: <https://gitlab.freedesktop.org/mesa/mesa>
* This particular build comes from <https://github.com/zenithblue-oss/panvk-kbase-android>,
  release `panvk-kbase-v26.3.1`, asset `libvulkan_panfrost-android-aarch64.so`.
* Version string in the binary: `Mesa 26.3.0-devel (git-795ca7ff3e, p0175, 2026-10-31)`.
* sha256: `62c2b3f98ca987d5ab50b6f01e2d2c1c5b3ee995fe93666aa5da9415f65c3348`

It is redistributed here unchanged, under the MIT license it was built with. If you are the
maintainer of that fork and want it removed from this repository, open an issue.

## `驱动模块/libvulkan_panfrost-f4343750-tiler16.so`

A **one-instruction modified** copy of the PanVK library that ships inside the iDroid APK
(Mesa `27.0.0-devel`, git `f43437501d`). Still Mesa, MIT. The modification is documented in
`src/patch_driver.py`; it is provided for research only — it does **not** make the device work
(see `docs/02-…`), it only gets one step further.

## `evidence/vendor-headers/*.h`

ARM Mali kbase UAPI headers, taken verbatim from the vendor kernel module source:

* <https://github.com/OnePlusOSS/android_vendor_mediatek_kernel_modules_mt6895>
  branch `oneplus/mt6895_s_12.1_oneplus_ace_race`,
  `vendor/mediatek/kernel_modules/gpu/gpu_mali/mali_valhall/mali-r32p1/.../include/uapi/gpu/arm/midgard/`
* `mali_kbase_ioctl.h`, `csf/mali_kbase_csf_ioctl.h` (saved as `csf_ioctl.h`).

These are included **for interoperability and documentation** — they describe the ABI this work
targets. They are not used to build anything that is redistributed here. ARM's own terms apply;
if that is a problem, delete `evidence/vendor-headers/` — the documentation quotes the relevant
struct layouts inline.

## KernelSU

The module runs inside [KernelSU](https://github.com/tiann/KernelSU) (GPL-2.0). Nothing from
KernelSU is bundled; the module only follows its module format.

## iDroid

`dev.idroid.panel` (<https://github.com/tiann/iDroid>) is not redistributed. The module only
replaces one shared library inside an installed copy on the user's own device.
