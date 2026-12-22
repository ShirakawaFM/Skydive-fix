@echo off
chcp 65001 >nul
setlocal
title Skydive-fix 一键修复
set "SF_SCRIPT=%~f0"
set "SF_ARGS=%*"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$src=[IO.File]::ReadAllText($env:SF_SCRIPT,[Text.Encoding]::UTF8); $m=[regex]::Match($src,'(?s)#POWERSHELL_BEGIN#\r?\n(.*)'); if(-not $m.Success){Write-Host '补丁文件不完整，请重新下载。' -ForegroundColor Red; exit 1}; $tmp=Join-Path $env:TEMP ('Skydive-fix-'+[guid]::NewGuid().ToString('N')+'.ps1'); [IO.File]::WriteAllText($tmp,$m.Groups[1].Value,(New-Object Text.UTF8Encoding $true)); try{ $a=@(); if($env:SF_ARGS -and $env:SF_ARGS.Trim()){ $a=$env:SF_ARGS.Trim() -split '\s+' }; & $tmp @a; exit $LASTEXITCODE } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }"
exit /b %ERRORLEVEL%

#POWERSHELL_BEGIN#
param(
    [string]$Proxy = "",
    [switch]$NoRestart,
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$CodexHome = Join-Path $env:USERPROFILE '.codex'
$EnvFile   = Join-Path $CodexHome '.env'
$AppxFamily = 'OpenAI.Codex_2p2nqsd0c76g0'

function Write-Step([string]$Text) { Write-Host "[*] $Text" -ForegroundColor Cyan }
function Write-OK  ([string]$Text) { Write-Host "[OK] $Text" -ForegroundColor Green }
function Write-Warn([string]$Text) { Write-Host "[!] $Text" -ForegroundColor Yellow }
function Write-Err ([string]$Text) { Write-Host "[X] $Text" -ForegroundColor Red }

Write-Host ''
Write-Host '========================================================' -ForegroundColor White
Write-Host '  Skydive-fix  -  ChatGPT / Codex / Skydive 假断线修复补丁' -ForegroundColor White
Write-Host '========================================================' -ForegroundColor White
Write-Host ''

# ---------- 管理员权限 ----------
$IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $IsAdmin) {
    Write-Warn '需要管理员权限才能同步 WinHTTP 代理，正在请求提权...'
    try {
        Start-Process -FilePath $env:SF_SCRIPT -ArgumentList $env:SF_ARGS -Verb RunAs
        exit 0
    } catch {
        Write-Err '提权失败，请右键本文件选择"以管理员身份运行"。'
        exit 1
    }
}

# ---------- 回退模式 ----------
if ($Uninstall) {
    Write-Step '卸载补丁并恢复默认设置'
    foreach ($name in @('HTTP_PROXY','HTTPS_PROXY','ALL_PROXY','NO_PROXY')) {
        [Environment]::SetEnvironmentVariable($name, $null, 'User')
    }
    Write-OK '已清除用户级代理环境变量'

    netsh winhttp reset proxy | Out-Null
    Write-OK '已重置 WinHTTP 代理为直连'

    if (Test-Path -LiteralPath $EnvFile) {
        $bak = Get-ChildItem -LiteralPath $CodexHome -Filter '.env.bak-skydive-fix-*' -File -ErrorAction SilentlyContinue |
               Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($bak) {
            Copy-Item -LiteralPath $bak.FullName -Destination $EnvFile -Force
            Write-OK ("已从备份恢复: " + $bak.Name)
        } else {
            $lines = Get-Content -LiteralPath $EnvFile -Encoding UTF8 |
                     Where-Object { $_ -notmatch '^\s*(HTTP_PROXY|HTTPS_PROXY|ALL_PROXY|NO_PROXY)\s*=' }
            [IO.File]::WriteAllText($EnvFile, (($lines -join "`r`n") + "`r`n"), (New-Object Text.UTF8Encoding $false))
            Write-OK '已移除 .codex\.env 中的代理配置行'
        }
    }
    $TomlBak = Get-ChildItem -LiteralPath $CodexHome -Filter 'config.toml.bak-skydive-fix-*' -File -ErrorAction SilentlyContinue |
               Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($TomlBak) {
        Copy-Item -LiteralPath $TomlBak.FullName -Destination (Join-Path $CodexHome 'config.toml') -Force
        Write-OK ('已恢复 config.toml: ' + $TomlBak.Name)
    }
    Write-Warn '请重启 ChatGPT / Skydive 使回退生效。'
    Write-Host ''
    exit 0
}

