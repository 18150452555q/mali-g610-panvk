# 驱动模块（panvk_g610）

把 iDroid 自带的 PanVK 换成**能在这台机器上真正工作**的版本。

| 项 | 值 |
|---|---|
| 模块 id | `panvk_g610` |
| 安装包 | `panvk_g610_kernelsu_module.zip` |
| 驱动版本 | **Mesa 26.3.0-devel (git-795ca7ff3e)**，来自 `zenithblue-oss/panvk-kbase-android` v26.3.1 |
| 驱动 sha256 | `62c2b3f98ca987d5ab50b6f01e2d2c1c5b3ee995fe93666aa5da9415f65c3348` |
| 适用 | Mali-G610/G710/G715 + kbase **UAPI 1.5**（本机：MT6895 / G610 MC6 / 内核 5.10.168） |
| 实测 | `vkCreateDevice` 成功；GPU 清屏+回读 **4096/4096** 像素正确 |

---

## ⚠️ 0.13.0 起已非必需

iDroid **`0.13.0-98-ge0f0716f`（2026-12-29）** 自带的 Mesa 27 `git-9b6ad8beea` 已经能在本机
正常工作（`vkCreateDevice -> VK_SUCCESS`，像素自检 4096/4096）。上游采纳了同样的 24→16 字节回退。

所以本模块现在是**回退手段**：新版本上建议停用它，别让它把官方驱动降级成旧的 Mesa 26.3.0。

```sh
touch /data/adb/modules/panvk_g610/disable_apply      # 开机跳过替换
# 官方哪天再退化时恢复：
rm /data/adb/modules/panvk_g610/disable_apply
/data/adb/modules/panvk_g610/bin/panvkctl apply
```

详见 [`../docs/10-0.13.0-官方驱动已可用.md`](../docs/10-0.13.0-官方驱动已可用.md)。

## 为什么需要它（针对 0.12.x 及更早）


iDroid（即使是最新的 `0.12.0-330-g3b16fdf4`，Mesa 27.0.0-devel git `94ae1fa1`）自带的 PanVK
在这台机器上**创建设备就失败**，app 表现为 `no graphics device (status 5)`。两个原因：

1. `CS_TILER_HEAP_INIT` 发的是 24 字节请求（UAPI 1.6+ 的结构），本机内核只认 **16 字节** →
   `ENOTTY`。实测：

   ```
   TILER_HEAP_INIT 24 bytes  cmd=0xc0188030  ENOTTY
   TILER_HEAP_INIT 16 bytes  cmd=0xc0108030  成功  heap_va=0x7f00000000
   dmesg: Unknown ioctl 0xc0188030 nr:48
   ```
2. 就算把①修好，子队列初始化提交的 CS 指令流会被本机 **CSF 1.1.0 固件**判为
   `FATAL_CS_INVALID_INSTRUCTION`（`CS_FATAL.EXCEPTION_TYPE: 0x49`）。

Mesa 26.3.0 这版两个问题都没有（日志：`tiler_heap_init layout=16 bytes`、
`queue_group_create layout=32 bytes`）。完整分析见仓库 `docs/01-技术报告.md`。

---

## 安装

**手机上**：把 `panvk_g610_kernelsu_module.zip` 传到手机 →
KernelSU → 模块 → 从文件安装 → 重启。

**连电脑**：用仓库里的 `一键部署/一键部署.bat`（一次装完两个模块，免重启）。

装完会自动把 `gpu_driver_mode` 设成 `PANVK`。

## 验证

```sh
adb shell su -c 'sh /data/adb/modules/panvk_g610/bin/panvkctl test'
```

期望结尾：

```
pixels matching the cleared colour: 4096 / 4096
RESULT: GPU round-trip OK -- the driver renders.
```

## 日常命令

```sh
su -c '/data/adb/modules/panvk_g610/bin/panvkctl status|apply|restore|test|log'
```

