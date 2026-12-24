# evidence/ — 原始证据

这里是结论的出处，全部来自真机实测（Redmi Note 11T Pro+ / MT6895 / Mali-G610 MC6）。

## `logs/`

| 文件 | 内容 |
|---|---|
| `00-session-transcript.txt` | 一次完整会话：kbase ioctl ABI 试探 → CS 接口参数 → Mesa 26.3.0 设备创建 → 真实渲染回读 → Mesa 27.0.0-devel+16B 补丁仍失败 |
| `dmesg-mali.txt` | 内核侧记录：`Unknown ioctl 0xc0188030 nr:48`（24 字节 tiler heap 被拒）、`CS_FATAL.EXCEPTION_TYPE: 0x49 (FATAL_CS_INVALID_INSTRUCTION)` |
| `logcat-mesa.txt` | 用户态：Mesa 日志、`tiler_heap_init layout=16 bytes`、`queue_group_create layout=32 bytes`、iDroid 的 `the GPU's host is up (PanVK, EXPERIMENTAL)` |

⚠️ `logcat-mesa.txt` 里含大量 `vendor.mesa.panvk.*` 的 `Access denied finding property`
—— 那是 app 域读不到 vendor 属性导致的**正常现象**，不是错误。

## `vendor-headers/`

从 OnePlusOSS 的 MT6895 厂商 GPU 驱动源码（分支 `oneplus/mt6895_s_12.1_oneplus_ace_race`，
Mali r32p1）里取出的 UAPI 头，是"16 字节 / nr 42"这些数字的权威出处：

* `mali_kbase_ioctl.h` — `KBASE_IOCTL_GET_GPUPROPS` 的方向位、`MEM_*` 结构
* `csf_ioctl.h` — 原文是 `include/uapi/gpu/arm/midgard/csf/mali_kbase_csf_ioctl.h`；
  `union kbase_ioctl_cs_tiler_heap_init`（16 字节）、
  `union kbase_ioctl_cs_queue_group_create` + `KBASE_IOCTL_CS_QUEUE_GROUP_CREATE`（nr 42 / 32 字节）、
  `union kbase_ioctl_cs_get_glb_iface`、以及文件头部的 UAPI 版本变更记录（1.1 → 1.5）

这些头仅用于**说明 ABI**，不参与构建。许可说明见 [`../THIRD_PARTY.md`](../THIRD_PARTY.md)。
如果你只想看结论，[`../docs/01-技术报告.md`](../docs/01-技术报告.md) 里已经内联了关键片段。

## 复现

见 [`../docs/03-复现与验证.md`](../docs/03-复现与验证.md)。所有数字都可以用 `tools/` 里的探针重新测出来。
