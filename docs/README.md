# 文档索引

| 文档 | 内容 | 适合谁 |
|---|---|---|
| [`01-技术报告.md`](01-技术报告.md) | **主线**：问题、实测证据、两个根因、最终方案、时间线 | 想快速了解"到底怎么回事" |
| [`02-原理-ioctl-ABI-与-CS-固件.md`](02-原理-ioctl-ABI-与-CS-固件.md) | 为什么 ioctl 的 size 也算身份、CSF/CS 指令流、固件异常码、iDroid 的加载路径 | 想把这套方法用到别的设备 |
| [`03-复现与验证.md`](03-复现与验证.md) | 从零复现：探针用法、模块安装、编工具、重打模块、自建编译环境 | 想自己跑一遍 |
| [`04-原始交接文档.md`](04-原始交接文档.md) | 上一轮在手机沙盒里做的静态分析（原始材料，未修改） | 想追溯推理过程 |
| [`05-实机验证记录-2026-12-25.md`](05-实机验证记录-2026-12-25.md) | 本次上机验证的完整记录（含当时的第一版结论） | 想核对每一步的原始输出 |
| [`06-性能分析.md`](06-性能分析.md) | “卡”的实测定位：iDroid 会话泄漏、shader 缓存、GPU 调频陷阱、被否掉的优化 | 想让它更流畅 |

## 一分钟版本

1. iDroid 自带的 PanVK（Mesa 27.0.0-devel `f43437501d`）在这台 G610 上建不出 Vulkan 设备。
2. 原因一：`CS_TILER_HEAP_INIT` 发 24 字节，本机内核只认 **16 字节**（UAPI 1.5）→ `ENOTTY`。
3. 原因二：修好①后，CS 指令流被 **CSF 1.1.0 固件**判为 `FATAL_CS_INVALID_INSTRUCTION`。
4. 解决：换 **Mesa 26.3.0-devel（panvk-kbase）** —— 设备创建成功，GPU 清屏回读 **4096/4096** 正确。
5. 落地：KernelSU 模块接管 iDroid 的驱动槽位，开机自愈、卸载还原。

## 术语

| 缩写 | 含义 |
|---|---|
| kbase | ARM 专有 Mali 内核驱动（`/dev/mali0`），不是开源的 panthor/panfrost |
| UAPI | 内核与用户态之间的 ioctl 接口版本号（本机 1.5） |
| CSF | Command Stream Frontend：由固件解释命令流的 GPU 前端 |
| CS | command stream，驱动生成、固件解释的指令序列 |
| CSG / CS / CSI | command stream group / command stream / interface 槽位 |
| DDK | 厂商驱动开发包，r32p1 是本机的代际 |