| 命令 | 作用 |
|---|---|
| `status` | 驱动是否已换、备份在哪、GPU 模式、最近日志 |
| `apply` | 立刻重装一次（app 升级后不用等重启） |
| `restore` | 还原 iDroid 原驱动 + 模式 `AUTO` |
| `test` | GPU 清屏+回读自检 |
| `log` | 应用日志 |

## 卸载 / 回滚

1. KernelSU → 模块 → 卸载 `panvk_g610` → **重启**（会自动还原原驱动 + `AUTO`）
2. 或立刻还原：`adb shell su -c 'sh /data/adb/panvk_g610/restore.sh'`
3. 或 `adb install -r` 重装 iDroid

原驱动备份：`/data/adb/panvk_g610/orig-libvulkan_panfrost.so`
（会随 iDroid 升级自动刷新成新版本自带的驱动，见下面第 6 条坑。）

## 目录里的其它文件

| 文件 | 说明 |
|---|---|
| `panvk_g610_kernelsu_module.zip` | 就是模块，装这个 |
| `libvulkan_panfrost-mesa26.3.1-aarch64.so` | 模块里那份驱动的原件，想手动塞也可以（见 `scripts/install_working_driver.sh`） |
| `libvulkan_panfrost-f4343750-tiler16.so` | **仅供研究**：旧 fork（f4343750）+ 把 24 字节改成 16 字节的一处二进制补丁。它只能让设备创建往前走一步，仍然过不了 CS 指令流那一关，不能日常用 |
| `源码/` | 这个模块的全部源码 + 用到的工具，见下 |

## 源码在哪（`源码/`）

```
源码/
├── panvk_g610/                 <- 模块本体（就是 zip 里的内容）
│   ├── module.prop             id / 名字 / 版本 / 描述
│   ├── customize.sh            安装时：打印说明、补执行位
│   ├── service.sh              每次开机：等 boot_completed 后调用 panvk_apply
│   ├── uninstall.sh            卸载时：还原 iDroid 原驱动 + AUTO
│   ├── lib.sh                  核心逻辑（找 app 目录、原子替换、改 pref、备份、急救脚本）
│   └── bin/panvkctl            命令行：status / apply / restore / test / log
├── src/patch_driver.py         那把 24 字节改成 16 字节的二进制补丁工具（生成本目录那个 tiler16.so）
├── src/vkprobe.c               自检工具：dlopen 驱动 → vkCreateDevice，打印版本/feature
├── src/vkclear.c               自检工具：GPU 清屏 + 回读 + 逐像素校验
└── patches/0001-...patch       给源码构建用的补丁（ENOTTY 时回退 16 字节）
```

**这个 `源码/` 是从仓库的 `module/panvk_g610/`、`src/`、`patches/` 自动复制过来的**
（`python3 scripts/sync_sources.py`），所以它和 zip 内容永远一致；
`--check` 可以验证有没有走样。

改完源码重新打包：

```sh
python3 scripts/sync_sources.py          # 刷新这份副本
python3 module/build_module.py --module panvk_g610
```

> 注意：真正的驱动（`libvulkan_panfrost-*.so`）是编译出来的二进制，源码不在这里 —
> 它是 Mesa / PanVK 的构建产物。上游和这个 fork 的编译方法见仓库 `patches/README.md`
> 与 `docs/03-复现与验证.md`。

---

# 踩过的坑

按踩到的顺序记，都是真机实测。

### 1. ioctl 的"大小"也是身份的一部分

kbase 按 `(nr, size)` 双重分发，`size` 不对就返回 `ENOTTY` —— 和"这个 ioctl 不存在"**同一个错误码**，
极易误判成"内核不支持该功能"。所以排查时先分清 `ENOTTY`（ABI 不对）和 `EINVAL/ENOMEM`（参数不对）。
`dmesg` 会直接打印 `Unknown ioctl 0xc0188030 nr:48`，把命令字拆开看 size 位最快。

### 2. `GET_GPUPROPS` 的方向位是 `_IOW`，不是 `_IOWR`

