# 修复内存泄露（idroid_reap）

iDroid 每启动一次就会 fork 出一百多个 `libikernel.so` 会话进程，它们不退出，把内存挤进 zram，
整机开始换页变卡。这个模块负责把它们回收掉。

| 项 | 值 |
|---|---|
| 模块 id | `idroid_reap` |
| 安装包 | `idroid_reap_kernelsu_module.zip` |
| 作用对象 | `dev.idroid.panel` |
| 实测效果 | 一次回收 **175 个会话、约 2.3 GB**；swap 从 2937 MB 掉回 1675 MB |
| 与驱动模块的关系 | **完全独立**，可单独装 / 单独卸 |

> 这是 iDroid 应用层的 bug，驱动层修不了。**官方到 `0.12.0-330-g3b16fdf4` 仍未修复**
> （实测：静止 10 秒 84 个会话 → 90 秒 187 个还在涨，swap 到 3001 MB）。
> 等作者修好了，直接卸载本模块即可，不影响 `驱动模块/`。

---

## 现象（为什么需要它）

启动 iDroid 后什么都不做，每 10 秒采样：

```
t=  0s  会话=0    可用=3464MB  swap=1474MB
t= 10s  会话=84   可用=3024MB  swap=1474MB
t= 30s  会话=152  可用=2312MB  swap=2148MB
t= 60s  会话=184  可用=2037MB  swap=2764MB
t= 90s  会话=187  可用=1734MB  swap=3001MB     <- 还在涨
```

每个 `libikernel.so` 是一个**完整的 iOS 沙盒会话**（16 线程，15 个睡在 futex 上）：

```
/data/app/.../lib/arm64/libikernel.so --root /data/user/0/dev.idroid.panel/files/root
        --panel-port 0 --panel-socket .../panel.sock --audio-socket ...
```

`am force-stop dev.idroid.panel` 一次能把它们全部回收（实测 133–175 个进程、释放 0.8–2.3 GB）。

---

## 安装与使用

**手机上**：`idroid_reap_kernelsu_module.zip` → KernelSU → 模块 → 从文件安装 → 重启。

装好后：

* **开机自动启动看门狗**（`service.sh` → `setsid watchdog.sh`）
* 每 60 秒判断一次，满足条件才动手
* KernelSU 模块页会有个**「动作」按钮**（= `reapctl now`）

```sh
# 状态
adb shell su -c '/data/adb/modules/idroid_reap/bin/reapctl status'

# 立即安全回收一次（iDroid 在前台会拒绝）
adb shell su -c '/data/adb/modules/idroid_reap/bin/reapctl now'

# 强制回收（会关掉 iDroid）
adb shell su -c '/data/adb/modules/idroid_reap/bin/reapctl force'

# 看/改阈值
adb shell su -c '/data/adb/modules/idroid_reap/bin/reapctl config'
```

状态长这样：

```
iDroid 会话/内存状态
  会话进程数      : 175   (阈值 100)
  可用内存        : 2303 MB   (阈值 800)
  swap 已用       : 2922 MB   (阈值 2600)
  PSI full avg10  : 3%   (阈值 2%)
  gpuhost RSS     : 673 MB
  看门狗          : 运行中 (pid 22341)
  自动回收        : 开启
  配置            : /data/adb/idroid_reap/config
```

## 紧急兜底（EMERGENCY，默认关）

前台默认不动手，但实测**前台跑久了会出现交换死亡螺旋**：164 个会话时 `kswapd0` 占满
8 个核、loadavg 25+、CPU 只剩 1 个可运行任务 —— 这种时候不回收就是一直卡。

打开后，若**会话数达标**且（可用内存 < `EMERGENCY_AVAIL_MB` 或 PSI > `EMERGENCY_PSI`），
**即使 iDroid 在前台也强制回收**。代价很明确：正在跑的应用会被关掉。

两种打开方式，按场景选：

**① 按场景（推荐：只在开 iOS 虚拟机时开，日常关）** —— 用开关文件，不改配置

