# 02 · 原理：kbase ioctl ABI 与 CS 指令流

本文把这次踩到的两个坑讲透，方便后来者复用到别的 Mali + kbase 设备上。

---

## 1. kbase 的 ioctl 分发：为什么"大小也算身份"

Linux 的 ioctl 号是 32 位：

```
bits 31-30  dir   (00 none, 01 write, 10 read, 11 read|write)
bits 29-16  size  (参数结构体大小)
bits 15-8   type  (驱动的魔数，kbase 是 0x80)
bits  7-0   nr    (命令号)
```

kbase 的 `kbase_ioctl` 用一张表按 **nr** 查处理函数，但每个处理函数还会**校验 size**
（很多地方是 `if (_IOC_SIZE(cmd) != sizeof(struct ...)) return -ENOTTY`）。
所以 **nr 对、size 不对 = `ENOTTY`（25）**，和"这个 ioctl 不存在"是一样的错误码 —— 这就是为什么
它极易被误判成"内核不支持该功能"。

这就是本次问题一的本质：

| ioctl | nr | UAPI 1.5 | 新 DDK | 结果 |
|---|---|---|---|---|
| `CS_TILER_HEAP_INIT` | 48 | **16 字节** | 24 字节（多了 `buf_desc_va`） | 24 → `ENOTTY`；16 → 成功 |
| `CS_QUEUE_GROUP_CREATE` | 42 | **32 字节** | 112 / 40 字节（多 `padding[8]` / `dvs_buf`） | 112/40 → `ENOTTY`；42/32 → 成功 |
| `GET_GPUPROPS` | 3 | 16 字节 | 16 字节 | 一致，但**方向必须是 `_IOW`** |

### 1.1 怎么快速判定一个 ioctl 的真实大小

不要猜，直接问内核。写个几十行的 C 程序，按不同 size 依次试，看哪个返回 0：

```c
#define CMD(dir, nr, sz) ((unsigned long)((dir) | ((unsigned long)(sz) << 16) | \
                                           (0x80UL << 8) | (nr)))
ioctl(fd, CMD(0xC0000000 /*RW*/, 48, 16), &req);   /* 16 -> 0    */
ioctl(fd, CMD(0xC0000000 /*RW*/, 48, 24), &req2);  /* 24 -> -1 ENOTTY */
```

`ENOTTY` = 内核没有这个 (nr, size) 组合；`EINVAL`/`ENOMEM` = 组合对但参数/资源有问题。
这个区分非常有用：**`ENOTTY` 说明是 ABI 问题，`EINVAL` 才说明是参数问题。**

同时看 `dmesg`：kbase 对未知 ioctl 会打印一行

```
mali 13000000.mali: Unknown ioctl 0xc0188030 nr:48
```

把 `0xc0188030` 拆开就是：dir=RW、size=0x18=24、type=0x80、nr=0x30=48。一眼就知道内核不认识 24 字节版本。

> 完整可运行的探针见 [`../src/probe.c`](../src/probe.c)，输出见
> [`../evidence/logs/00-session-transcript.txt`](../evidence/logs/00-session-transcript.txt)。

### 1.2 初始化顺序同样重要

PanVK 的 kbase 后端按下面顺序建上下文，顺序错了会得到**误导性**的错误：

```
CSF_VERSION_CHECK {1,21}   -> 内核返回 {1,5}           (拿到真实 UAPI 版本)
SET_FLAGS                  -> 必须先做
mmap(tracking page, 3<<12) -> 必须在 SET_FLAGS 之后     (早了会 EPERM，之后所有 MEM_ALLOC 都 EINVAL)
MEM_JIT_INIT               -> CSF 需要，否则 CS_TILER_HEAP_INIT 一律 ENOMEM
MEM_EXEC_INIT              -> 可选（本机返回 EPERM，不影响渲染）
GET_GPUPROPS               -> 查 GPU 属性（判断 arch / model / variant）
CS_GET_GLB_IFACE           -> 查 CS 接口（寄存器数 / scoreboard 数 / CSG 数）
```

"tracking page 要放在 `SET_FLAGS` 之后"这条尤其坑：放早了不是直接失败，而是留下一个半初始化的
上下文，之后**每一次** `MEM_ALLOC` 都返回 `EINVAL`，看上去像分配参数错了。

### 1.3 方向位（dir）也要对

`GET_GPUPROPS` 在厂商头里是 `_IOW`（`0x40108003`？不，是 `0xc0108003` 里的 dir 位…… 见下）：

```
厂商头：  #define KBASE_IOCTL_GET_GPUPROPS  _IOW(KBASE_IOCTL_TYPE, 3, struct kbase_ioctl_get_gpuprops)
实测 cmd：0x40108003   -> dir=01(_IOW), size=0x10=16, type=0x80, nr=3     ✅
若用 _IOWR：0xc0108003 -> 内核回 ENOTTY，dmesg 打 "Unknown ioctl 0xc0108003 nr:3"  ❌
```

注意：**内核只比对 size 和 nr，不看 dir 位**（`_IOC_SIZE`/`_IOC_NR` 会屏蔽 dir），
所以理论上 `_IO` / `_IOW` / `_IOWR` 都能过。但为了和厂商头一致、避免以后被收紧，还是照抄头文件。
（本次探针里用 `_IOWR` 就吃到了 `ENOTTY`，属于自找的。）

