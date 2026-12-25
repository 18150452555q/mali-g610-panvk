#requires -version 5.1
<#
  PanVK (Mali-G610 / kbase UAPI 1.5) 一键部署

  1. 找 adb，等手机连接，确认 root
  2. 安装两个【互相独立】的 KernelSU 模块：
       panvk_g610   —— 驱动（把 iDroid 的 libvulkan_panfrost.so 换成可用版本）
       idroid_reap  —— 会话回收器（iDroid 泄漏的 libikernel 进程）
  3. 立即激活（不需要重启）
  4. 打印状态并重启 iDroid

  两个模块分开装、分开卸：iDroid 官方修好会话泄漏之后，卸载 idroid_reap 即可，驱动不受影响。

  用法：  .\configure.ps1 [-Serial 序列号] [-ModuleZip 驱动包] [-ReaperZip 回收包]
                         [-NoReaper] [-NoRestart] [-NoPause]
#>
[CmdletBinding()]
param(
    [string]$Serial,
    [string]$ModuleZip,
    [string]$ReaperZip,
    [switch]$NoReaper,
    [switch]$NoRestart,
    [switch]$NoPause
)

$ErrorActionPreference = 'Stop'
$script:AdbPath = $null
$Pkg = 'dev.idroid.panel'
$DriverId = 'panvk_g610'
$ReaperId = 'idroid_reap'

function Say($msg, $color = 'Gray') { Write-Host $msg -ForegroundColor $color }
function Step($msg) { Write-Host "`n== $msg" -ForegroundColor Cyan }

function Wait-Key {
    if ($NoPause) { return }
    try { $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown') } catch { }
}

function Fail($msg) {
    Write-Host "`n[X] $msg" -ForegroundColor Red
    Write-Host "`n按任意键退出..." -ForegroundColor DarkGray
    Wait-Key
    exit 1
}

function Find-Adb {
    if ($env:ADB -and (Test-Path $env:ADB)) { return $env:ADB }
    $cmd = Get-Command adb -CommandType Application -ErrorAction SilentlyContinue
    if ($cmd) { return @($cmd)[0].Path }
    $candidates = @(
        'F:\系统\Android ADB\platform-tools-latest-windows\platform-tools\adb.exe',
        (Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'),
        (Join-Path $env:ANDROID_HOME 'platform-tools\adb.exe'),
        'C:\platform-tools\adb.exe'
    )
    foreach ($c in $candidates) { if ($c -and (Test-Path $c)) { return $c } }
    return $null
}

function Invoke-Adb {
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$AdbArgs)
    # adb writes progress/“daemon started” chatter to stderr; with ErrorActionPreference=Stop
    # that would abort the script, so relax it here and flatten everything to strings.
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & $script:AdbPath @AdbArgs 2>&1 | ForEach-Object { "$_" }
        return (@($out) | Out-String).Trim()
    } finally {
        $ErrorActionPreference = $prev
    }
}

# 模块包可能放在三种地方：脚本旁边（解压后的部署包）、仓库里的模块目录、仓库根目录。
function Find-ModuleZip([string]$id, [string]$folder) {
    $candidates = @(
        (Join-Path $PSScriptRoot "$id`_kernelsu_module.zip"),
        (Join-Path $PSScriptRoot "..\$folder\$id`_kernelsu_module.zip"),
        (Join-Path $PSScriptRoot "..\$id`_kernelsu_module.zip")
    )
    foreach ($c in $candidates) {
        if (Test-Path $c) { return (Resolve-Path $c).Path }
    }
    return (Join-Path $PSScriptRoot "$id`_kernelsu_module.zip")
}

