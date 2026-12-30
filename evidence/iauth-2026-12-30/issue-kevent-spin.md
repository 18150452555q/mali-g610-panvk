# iOS 守护进程在 ikernel 里忙循环，把 CPU 吃干净（设备卡顿的主因）

> 可直接贴到 iDroid issue 区。测量环境见文末。所有数字来自设备实测，不是推测。

## 一句话

**卡顿不在 GPU。** GPU 全程 `0 dropped`、自身只占 7% CPU；真正把 8 核吃满的是
`fileproviderd` / `spaceattributiond` / `cfprefsd` / `backboardd` 在 ikernel 里的
**kevent 忙循环**，合计相当于 20+ 个核的 tick。

## 证据 1：GPU 从未失败

`files/gpu-host.log` 里 **1649 条**推帧记录，丢帧数为 **0**：

```
gpu-host: the display: 57 frames to the app in 1.01 s
          (57 presents asked, 57 released, 0 dropped, 0 waits for release, 3 held)
```

`libgpuhost.so` 进程 CPU 占用 **7%**。CPU 被释放的瞬间，帧率立刻到 **54–57 fps**。

## 证据 2：iOS 守护进程的真实占用

用 `/proc/<pid>/stat` 的 `utime+stime` 在 2 秒窗口内差分（避开 top 的瞬时误差）：

```
pid=19185  fileproviderd      1992%
pid=19281  spaceattributio     458%
pid=12799  backboardd          189%
pid=28115  cfprefsd            166%
pid=28105  cfprefsd            114%
pid=12785  SpringBoard          94%
```

同时 `loadavg` 长期 15–16（8 核），大核锁在 2850 MHz 仍不够；`kswapd0` 一度 85%。

## 证据 3：忙循环是 kevent

`files/ikernel.log` 最近 400 行中 **355 行是 `kev`（89%）**，同一 ident 无限重触发：

```
kev W kq 3 ident 0x31050fa60 filter -17 flags 0x5 fflags 0x111 udata 0x31050fa60 err/owner 0
kev W kq 3 ident 0x31050fa60 filter -17 flags 0x7 fflags 0x1   udata 0x31050fa60 err/owner 0
kev C kq 3 ident 0x2b03      filter -8  flags 0x184 fflags 0x700080e udata 0xa81381d40 err/owner 0
kev E kq 3 ident 0x2b03      filter -8  flags 0x180 fflags 0         udata 0xa81381d40 err/owner 0
```

`filter -17` 与 `filter -8` 分别落在 `EVFILT_USER` / `EVFILT_MACHPORT` 区间。
表现是**没有真正挂起、立即返回**，调用方收到返回值后马上重试 —— 典型的忙循环。

## 证据 4：杀进程和停 plist 都无效

| 尝试 | 结果 |
|---|---|
| 45 秒内 `kill -9` 共 20 次（fileproviderd / spaceattributiond / cfprefsd） | 进程立刻被 launchd 拉起，CPU 仍 1992%，帧率无改善 |
| 把 `com.apple.FileProvider.plist`、`com.apple.spaceattributiond.plist` 改名禁用后重启 | 进程照样出现 —— **ikernel 自己拉起这些守护进程，不走 plist** |

## 下游影响（可以直接观测到）

* `late-frame-guest` 持续增长：**718 → 1341 → 1613**（帧「迟到」来自 guest，不是 GPU）；
* 跨页面滑动时帧率掉到 **1–7 fps**；
* swap 反复换入换出：`pswpin 9,672,151` / `pswpout 18,622,028` / `pgmajfault 10,887,033`；
* 连带 Android 侧：`surfaceflinger` 56%、`composer@2.3-se` 34%。

## 建议的排查方向

1. **`EVFILT_USER`（-17）与 `EVFILT_MACHPORT`（-8）的挂起语义**：
   这类 filter 必须真正阻塞到事件到来；任何「立即返回」都会把重试型守护进程变成忙循环；
2. `fileproviderd` 启动后会立刻枚举 FileProvider 域。若 `Mobile Documents`
   或共享目录不可达，容易走重试路径 —— 建议加「目录不可用时不重试」；
3. `cfprefsd` 同时出现两个实例、各吃 120–170%，指向 `CFPreferences` 的文件监视
   （`kFSEventStream` 一类）没有被正确挂起；
4. 建议 ikernel 增加一个自检指标：**同一 pid 单位时间内的 kevent 次数**。
   这类问题的日志特征就是 `kev` 刷屏，很容易自动化发现并提前告警。

## 测量环境

```
iDroid   : 0.14.1-81-ga3cceb6e (versionCode 2178)
设备     : Redmi Note 11T Pro+ (MT6895 / Mali-G610 MC6 / 8 GB)
Android  : 13
iOS      : 27.2.1 (24B156)
GPU 驱动 : PanVK（AUTO 模式），reims-vgpu 宿主
iAuth    : 0.7.0（仅用于账户，与本问题无关）
```

补充：同时刻 `gpu-host.log` 的推帧统计、`/proc/pressure/cpu`、`/proc/loadavg`
三处数据一致，可复现。

## 一个相关的观察

`/proc/pressure/cpu` 的 `some avg10` 约 **7.4%**，而 `loadavg` 是 15 —— 说明大量
任务处于 **D 状态（等 I/O / 等内核）**而非纯计算，这与「kevent 挂起语义不对」的
判断一致。