---

## 2. CSF：CS 指令流与固件代际

### 2.1 什么是 CS

CSF（Command Stream Frontend）机型上，GPU 的调度由**固件**负责。驱动不再直接写硬件寄存器，
而是生成一段 **CS（command stream）程序**交给固件解释执行：

```
驱动 (PanVK) --写 CS 指令--> 环形队列 --KICK--> 固件解释执行 --> 硬件
```

`vkCreateDevice` 时 PanVK 会提交一小段 CS 用来初始化子队列：把 CS 上下文地址写进
`cs_subqueue_ctx_reg`、设置 scoreboard、预置 tiler heap 指针。这段代码在
`src/panfrost/vulkan/csf/panvk_vX_gpu_queue.c` 的 `init_subqueue()`。

### 2.2 固件会说"这条指令我不认识"

如果 CS 里出现当前固件不支持的 opcode，挂掉的是**固件**，不是 CPU。dmesg 会给出：

```
mali 13000000.mali: Ctx <pid>_<id> Group 0 CSG 4 CSI: 0
CS_FATAL.EXCEPTION_TYPE: 0x49 (FATAL_CS_INVALID_INSTRUCTION)
CS_FATAL_INFO.EXCEPTION_DATA: 0x<addr>
```

`0x49` 这个名字来自 `mali_kbase_gpu_fault_csf.c` 的 `kbase_gpu_exception_name()`：
`CS_FATAL_EXCEPTION_TYPE_CS_INVALID_INSTRUCTION`。同族还有 `CS_FAULT`（可恢复）与
`INSTR_INVALID_ENC`（编码非法）等。

驱动侧对应的是 `read()` 通知队列里的 `GPU_QUEUE_GROUP_ERROR`，PanVK 打印成：

```
kbase: queue group 0: queue fault (type 1), status 0x00000049 (exception 0x49)
```

### 2.3 常见原因与排除顺序

| 可能原因 | 怎么排除 |
|---|---|
| CS 接口参数解码错（`cs_reg_count` 塌缩成 1） | 跑 [`../src/csif.c`](../src/csif.c)，看 `streams[0].features` 是否合理（v10 约 `0x...ff`，得 96 个寄存器）；`group_num`/`stream_num` 是否为 0 |
| 指令流里用了新固件才有的 opcode | 对照 `genxml/cs.xml` 与目标 DDK 的 CSF 版本；在 `init_subqueue()` 里逐条注释排查 |
| 上下文/堆指针是错的（0 或未对齐） | 打印 `panvk_priv_mem_dev_addr(...)` 的返回值；注意 `MEM_JIT_INIT` 失败会让 tiler heap 分配失败 |
| 提交的 CS 长度/地址不对 | 检查 `cs_root_chunk_size()` / `cs_root_chunk_gpu_addr()` 与 `pan_kmod_kbase_csf_submit()` 的参数 |

本次的实测结论是**第一行健康、第二行命中**：96 寄存器 / 8 scoreboard / 8 CSG 都正常，
指令流却仍被判非法 → 只能改驱动源码（换指令或去掉这一段），或者换一个适配该固件的构建。

### 2.4 一个有用的判别技巧

把同一个 `vkCreateDevice` 分别用"能跑"和"不能跑"的两个构建各跑一遍，比对它们提交的 CS。
如果两份 CS 在初始化段长度就不同，问题基本可以锁定在指令流；如果长度相同而失败，才去怀疑内存/地址。
本次就是这样定位到"不是常量问题"的。

---

## 3. iDroid 的驱动加载路径（为什么换文件就能生效）

```
iDroid (Kotlin)
  Gpu.driver()  ->  --driver <nativeLibraryDir>
                    IDROID_VULKAN_DRIVER_NAME=libvulkan_panfrost.so
                    PAN_I_WANT_A_BROKEN_VULKAN_DRIVER=1
                    MESA_VK_ENABLE_SUBMIT_THREAD=1
        |
        v
  gpu-host (libgpuhost.so) --libadrenotools--> dlopen(<nativeLibraryDir>/libvulkan_panfrost.so)
        |
        v
  vulkan_shim.c: 校验 driverID == VK_DRIVER_ID_MESA_PANVK
```

关键点：

* 加载路径是 **app 的 `nativeLibraryDir`**，不是 `/vendor/lib64`。
* APK 的 `extractNativeLibs=true` → 这些 `.so` 是真实文件，root 可替换（`system:system 0755`，
  SELinux `apk_data_file`）。
* `vulkan_shim.c` 只校验 `driverID`，实测新构建返回 `20 = VK_DRIVER_ID_MESA_PANVK`，通过。

验证方法：`logcat | grep hook_impl` 会打印

```
I/hook_impl: hook_android_dlopen_ext: loading custom driver: /data/app/.../lib/arm64/libvulkan_panfrost.so
```

---

## 4. 参考

* Mesa PanVK kbase 后端：`src/panfrost/lib/kmod/kbase_kmod.c`（UAPI 结构体与 ioctl 号都在这个文件里）
* CS 构建器：`src/panfrost/genxml/cs_builder.h`、`cs.xml`
* 固件异常名：`mali_kbase_gpu_fault_csf.c`（`kbase_gpu_exception_name`）
* 厂商 UAPI：[`../evidence/vendor-headers/`](../evidence/vendor-headers/)（r32p1）