# ---------- 1. 确定代理地址 ----------
function Get-SystemProxy {
    $k = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
    if ($k -and $k.ProxyEnable -eq 1 -and $k.ProxyServer) {
        $s = ($k.ProxyServer -split ';')[0].Trim()
        if ($s -and $s -notmatch '^https?://') { $s = 'http://' + $s }
        return $s.TrimEnd('/')
    }
    return ''
}

$TargetProxy = $Proxy.Trim().TrimEnd('/')
if (-not $TargetProxy) { $TargetProxy = Get-SystemProxy }
if (-not $TargetProxy) {
    Write-Warn '未检测到系统代理。'
    $TargetProxy = Read-Host '请输入代理地址（例如 http://192.168.1.30:7890）'
    $TargetProxy = $TargetProxy.Trim().TrimEnd('/')
}
if (-not $TargetProxy) { Write-Err '没有代理地址，已取消。'; exit 1 }
if ($TargetProxy -notmatch '^https?://') { $TargetProxy = 'http://' + $TargetProxy }
$NoProxy = 'localhost,127.0.0.1,::1'
Write-Step ("目标代理: " + $TargetProxy)

$Uri = [Uri]$TargetProxy
$ProxyHost = $Uri.Host
$ProxyPort = $Uri.Port

# ---------- 2. 校验代理可达 ----------
Write-Step '检测代理端口连通性...'
$tcp = Test-NetConnection -ComputerName $ProxyHost -Port $ProxyPort -WarningAction SilentlyContinue
if (-not $tcp.TcpTestSucceeded) {
    Write-Err ("代理 " + $ProxyHost + ':' + $ProxyPort + ' 无法连接！')
    Write-Warn '请确认代理软件已开启，或传入正确地址：Skydive-fix.cmd http://IP:端口'
    exit 1
}
Write-OK '代理端口可连接'

# ---------- 3. 修复 ~/.codex/.env ----------
Write-Step '修复 ~/.codex\.env ...'
if (-not (Test-Path -LiteralPath $CodexHome)) { New-Item -ItemType Directory -Path $CodexHome -Force | Out-Null }
if (Test-Path -LiteralPath $EnvFile) {
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $bakPath = Join-Path $CodexHome ('.env.bak-skydive-fix-' + $stamp)
    Copy-Item -LiteralPath $EnvFile -Destination $bakPath -Force
    Write-OK ("已备份原文件: " + [IO.Path]::GetFileName($bakPath))
    $lines = Get-Content -LiteralPath $EnvFile -Encoding UTF8
} else {
    $lines = @()
}
$lines = @($lines | Where-Object { $_ -notmatch '^\s*(HTTP_PROXY|HTTPS_PROXY|ALL_PROXY|NO_PROXY)\s*=' })
$lines += 'HTTP_PROXY="' + $TargetProxy + '"'
$lines += 'HTTPS_PROXY="' + $TargetProxy + '"'
$lines += 'ALL_PROXY="' + $TargetProxy + '"'
$lines += 'NO_PROXY="' + $NoProxy + '"'
[IO.File]::WriteAllLines($EnvFile, $lines, (New-Object Text.UTF8Encoding $false))
Write-OK '.codex\.env 代理配置已更新'

