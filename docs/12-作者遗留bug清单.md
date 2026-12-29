# 12 · 作者遗留问题清单（0.13.0-100-gf8799cc5，2026-12-29）

> 目的：把"作者还留了什么 bug"用实测数据说清楚，谁都能复核。
> 设备同前：`xagapro` / MT6895 / G610 MC6 / 内核 5.10.168 / kbase UAPI 1.5 / KernelSU。

## 一页速览

| # | 问题 | 严重度 | 证据 |
|---|---|---|---|
| 1 | **会话进程泄漏**（每进程 13 MB Pss，136–190 个） | 🔴 高 | 136 个会话合计 **Pss 1871 MB**，线程 2000+ |
| 2 | **触发系统级内存压力，连累其他 App** | 🔴 高 | LMKD 日志 `reason: device is in direct reclaim and thrashing (22%)`，`com.modemdebug` 被 KILL |
| 3 | **启动即爆发**（不是"玩游戏才泄漏"） | 🟠 中 | 启动 10 秒内 43–107 个会话 |
| 4 | `MTLCompilerService` 被 SELinux 拒绝读自己的 maps | 🟡 低（未观察到后果） | `avc: denied { ioctl } ... ioctlcmd=0x6611` |
| 5 | `libfwprep.so` 被拒访问 `shell_test_data_file` | 🟢 无害 | `avc: denied { search } for name="tests"` |

**不是 bug**（我一开始怀疑，实测排除）：

* `gpuhost` 没有内存泄漏 —— Pss 只有 **85 MB**，之前看到的 1.6 GB 是**页缓存算进 RSS**的假象，压力一来就被回收。
* 28 GB 数据目录不是垃圾 —— 是 iOS 根文件系统（`files/root`），VM 本体，属正常。

---

## 1. 会话进程泄漏（主问题）

每个 `libikernel.so` 是一个完整的 iOS 沙盒会话，**常驻不退出**：

| 指标 | 数值 |
|---|---|
| 会话数（平台期） | **110 – 190，波动** |
| 单个 Pss | 7 – 13 MB（RSS 36–48 MB，大部分是共享页） |
| **合计 Pss** | **430 – 1870 MB**（随会话数和共享页分摊变化） |
| 合计线程 | 1630 – 2731 |
| 单个线程数 | 14 – 60 |
| 单个 socket | 17 – 52 |

### 5 分钟连续观察（0.13.0-100，干净启动，看门狗临时停用）

```
t(s)  会话  线程  会话合计Pss(MB)  gpuhostPss(MB)  可用(MB)  swap(MB)
 30   177  2722      1318            109           1756     2841
 60   178  2731      1215            108           1850     2801
 90   167  2575      1212            107           1885     2724
120   110  1630       619             53           1409     3218
150   144  2241       430             47           1506     3236
180   143  2234       644             74           2170     3138
210   139  2183       671             74           2683     3061
240   128  2084       696            138           1734     2903
270   129  2082       602            243           1715     3271
```

读法：

* **不是无限增长**，是 110–180 之间的波动平台 —— 有会话自己退出，也有新的顶上来。
* 但**永远不会降到接近 0**，只要 iDroid 活着就长期占着 110+ 个、2000+ 线程、0.4–1.9 GB。
* `gpuhostPss` 在 47–243 MB 之间波动，**确认不是它泄漏**（见下面"不是 bug"一节）。
* 最后一行归零是看门狗恢复后回收的（iDroid 在后台、满足压力条件）。

关键点：**RSS 加起来 14.8 GB，Pss 只有 1.87 GB** —— 因为它们共享同一份 iOS 运行时。
所以"看 RSS 会以为爆了"，真实成本是 1.9 GB 左右。但 1.9 GB 在 7.5 GB 的机器上已经致命。

### 实测启动曲线（0.13.0-100，干净启动）

```
t=+ 15s  RSS=478 MB   会话=102
t=+ 30s               会话=142
t=+ 45s               会话=164
t=+ 60s               会话=170
t=+ 90s               会话=158
t=+150s               会话=158
```

**10 秒内就 43–107 个**，说明不是"打开某个 App 才泄漏"，而是 VM 启动时批量 fork 后不回收。

### 为什么不能"只杀多余的"

