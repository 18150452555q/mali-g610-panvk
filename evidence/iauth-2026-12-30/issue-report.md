# iAuth 0.7.0 + iDroid 0.14.0：Apple 账户登录「验证失败：发生未知错误」

> 可直接贴到 https://github.com/tiann/iauth/issues 的报告正文。
> 相关日志在 `evidence/iauth-2026-12-30/`。

## 环境

| 项 | 值 |
|---|---|
| 手机 | Redmi Note 11T Pro+（Dimensity 8100 / Mali-G610 MC6 / 8 GB） |
| Android | 13 |
| iDroid | **0.14.0**（versionCode 2060，2026-12-30 00:48 安装；0.13.0 上同样失败） |
| iOS | 27.2.1 (24B156)，iPhone14,7 |
| iAuth | **0.7.0**（AuthCompat.dylib 429408 B，2026-12-28 13:02） |
| ElleKit | libinjector.dylib 136960 B |
| 引导环境 | RootHide（`.jbroot-000114514191980C`），Irisin 安装 |
| 网络 | Wi-Fi CMCC-zuZD，无 VPN（`Active default network ... NOT_VPN`） |
| 账户 | 邮箱登录（非手机号），该账户在两台真 iPhone 上可正常登录 |

## 复现步骤

1. iOS 设置 → Apple 账户 → 手动登录
2. 输入邮箱 + 密码 → 继续
3. 约 90 秒后弹出 **「验证失败 / 发生未知错误」**

## 实际行为（auth-compat.log）

```
[01:10:38.664] [akd] aligned ak_addDeviceUDID host=gsa.apple.com path=/grandslam/GsService2/fetchAuthMode
[01:10:38.690] [akd] aligned webview      host=gsa.apple.com path=/grandslam/GsService2/fetchAuthMode
[01:10:43.257] [akd] reprovision (nat_erase) -> ok=1
[01:10:43.259] [akd] provision -> AKAnisetteData #1 ok=1
[01:10:43.590] [akd] nat_erase: order 2 in a row, keeping the identity, retry in 1 s
...                                        （1 / 2 / 4 / 8 / 16 s 退避）
[01:11:16.350] [akd] nat_erase: GSA refused the identity 7 times in a row, giving up
[01:11:25.386] [akd] aligned ... fetchAuthMode                    ← 第二轮
[01:12:01.797] [akd] nat_erase: GSA refused the identity 7 times in a row, giving up
[01:12:01.903] [akd] AIASSession GSA path=/grandslam/GsService2 op=init has_cpd=1 aligned=1
[01:12:05.364] [akd] AIASSession GSA path=/grandslam/GsService2 op=init has_cpd=1 aligned=1
```

**`op=init` 出现，`op=complete` 全程 0 次。**

## anisetted 侧：provisioning 是成功的

```
[01:10:39.889] PROV   starting GSA Anisette provisioning...
[01:10:42.312] PROV   midStartProvisioning OK (spim=347 bytes)
[01:10:43.257] PROV   GSA Anisette provisioned! rinfo=67437824 mid=wrx7ucaq...
```

同一轮里发生了 3 次成功 provisioning，但每个后续请求仍被判为「需要重新 provision」，
即源码 L705 注释里的 **HTTP 433**。

## 已排除（均有实测）

| 怀疑 | 实测 |
|---|---|
| 插件未安装 / 注入未生效 | AuthCompat 注入 19 个进程（accountsd 9、akd 50、appleaccountd 43、appstored 105、itunesstored 92、Preferences 55 hooks） |
| 守护进程未运行 | idroid-anisetted / nacd / fairplayd 3/3 在跑，6969 / 6968 / 19836 均在监听 |
| Anisette 无数据 | `GET /v1/anisette` → `ok:true`，OTP 正常供应；`GET /health` → `provisioned:true` |
| 网络 / DNS / TLS | `setup.icloud.com` HTTP 200；gsa / appleid / setup.icloud 443 均可连 |
| 时钟偏差 | 苹果 `Date: Tue, 29 Dec 2026 17:16:13 GMT`，宿主 UTC `17:16:14`（差 1 s），guest 日志时间一致 |
| VPN / 代理 | `Active default network` 为 WIFI 且 `NOT_VPN` |
| 虚拟序列号被苹果限制 | 按文档重置设备身份并重启：serial `2B7YJS0EDJ` → `EXETTZ0AP6`，device_id / store_guid / hardware_hex 全部重生成，provisioning 再次成功，**失败模式完全不变** |
| 手机号路径（433 常见诱因） | 全程使用邮箱登录 |
| 内存压力 / jetsam | 0.14 重启后无 jetsam；GSSCred 崩溃 0 次新增（0.13 的 #5548 已由 0.14 修复） |
| 崩溃 | 该次登录未产生任何崩溃报告 |