```sh
su -c 'sh /data/adb/idroid_reap/emergency.sh on'      # 玩之前
su -c 'sh /data/adb/idroid_reap/emergency.sh off'     # 玩完
su -c 'sh /data/adb/idroid_reap/emergency.sh status'  # 看当前
```

或者一步到位（清内存 + 开兜底 + 启动 iDroid）：

```sh
su -c 'sh /data/adb/idroid_reap/idroid-launch.sh'
su -c 'sh /data/adb/idroid_reap/idroid-launch.sh --off'   # 玩完关掉
```

**② 长期打开** —— 改配置

```sh
su -c 'sed -i "s/^EMERGENCY=0/EMERGENCY=1/" /data/adb/idroid_reap/config'
su -c 'sed -i "s/^EMERGENCY=1/EMERGENCY=0/" /data/adb/idroid_reap/config'
```

判定是"或"关系：`EMERGENCY=1` **或** 存在 `/data/adb/idroid_reap/emergency` 文件，
就认为紧急兜底已启用。所以日常保持 `EMERGENCY=0` + 没有场景文件 = 绝不打扰你。

阈值：`EMERGENCY_PSI=25`（%）、`EMERGENCY_AVAIL_MB=400`（MB）。

实测触发一次：

```
reaped (EMERGENCY while foreground: 164 sessions, available 1403MB < 99999):
  sessions 164 -> 0, available 1418MB -> 4898MB, swap 2535MB -> 1695MB
```

开关判断流水（`--auto`）：

```
会话数 < MIN_PROCS                -> 什么都不做
没有压力信号                      -> 记 holding
有压力 + iDroid 在后台            -> 直接回收
有压力 + iDroid 在前台 + EMERGENCY=0 -> 记 skipping
有压力 + iDroid 在前台 + EMERGENCY=1 + 超过紧急阈值 -> 硬回收
```

## 判断逻辑（三个信号缺一不可）

**会话数 ≥ `MIN_PROCS`** 且 **iDroid 不在前台** 且 满足任一压力信号：
可用内存 < `MIN_AVAIL_MB` / swap > `MAX_SWAP_MB` / PSI `full avg10` > `PSI_FULL`

默认：`MIN_PROCS=100`、`MIN_AVAIL_MB=800`、`MAX_SWAP_MB=2600`、`PSI_FULL=2`、`INTERVAL=60`

为什么是"且"不是"或"：只有会话数能确认是 iDroid 干的；只有压力信号会在你正常用手机时乱杀。

配置文件 `/data/adb/idroid_reap/config`，改完存盘下一轮生效：

```sh
# 完全关掉自动回收（只留按钮/手动）
su -c 'sed -i "s/^ENABLED=1/ENABLED=0/" /data/adb/idroid_reap/config'
# 更激进
su -c 'echo MIN_PROCS=60 >> /data/adb/idroid_reap/config'
```

## 卸载

KernelSU → 模块 → 卸载 `idroid_reap`（下次开机执行 `uninstall.sh`，只停看门狗，别的都不动）。
想立刻停：`su -c 'sh /data/adb/modules/idroid_reap/uninstall.sh'`。

## 源码在哪（`源码/`）

```
源码/idroid_reap/               <- 模块本体（就是 zip 里的内容）
├── module.prop                 id / 版本 / 描述（含默认阈值说明）
├── customize.sh                安装时：打印说明、补执行位
├── service.sh                  开机：等 boot_completed → setsid 拉起 watchdog
├── watchdog.sh                 后台循环：每 INTERVAL 秒跑一次 reap.sh --auto
├── reap.sh                     **核心**：数会话、判断三个压力信号、执行 force-stop
├── action.sh                   KernelSU 模块页的「动作」按钮
├── uninstall.sh                卸载：停看门狗（cmdline 扫描兜底）
└── bin/reapctl                 命令行：status / now / force / config / log
```

**这份 `源码/` 是从仓库 `module/idroid_reap/` 自动复制过来的**
（`python3 scripts/sync_sources.py`），跟 zip 内容永远一致，`--check` 可以验证。

重新打包：

```sh
python3 scripts/sync_sources.py
python3 module/build_module.py --module idroid_reap
```