# ---------- 3b. 清理 config.toml 中残留的本地端点覆盖 ----------
$TomlFile = Join-Path $CodexHome 'config.toml'
if (Test-Path -LiteralPath $TomlFile) {
    $tomlLines = Get-Content -LiteralPath $TomlFile -Encoding UTF8
    $bad = @($tomlLines | Where-Object { $_ -match '^\s*#?\s*(openai_base_url|base_url)\s*=' -and $_ -match '127\.0\.0\.1|localhost' })
    if ($bad.Count -gt 0) {
        $stamp2 = Get-Date -Format 'yyyyMMdd-HHmmss'
        Copy-Item -LiteralPath $TomlFile -Destination (Join-Path $CodexHome ('config.toml.bak-skydive-fix-' + $stamp2)) -Force
        $tomlLines = @($tomlLines | ForEach-Object {
            if ($_ -match '^\s*#?\s*(openai_base_url|base_url)\s*=' -and $_ -match '127\.0\.0\.1|localhost') {
                if ($_ -match '^\s*#') { $_ } else { '# ' + $_ }
            } else { $_ }
        })
        [IO.File]::WriteAllLines($TomlFile, $tomlLines, (New-Object Text.UTF8Encoding $false))
        Write-OK ('已注释 config.toml 中 ' + $bad.Count + ' 行失效的本地端点覆盖')
    } else {
        Write-OK 'config.toml 无本地端点覆盖'
    }
}

# ---------- 4. 同步 WinHTTP 代理 ----------
Write-Step '同步 WinHTTP 代理...'
netsh winhttp import proxy source=ie | Out-Null
$winhttp = netsh winhttp show proxy
if ($winhttp -match [regex]::Escape($ProxyHost + ':' + $ProxyPort)) {
    Write-OK 'WinHTTP 代理已同步'
} else {
    netsh winhttp set proxy proxy-server=($ProxyHost + ':' + $ProxyPort) bypass-list='localhost;127.*;192.168.*;10.*;<local>' | Out-Null
    Write-OK 'WinHTTP 代理已手动设置'
}

# ---------- 5. 写入用户级环境变量 ----------
Write-Step '写入用户级代理环境变量...'
[Environment]::SetEnvironmentVariable('HTTP_PROXY', $TargetProxy, 'User')
[Environment]::SetEnvironmentVariable('HTTPS_PROXY', $TargetProxy, 'User')
[Environment]::SetEnvironmentVariable('ALL_PROXY', $TargetProxy, 'User')
[Environment]::SetEnvironmentVariable('NO_PROXY', $NoProxy, 'User')
Write-OK 'HTTP_PROXY / HTTPS_PROXY / ALL_PROXY / NO_PROXY 已写入'

# ---------- 6. 实测访问 ChatGPT ----------
Write-Step '实测 ChatGPT 连通性...'
$curlExe = Join-Path $env:WINDIR 'System32\curl.exe'
$code = ''
if (Test-Path -LiteralPath $curlExe) {
    $code = & $curlExe -sS -m 12 -o NUL -w '%{http_code}' -x $TargetProxy https://chatgpt.com/ 2>$null
}
if ($code -eq '200' -or $code -eq '301' -or $code -eq '302') {
    Write-OK ('chatgpt.com 访问正常 (HTTP ' + $code + ')')
} elseif ($code) {
    Write-Warn ('chatgpt.com 返回 HTTP ' + $code + '，请留意代理节点是否可用')
} else {
    Write-Warn '无法完成 HTTP 自检，但代理端口是通的'
}

# ---------- 7. 重启相关进程 ----------
if ($NoRestart) {
    Write-Warn '已跳过自动重启（使用了 -NoRestart 参数）。'
} else {
    Write-Step '重启 explorer / ChatGPT / Skydive ...'
    Get-Process Skydive,ChatGPT -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
    Get-Process explorer -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe; Start-Sleep -Seconds 2 }
    Start-Process -FilePath 'explorer.exe' -ArgumentList ('shell:AppsFolder\' + $AppxFamily + '!App')
    Start-Sleep -Seconds 6
    Start-Process -FilePath 'explorer.exe' -ArgumentList ('shell:AppsFolder\' + $AppxFamily + '!Skydive')
    Write-OK '已重新启动，桌面可能短暂刷新'
}

Write-Host ''
Write-Host '========================================================' -ForegroundColor Green
Write-Host '  修复完成！如有问题可运行：Skydive-fix.cmd -Uninstall' -ForegroundColor Green
Write-Host '========================================================' -ForegroundColor Green
Write-Host ''
exit 0
