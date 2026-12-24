# src/ — 诊断工具与二进制补丁

四个 C 程序和一支 Python 脚本。前四个用 NDK 交叉编译成 Android arm64 可执行文件，
放设备上以 root 运行；`patch_driver.py` 在 PC 上跑。

| 文件 | 作用 | 运行位置 |
|---|---|---|
| `probe.c` | 按不同**请求大小**试 kbase ioctl，确定本机 UAPI 真实 ABI（tiler heap / queue group / 版本握手 / JIT / exec） | 设备 root |
| `csif.c` | 调 `CS_GET_GLB_IFACE`，打印 `group_num`、`total_stream_num`、`streams[0].features`，并换算成 PanVK 会得到的 `cs_reg_count` / `scoreboard_slot_count` | 设备 root |
| `vkprobe.c` | 无 loader 的 Vulkan 探针：`dlopen` 指定 ICD → `vk_icdGetInstanceProcAddr` → instance → physical device → **`vkCreateDevice`**，打印 driverID/版本/关键 feature | 设备 root |
| `vkclear.c` | 功能自检：建图 → GPU 清屏 → 拷回 → **逐像素校验**。不需要 shader 编译器 | 设备 root |
| `patch_driver.py` | 在预编译 `libvulkan_panfrost.so` 上把 `CS_TILER_HEAP_INIT` 从 24 字节改成 16 字节（等价源码补丁） | PC |

## 为什么要绕开系统 Vulkan loader

很多 Android ROM 的 loader 无视 `VK_ICD_FILENAMES`，强制加载厂商驱动（本机实测会加载
`vulkan.mali.so`，报 Vulkan 1.1.177）。所以 `vkprobe`/`vkclear` 自己 `dlopen` 目标 `.so`，
通过 `vk_icdGetInstanceProcAddr` 直接驱动它 —— 这也是 iDroid 里 libadrenotools 的做法。

依赖：`vkprobe`/`vkclear` 链接 `-ldl`；驱动本身 `DT_NEEDED` 里有 `libc++.so`、`libhardware.so`、
`libnativewindow.so`、`libsync.so`，这些由设备系统提供（`/system/lib64`）。

## 编译

```sh
export ANDROID_NDK_HOME=/path/to/android-ndk-r29
scripts/build-tools.sh          # -> tools/
```

## patch_driver.py 在改什么

```
0x105E894  mov  w1, #0x8030
0x105E89C  movk w1, #0xc018, lsl #16     ; 0xC0188030 = _IOWR(0x80,48,24)
```
改成

```
0x105E89C  movk w1, #0xc010, lsl #16     ; 0xC0108030 = _IOC(RW,0x80,48,16)
```

机器码 `0x72B80301 → 0x72B80201`，文件偏移 `0x105A89C`。脚本会先校验这一条和它前面那条
`mov w1,#0x8030`，不匹配就拒绝写入 —— 换一个 Mesa 版本后偏移会变，此时应当改源码而不是改二进制。

注意：**这一步不足以让设备工作**，见 [`../docs/01-技术报告.md`](../docs/01-技术报告.md) 第 3 节。
