# iAuth / Apple 账户登录失败 —— 诊断证据（2026-12-30 00:54 复现）

## 环境

| 项 | 值 |
|---|---|
| iDroid | **0.14.0**（versionCode 2060，2026-12-30 00:48 安装） |
| iOS | iPhone OS 27.2.1 (24B156)，iPhone14,7 |
| 越狱根 | `private/var/containers/Bundle/Application/.jbroot-000114514191980C` |
| ellekit | libinjector.dylib 136960 B（2026-12-29 21:20） |
| appleauth | **0.7.0**（AuthCompat.dylib 429408 B，2026-12-28 13:02） |
| anisetted | v0.7.0，apple-auth=0.1.3 |
| 网络 | Wi-Fi CMCC-zuZD，`setup.icloud.com` 返回 HTTP 200 |

## 插件确实在工作（证据）

`auth-compat.log` 显示注入 19 个进程，各自安装 Hook：

```
[00:48:48] [accountsd:68]         installed 9 ObjC hooks
[00:48:50] [identityservicesd:74] installed 28 ObjC hooks
[00:48:52] [cloudd:96]            installed 28 ObjC hooks
[00:48:54] [cdpd:107]             installed 35 ObjC hooks
[00:48:56] [akd:124]              installed 50 ObjC hooks
[00:48:57] [appleaccountd:131]    installed 43 ObjC hooks
[00:48:59] [appstored:126]        installed 105 ObjC hooks
[00:49:00] [itunesstored:143]     installed 92 ObjC hooks
[00:51:20] [Preferences:207]      installed 55 ObjC hooks
```

三个守护进程在跑，端口在听：

```
pid=11950 comm=idroid-anisette   127.0.0.1:6969
pid=11982 comm=idroid-fairplay   127.0.0.1:6968
pid=12043 comm=idroid-nacd       127.0.0.1:19836
```

`GET /health`（失败后立即取样）：

```json
{"apple_auth_version":"0.1.3","provisioned":true,"store_provisioned":true,
 "sap_ready":false,"sap_hits":0,"store_hits":0,"md_profiles":0,"md_hits":0,
 "kbsync_hits":0,"gsa_hits":60,"routing_info":"67437824",
 "serial_number":"2B7YJS0EDJ","device_id":"AE58A866-2AB1-49BA-B6C9-E873ABE59BB5"}
```

## 失败序列（00:54:49 – 00:56:16，一次真实登录尝试）

```
[00:54:49.099] [akd:129] aligned ak_addDeviceUDID host=gsa.apple.com path=/grandslam/GsService2/fetchAuthMode
[00:54:49.125] [akd:129] aligned webview host=gsa.apple.com path=/grandslam/GsService2/fetchAuthMode
[00:54:52.480] [akd:129] reprovision (nat_erase) -> ok=1
[00:54:52.488] [akd:129] provision -> AKAnisetteData #1 ok=1
[00:54:52.779] [akd:129] nat_erase: order 2 in a row, keeping the identity, retry in 1 s
...（每轮间隔翻倍：1/2/4/8/16 s）
[00:55:25.358] [akd:129] nat_erase: GSA refused the identity 7 times in a row, giving up
[00:55:35.632] [akd:129] aligned ... fetchAuthMode          ← 第二轮，同样 7 次
[00:56:12.449] [akd:129] nat_erase: GSA refused the identity 7 times in a row, giving up
[00:56:12.472] [akd:129] AKNativeAnisetteService.fetchAttestationData #1 -> baa=1
[00:56:12.475] [akd:129] AKAppleIDPushHelperService._publicAPSToken fast-nil (conn=1)
[00:56:12.521] [akd:129] AIASSession GSA path=/grandslam/GsService2 op=init has_cpd=1 aligned=1
[00:56:16.811] [akd:129] AIASSession GSA path=/grandslam/GsService2 op=init has_cpd=1 aligned=1
                                                  ↑ 始终没有 op=complete
```

用户界面报错：**「验证失败，发生未知错误。」**

## 同时，anisetted 侧 provisioning 是成功的

```
[00:54:50.709] PROV   starting GSA Anisette provisioning...
[00:54:52.167] PROV   midStartProvisioning OK (spim=347 bytes)
[00:54:52.477] PROV   GSA Anisette provisioned! rinfo=67437824 mid=CZg/PQG95fSiLh2V8Orf9NjX1l/7W9aU7osK4J+...
[00:55:37.629] PROV   GSA Anisette provisioned! rinfo=67437824 ...
[00:56:16.755] PROV   GSA Anisette provisioned! rinfo=67437824 ...
```

也就是说：**苹果肯下发 Anisette 身份，但随后的账户认证请求被 GSA 拒绝。**

## 排除项（都已验证不是原因）