## 补充观察

1. **`md_profiles: 0` / `md_hits: 0` 不是异常** —— `md_profiles_` 按 dsid 索引，
   未登录任何账户时必然为 0（`idroid_anisetted.mm` L813 / L1557）。
2. `nat_erase` 与 `fast-nil` 都是设计行为（节流 / 防 30 s 挂起），不是故障点。
3. `routing_info` 在不同设备身份下恒为 `67437824`，说明是固定申请的 routing 值。
4. 0.7.0 发布（2026-12-28 05:02Z）**早于** iDroid 0.14.0（约 2026-12-29），
   但同样的问题在 0.13.0 上就已存在。
5. 插件自带的 `idroid-auth-selftest` 由 anisetted 启动后 12 s `execl` 拉起，
   其结果写入 guest 的 `/tmp/auth-selftest.log`；该路径在 Android 侧不可见，
   未能取回自检文本。

## 期望

希望能告知：

* `fetchAuthMode` 收到 433 时，iAuth 是否有可调项（例如换 GSA client-info 机型、
  或强制重新走 `midStartProvisioning` 之外的 ADI 路径）？
* 是否需要 guest 侧 `/tmp/auth-selftest.log`？若需要，请教正确的取回方式。

---

## 追加实验（01:25–01:40）：改动 X-Idroid-GSA-Client-Info 里的机型，苹果的应答会变

idroid_anisetted.mm L69 的 kClientInfoGsa 是硬编码：

`
<MacBookPro13,3> <Mac OS X;26.6;25F84> <com.apple.AuthKit/1 (com.apple.akd/1.0)>
`

MacBookPro13,3 是 2016 款 MacBook Pro，而声明运行 macOS 26.6 (25F84)，这个组合在真机上不存在。
用**等长二进制替换**（只改机型那 14 字节，文件大小/偏移/签名结构均不变，实测未被签名校验拦截）试了三种：

| 机型 | 结果 |
|---|---|
| MacBookPro13,3（官方） | fetchAuthMode → 立即 433，nat_erase ×7 放弃，**nacd 全程只有 START/READY**，约 90 s 后报错 |
| **MacBookPro18,1** | **流程推进一层**：[Preferences] AAAbsintheSigner NAC relay OK data=7 sig=405，nacd 首次真正工作：NAC qualify/cert OK (2385 bytes) / NAC session established #1 in 1215ms / NAC sign #1 in=7 -> sig=405 B；随后仍是 nat_erase ×7 + AIASSession op=init 反复，op=complete 依旧 0 次，最终同样报错 |
| Mac14,2（与 nacd 的 hw_model 对齐） | 退回到立即 433，nacd 不再被调用 |

### 由此得到的两点

1. **这个机型字符串是有作用的**：它直接决定苹果是「立刻要求重新 provision」还是「进入设备认证（Absinthe/NAC）」。
   MacBookPro18,1 是三者中唯一能走到 NAC 的。
2. 但**修好机型并不足以登录**。NAC 成功之后，失败点移到了 AIASSession：
   etchAttestationData ×5、AIASSession op=init ×多数、_publicAPSToken fast-nil、op=complete 仍为 0。

### 一个值得作者注意的不一致

X-Idroid-GSA-Client-Info 的机型（anisetted，可改）与 hw.model（nacd 的
SyntheticIdentity::hw_model，Mac14,2，7 字符硬编码、不读 identity.json）是两个独立来源，
天然可能不一致；把 anisetted 改成与 nacd 相同的 Mac14,2 反而更差，说明苹果更在意
client-info 里的机型是否与所报 macOS 版本自洽，而不是与 NAC 的 hw.model 一致。

### 实验后已还原

