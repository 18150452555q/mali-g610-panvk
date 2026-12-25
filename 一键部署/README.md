# 一键部署（Windows）

双击 `一键部署.bat`，一次装好**两个模块**并立刻生效（不用重启）。

```
一键部署/
├── 一键部署.bat              <- 双击这个
├── configure.ps1             <- 实际逻辑（bat 会调用它）
├── 一键部署说明.md            <- 给最终用户看的说明
└── PanVK_G610_一键部署包.zip  <- 自动打好的独立包（解压就能用）
```

模块 zip 不在这两个文件夹里复制一份，`configure.ps1` 会去

```
../驱动模块/panvk_g610_kernelsu_module.zip
../修复内存泄露/idroid_reap_kernelsu_module.zip
```

找；找不到再看脚本自己旁边（解压 `PanVK_G610_一键部署包.zip` 之后就是这种布局）。

## 它会做什么

1. 找 adb（`$env:ADB` → PATH → 常见安装路径）
2. 等手机连接、确认 root 和 KernelSU
3. `ksud module install` 两个模块
4. **立即激活**：把 `modules_update/<id>` 挪进 `modules/<id>`，再跑一次各自 `service.sh`
5. 打印驱动状态 + 回收器状态
6. 重启 iDroid

## 参数

```bat
一键部署.bat -Serial <YOUR_SERIAL>   :: 多台设备
一键部署.bat -NoReaper               :: 只装驱动
一键部署.bat -NoRestart              :: 不重启 iDroid
一键部署.bat -ModuleZip <path>       :: 指定驱动包
一键部署.bat -ReaperZip <path>       :: 指定回收包
set ADB=F:\path\to\adb.exe           :: adb 不在 PATH
```

## 重新生成那个 zip

```sh
python3 module/build_module.py      # 先打两个模块
python3 scripts/pack_deployer.py    # 再打一键部署包
```

## 出问题了去哪说

仓库开了 issue 模板：`.github/ISSUE_TEMPLATE/bug_report.yml`，会要求你贴
`panvkctl status` / `panvkctl test` / `dmesg` / `reap.log` —— 这几样齐了基本能直接定位。

## 踩过的坑

### 1. `Compress-Archive` 打出来的 zip 在 Android 上是坏的

Windows 的 zip 条目名用反斜杠（`dir\file`），Android 的解压实现不把它当分隔符，
解出来是一堆扁平的怪文件名，模块直接废。所以模块和部署包都用 Python 的 `zipfile`
自己写：`/` 分隔 + 把 Unix 权限写进 `external_attr`（否则 shell 脚本和探针没有执行位）。

### 2. PowerShell 函数名会遮蔽同名 exe

我一开始把 adb 包装函数叫 `Adb`，结果 `Get-Command adb` 找到的是**那个函数**（函数的优先级
高于外部命令），`.Source` 为空 → 脚本报"找不到 adb"。改名为 `Invoke-Adb` 就好了。

### 3. `$ErrorActionPreference='Stop'` 会被 adb 的 stderr 打断

adb 往 stderr 写进度（`1 file pushed`、`daemon started`），在 `Stop` 模式下会变成终止性错误，
脚本直接退出。做法是在调用处临时放宽，并把输出全部拍平成字符串：

```powershell
$prev = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
try { $out = & $script:AdbPath @Args 2>&1 | ForEach-Object { "$_" } } finally { ... }
```

### 4. `ksud module install` 不会立刻生效

它只把模块放进 `/data/adb/modules_update/<id>`，要重启才合并。所以脚本自己做了激活：
挪目录 + 删 `update` 标记 + 跑一次 `service.sh`。**这是唯一免重启的路径。**

### 5. `ReadKey` 在没有控制台时会抛异常

脚本末尾的"按任意键"用 `$Host.UI.RawUI.ReadKey`，在非交互执行（CI / 我测试时）会抛异常，
把脚本搞成失败退出。现在包在 try/catch 里，并支持 `-NoPause`。

### 6. `.ps1` 必须存成「UTF-8 带 BOM」+ CRLF

这条差点把整个脚本搞废：`configure.ps1` 里全是中文，一旦保存成**不带 BOM** 的 UTF-8，
Windows PowerShell 5.1 会按 ANSI（GBK）去读，中文变成乱码；更糟的是某个中文字符的
第二字节会**吃掉后面的引号或括号**，于是报一堆

```
Missing closing '}' in statement block or type definition.
```

看起来像括号不匹配，其实是编码问题。规矩：

| 文件 | 编码 | 换行 |
|---|---|---|
| `*.ps1` | UTF-8 **带 BOM** | CRLF |
| `*.bat` | UTF-8 无 BOM（内容最好纯 ASCII） | CRLF |
| `*.sh` `*.py` `*.md` `*.prop` | UTF-8 无 BOM | **LF** |

`.gitattributes` 钉住了换行；BOM 钉不住，所以仓库里有 `build/perf/check_encoding.py`
（本地检查脚本）会验：`.ps1` 有 BOM、`.bat` 纯 CRLF、其它文件无 CRLF 且能按 UTF-8 解码。

### 7. 中文/UTF-8 的坑（这个最坑）

用 PowerShell 的 `[IO.File]::ReadAllText` + `WriteAllText` 往返改中文文件，两次把
`module.prop` 和 `reap.sh` 写成了乱码（还把换行吃掉，`# 注释` 和下一行粘在一起）。
现在所有中文文件只用编辑器/`write` 工具或 Python（显式 `encoding="utf-8"`）改，
并且加了一个检查脚本扫 UTF-8 解码失败 / 乱码特征 / 意外的 CRLF。
`.gitattributes` 也钉住了：`*.sh/*.py/*.md/*.prop` 强制 LF，`*.bat/*.ps1` 强制 CRLF。
