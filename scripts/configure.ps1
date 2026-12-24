#requires -version 5.1
<#
  PanVK (Mali-G610 / kbase UAPI 1.5) 一键部署

  1. 找 adb，等手机连接，确认 root
  2. 把 panvk_g610_kernelsu_module.zip 交给 KernelSU 安装
  3. 立即激活（不需要重启），把驱动装进 iDroid 并把 GPU 驱动设为 PANVK
  4. 打印状态并重启 iDroid

  用法：  .\configure.ps1  [-Serial 序列号] [-ModuleZip 路径] [-NoRestart] [-NoPause]
#>
[CmdletBinding()]
param(
    [string]$Serial,
    [string]$ModuleZip,
    [switch]$NoRestart,
    [switch]$NoPause
)

$ErrorActionPreference = 'Stop'
$script:AdbPath = $null
$ModuleId = 'panvk_g610'
$Pkg = 'dev.idroid.panel'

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
    $cmd = Get-Command adb -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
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

# ------------------------------------------------------------------ main
Clear-Host
Say "==============================================="  Yellow
Say "  PanVK kbase 一键部署   (Mali-G610 / r32p1)"     Yellow
Say "==============================================="  Yellow

$script:AdbPath = Find-Adb
if (-not $script:AdbPath) {
    Fail "没找到 adb。把它放进 PATH，或先执行： set ADB=<你的路径>\adb.exe"
}
Say "adb : $script:AdbPath"

if (-not $ModuleZip) { $ModuleZip = Join-Path $PSScriptRoot 'panvk_g610_kernelsu_module.zip' }
if (-not (Test-Path $ModuleZip)) {
    $alt = Get-ChildItem $PSScriptRoot -Filter '*kernelsu_module.zip' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($alt) { $ModuleZip = $alt.FullName }
    else { Fail "找不到模块包 panvk_g610_kernelsu_module.zip（要和本脚本放同一目录）" }
}
Say "模块: $(Split-Path $ModuleZip -Leaf)  ($([math]::Round((Get-Item $ModuleZip).Length / 1MB, 2)) MB)"

Step "1/5  等待手机连接"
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

Step "2/5  检查 root"
$id = Invoke-Adb -s $Serial shell "su -c id"
if ($id -notmatch 'uid=0') {
    Say "su 返回： $id" -ForegroundColor Yellow
    Fail "拿不到 root。请在 KernelSU 里给 Shell 授权。"
}
Say "root: uid=0  $(([regex]::Match($id, 'context=\S+')).Value)" -ForegroundColor Green

$ksudPath = Invoke-Adb -s $Serial shell "su -c 'ls /data/adb/ksud'"
if ($ksudPath -match 'No such file') { Fail "没有 KernelSU（/data/adb/ksud 不存在）。本模块只能用 KernelSU 安装。" }
Say "KernelSU: ksud 就绪" -ForegroundColor Green

Step "3/5  安装模块"
$remoteZip = "/data/local/tmp/$ModuleId`_kernelsu_module.zip"
Say (Invoke-Adb -s $Serial push $ModuleZip $remoteZip)
$install = Invoke-Adb -s $Serial shell "su -c '/data/adb/ksud module install $remoteZip'"
Say $install
if ($install -notmatch 'installed successfully') {
    Fail "KernelSU 没报告安装成功，看上面的输出。"
}
Say "模块已安装" -ForegroundColor Green

Step "4/5  立即激活（不用重启）"
$activate = @"
su -c 'if [ -d /data/adb/modules_update/$ModuleId ]; then
         rm -rf /data/adb/modules/$ModuleId
         mv /data/adb/modules_update/$ModuleId /data/adb/modules/$ModuleId
       fi
       rm -f /data/adb/modules/$ModuleId/update
       chmod 0755 /data/adb/modules/$ModuleId/bin/* /data/adb/modules/$ModuleId/*.sh 2>/dev/null
       sh /data/adb/modules/$ModuleId/service.sh
       echo ACTIVATED'
"@ -replace "`r`n", "`n"
$result = Invoke-Adb -s $Serial shell $activate
if ($result -notmatch 'ACTIVATED') { Say $result; Fail "激活失败，看上面的输出。" }
Say "驱动已应用到 iDroid" -ForegroundColor Green

$status = Invoke-Adb -s $Serial shell "su -c 'sh /data/adb/modules/$ModuleId/bin/panvkctl status'"
Write-Host "`n---------- 当前状态 ----------" -ForegroundColor Cyan
Write-Host $status
Write-Host "------------------------------" -ForegroundColor Cyan

if ($status -notmatch 'module driver installed') { Fail "驱动没装上，状态见上。" }
if ($status -notmatch 'PANVK') { Say "提示：GPU 驱动模式不是 PANVK（iDroid 可能还没启动过一次）。" -ForegroundColor Yellow }

Step "5/5  重启 iDroid"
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
  adb shell su -c 'sh /data/adb/modules/$ModuleId/bin/panvkctl test'
  应看到  pixels matching the cleared colour: 4096 / 4096
          RESULT: GPU round-trip OK -- the driver renders.

模块内命令（su 下）：
  /data/adb/modules/$ModuleId/bin/panvkctl  status | apply | restore | test | log

回滚：KernelSU -> 模块 -> 卸载 $ModuleId （会自动还原 iDroid 原驱动并把模式改回 AUTO）
app 升级覆盖了驱动？重启手机，或跑一次 panvkctl apply。
"@
Write-Host "`n按任意键关闭..." -ForegroundColor DarkGray
Wait-Key
