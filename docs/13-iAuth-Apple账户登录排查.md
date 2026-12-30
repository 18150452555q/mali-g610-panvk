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