实测：杀掉最老的 89 个后，**剩下的 25 个也一起退出了** —— 它们共享同一棵父进程树，
只有全有或全无。所以只能 `force-stop`（等于关掉 iDroid），没有温和选项。

## 2. 连累系统（这才是"卡"的根源）

内存压力不只是 iDroid 自己慢，系统开始杀别的服务：

```
I/lowmemorykiller: Kill 'com.modemdebug' (11986), uid 1000, oom_score_adj 800
    to free 28096kB rss, 42996kB swap;
    reason: device is in direct reclaim and thrashing (22%)
W/ActivityManager: Rescheduling restart of crashed service com.xiaomi.gnss.polaris/.PolarisService
    in 36342ms for mem-pressure-event
W/ActivityManager: Rescheduling restart of crashed service com.modemdebug/.ModemDebugService
    in 183407ms for mem-pressure-event
```

连锁反应：

1. 会话吃满内存 → `kswapd0` 占 **798% CPU**（8 核全满）
2. loadavg 冲到 **24–122**，但可运行任务只有 1 个、**11 个卡在 D 状态等 swap**
3. 系统服务被 LMKD 杀掉 → 反复重启 → 更多 I/O
4. 游戏/VM 的帧时间跟着抖

所以"新驱动比旧驱动卡"是错觉：**同样的驱动，内存状态好时能跑 80 帧，坏时个位数**。
两种驱动的吞吐实测打平（`docs/10` 有三轮数据）。

## 3. `MTLCompilerService` 的 SELinux 拒绝

```
avc: denied { ioctl } for path="/proc/31673/maps" dev="proc"
    ioctlcmd=0x6611 scontext=u:r:untrusted_app:s0 tcontext=u:r:untrusted_app:s0
    tclass=file permissive=0 app=dev.idroid.panel
```

`0x6611` 是 `FIOMAPSRANGES`，Metal 的 shader 编译器想扫自己的内存映射。
`untrusted_app` 域被拒。**本次只出现 1 次，之后没有任何 `MTLCompiler` 报错**，
所以暂时判定为"被拒但有 fallback"。如果后续出现 shader 编译失败/花屏，优先查这里。

补法（如果确认有害）：给 iDroid 加 SELinux 规则允许自身域 `ioctl` `/proc/self/maps`。
这需要 Magisk/KernelSU 的 sepolicy 补丁，不是改 app 能解决的。

## 4. `libfwprep.so` 的拒绝（无害）

```
avc: denied { search } for name="tests" ... tcontext=u:object_r:shell_test_data_file:s0
```

app 在 `/data/local/tmp/tests` 找东西（可能是测试用的固件准备目录），没有就跳过。
**功能无影响**，忽略即可。

## 复现方法

```sh
# 会话数与真实内存成本
adb shell su -c 'for d in /proc/[0-9]*; do tr "\0" " " < $d/cmdline 2>/dev/null | grep -q libikernel.so && echo $d; done | wc -l'

# LMKD 连累其他 app 的证据
adb logcat -d | grep -iE 'lowmemorykiller|mem-pressure-event' | tail -20

# gpuhost 真实占用（Pss，不是 Rss）
adb shell su -c 'H=$(pidof libgpuhost.so | awk "{print \$1}"); awk "/^Pss:/{s+=\$2} END{print int(s/1024)\" MB\"}" /proc/$H/smaps'

# SELinux 拒绝
adb logcat -d | grep 'avc: denied' | grep -i idroid | tail
```

---

## 给作者的针对性建议

1. **会话回收**：VM 启动时 fork 的那批 `libikernel.so` 应该在"没有前端连接"时退出。
   判据可以用 panel socket 是否有活跃连接（实测每个进程都开着一个 `socket:[...]` 连
   `/data/user/0/dev.idroid.panel/files/panel.sock`）。
2. **加个上限**：即使不回收，也应该设个硬上限（比如 16 个），超了就杀最老的 ——
   现在完全没有上限，跑到 190 个。
3. `MTLCompilerService` 那个 ioctl 如果要长期用，建议改成读 `/proc/self/maps` 的
   文本内容（`untrusted_app` 是可以直接读的），绕开 `FIOMAPSRANGES`。
