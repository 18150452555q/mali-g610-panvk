# PanVK on Mali-G610 (MT6895 / Dimensity 8100) — kbase, UAPI 1.5

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Device](https://img.shields.io/badge/device-Mali--G610%20%2F%20MT6895-blue.svg)](#)
[![kbase UAPI](https://img.shields.io/badge/kbase%20UAPI-1.5-green.svg)](#)

**直接下载**（`v1.0`）：[Releases](https://github.com/18150452555q/mali-g610-panvk/releases/tag/v1.0) 里的 `panvk_g610_kernelsu_module.zip` / `idroid_reap_kernelsu_module.zip` / `PanVK_G610_one_click_deploy.zip`。也可以直接从仓库拿：或从仓库里拿 —— 驱动 [`驱动模块/panvk_g610_kernelsu_module.zip`](驱动模块/panvk_g610_kernelsu_module.zip)、回收器 [`修复内存泄露/idroid_reap_kernelsu_module.zip`](修复内存泄露/idroid_reap_kernelsu_module.zip)、Windows 一键 [`一键部署/PanVK_G610_一键部署包.zip`](一键部署/PanVK_G610_一键部署包.zip)。

Getting Mesa's **PanVK** Vulkan driver to actually run on a MediaTek Dimensity 8100
(Redmi Note 11T Pro+, `xagapro`) — ARM Mali-G610 MC6 behind the vendor **kbase** node
(`/dev/mali0`), kernel `5.10.168-android12-9`, kbase **UAPI 1.5** (Mali r32p1 DDK, CSF 1.1.0).

This repo contains the working KernelSU module, the diagnosis tools, the failure analysis,
and the raw evidence — everything needed to reproduce or continue the work.

> 中文说明见下方「中文」一节。KernelSU 模块与一键部署脚本在 [`驱动模块/`](驱动模块/)。

---

## What this is

The iDroid app (`dev.idroid.panel`) ships a PanVK build (**Mesa 27.0.0-devel, git `f43437501d`**)
that **cannot create a Vulkan device** on this GPU: it fails with two independent problems.
After fixing both, PanVK renders correctly. This repo pins down exactly what was wrong and
ships a driver that works.

| stage | result |
|---|---|
| iDroid stock PanVK (`f4343750`) | `vkCreateDevice` → `VK_ERROR_INITIALIZATION_FAILED`, app logs `no graphics device (status 5)` |
| + 16-byte `CS_TILER_HEAP_INIT` fix | still fails: hardware reports `CS_FATAL ... 0x49 (FATAL_CS_INVALID_INSTRUCTION)` |
| **Mesa 26.3.0-devel (`panvk-kbase` branch)** | `vkCreateDevice` → `VK_SUCCESS`; GPU clear + read-back **4096/4096 pixels correct** |

`vkCreateDevice` succeeding is one thing; actually rendering is another, so the self-test in this
repo does a real GPU round-trip (clear an image on the GPU, copy it back, verify every pixel)
and needs no shader compiler.

## Two problems, both confirmed on hardware

### 1. `CS_TILER_HEAP_INIT` size — 24 bytes vs 16 bytes

kbase dispatches ioctls on the size encoded in the ioctl command, so the number and the struct
size must both match. UAPI 1.6+ added `buf_desc_va` (24-byte union); **UAPI 1.5 has a 16-byte
union**. The fork sends 24 bytes → `ENOTTY`.

Measured on the device (`tools/probe`, see [`evidence/logs/ioctl-probe.txt`](evidence/logs/00-session-transcript.txt)):

```
TILER_HEAP_INIT 24 bytes  cmd=0xc0188030  ret=-1 errno=25 (ENOTTY)
TILER_HEAP_INIT 16 bytes  cmd=0xc0108030  ret= 0   heap_va=0x7f00000000 first_chunk=0x7f00002000
TILER_HEAP_INIT 32/40/8   ENOTTY
CS_QUEUE_GROUP_CREATE 112 / 40  ENOTTY      32 bytes @ nr 42  ret= 0
```

Kernel agrees: `mali 13000000.mali: Unknown ioctl 0xc0188030 nr:48`.

Vendor header confirms the layout — [`evidence/vendor-headers/csf_ioctl.h`](evidence/vendor-headers/csf_ioctl.h):

```c
union kbase_ioctl_cs_tiler_heap_init {   /* 16 bytes, no buf_desc_va */
    struct { __u32 chunk_size, initial_chunks, max_chunks;
             __u16 target_in_flight; __u8 group_id, padding; } in;
    struct { __u64 gpu_heap_va, first_chunk_va; } out;
};
#define KBASE_IOCTL_CS_QUEUE_GROUP_CREATE  _IOWR(0x80, 42, 以上 union)   /* 32 bytes */
```

Fix for source builds: [`patches/0001-kbase-add-r32p1-UAPI-1.5-CSF-compat.patch`](patches/0001-kbase-add-r32p1-UAPI-1.5-CSF-compat.patch)
(24 B → fall back to 16 B on `ENOTTY`). For a prebuilt binary, [`src/patch_driver.py`](src/patch_driver.py)
does the same with one instruction (`movk w1,#0xc018` → `#0xc010`, file offset `0x105A89C`).

### 2. CS instruction stream vs CSF 1.1.0 firmware

With problem 1 fixed, `vkCreateDevice` gets further and then the **firmware** rejects the command
stream that `init_subqueue()` submits:

```
dmesg: mali 13000000.mali: Ctx ... Group 0 CSG 4 CSI: 0
       CS_FATAL.EXCEPTION_TYPE: 0x49 (FATAL_CS_INVALID_INSTRUCTION)
logcat: kbase: queue group 0: queue fault (type 1), status 0x00000049
        panvk_vX_gpu_queue.c:588: Failed to initialize subqueue 0
```

The common cause (a collapsed register space) was ruled out — the CS interface is healthy:
`cs_reg_count 96`, `scoreboard_slot_count 8`, `csg_slot_count 8`, `glb_version 0x01010000`
(CSF 1.1.0), see [`evidence/logs/cs-get-glb-iface.txt`](evidence/logs/00-session-transcript.txt).
So this is a driver/firmware generation mismatch, not a constant that can be patched.

**Mesa 26.3.0-devel** (`panvk-kbase` branch) handles both natively — its own log says
`tiler_heap_init layout=16 bytes` and `queue_group_create layout=32 bytes`.

## Install

### A. KernelSU modules (recommended)

Two **independent** modules — install one or both, uninstall them separately:

| zip | what | uninstall restores |
|---|---|---|
| `驱动模块/panvk_g610_kernelsu_module.zip` | the driver | iDroid's own `.so` + `AUTO` |
| `修复内存泄露/idroid_reap_kernelsu_module.zip` | iDroid session reaper (see Performance) | just stops the watchdog |

So if iDroid ever fixes its session leak, drop `idroid_reap` and keep the driver.

In **KernelSU → Modules → install from file**, pick each zip, then **reboot**.

Module ids: `panvk_g610` (driver, sets `gpu_driver_mode=PANVK`) and `idroid_reap` (reaper). Both are listed in KernelSU's module list after install.

What it does:

| when | action |
|---|---|
| every boot | if iDroid's `libvulkan_panfrost.so` is not this module's build, replace it; force `gpu_driver_mode=PANVK` |
| first run | backs up iDroid's own driver to `/data/adb/panvk_g610/`, writes a rescue script `restore.sh` |
| uninstall | restores iDroid's driver and `AUTO` (KernelSU runs this at the **next boot**) |

So an iDroid update that overwrites the driver is healed automatically at the next boot
(verified by simulating it). The driver file lives in the app's `nativeLibraryDir`
(`extractNativeLibs=true`), not in `/vendor`, because that is where iDroid's libadrenotools
path loads it from.

### B. One-click over USB (no reboot)

Unzip `一键部署/PanVK_G610_一键部署包.zip` and double-click **`一键部署.bat`** (Windows).
It finds adb, checks root, installs the module, **activates it immediately**, prints status and
restarts iDroid. Optional: `set ADB=<path to adb.exe>`, `-Serial <serial>`.

### Verify

```sh
adb shell su -c '/data/adb/modules/panvk_g610/bin/panvkctl test'
```

Expect:

```
pixels matching the cleared colour: 4096 / 4096
RESULT: GPU round-trip OK -- the driver renders.
```

### Roll back

1. KernelSU → Modules → uninstall `panvk_g610` (driver) and/or `idroid_reap` (reaper) → **reboot**, or
2. `adb shell su -c 'sh /data/adb/panvk_g610/restore.sh'` (works even if the module dir is gone), or
3. reinstall iDroid (`adb install -r`) — the APK's libs overwrite it.

Original driver backup: `/data/adb/panvk_g610/orig-libvulkan_panfrost.so`
(18,916,832 bytes, sha256 `41e87601…` = iDroid's stock Mesa 27.0.0-devel `f43437501d`).

## Repository layout

Three top-level folders are what most people want — each is self-contained, with its own
README (install / verify / rollback) and a list of the pitfalls hit while building it:

```
README.md                     this file
校验和.txt                     sha256 of every released artifact

驱动模块/                      ★ the driver module (install this)
  README.md                     what it fixes, how to install/verify/rollback, 10 pitfalls
  panvk_g610_kernelsu_module.zip
  libvulkan_panfrost-mesa26.3.1-aarch64.so      the driver inside the module
  libvulkan_panfrost-f4343750-tiler16.so        research only: patched old fork, still fails
  源码/                          the module + tool sources, kept in step with the zip

修复内存泄露/                   ★ iDroid session reaper module (independent)
  README.md                     the leak, the thresholds, 7 pitfalls
  idroid_reap_kernelsu_module.zip
  源码/                          the module sources, kept in step with the zip

一键部署/                       ★ one-click Windows installer (installs both, no reboot)
  README.md
  一键部署.bat
  configure.ps1
  一键部署说明.md                                 end-user instructions
  PanVK_G610_一键部署包.zip                        self-contained package of the above

docs/                         analysis (01-03), history (04-05), performance (06),
                              version comparison (07), release notes (08), repo meta (09)
patches/                      the r32p1 UAPI-1.5 source patch + how to apply it
module/panvk_g610/            KernelSU module source: the driver
module/idroid_reap/           KernelSU module source: the reaper
module/build_module.py        packs either/both module trees into installable zips
src/                          C probes, the benchmark, and the binary patch tool
scripts/                      build helpers, device-side install/rollback/verify, reaper
evidence/                     vendor UAPI headers and captured logs (the raw findings)
```

Rebuilding the probes and the modules: see [`docs/03-复现与验证.md`](docs/03-复现与验证.md).

## Status: 0.13.0 ships a working driver — the driver module is now optional

iDroid `0.13.0-98-ge0f0716f` (2026-12-29) bundles **Mesa 27.0.0-devel `git-9b6ad8beea`**, and it
**works on this GPU**: `vkCreateDevice -> VK_SUCCESS`, and our pixel self-test gives 4096/4096.
Upstream evidently adopted the same 24-byte → 16-byte fallback this repo documented.

| version | bundled PanVK | `vkCreateDevice` |
|---|---|---|
| `0.12.0-135` | Mesa 27 `f43437501d` | fails |
| `0.12.0-330` | Mesa 27 `94ae1fa154` | fails (still 24-byte tiler-heap) |
| **`0.13.0-98`** | **Mesa 27 `9b6ad8beea`** | **works** |

So **`驱动模块/` is now a fallback, not a requirement**. If you are on 0.13.0+, keep it disabled:

```sh
touch /data/adb/modules/panvk_g610/disable_apply     # boots skip the swap
# to go back if a future update regresses:
rm /data/adb/modules/panvk_g610/disable_apply && /data/adb/modules/panvk_g610/bin/panvkctl apply
```

`修复内存泄露/` is **still required**: the session leak is unchanged (112 sessions within 15 s of
launch on 0.13.0, plateau 160–190), and that is what makes it stutter, not the driver.

Details and numbers: [`docs/10-0.13.0-官方驱动已可用.md`](docs/10-0.13.0-官方驱动已可用.md).

## What the app still gets wrong (0.13.0-100, measured)

[`docs/12-作者遗留bug清单.md`](docs/12-作者遗留bug清单.md) has the full evidence. Summary:

* **Session leak is the whole story.** 136–190 `libikernel.so` sessions, each ~13 MB **Pss**
  (RSS looks like 14.8 GB but they share one iOS runtime), ~2000–2700 threads total,
  **1.87 GB Pss** at 136 sessions. They all die together, so there is no gentle option —
  only `force-stop`.
* **It takes the rest of the phone down with it.** LMKD kills unrelated system services:
  `Kill 'com.modemdebug' ... reason: device is in direct reclaim and thrashing (22%)`,
  then `gnss.polaris` / `ModemDebugService` keep getting rescheduled for mem-pressure-event.
* **Not bugs** (checked and ruled out): `gpuhost` shows 1.6 GB RSS in some moments but its
  **Pss is 85 MB** — that was page cache, reclaimed under pressure. The 28 GB data directory
  is the iOS rootfs, not garbage.
* One low-severity oddity: `MTLCompilerService` is denied `FIOMAPSRANGES` on its own
  `/proc/<pid>/maps` by SELinux. Seen once, no compiler errors afterwards, so it has a
  fallback — but it is the first place to look if shaders ever misbehave.

## Performance — where the stutter actually comes from

Measured on this device (details and raw numbers in [docs/06-性能分析.md](docs/06-性能分析.md)):

* **The driver is not the bottleneck.** Fill 17–61 Gpix/s, copy 12–18 GB/s, 0.13–0.22 ms per
  empty frame submit (4500+ fps ceiling).
* **iDroid leaks session processes.** Ten seconds after launch it has forked 107
  libikernel.so sessions, each a full 16-thread sandbox; it grows to 173+ and eats over 2 GB.
  Idle RAM went 2652 MB -> 53 MB. Under that pressure GPU buffer copies drop ~33%.
  m force-stop dev.idroid.panel reclaims all of it at once (352 MB -> 2709 MB free).
  Use `panvkctl reap` (shipped in the module) — it refuses to act while iDroid is in the
  foreground, so it will not kill a session you are using.
* **Mesa's shader cache never initialises** here: `Failed to create //.cache` because
  `XDG_CACHE_HOME` is unset, so every process recompiles every shader on cold start.
  Worth setting to a writable dir on the iDroid side.
* **The CPU is not the problem either, but it is not idle.** Measured on 0.13.0: loadavg
  13.7/18.7/21.6 on 8 cores while only 1 task was runnable -- 11 were in D state waiting on
  swap I/O and `kswapd0` was burning 250% CPU. Cleaning up (reap + stop background apps)
  took available RAM 2039 -> 4354 MB, swap 2956 -> 1606 MB and CPU PSI avg10 6.10% -> 1.05%.
  `scripts/prepare-gaming.sh` does exactly that. Also note the CPU frequency ceiling is
  locked below spec (1400/2550/2350 MHz vs 2000/2850/2850) and root cannot raise it.
  See `docs/11-为什么卡-CPU与内存实测.md`.
* **Do not touch the GPU clock.** `devfreq` reports `max 747 MHz governor dummy` but the real
  DVFS is MediaTek's gpufreq and reaches 852 MHz under load. Pinning min to 747 and switching to
  `performance` made fill rate *worse* (61.5 -> 44.4 Gpix/s).
* One optimisation was tested and **rejected**: `PANVK_KBASE_COHERENT_POOLS=1` looked 11% faster
  in interleaved runs, but the driver then logs `needs CSF and ACE-Lite or ACE` — this GPU has no
  IO coherency, so the knob is inert and the gain was noise.
## Caveats

* The working driver is a **third-party prebuilt** binary from
  [`zenithblue-oss/panvk-kbase-android`](https://github.com/zenithblue-oss/panvk-kbase-android)
  (Mesa, MIT). We verified it on this exact device but did not compile it. Building from source
  is documented (`pc_build_and_package.sh` from the original handoff, or the chroot route in the docs).
* Known noisy warnings, harmless for our self-test:
  `u_gralloc_get_buffer_basic_info failed`, `[P0A-V19-FULLPLANE] mapper load failed`.
  They affect **importing external buffers** (video / composer surfaces), not our own allocations.
* `MEM_EXEC_INIT` returns `EPERM` on this kernel; executable BOs fall back to SAME_VA. Render
  works anyway.
* Not affiliated with ARM, MediaTek, Xiaomi, Mesa, iDroid or KernelSU. Tested on one unit;
  other Mali-G610/G710/G715 + kbase UAPI 1.5 devices may behave differently.

## Credits

* Mesa / PanVK — Collabora, Arm, and the Mesa contributors.
* [`JimVulkan/mali-panvk`](https://github.com/JimVulkan/mali-panvk) — the kbase-backed fork
  the original task targeted (`f43437501d`).
* [`zenithblue-oss/panvk-kbase-android`](https://github.com/zenithblue-oss/panvk-kbase-android) —
  the Mesa 26.3.0-devel build that works on r32p1.
* Vendor UAPI headers from OnePlusOSS `android_vendor_mediatek_kernel_modules_mt6895`
  (branch `oneplus/mt6895_s_12.1_oneplus_ace_race`, Mali r32p1).
* iDroid (`tiann/iDroid`) — the app the driver plugs into.

## 中文

这是在 **Redmi Note 11T Pro+（MT6895 / Mali-G610 MC6，kbase UAPI 1.5）** 上把 Mesa **PanVK**
真正跑通的完整记录与成品。

**结论**：iDroid 自带的 PanVK（Mesa 27.0.0-devel `f43437501d`）在这台机器上有两个问题 ——
① `CS_TILER_HEAP_INIT` 发 24 字节请求，本机内核只认 **16 字节**（`ENOTTY`，已用设备上的
探针逐字节证实）；② 修掉 ① 之后硬件报 `FATAL_CS_INVALID_INSTRUCTION`（CS 指令流与
CSF 1.1.0 固件不匹配）。换成 **Mesa 26.3.0-devel（`panvk-kbase` 分支）** 两个问题都没有，
`vkCreateDevice` 成功且 GPU 清屏回读 **4096/4096** 像素正确。

**用法**：仓库里有三个目录，直接照名字用就行：

| 目录 | 是什么 | 怎么用 |
|---|---|---|
| `驱动模块/` | 修 PanVK（必需） | 装里面的 `panvk_g610_kernelsu_module.zip` |
| `修复内存泄露/` | 回收 iDroid 泄漏的会话进程 | 装里面的 `idroid_reap_kernelsu_module.zip` |
| `一键部署/` | Windows 一键装上面两个（免重启） | 解压后双击 `一键部署.bat` |

两个模块**互相独立**：iDroid 官方哪天修好了会话泄漏，只卸载 `idroid_reap` 即可，驱动不受影响。
每个目录里的 `README.md` 都写了「装/验证/回滚」和**踩过的坑**。

**最新版实测（`0.12.0-330-g3b16fdf4`，2026-12-26）：两个问题都没修** ——
驱动仍然发 24 字节 tiler heap 请求导致 `vkCreateDevice` 失败；会话泄漏 90 秒涨到 187 个。
详见 `docs/07-新版对比-2026-12-26.md`。

模块每次开机自动检查并修复被 app 升级覆盖的驱动；卸载时自动还原原驱动与 `AUTO` 设置。

**性能**：实测驱动本身不是瓶颈（填充 17–61 Gpix/s、拷贝 12–18 GB/s、每帧提交 0.13–0.22 ms）。"卡" 的主因是 iDroid 启动后 10 秒内泄漏出 107 个会话进程、涨到 173 个，把 2.6 GB 空闲内存吃到 53 MB；m force-stop 一次能回收 2.3 GB。模块自带 panvkctl reap 可安全回收（iDroid 在前台时不动手）。**不要锁 GPU 频率**——实测会更慢。详见 docs/06-性能分析.md。

**自检**：

```sh
adb shell su -c '/data/adb/modules/panvk_g610/bin/panvkctl test'
```

看到 `RESULT: GPU round-trip OK -- the driver renders.` 即成功。

## License

Our own code (module, tools, scripts, docs): **MIT**, see [`LICENSE`](LICENSE).
Bundled third-party components keep their own licenses — see [`THIRD_PARTY.md`](THIRD_PARTY.md).