# 安装一个模块并立刻激活（不重启）。激活 = 把 modules_update/<id> 挪进 modules/<id> + 跑一次 service.sh
function Install-Module([string]$id, [string]$zip) {
    if (-not (Test-Path $zip)) { Fail "找不到 $zip" }
    Say "[$id] $(Split-Path $zip -Leaf)  ($([math]::Round((Get-Item $zip).Length / 1MB, 2)) MB)"
    $remote = "/data/local/tmp/$id`_kernelsu_module.zip"
    Say (Invoke-Adb -s $Serial push $zip $remote)
    $install = Invoke-Adb -s $Serial shell "su -c '/data/adb/ksud module install $remote'"
    if ($install -notmatch 'installed successfully') {
        Say $install
        Fail "[$id] KernelSU 没报告安装成功。"
    }
    Say "[$id] 已安装" -ForegroundColor Green

    $activate = @"
su -c 'if [ -d /data/adb/modules_update/$id ]; then
         rm -rf /data/adb/modules/$id
         mv /data/adb/modules_update/$id /data/adb/modules/$id
       fi
       rm -f /data/adb/modules/$id/update
       chmod 0755 /data/adb/modules/$id/bin/* /data/adb/modules/$id/*.sh 2>/dev/null
       sh /data/adb/modules/$id/service.sh
       echo "ACTIVATED_$id"'
"@ -replace "`r`n", "`n"
    $result = Invoke-Adb -s $Serial shell $activate
    if ($result -notmatch "ACTIVATED_$id") {
        Say $result
        Fail "[$id] 激活失败。"
    }
    Say "[$id] 已激活" -ForegroundColor Green
}

# ------------------------------------------------------------------ main
Clear-Host
Say "==============================================="  Yellow
Say "  PanVK kbase 一键部署   (Mali-G610 / r32p1)"     Yellow
Say "  驱动模块 + 会话回收模块（互相独立）"                  Yellow
Say "==============================================="  Yellow

$script:AdbPath = Find-Adb
if (-not $script:AdbPath) {
    Fail "没找到 adb。把它放进 PATH，或先执行： set ADB=<你的路径>\adb.exe"
}
Say "adb : $script:AdbPath"

if (-not $ModuleZip) { $ModuleZip = Find-ModuleZip 'panvk_g610' '驱动模块' }
if (-not (Test-Path $ModuleZip)) { Fail "找不到驱动模块包 panvk_g610_kernelsu_module.zip（在 驱动模块/ 里）" }

$reaperReady = $false
if (-not $NoReaper) {
    if (-not $ReaperZip) { $ReaperZip = Find-ModuleZip 'idroid_reap' '修复内存泄露' }
    if (Test-Path $ReaperZip) { $reaperReady = $true }
    else { Say "提示：没找到回收模块包，本次只装驱动（加 -NoReaper 可跳过这条提示）。" -ForegroundColor Yellow }
}

Step "1/6  等待手机连接"
if (-not $Serial) {
    $deadline = (Get-Date).AddSeconds(120)
    do {
        $lines = & $script:AdbPath devices 2>&1 | Select-Object -Skip 1 | Where-Object { $_ -match '\S' }
        $ready = @($lines | Where-Object { $_ -match '\sdevice$' })
        if ($ready.Count -gt 1) {
            Say "检测到多台设备：" -ForegroundColor Yellow
            $ready | ForEach-Object { Say "   $_" }
            Fail "请用 -Serial 指定一台。"
        }
        if ($ready.Count -eq 1) { $Serial = ($ready[0] -split '\s+')[0]; break }
        if (@($lines | Where-Object { $_ -match 'unauthorized' }).Count -gt 0) {
            Say "手机还没授权 USB 调试：请在手机弹窗点『允许』" -ForegroundColor Yellow
        } else {
            Say "等待设备...（检查数据线 / USB 调试）"
        }
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $deadline)
    if (-not $Serial) { Fail "等不到设备。（有些线只能充电，要换数据线）" }
}
Say "设备: $Serial" -ForegroundColor Green

Step "2/6  检查 root"
$id = Invoke-Adb -s $Serial shell "su -c id"
if ($id -notmatch 'uid=0') {
    Say "su 返回： $id" -ForegroundColor Yellow
    Fail "拿不到 root。请在 KernelSU 里给 Shell 授权。"
}
Say "root: uid=0  $(([regex]::Match($id, 'context=\S+')).Value)" -ForegroundColor Green

$ksudPath = Invoke-Adb -s $Serial shell "su -c 'ls /data/adb/ksud'"
if ($ksudPath -match 'No such file') { Fail "没有 KernelSU（/data/adb/ksud 不存在）。这两个模块只能用 KernelSU 安装。" }
Say "KernelSU: ksud 就绪" -ForegroundColor Green

Step "3/6  安装模块"
Install-Module $DriverId $ModuleZip
if ($reaperReady) { Install-Module $ReaperId $ReaperZip }
else { Say "跳过回收模块（-NoReaper 或打包缺失）" -ForegroundColor DarkGray }

Step "4/6  查看驱动状态"
$status = Invoke-Adb -s $Serial shell "su -c 'sh /data/adb/modules/$DriverId/bin/panvkctl status'"
Write-Host "`n---------- 驱动 ----------" -ForegroundColor Cyan
Write-Host $status
if ($status -notmatch 'module driver installed') { Fail "驱动没装上，状态见上。" }
if ($status -notmatch 'PANVK') { Say "提示：GPU 驱动模式不是 PANVK（iDroid 可能还没启动过一次）。" -ForegroundColor Yellow }

if ($reaperReady) {
    Step "5/6  查看回收器状态"
    $rst = Invoke-Adb -s $Serial shell "su -c 'sh /data/adb/modules/$ReaperId/bin/reapctl status'"
    Write-Host "`n---------- 会话回收 ----------" -ForegroundColor Cyan
    Write-Host $rst
    Write-Host "------------------------------" -ForegroundColor Cyan
}
else { Step "5/6  跳过回收器" }

Step "6/6  重启 iDroid"
if (-not $NoRestart) {
    $null = Invoke-Adb -s $Serial shell "am force-stop $Pkg"
    Start-Sleep -Seconds 1
    $null = Invoke-Adb -s $Serial shell "am start -n $Pkg/.MainActivity"
    Say "iDroid 已重启" -ForegroundColor Green
}

Write-Host "`n===============================================" -ForegroundColor Green
Write-Host " 完成：PanVK 已生效" -ForegroundColor Green
Write-Host "===============================================" -ForegroundColor Green
Write-Host @"

验证（可选）：
  adb shell su -c 'sh /data/adb/modules/$DriverId/bin/panvkctl test'
  应看到  pixels matching the cleared colour: 4096 / 4096
          RESULT: GPU round-trip OK -- the driver renders.

驱动：  /data/adb/modules/$DriverId/bin/panvkctl  status | apply | restore | test | log
回收：  /data/adb/modules/$ReaperId/bin/reapctl  status | now | force | config | log
        （KernelSU 模块页上也有一个“动作”按钮，等于 reapctl now）

两个模块互不依赖，可以只卸其中一个：
  驱动：KernelSU -> 模块 -> 卸载 $DriverId（会还原 iDroid 原驱动 + AUTO）
  回收：KernelSU -> 模块 -> 卸载 $ReaperId（只停掉看门狗，不动驱动）
iDroid 官方如果修好了会话泄漏，卸载 $ReaperId 就行。
"@
Write-Host "`n按任意键关闭..." -ForegroundColor DarkGray
Wait-Key
