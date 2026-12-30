# scripts/ — 部署、回滚、构建

分两类：**PC 上跑的**（Windows PowerShell / bash）和**设备上跑的**（root shell）。

## PC 侧

| 文件 | 用途 |
|---|---|
| （已移到 `一键部署/`）`configure.ps1` | 一键部署：找 adb → 校验 root → 装**两个** KernelSU 模块（驱动 + 回收器）→ **立即激活（免重启）** → 打印状态 → 重启 iDroid；`-NoReaper` 可只装驱动 |
| （已移到 `一键部署/`）`一键部署.bat` | 双击入口，调用 `configure.ps1`（已带 `ExecutionPolicy Bypass`） |
| `pack_deployer.py` | 把脚本 + 两个模块 zip + 说明打包成 `一键部署/PanVK_G610_一键部署包.zip` |
| `build-tools.sh` | 用 NDK 交叉编译 `src/*.c` → `tools/` |
| `一键部署说明.md` | 部署包里给最终用户看的说明 |

用法：

```bat
一键部署.bat
一键部署.bat -Serial <YOUR_SERIAL>
set ADB=F:\path\to\adb.exe && 一键部署.bat
```

`configure.ps1` 做了几件容易被忽略的事：

* adb 可能在 PATH 里叫别的名字 → 先看 `$env:ADB`，再 `Get-Command adb -CommandType Application`
  （**注意不能定义同名函数**，否则会遮蔽 adb），最后才回落到常见安装路径；
* adb 往 stderr 写进度，`ErrorActionPreference=Stop` 会让脚本炸掉 → 调用处局部放宽；
* KernelSU 的 `ksud module install` 只把模块放进 `modules_update`，重启才生效 →
  脚本自己完成"移动到 modules/ + 跑一次 service.sh"的激活动作。

## 设备侧（`su -c '...'`）

| 文件 | 用途 |
|---|---|
| `install_working_driver.sh` | 把指定 `.so` 装进 iDroid（自动定位 `nativeLibraryDir`、备份原驱动、设 `PANVK`）；`--rollback` 还原 |
| `rollback_idroid_driver.sh` | `install_working_driver.sh --rollback` 的快捷方式 |
| `verify.sh` | 自检：`vkprobe` + `vkclear`，输出 `VERIFY OK` / `VERIFY FAILED` |
| `prepare-gaming.sh` | 开游戏前清一遍：回收 iDroid 会话、可选停掉后台大户、丢页面缓存，前后各报 loadavg/内存/PSI/D 状态。停在最前的是 `BACKGROUND_APPS` 列表，按需改 |
| `post-update-check.sh` | iDroid 更新后跑一次：版本、自带驱动能否建/渲染、模块有没有误覆盖官方驱动、会话泄漏是否仍存在 |
| `emergency.sh` | 按场景开/关紧急兜底（`on`/`off`/`status`），靠 `/data/adb/idroid_reap/emergency` 开关文件，不改配置 |
| `idroid-launch.sh` | 开 iOS 虚拟机专用：清内存 + 开紧急兜底 + 启动 iDroid；`--off` 用完后关闭 |
| `idroid-reap.sh` | 单文件版回收器（不装模块时用）；默认 iDroid 在前台不动手；`--status` / `--force` |

典型用法：

```sh
adb push scripts/install_working_driver.sh /data/local/tmp/
adb shell su -c 'sh /data/local/tmp/install_working_driver.sh /data/local/tmp/new.so'
adb shell su -c 'sh /data/local/tmp/verify.sh'
adb shell su -c 'sh /data/local/tmp/install_working_driver.sh --rollback'
```

> 平时推荐用 KernelSU 模块（`module/`），它会**每次开机自动维护**这些状态。
> 这里的脚本更适合临时试验或救砖。

所有设备侧脚本都自己解析 iDroid 的安装路径，不硬编码 `/data/app/~~xxx==/`，因此
app 升级、多用户、不同机型的路径变化都不影响。

## 仓库维护脚本

| 文件 | 用途 |
|---|---|
| `check_encoding.py` | 检查所有文本文件：`.ps1` 必须 UTF-8 带 BOM、`.bat` 纯 CRLF、其它文件无 CRLF 且能按 UTF-8 解码。`--fix-eol` 可顺手把 CRLF 改成 LF |
| `checksums.py` | 重新生成仓库根目录的 `校验和.txt` |
| `sync_sources.py` | 把各模块源码同步到 `驱动模块/源码/`、`修复内存泄露/源码/`，让每个成品目录自包含；`--check` 验证是否走样 |
| `linkcheck.py` | 检查所有 markdown 里的相对链接能否解析（GitHub 上点得开）；`http(s)`/锚点跳过 |
| `validate_templates.py` | 校验 `.github/ISSUE_TEMPLATE/*.yml` 的 YAML 语法与必备字段（需要 `pyyaml`） |

```sh
python3 scripts/check_encoding.py
python3 scripts/checksums.py
python3 scripts/sync_sources.py          # 刷新成品目录里的源码副本
python3 scripts/sync_sources.py --check  # 只检查有没有走样
python3 scripts/linkcheck.py             # 死链检查
python3 scripts/validate_templates.py    # issue 模板校验（需 pyyaml）
```

这两个是踩坑之后加的：某次 `.ps1` 存成无 BOM 的 UTF-8，PowerShell 5.1 按 ANSI 读，
中文把后面的引号吃掉，报了一堆假的"缺少 }"。


## iAuth / Apple 账户（排查记录见 [docs/13](../docs/13-iAuth-Apple账户登录排查.md)）

| 文件 | 用途 |
|---|---|
| `iauth-diag.sh` | **设备侧**只读诊断：越狱根、插件文件、三个守护进程、6969/6968/19836 端口、`/health`、注入日志、`GSA refused` / `op=init` / `op=complete` 计数、崩溃报告数量 |
| `iauth-build-macos.sh` | **PC 侧（macOS）**编译 `AuthCompat.dylib`：只用 Command Line Tools 的 clang + theos 的 iPhoneOS SDK，约 9 秒，**不需要 30 GB 的完整 Xcode**；自带 `xcrun` 垫片让源码里的 `xcrun --sdk iphoneos` 能找到 SDK |
| `iauth-patch-anisetted.py` | **等长**替换 `idroid-anisetted` 里写死的 GSA 机型字符串：只改机型那一段、用空格补齐到同长，因此不动任何偏移与签名结构；`--dry-run` 看当前机型，`--restore` 还原 |

```sh
# 设备侧诊断
adb push scripts/iauth-diag.sh /data/local/tmp/
adb shell su -c 'sh /data/local/tmp/iauth-diag.sh'

# 编译一个只加日志的 AuthCompat（在 macOS 上）
./scripts/iauth-build-macos.sh --src ~/build/iauth-main

# 看/改设备身份里写死的机型
python3 scripts/iauth-patch-anisetted.py --binary anisetted --dry-run
python3 scripts/iauth-patch-anisetted.py --binary anisetted --model MacBookPro18,1
```

三条经验，都是踩出来的：

* 插件装在 `.jbroot-*` 里，**不是** iOS 根目录的 `/usr/lib`；只看根目录会得出"没装"的错误结论；
* `akd` 的 GSA 流量走 `__NSURLSessionLocal` + delegate **`AKURLSession`**，
  hook `NSURLSession` 的 `dataTaskWithRequest:completionHandler:` **抓不到任何响应**；
* **只改请求头里的机型没有意义**——`idroid-anisetted` 的 provisioning 与对外上报
  用的是同一个写死的常量，两边不一致反而更容易被苹果拒（`-29004`）。