idroid-anisetted 已恢复官方 sha256 8f351c58…，X-Idroid-GSA-Client-Info 回到
<MacBookPro13,3>，三个守护进程正常。补丁版（33a62e3… = MacBookPro18,1、
13e46298… = Mac14,2）留在本地备查，未部署。

### 补充提问

* kClientInfoGsa 为什么选 MacBookPro13,3？换成 Apple Silicon 机型（如 MacBookPro18,1）
  能让流程进入 NAC，是否说明该机型字符串需要随 macOS 版本调整？
* _publicAPSToken fast-nil 之后 AIAS 会话始终无法 op=complete，是否与推送令牌缺失有关？

---

## 决定性证据（2026-12-30 02:39）：抓到了 Apple 的完整拒绝正文

前述所有推断都是在没有正文的情况下做的。为了拿到它，我用作者源码重新编译了
`AuthCompat.dylib`（macOS 14.8.9 虚拟机 + `clang 16` + `iPhoneOS16.5.sdk`，
`-target arm64e-apple-ios15.0`，9 秒编译），只加诊断、不改逻辑：

1. hook `NSURLSession` 的 `dataTaskWithRequest:completionHandler:`；
2. 探针 hook `dataTaskWithRequest:`，打印 `delegate` 的真实类名 →
   **发现 akd 用的是 `__NSURLSessionLocal` + delegate `AKURLSession`**
   （而不是 `AKAppleIDServerResourceLoadDelegate`，作者 hook 的是后者用来签名）；
3. hook `AKURLSession` 的 `URLSession:dataTask:didReceiveData:` 累积正文、
   `URLSession:task:didCompleteWithError:` 打印状态码与正文。

结果（`evidence/iauth-2026-12-30/auth-compat-diag5.log`）：

```
[02:39:21.754] [akd:134] GSA-RESP path=/grandslam/GsService2/fetchAuthMode code=433 bytes=348 err=none
body=<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>ec</key>
    <integer>-29004</integer>
    <key>em</key>
    <string>This action could not be completed due to possible environment mismatch.</string>
</dict>
</plist>
```

即 **HTTP 433 + `ec = -29004` + "possible environment mismatch"**。

### 这条证据排除了什么

用它重测了「机型与所报 macOS 版本不自洽」的假设：

| client-info 机型 | 该机型能否运行 macOS 26 | `fetchAuthMode` 结果 |
|---|---|---|
| `MacBookPro13,3`（2016 Intel） | 不能 | **433 / -29004** |
| `MacBookPro18,1`（2021 M1 Pro） | 能 | **433 / -29004（完全相同）** |

两次的 `ec`、`em`、响应字节数（348）**逐字节一致**，因此
「2016 款 MacBook Pro 假装跑 macOS 26.6」**不是** -29004 的成因。

### -29004 在 Anisette 语境里的含义

`environment mismatch` 表示 Apple 认为**当前呈报的环境与这次请求所依据的身份不是同一个**。
已排除的候选（均有实测）：

* 设备身份被限制 —— 已整体换新身份（serial `2B7YJS0EDJ` → `EXETTZ0AP6`），不变；
* 机型与 OS 版本失配 —— 见上表，不变；
* Anisette 数据缺失 —— `/v1/anisette` `provisioned:true`，OTP 正常，且
  `midStartProvisioning OK` + `GSA Anisette provisioned!` 反复成功；
* 网络 / DNS / TLS / 时钟 —— 均已单独排除；
* 邮箱 vs 手机号 —— 用的是邮箱，文档说手机号才会触发 -29004，此处不符。

尚未验证的候选（需要作者或更多实验）：

1. **`routing_info` 恒为 `67437824`**，且 OTP 版本字节为 `05` 而 rinfo 首字节也是 `05`，
   但换身份后 rinfo 不变 —— 若 Apple 期望 provisioning 返回的 rinfo 随身份变化，这里就对不上；
2. `X-Apple-I-TimeZone: UTC`、`X-Apple-Locale: en_US` 与实际出口 IP（中国）不一致；
3. `X-Apple-I-SRL-NO`（10 位随机串）与该机型真实序列号格式的匹配性；
4. `X-Apple-I-MD-LU` / `mid` 与 `device_id` 的对应关系。

### 给作者的可复现材料