想改判断阈值**不用改源码**：直接编辑手机上的 `/data/adb/idroid_reap/config`，
下一轮就生效。改源码反而要先重新打包、重装模块。

---

# 踩过的坑

这个模块的核心难点其实是"把进程数数对"。我踩了三个坑，都是真机验证出来的。

### 1. `ps -A -o NAME` 在 KernelSU 下**静默返回空**

看门狗明明在跑、也每 60 秒判断一次，但永远不动作。原因：KernelSU 的 PATH 里
`/data/adb/ksu/bin` 优先，那里的 busybox `ps` 不支持 `-o NAME`：

```
ps: bad -o argument 'NAME', supported arguments: user,group,comm,args,pid,ppid,pgid,...
```

**它不报错、不写日志，只是没有输出** → `grep -c` 得到 0 → 计数恒为 0。
教训：脚本里 `ps -o` 的字段名不可移植，要么限定 `/system/bin/ps`，要么干脆别用 `ps`。

### 2. `/proc/<pid>/comm` 也是假的

换成读 `comm` 之后还是 0。因为这些会话进程把自己改名了：

```
/proc/26166/comm     -> launchd
/proc/26166/cmdline  -> .../lib/arm64/libikernel.so --root ... --panel-socket ...
```

toybox `ps` 的 `NAME` 列其实取的是 **cmdline 的 argv[0] 文件名**，不是 comm。

最终做法（不依赖任何 ps 实现，也不受改名影响）：

```sh
cat /proc/[0-9]*/cmdline 2>/dev/null | tr '\0' '\n' | grep -c '^/[^ ]*/libikernel\.so$'
```

约 120 ms 一次，60 秒一轮完全够。**在这一步之前，看门狗的所有"自动"都是假的。**

### 3. `MemAvailable` 会骗人，必须看 swap / PSI

第一版判据是「会话数 + 可用内存」，结果**永远不触发**：

```
175 个泄漏会话时，MemAvailable 还有 2.1 GB
```

因为这台机器有 **6 GB zram**，泄漏的匿名页被压进交换区，`MemAvailable` 看着一直健康，
但 `pswpout` 一路涨、整机已经在卡。真正有效的信号是 **swap 已用** 和
**`/proc/pressure/memory` 的 `full avg10`**。

改成多信号后一次命中：

```
reaped (auto: 175 sessions, swap 2937MB > 2600):
  sessions 175 -> 0, available 2410MB -> 4565MB, swap 2937MB -> 1675MB
```

### 4. `pidfile` 会过时，别用它判断"还活着"

`reapctl status` 一度显示"未运行"，而进程其实好好活着（pidfile 里是 su 会话结束前留下的旧 pid）。
现在改成**按 cmdline 扫**看门狗进程，pidfile 只作辅助（`service.sh` 启动后才回填真实 pid）。

### 5. `ksud module action` 的执行环境和 root shell 不完全一样

第一版 `action.sh` 自己 `ps` 数进程，在 KernelSU 调起时数出 0（同坑 1），于是按钮点了等于没点，
还打印"没有残留会话进程"。现在 `action.sh` **不自己判断**，全部交给 `reap.sh` —— 同一个环境、
同一套逻辑，结论才一致。

### 6. 卸载是"延迟"的

`ksud module uninstall` 只写一个 `remove` 标记，真正的 `uninstall.sh` 在**下次开机**执行。
所以别指望卸完立刻停——要么等重启，要么手动跑一次 `uninstall.sh`。

### 7. 配置升级

旧 `config` 缺新键会导致行为退回默认。`reap.sh` 现在会检查缺哪些键并**追加**默认值，
升级不用手动删配置文件。注意：已有的值不会被覆盖。

---

## 设计取舍（说清楚，免得误会）

* 回收方式是 `force-stop dev.idroid.panel` —— **后台正在跑的 iDroid 任务也会一起结束**。
  这是有意的：175 个会话本身就是坏的，逐个 kill 更不可预测。
* 所以默认加了"iDroid 不在前台才动手"的保护。代价是：如果你把 iDroid 留在后台用，
  它到阈值时会被回收。
* 想完全不要自动行为：`ENABLED=0`，只留按钮和手动命令。
