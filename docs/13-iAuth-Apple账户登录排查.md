# iAuth / Apple 账户登录排查（2026-12-30 → 12-31）

## 一句话结论

**「验证失败，发生未知错误」是 iDroid 0.14.0 早期构建的问题，不是 iAuth 插件的问题。**
把 iDroid 从 `0.14.0-34-g3dd65408` 升到 `0.14.1-81-ga3cceb6e` 后，同一个 iAuth 0.7.0、
同一个 Apple 账户、同一台手机，直接登录成功。

## 现象与最终定位

| 阶段 | iDroid 版本 | `fetchAuthMode` | 结果 |
|---|---|---|---|
| 排查时 | `0.14.0-34-g3dd65408`（vC 2094） | **433** | 失败，`ec=-29004` |
| 升级后 | `0.14.1-81-ga3cceb6e`（vC 2178） | **200** | 成功 |

苹果的原始应答（此前从未被记录过）：

```
GSA-RESP path=/grandslam/GsService2/fetchAuthMode code=433 bytes=348
<dict><key>ec</key><integer>-29004</integer>
      <key>em</key><string>This action could not be completed due to
      possible environment mismatch.</string></dict>
```

`-29004 / environment mismatch` 是 iDroid 0.14.0 早期构建造成的。佐证：该版本的发布说明
自己就把「Signing in to an Apple Account can fail with "Verification Failed" (#2377)」
列为已知问题。

## 关键发现：怎么才能抓到 GSA 的真实响应

iAuth 0.7.0 的 `AuthCompat` 只记录**请求**，不记录**响应**，所以此前所有判断都只能是推断。
在 macOS 虚拟机上重编译一个只加日志的 `AuthCompat.dylib` 后才发现：

* `akd` 的 GSA 流量走 **`__NSURLSessionLocal` + delegate `AKURLSession`**；
* hook `NSURLSession` 的 `dataTaskWithRequest:completionHandler:` **抓不到任何东西**
  （akd 不用 completion handler）；
* 正确做法是 hook `AKURLSession` 的
  `URLSession:dataTask:didReceiveData:`（累积正文）和
  `URLSession:task:didCompleteWithError:`（打印状态码 + 正文）。

完整补丁见 `evidence/iauth-2026-12-30/gsa-response-logging.patch`，
原始应答见同目录 `gsa-433-bodies.txt`、成功链路见 `success-0.14.1.log`。

## 成功链路的四个里程碑

```
[00:55:02.021] GSA-RESP fetchAuthMode code=200                 ← 此前永远 433
[00:55:35.819] aligned ... lookup/v2/000375-08-d8285d7d-99a7-…  ← 按账号 DSID
[00:55:37.066] GSA-RESP lookup/v2/<DSID> code=200 bytes=43367
[00:55:46.209] AIASSession ... op=complete                     ← 此前 0 次
```

那个 DSID 与同一宿主上 macOS 虚拟机里登录同一账户的 `AccountAlternateDSID` 完全一致。

## 排查中被排除的假设（都有实测）

| 假设 | 结论 |
|---|---|
| 插件没装好 / 装错位置 | 否。插件在 `.jbroot-*`（不是 iOS 根目录），注入 19 个进程 |
| 守护进程没起 | 否。anisetted / nacd / fairplayd 3/3，6969 / 6968 / 19836 都在听 |
| Anisette 数据缺失 | 否。`provisioned:true`，`midStartProvisioning OK` + `GSA Anisette provisioned!` 反复成功 |
| 网络 / DNS / TLS / 时钟 | 否。`setup.icloud.com` 200，Apple `Date` 与本机差 1 秒 |
| VPN | 否。活动网络 `NOT_VPN` |
| 虚拟序列号被 Apple 限制 | 否。整体换新身份（serial `2B7YJS0EDJ` → `EXETTZ0AP6`），失败模式不变 |
| 手机号路径（作者文档说法） | 否。全程用邮箱 |
| 机型与所报 macOS 版本不自洽 | 否。`MacBookPro13,3`（2016）与 `MacBookPro18,1`（2021）拿到的 433 响应**逐字节相同** |

## 一个附带的方法：不用完整 Xcode 编译 iOS 插件

在一台 macOS 虚拟机上（本机是 reims-vgpu 跑的 macOS 14.8.9）：

```sh
# 只装 Command Line Tools（约 700 MB），再拉 theos 的 iOS SDK（约 221 MB）
clang++ -target arm64e-apple-ios15.0 \
  -isysroot <iPhoneOS16.5.sdk> -dynamiclib -std=c++20 -O2 -fobjc-arc \
  -installpath @rpath/AuthCompat.dylib -framework Foundation -framework Security \
  src/auth_compat.mm src/function_hooks.mm -o AuthCompat.dylib
codesign -f -s - AuthCompat.dylib
```

`AuthCompat.dylib` 单文件编译 **9 秒**完成，不需要完整 Xcode（约 30 GB）。
若要编译 `idroid-anisetted` / `nacd` 则需要 `build_deps.sh` 先构建
mbedtls + apple-auth + unicorn 静态库。

## 复现与复查

```sh
# 只读诊断（设备上执行）
adb push scripts/iauth-diag.sh /data/local/tmp/ && \
adb shell "su -c 'sh /data/local/tmp/iauth-diag.sh'"
```

脚本会报告：越狱根、插件文件、守护进程、三个端口、`/health`、注入日志、
`GSA refused` / `op=init` / `op=complete` 计数、崩溃报告数量。

## 交付物

| 文件 | 内容 |
|---|---|
| `evidence/iauth-2026-12-30/issue-report.md` | 完整报告（含可提交给作者的正文） |
| `evidence/iauth-2026-12-30/gsa-response-logging.patch` | 145 行诊断补丁 |
| `evidence/iauth-2026-12-30/gsa-433-bodies.txt` | 4 次 433 的原始应答 |
| `evidence/iauth-2026-12-30/success-0.14.1.log` | 成功链路原始日志 |
| `scripts/iauth-diag.sh` | 一键只读诊断 |

## 给作者的反馈要点

1. `-29004` 的正文只有 hook `AKURLSession` 才拿得到，建议内建一个默认关闭的
   「GSA 响应日志」开关；
2. 排错文档可以把「iDroid 版本过低」加进 `-29004` 的排查顺序；
3. #2377 在 `0.14.1-81` 已修复。


## 更深一层（2026-12-31 01:20）：iCloud 为什么挂不上 —— 是 APNs

登录成功之后仍然有一个现象：这台设备在别的 iPhone 上看不到，家人共享不可用，「查找」也关不掉。
把非 200 的 iCloud 响应正文打出来之后，原因就完全确定了。

### 苹果的原始拒绝

`setup.icloud.com/setup/prefpane/loginDelegates` → **HTTP 400，`reasonCode=3005`**：

```xml
<key>ErrorID</key>          <string>ICLOUD_INVALID_DEVICE_TOKEN</string>
<key>localizedError</key>   <string>ICLOUD_INVALID_DEVICE_TOKEN</string>
<key>Header</key>           <string>无法登录 iCloud。</string>
<key>Body</key>
<string>由于验证此 Mac 的身份时出现问题，因此你无法登录 iCloud。
请尝试重新启动 Mac，然后重新登录。</string>
<key>DialogType</key>       <string>GenericDialog</string>
```

同一份日志里紧接着给出了令牌为什么无效
（`gsas.apple.com/grandslam/GsService2/postdata` → 401）：

```xml
<key>ec</key> <integer>-800012</integer>
<key>em</key> <string>Push token is invalid.</string>
```

### 因果链

```
iDroid 没有真实的 APNs 连接
  → akd 的 _publicAPSToken 返回 nil（AuthCompat 里那条 fast-nil 守卫正是为此而设）
  → 苹果收到无效推送令牌：-800012 "Push token is invalid."
  → iCloud 判定设备令牌无效：ICLOUD_INVALID_DEVICE_TOKEN
  → loginDelegates 400 → 设备登记失败
  → 设备列表不可见 / 查找不可切换 / 家人共享不可用
```

注意 `_publicAPSToken fast-nil` 在早期日志里就反复出现，当时被当成「避免 30 秒挂起的正常设计」，
实际上它就是这个问题的源头。

### 能力边界（实测）

| 能力 | 状态 | 依据 |
|---|---|---|
| Apple 账户凭据验证 | ✅ | `signin/v2/login` 200 |
| 账户名字显示 | ✅ | 设置内正常 |
| App Store 登录 / 下载 / 购买 | ✅ | 用户实测；`amp-account` 付款摘要 200 |
| **iCloud 设备登记** | ❌ | `loginDelegates` 400 / `ICLOUD_INVALID_DEVICE_TOKEN` |
| 设备列表 / 查找我的 / 家人共享 | ❌ | 依赖设备登记 |
| iCloud 云盘 / 备份同步 | ❌ | 同上 |

这正是作者文档里 `ICLOUD_UNSUPPORTED_DEVICE` 写着「原因还没有完全查明」的那一件事。

### 为什么换一台真 Mac、或者用 macOS 虚拟机，都救不了

APNs 令牌是苹果按 **「设备 + 应用证书」** 签发给该设备本身的，服务端会校验其有效性：

* 真 Mac / macOS 虚拟机各有自己的令牌，**无法转让**给 iDroid 里那台虚拟 iPhone；
* 多一台 Mac 只是让账户的设备列表里多一台 Mac，iDroid 那台仍然登记不上；
* 因此唯一可能的出路是 **iDroid 自己实现 APNs 桥接**（真实的推送连接 + 对应证书），
  这是 iDroid 侧的功能开发，不是 iAuth 能补的。

### 给作者的反馈

1. iAuth 文档可以把能力边界写清楚：**覆盖账户与 App Store，不含 iCloud 设备登记**，
   避免用户以为「登录成功 = iCloud 可用」；
2. `ICLOUD_INVALID_DEVICE_TOKEN` 与 `-800012 Push token is invalid` 是这条链路的指纹，
   可以直接写进排错文档；
3. 若要支持 iCloud，需要 APNs 桥接，可在文档里作为「不支持」明确写出。


## 合并实验（2026-12-31 01:44）：真正的墙是设备证明，不是推送令牌

为了让一次重启同时回答三个问题，做了一个探针版 `AuthCompat`：

1. 打印 iDroid 实际呈报的身份字段；
2. 保留非 200 响应的完整正文（`AAFAIL`）；
3. **只要 `<jbroot>/var/db/idroid-auth/fake_aps` 存在，
   `_publicAPSToken` 就返回一个合成但格式合法的 32 字节令牌**，
   用来区分"苹果没收到令牌"和"苹果不认这个令牌"。

> 探针用完已撤销，`fake_aps` 已删除，设备恢复官方 `AuthCompat`（`861939d1`）。

### 结果一：合成令牌让 `postdata` 从 401 变成 200

```
之前  postdata → 401  ec=-800012  em="Push token is invalid."
之后  postdata → 200  返回 attestationNonce
```

说明在**这一层苹果并不校验令牌真伪，只要求格式合法**。

### 结果二：但 `loginDelegates` 仍然拒绝

同一次尝试里紧接着：

```
[01:45:11.380] AAURLSessionContext NAC relay OK data=538 flow=0 sig=933 b64=1244
[01:45:08.542] AAFAIL .../loginDelegates http=400 reason=3005
              ErrorID = ICLOUD_INVALID_DEVICE_TOKEN
```

即：苹果下发 `attestationNonce` → iDroid 用 nacd 对 nonce 签名（本地成功，
`NAC relay OK sig=933`）→ **苹果仍然不接受**。

### 因此要修正前面的说法

之前把 `-800012 Push token is invalid.` 当成根本原因，**这个结论不完整**。
实际是两道门：

| 门 | 内容 | 状态 |
|---|---|---|
| 第 1 道 | 推送令牌格式合法 | ✅ 合成令牌即可通过 |
| 第 2 道 | **设备证明（attestation / Absinthe-NAC）** | ❌ 苹果发 nonce、本机签名成功、苹果不接受 |

`ICLOUD_INVALID_DEVICE_TOKEN` 里的 "DEVICE_TOKEN" 指的是**设备证明令牌**，
不是推送令牌。

### 为什么 macOS 过得去、iOS 过不去

* **macOS（Intel）**：iCloud 只认「软件身份自洽」，不做硬件证明 —— 所以虚拟机可以登录；
* **iOS**：要求由可信硬件 / SEP 背书的设备证明。iDroid 用 Unicorn 模拟 Apple 的
  `AppleAccount` 二进制去签名，本地能产出签名，但苹果不承认。

### 对照组给出的身份差异

同一宿主上**已被苹果接受**的 macOS 虚拟机（`gxdianjianshe@qq.com` 已登录）：

| 字段 | macOS 虚拟机（接受 ✅） | iAuth（拒绝 ❌） |
|---|---|---|
| `hw.model` | `iMac20,1` | `MacBookPro18,1` |
| Serial | `C02HQGYHPN5T`（12 位 Intel 格式） | `EXETTZ0AP6`（10 位，`arc4random` 派生） |
| **Board-ID** | `Mac-CFF7D910A743CAAF` | **没有这个概念** |
| **ROM** | `52:54:00:1e:a3:0e`（网卡 MAC） | **没有** |
| MLB | 未注入也能过 | 无 |
| Hardware UUID | `48B3D9DD-5EFC-59D0-8D09-E65943E82E66` | `0DD54E1A-4DB4-452B-B7D6-EAB7E984CF40` |

**这是唯一还没验证过的可测假设**：设备证明很可能绑定 `board-id` 与机型，
而 iAuth 只伪造了 `hardware_hex` + `serial` + `model` 三样。

难点：`board-id` / `ROM` 不是 HTTP 头，而是 `idroid-anisetted` 在 provisioning
请求体（`cpd`）里带的，**运行时改不了**，必须重编译 anisetted
（需先跑 `build_deps.sh` 构建 mbedtls + apple-auth + unicorn 静态库）。


## 身份对齐实验（2026-12-31 02:00）：四组 client-info 全部同样被拒

为了验证「签发 anisette 的身份」与「做设备证明的身份」不一致才是原因，
从源码重新编译了 `idroid-anisetted`，并把 `kClientInfoGsa` 改成**运行时可覆盖**
（`<jbroot>/var/db/idroid-auth/client_info.txt`，一行文本，重启守护进程生效），
这样换环境串不必反复重编译。

编译方式（不需要完整 Xcode，也不需要 unicorn）：

```sh
clang++ -arch arm64e -miphoneos-version-min=15.0 -isysroot <iPhoneOS16.5.sdk> \
  -std=c++20 -O2 -fobjc-arc -DAPPLE_AUTH_STATIC_DEFINE -DIDROID_PKG_VERSION='"0.7.0-idx"' \
  -Ibuild/deps/include -Ideps/apple-auth/include -framework Foundation \
  src/idroid_anisetted.mm \
  build/deps/lib/libapple_auth.a build/deps/lib/libmbedx509.a build/deps/lib/libmbedcrypto.a \
  -o idroid-anisetted
```

`build_deps.sh` 会顺带尝试构建 unicorn（需要 cmake，本机没有），
但 **anisetted 只需要 apple-auth + mbedtls 三个静态库**，所以不受影响。

### 结果：四组全部 400 / 3005

| client-info | `loginDelegates` |
|---|---|
| `<MacBookPro13,3> <Mac OS X;26.6;25F84>`（官方默认） | 400 / `3005` |
| `<MacBookPro18,1> <Mac OS X;26.6;25F84>` | 400 / `3005` |
| `<MacBookPro18,1> <Mac OS X;26.0;26A434>`（OS/构建号对齐 nacd 的 AppleAccount） | 400 / `3005` |
| `<Mac14,2> <Mac OS X;26.0;26A434>`（**机型也与 nacd 的 hw_model 完全一致**） | 400 / `3005` |

四次尝试的 `signin/v2/login` 都是 200，`loginDelegates` 都是 400 / `3005`。

**结论：client-info（机型 / 系统版本 / 构建号）不是变量。** 与 nacd 完全对齐也没有任何变化，
说明被拒的是**设备证明签名本身**，而不是我们呈报的元数据。

### 同时排除：board-id / ROM / MLB 根本不在协议里

读过 `apple-auth` 的 provisioning 实现后确认，anisette 只知道这些输入：

```cpp
lookup                GET  /GsService2/lookup
midStartProvisioning  POST                      → spim（240 字节挑战）
ProvisioningSession(spim, hardware, seconds, platform)
midFinishProvisioning POST { cpim }             → ptm / tk / X-Apple-I-MD-RINFO
```

即：**20 字节 `hardware`（MID 的根）、platform（mac/ios）、serial、client-time、locale、client-info**。
`X-Apple-Device-Model` 只出现在 testflight 与 App Store 路径，不在 anisette 里。

所以「给 anisetted 补 board-id / ROM」是无效方向 —— 苹果不读这些字段。
这一点在动手前就查清了，省掉了一次无用的重编译。

### 最终结论

| 关卡 | 可绕过？ | 依据 |
|---|---|---|
| 推送令牌 | ✅ 可以（合成 32 字节令牌即通过 `postdata` → 200） | 实测 |
| **设备证明 attestation** | ❌ **不行** | 苹果发 nonce、本机 `NAC relay OK sig=933`、`loginDelegates` 仍 400 |

因此 iCloud 设备登记在 iDroid 上不可达，且**不是靠改元数据能接近的**：
它要求能通过苹果校验的设备证明。macOS（Intel）不需要这一层，所以同一宿主上的
macOS 虚拟机可以正常登录——这也解释了此前观察到的 macOS / iOS 不对称。