* 诊断版源码改动（三处，纯增量）在 issue 附件里；
* 编译方法（无需完整 Xcode）：
  `clang++ -target arm64e-apple-ios15.0 -isysroot iPhoneOS16.5.sdk -dynamiclib -std=c++20 -O2 -fobjc-arc -framework Foundation -framework Security src/auth_compat.mm src/function_hooks.mm`
* 还加了**运行时覆盖 client-info** 的开关：把一行文本写进
  `<jbroot>/var/db/idroid-auth/client_info.txt` 即生效，不必重编译 ——
  方便逐个试环境串。

### 一个额外收获

`AKURLSession` 这个名字此前在源码里没有出现。如果作者想自己记录 GSA 响应，
hook `AKURLSession` 的 `URLSession:dataTask:didReceiveData:` 与
`URLSession:task:didCompleteWithError:` 即可，用
`NSURLSession` 的 `dataTaskWithRequest:completionHandler:` 是抓不到的（akd 不走那条路径）。

---

## 附录：一台「被 Apple 接受」的真实环境参考值（2026-12-30 02:53）

同一台 Windows 宿主上的 macOS 虚拟机（reims-vgpu，macOS 14.8.9）**已用同一个
Apple 账户 `gxdianjianshe@qq.com` 登录成功**（DSID 21915656838）。它的环境参数如下，
可作为 iAuth 伪造环境的对照：

| 字段 | 真实 Mac（Apple 接受 ✅） | iAuth 伪造（Apple 拒绝 ❌） |
|---|---|---|
| `hw.model` | `iMac20,1` | `MacBookPro13,3` / `MacBookPro18,1` |
| 序列号 | `C02HQGYHPN5T`（12 位，Intel 格式） | `EXETTZ0AP6`（10 位，`arc4random` 派生） |
| SystemVersion | `14.8.9` | 自称 `26.6` |
| BuildVersion | `23J631` | 自称 `25F84` |
| Hardware UUID | `48B3D9DD-5EFC-59D0-8D09-E65943E82E66` | `0DD54E1A-4DB4-452B-B7D6-EAB7E984CF40`（随机） |
| 时区 | `Asia/Shanghai` | `X-Apple-I-TimeZone: UTC`（硬编码） |
| Locale | 跟随系统 | `en_US`（硬编码） |

### 已验证无效的两个改法

1. **换机型**：`MacBookPro13,3`（2016，跑不了 macOS 26）与 `MacBookPro18,1`
   （2021 M1 Pro，能跑）两次的 433 响应**逐字节相同**（348 B，`ec=-29004`）。
   机型与所报 macOS 版本是否自洽，**不是** -29004 的成因。
2. **只改请求头**：用运行时覆盖让 `AuthCompat` 在请求头里换成真实
   `<iMac20,1> <Mac OS X;14.8.9;23J631>`，但 `anisetted` 的 provisioning
   仍用自身硬编码串 —— 造成「provision 用 A、请求用 B」的新不一致，反而更糟。
   已撤销该覆盖。

### 由此得到的两个方向

* 若要真正替换环境，必须重建 `idroid-anisetted`（`kClientInfoGsa` 在
  `idroid_anisetted.mm` L68，被 L565 的 `/v1/anisette` 响应与 L1710 的
  provisioning 请求共用），并同时处理 `derive_serial_number()` 让序列号格式与机型匹配。
  重建需要先跑 `build_deps.sh` 生成 mbedtls + apple-auth 静态库。
* 或者先排除**账号维度**：用另一个 Apple ID 在这台 iDroid 上试一次。
  若另一个账号成功，则 -29004 与账号安全状态有关，而非环境伪造。

---

# 结论（2026-12-31 00:55）：已解决，原因在 iDroid 一侧，不在 iAuth

用户安装了第二次更新后，Apple 账户**登录成功**。

```
iDroid 0.14.0-34-g3dd65408   versionCode 2094   2026-12-30 13:46  → 失败（433 / -29004）
iDroid 0.14.1-81-ga3cceb6e   versionCode 2178   2026-12-31 00:50  → 成功
```

## 成功链路的完整证据（auth-compat.log）