| 怀疑 | 结论 |
|---|---|
| 插件没装 / 装错位置 | 否。装在 `.jbroot`，注入 19 个进程 |
| 守护进程没起 | 否。三个都在跑，端口都在听 |
| Anisette 拿不到数据 | 否。`/v1/anisette` 返回 `ok:true`，OTP 正常供应 |
| 网络 / DNS / TLS | 否。`setup.icloud.com` HTTP 200，GSA provisioning 成功 |
| 时间偏差 | 否。VM UTC 与宿主一致 |
| 崩溃 | 否。这次尝试**没有产生任何崩溃报告** |
| 内存压力 / jetsam | 否。0.14 重启后无 jetsam 记录 |
| GSSCred 反复崩溃（0.13 的 #5548） | 已随 0.14 消失（0 次新增） |

## 尚未解释的观察

1. `sap_ready: false`、`sap_hits: 0`、`store_hits` 在手动 GET /store 前为 0。
   SAP-200 需要 Store bag 里的 `sign-sap-setup-cert` / `sign-sap-setup-buffer`，
   再访问 `s.mzstatic.com/sap/setupCert.plist` 与 `fpinit.itunes.apple.com/v1/signSapSetup/legacy`。
   本次登录流程从未触发该路径。
2. `nacd`（NAC/Absinthe 设备认证，Unicorn 模拟 macOS AppleAccount）在登录期间**完全没有被调用**，
   只有启动日志。它已缓存 `AppleAccount_26A434`（4771992 B）。
3. `routing_info` 从启动时的 `84215040`（0x05050100）变为 re-provision 后的 `67437824`（0x04050500），
   而 OTP 内容仍以版本字节 `05` 开头（`AAAABQ...`）。字节序是否一致未确认。
4. `_publicAPSToken fast-nil` —— 推送令牌为 nil。
5. `AIASSession ... op=init` 出现但 `op=complete` 从未出现。

## 与上游已知问题的对应

iDroid v0.14.0 发布说明「已知问题」原文：

> **Signing in to an Apple Account can fail with "Verification Failed" (#2377).**
> 登录 Apple 账户可能失败并提示「验证失败」。

本次报错文案与之一致。

## 建议的下一步

1. 在 iOS 的 IRISIN 中刷新源，检查 `iDroid Apple Auth` 是否有 > 0.7.0 的版本（本机装的 0.7.0 构建于 12-28）。
2. 若仍失败，把本目录日志附到 #2377。

---

## 追加（01:08）：作者文档给出的解法 + 已执行的设备身份重置

拉到 \	iann/iauth\ 源码后发现，仓库 0.7.0 之后只改了仓库索引/网站/测试，
\src/\ 一行未动 —— 没有等来的修复。但作者站点
\site/pages/zh/troubleshooting.html\ 有一条标题与本次报错**逐字相同**：

> ## 提示"验证失败：发生未知错误"
> 请改用 Apple 账户的邮箱地址而不是手机号作为用户名登录：即使 iAuth 一切正常，
> 手机号路径也可能触发 Apple 返回 433 / -29004 导致验证失败。如果开了 VPN 或代理，
> 请先关闭重试。如果换不同账号在这台 iDroid 上都报此错误，可能是当前虚拟序列号
> 已被 Apple 限制：请在 iDroid 设置里重新随机一个序列号，然后换一个设备身份重新开始。

\site/pages/zh/sign-in.html\ 给出「换一个设备身份重新开始」的步骤：
删除 \ar/db/idroid-auth/*\（fairplay 是目录，属于正常，会保留），
再关闭所有实例、重新打开 iDroid。注意 \sign-in.html\ 里也写明
**「请尽量不要用手机号作为用户名登录，手机号路径可能会触发"验证失败"」**。

已执行（保留 fairplay 授权，其余备份到 /data/local/tmp/iauth-identity-backup）：

| | 旧 | 新 |
|---|---|---|
| serial | 2B7YJS0EDJ | EXETTZ0AP6 |
| device_id | AE58A866-2AB1-49BA-B6C9-E873ABE59BB5 | 0DD54E1A-4DB4-452B-B7D6-EAB7E984CF40 |
| hardware_hex | 3f15da4e... | 7b6326bb... |
| store_guid | A3E3B1639E38 | 7777D57D08F0 |
| routing_info | 67437824 | **67437824（未变）** |

重启后 anisetted 日志：\INIT created v2 identity ... serial=EXETTZ0AP6\ 随后
\PROV midStartProvisioning OK\ → \PROV GSA Anisette provisioned! rinfo=67437824\。

### 更正上一节第 3 条观察

原先怀疑 \outing_info\ 从 84215040 → 67437824 是字节错位/解析 bug。
换了全新设备身份后 rinfo 仍是 67437824，说明这是插件固定向 Apple 申请的
routing 值，与设备身份无关，**不是 bug**。此项排除。