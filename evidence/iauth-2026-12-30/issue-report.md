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