```
[00:55:01.698] [akd:260] reprovision (nat_erase) -> ok=1
[00:55:01.701] [akd:260] provision -> AKAnisetteData #1 ok=1
[00:55:02.021] [akd:260] GSA-RESP path=/grandslam/GsService2/fetchAuthMode code=200 bytes=320
[00:55:35.819] [akd:260] aligned ak_addDeviceUDID host=gsa.apple.com
                         path=/grandslam/GsService2/lookup/v2/000375-08-d8285d7d-99a7-4d34-8286-096aa6f1973d
[00:55:37.066] [akd:260] GSA-RESP path=/grandslam/GsService2/lookup/v2/000375-08-d8285d7d-... code=200 bytes=43367
[00:55:46.209] [akd:260] AIASSession GSA path=/grandslam/GsService2 op=complete has_cpd=1 aligned=1
[00:55:49.306] [akd:260] GSA-TASK path=/grandslam/GsService2/postdata ... delegate=AKURLSession
[00:55:49.543] [akd:260] GSA-RESP path=/grandslam/GsService2/postdata code=401 bytes=299
```

四个在此之前从未出现过的里程碑：

1. `fetchAuthMode` 返回 **200**（此前每次都 433）；
2. 出现按账号查询 `/lookup/v2/<AccountAlternateDSID>`，返回 **200 / 43367 字节**；
3. **`AIASSession ... op=complete`** —— 这正是之前判定「永远为 0」的那一项；
4. 后续 `postdata` 401 属于未附凭据的探测请求，正常。

其中 DSID `000375-08-d8285d7d-99a7-4d34-8286-096aa6f1973d` 与同一宿主上
macOS 虚拟机里已登录该账号的 `AccountAlternateDSID` **完全一致**，说明苹果侧确认
是同一个 Apple 账户。

## 归因

`-29004 / environment mismatch` 是 **iDroid 0.14.0 早期构建**造成的，不是 iAuth 0.7.0 的问题。
依据：

* 同一个 iAuth 0.7.0、同一个 Apple 账户、同一台手机，只把 iDroid 从
  `0.14.0-34` 换成 `0.14.1-81`，结果从 433 变为 200；
