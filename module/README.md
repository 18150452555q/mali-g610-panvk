# module/ — 两个独立的 KernelSU 模块

| 目录 | 模块 id | 干什么 | 卸了会怎样 |
|---|---|---|---|
| `panvk_g610/` | `panvk_g610` | 把 iDroid 的 `libvulkan_panfrost.so` 换成可用的 PanVK，并设 `gpu_driver_mode=PANVK` | 还原原驱动 + `AUTO` |
| `idroid_reap/` | `idroid_reap` | 回收 iDroid 泄漏的 `libikernel.so` 会话进程 | 只停掉看门狗，**不影响驱动** |

**为什么拆成两个**：iDroid 官方哪天修好了会话泄漏，你只需卸载 `idroid_reap`，
驱动模块继续用。反过来，换驱动也不影响回收策略。两个模块之间**没有任何代码依赖**
（`panvkctl reap` 只是转发到回收模块，找不到就打印提示）。

## 目录里有什么（都是源码，二进制在 驱动模块/）

```
panvk_g610/                 idroid_reap/
  module.prop                 module.prop
  customize.sh                customize.sh
  service.sh                  service.sh
  uninstall.sh                uninstall.sh
  lib.sh                      action.sh        <- KernelSU 模块页按钮
  bin/panvkctl                reap.sh          <- 回收核心逻辑
                              watchdog.sh      <- 后台循环
                              bin/reapctl
```

生成物（不进 git，打包时补贴）：

| 生成路径 | 来源 |
|---|---|
| `panvk_g610/driver/libvulkan_panfrost.so` | `驱动模块/libvulkan_panfrost-mesa26.3.1-aarch64.so` |
| `panvk_g610/bin/vkprobe`, `bin/vkclear` | `tools/` |

## 打包

```sh
python3 module/build_module.py                 # 两个都打 -> 驱动模块/*_kernelsu_module.zip
python3 module/build_module.py --module idroid_reap
python3 module/build_module.py --driver /path/to/libvulkan_panfrost.so
```

`build_module.py` 会校验 `module.prop` 在 ZIP 根、条目名里没有反斜杠（Android 解压的坑），
并把执行位写进 `external_attr`。

---

## panvk_g610：驱动模块

| 时刻 | 动作 |
|---|---|
| 每次开机 | 比对 iDroid 的 `libvulkan_panfrost.so`，不是模块那版就换回去；`gpu_driver_mode` 不是 `PANVK` 就改 |
| 首次运行 | 把 app 自带驱动备份到 `/data/adb/panvk_g610/`，写一个急救脚本 `restore.sh` |
| 卸载 | 还原原驱动 + `AUTO`（KernelSU 在**下次开机**执行） |

要点：

* **为什么换 app 目录里的文件**：iDroid 的 PanVK 模式不从 `/vendor/lib64` 加载，
  libadrenotools 读的是 `nativeLibraryDir`（`Gpu.driver()` → `--driver <nativeLibraryDir>`）。
  APK 是 `extractNativeLibs=true`，所以那是磁盘上的真实文件，root 可写。
* **原子替换**：先写 `.panvk.tmp`，补 `chown system:system` / `chmod 0755` /
  `chcon u:object_r:apk_data_file:s0`（和同目录其它 .so 一致），再 `mv -f` 顶替。
  直接原地写会破坏正在映射它的进程。
* **幂等**：先 `cmp`，相同就什么都不做，日志写 `driver already current`。
* **自愈**：只比内容，所以 iDroid 升级把 `.so` 覆盖回去，下次开机自动修好。
* **逃生阀**：`$MODDIR/disable_apply` 跳过；`$PANVK_PERSIST/restore.sh` 在模块目录之外，
  模块被删掉也能用。

## idroid_reap：会话回收模块

| 时刻 | 动作 |
|---|---|
| 每次开机 | `service.sh` 等 `sys.boot_completed`，用 `setsid` 拉起 `watchdog.sh`（写 pidfile） |
| 每 `INTERVAL` 秒 | `reap.sh --auto`：会话数 ≥ `MIN_PROCS` **且** iDroid 不在前台 **且** 满足任一压力信号（可用内存 / swap / PSI）才 `force-stop` |
| 动作按钮 | `action.sh`：先报状态；不在前台就直接回收一次 |
| 卸载 | 杀掉看门狗（pidfile + 命令行兜底），其它无需还原 |

判断细节（都是实测踩出来的，见 `docs/06-性能分析.md` §7）：

* **不能只看 `MemAvailable`**：6 GB zram 会把泄漏吸收掉，175 个会话时 `MemAvailable`
  还有 2 GB，但 `Swap` 已从 1.7 GB 涨到 2.9 GB。
* **不能用 `ps -o NAME` / `/proc/<pid>/comm`** 数会话：KernelSU 的 busybox `ps` 不支持
  `-o NAME`（静默返回空），而这些进程把 comm 改成了 `launchd`。改成扫 `cmdline`。
* 默认值：`MIN_PROCS=100`、`MIN_AVAIL_MB=800`、`MAX_SWAP_MB=2600`、`PSI_FULL=2`、`INTERVAL=60`。
* 配置升级：`reap.sh` 发现旧 config 缺新键会自己补上，不用手动删文件。
* 完全关闭自动回收：`sed -i 's/^ENABLED=1/ENABLED=0/' /data/adb/idroid_reap/config`