厂商头里是 `_IOW(0x80, 3, 16字节)`。我用 `_IOWR` 试的时候拿到 `ENOTTY` + dmesg
`Unknown ioctl 0xc0108003 nr:3`，差点误判成"属性查询不支持"。
（严格说内核只看 `size`/`nr`，但照抄厂商头最稳。）

### 3. `MEM_EXEC_INIT` 返回 `EPERM` 是正常的

本机内核拒绝对可执行 VA 区预留，可执行 BO 会退化成 SAME_VA。**不影响渲染**（自检 4096/4096 已通）。
不要因为这个 EPERM 去改代码。

### 4. 初始化顺序错一步，错误会指向别处

必须 `SET_FLAGS` → `mmap(tracking page, 3<<12)` → `MEM_JIT_INIT` → 再谈 tiler heap。
tracking page 放早了不是直接失败，而是留下半初始化上下文，之后**每次** `MEM_ALLOC` 都 `EINVAL`，
看起来像"分配参数错了"。JIT 没初始化则 `CS_TILER_HEAP_INIT` 一律 `ENOMEM`。

### 5. 别用 `ps -A -o NAME` / `/proc/pid/comm` 认进程（做回收模块时）

KernelSU 的 PATH 里 `/data/adb/ksu/bin` 优先，那里的 busybox `ps` **不支持 `-o NAME`**，
会静默返回空；而这些 iOS 会话进程会把 `comm` 改名成 `launchd`。
正确做法是扫 `cmdline`。细节见 `修复内存泄露/README.md`。

### 6. 模块备份会过期（app 升级后）

第一版只在"备份不存在"时备份。于是升级 iDroid 后备份还是**老版本**的驱动，卸载会把老驱动塞进新版 app。
现在改成：目标文件既不是模块驱动、也不等于已备份内容 → 判定为"app 被更新了"，**刷新备份**。
日志会写 `app update detected: refreshed the backup from the new stock driver`。

### 7. 换文件必须"原子替换 + 正确的 SELinux 标签"

直接原地写会破坏正在映射这个 `.so` 的进程。正确姿势：写 `.panvk.tmp` →
`chown system:system` → `chmod 0755` → `chcon u:object_r:apk_data_file:s0` → `mv -f` 顶替。
标签漏了会 `dlopen` 失败，而且报错很难懂。

### 8. iDroid 不从 `/vendor/lib64` 加载驱动

它用 libadrenotools 从 app 自己的 `nativeLibraryDir` 读 `libvulkan_panfrost.so`
（`Gpu.driver()` → `--driver <nativeLibraryDir>`）。所以换 `/vendor` 完全没用；
而这个 APK 是 `extractNativeLibs=true`，那些 `.so` 是磁盘上的真实文件，root 可直接替换 —— 方案才成立。

### 9. 系统 Vulkan loader 会无视 `VK_ICD_FILENAMES`

本机 loader 强制加载厂商驱动（`vulkan.mali.so`，Vulkan 1.1.177）。所以自检工具是
`dlopen` + `vk_icdGetInstanceProcAddr` 自己驱动，不走系统 loader。

### 10. 一次"看起来很赚"的假优化

`PANVK_KBASE_COHERENT_POOLS=1` 交错测三轮像快 11%，我甚至改掉了驱动里的默认值 ——
结果驱动自己打印 `needs CSF and ACE-Lite or ACE`：**这块 GPU 没有 IO 一致性，开关根本不生效**，
11% 是噪声。教训：Mali/Mesa 的开关很多有前置条件，改完一定要看驱动的断言日志。

---

## 校验

```
62c2b3f98ca987d5ab50b6f01e2d2c1c5b3ee995fe93666aa5da9415f65c3348  libvulkan_panfrost-mesa26.3.1-aarch64.so
756f4c1fe04251da599b49111a60203ff2701d5428bebcdae7abd564a76506e1  libvulkan_panfrost-f4343750-tiler16.so
```

模块 zip 的 sha256 见仓库根目录 `校验和.txt`，或安装后
`adb shell su -c 'sha256sum /data/adb/modules/panvk_g610/driver/libvulkan_panfrost.so'`。