* 而且 iDroid 0.14.0 自己的发布说明就把
  「Signing in to an Apple Account can fail with "Verification Failed" (#2377)」
  列为已知问题；
* 这也解释了为什么作者文档里关于 -29004 的说法（手机号路径、序列号被限）
  与本次现象不完全吻合 —— 那些是 iAuth 侧的解释，本次是 iDroid 侧。

### 归因上的一个保留

成功那一刻机器上装的是**非原版**组合：

* `AuthCompat.dylib` = 我编译的诊断版（只加日志，逻辑未改）；
* `idroid-anisetted` = 我把 `kClientInfoGsa` 的机型从 `MacBookPro13,3` 换成
  `MacBookPro18,1` 的补丁版（等长二进制替换，2 字节）。

因此严格来说，不能 100% 排除机型补丁也有贡献。但可以排除它**单独**起作用：
在 0.14.0-34 上，`MacBookPro13,3` 与 `MacBookPro18,1` 拿到的 433 响应
**逐字节相同**（348 B，`ec=-29004`）。

若要彻底隔离，可用原版 `idroid-anisetted`（`sha256 8f351c58…`）在 0.14.1-81 上
退出登录后重新登一次；原版备份在 `/data/local/tmp/iauth-bin-backup/idroid-anisetted`。

## 对 iAuth 项目的建议

1. **这不是 iAuth 的 bug**，但 iAuth 的排错文档可以把「iDroid 版本过低」列进
   -29004 的排查顺序，并在文档里给出**如何抓 GSA 真实响应**的方法；
2. `-29004` 的正文信息（`ec` + `em`）只有 hook `AKURLSession` 才能拿到，
   hook `NSURLSession` 的 `dataTaskWithRequest:completionHandler:` 是抓不到的；
3. 建议 iAuth 内置一个「GSA 响应日志」开关（默认关），这能省掉大量往返。

## 最终状态

* iDroid `0.14.1-81-ga3cceb6e`，Apple 账户已登录；
* `scripts/iauth-diag.sh` 保留为一键只读诊断；
* 诊断补丁见 `gsa-response-logging.patch`，原始响应见 `gsa-433-bodies.txt`。


---

## 追加（2026-12-31 01:20）：登录成功之后，iCloud 仍然挂不上

账户登录通过、App Store 可用，但设备不出现在其他 iPhone 的设备列表里，家人共享与「查找」均不可用。
把非 200 的 iCloud 响应正文打出来后，原因确定为 **APNs 推送令牌缺失**：

`setup.icloud.com/setup/prefpane/loginDelegates` → 400 / `reasonCode=3005`

```
ErrorID        : ICLOUD_INVALID_DEVICE_TOKEN
Header         : 无法登录 iCloud。
Body           : 由于验证此 Mac 的身份时出现问题，因此你无法登录 iCloud。
                 请尝试重新启动 Mac，然后重新登录。
DialogType     : GenericDialog
```

`gsas.apple.com/grandslam/GsService2/postdata` → 401

```
ec = -800012
em = "Push token is invalid."
```

即：iDroid 没有真实 APNs 连接 → `_publicAPSToken` 返回 nil（AuthCompat 的 fast-nil 守卫）
→ 令牌无效 → iCloud 判定 `ICLOUD_INVALID_DEVICE_TOKEN` → 设备登记失败。

### 能力边界

* 可用：账户凭据验证、名字显示、App Store 登录/下载/购买；
* 不可用：iCloud 设备登记、设备列表、查找我的、家人共享、云盘与备份同步。

### 不是换设备能解决的

APNs 令牌按「设备 + 应用证书」签发并由服务端校验，真 Mac 或 macOS 虚拟机的令牌不能转让给
iDroid 的虚拟 iPhone。要支持 iCloud，必须由 iDroid 实现 APNs 桥接。

原始日志见 `icloud-aafail-2026-12-31.log`。


---

## 追加（2026-12-31 01:44）：合成推送令牌只过了第一道门

探针版让 `_publicAPSToken` 返回合成 32 字节令牌后：

* `postdata` 从 **401 `-800012 Push token is invalid.`** 变为 **200**，返回 `attestationNonce`
  → 这一层苹果只校验令牌格式，不校验真伪；
* `loginDelegates` 仍然 **400 / `ICLOUD_INVALID_DEVICE_TOKEN`**；
* 中间出现 `AAURLSessionContext NAC relay OK data=538 flow=0 sig=933 b64=1244`，
  即本机确实对 nonce 签了名，但苹果不接受。

因此真墙是**设备证明（attestation / Absinthe-NAC）**，`ICLOUD_INVALID_DEVICE_TOKEN`
中的 "DEVICE_TOKEN" 指设备证明令牌，而非推送令牌。

### 对照组身份差异（同一宿主、同一账号、已被苹果接受的 macOS 虚拟机）

```
hw.model   iMac20,1                          vs  MacBookPro18,1
Serial     C02HQGYHPN5T (12 位 Intel)        vs  EXETTZ0AP6 (10 位随机)
Board-ID   Mac-CFF7D910A743CAAF              vs  （无）
ROM        52:54:00:1e:a3:0e                 vs  （无）
MLB        （未注入也能过）                   vs  （无）
HW UUID    48B3D9DD-5EFC-59D0-8D09-E65943E82E66 vs 0DD54E1A-...
```

待验证：若设备证明绑定 board-id/机型，补齐这两项后 `loginDelegates` 是否仍然拒绝。
需要重编译 `idroid-anisetted`（`board-id`/`ROM` 位于 provisioning 请求体的 `cpd` 内，非 HTTP 头）。


---

## 追加（2026-12-31 02:00）：身份对齐四组实验，全部同样被拒

重编译 `idroid-anisetted`（源码级，含运行时 client-info 覆盖），逐一测试：

| client-info | loginDelegates |
|---|---|
| `MacBookPro13,3` / 26.6 / 25F84 | 400 `3005` |
| `MacBookPro18,1` / 26.6 / 25F84 | 400 `3005` |
| `MacBookPro18,1` / 26.0 / 26A434 | 400 `3005` |
| `Mac14,2` / 26.0 / 26A434（与 nacd hw_model 完全一致） | 400 `3005` |

同时从 `apple-auth` 源码确认：anisette 的 provisioning 只使用
**20 字节 `hardware` + platform + serial + client-info**，
**不含 board-id / ROM / MLB**（`X-Apple-Device-Model` 仅见于 testflight 与商店路径）。

结论：被拒的是设备证明签名本身，不是元数据；iCloud 设备登记不可达。
实验后已把 `idroid-anisetted`（`8f351c58`）与 `AuthCompat`（`861939d1`）恢复官方原版，
并删除 `client_info.txt`。
