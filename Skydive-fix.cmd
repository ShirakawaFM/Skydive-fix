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
    [switch]$NoWatch,
    [switch]$Uninstall,
    [switch]$WatchOnce,
    [switch]$Direct
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$CodexHome  = Join-Path $env:USERPROFILE '.codex'
$EnvFile    = Join-Path $CodexHome '.env'
$TomlFile   = Join-Path $CodexHome 'config.toml'
$StateFile  = Join-Path $CodexHome '.skydive-fix-state.json'
$WatchLog   = Join-Path $CodexHome '.skydive-fix-watch.log'
$AppxFamily = 'OpenAI.Codex_2p2nqsd0c76g0'
$TaskName   = 'Skydive-fix-Watch'
$NoProxy    = 'localhost,127.0.0.1,::1'
$Utf8NoBom  = New-Object Text.UTF8Encoding $false

function Write-Step([string]$Text) { Write-Host "[*] $Text" -ForegroundColor Cyan }
function Write-OK  ([string]$Text) { Write-Host "[OK] $Text" -ForegroundColor Green }
function Write-Warn([string]$Text) { Write-Host "[!] $Text" -ForegroundColor Yellow }
function Write-Err ([string]$Text) { Write-Host "[X] $Text" -ForegroundColor Red }
function Write-Log ([string]$Text) {
    try { Add-Content -LiteralPath $WatchLog -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $Text) -Encoding UTF8 } catch {}
}

function Get-SystemProxy {
    $k = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
    if ($k -and $k.ProxyEnable -eq 1 -and $k.ProxyServer) {
        $s = ($k.ProxyServer -split ';')[0].Trim()
        if ($s -and $s -notmatch '^https?://') { $s = 'http://' + $s }
        return $s.TrimEnd('/')
    }
    return ''
}

function Test-PortFast([string]$HostName, [int]$Port, [int]$TimeoutMs = 900) {
    try {
        $c = New-Object Net.Sockets.TcpClient
        $ar = $c.BeginConnect($HostName, $Port, $null, $null)
        $ok = $ar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)
        if ($ok -and $c.Connected) { $c.Close(); return $true }
        $c.Close(); return $false
    } catch { return $false }
}

function Read-State {
    if (Test-Path -LiteralPath $StateFile) {
        try { return (Get-Content -LiteralPath $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json) } catch {}
    }
    return $null
}

function Save-State([string]$ProxyUrl, [string]$Mode, [string]$Source) {
    $obj = [ordered]@{ proxy = $ProxyUrl; mode = $Mode; source = $Source; updated = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') }
    [IO.File]::WriteAllText($StateFile, ($obj | ConvertTo-Json -Depth 3), $Utf8NoBom)
}

# 切到直连：清除补丁写入的全部代理痕迹，不影响任何软件
function Set-ProxyDirect {
    foreach ($n in @('HTTP_PROXY','HTTPS_PROXY','ALL_PROXY','NO_PROXY')) {
        [Environment]::SetEnvironmentVariable($n, $null, 'User')
    }
    netsh winhttp reset proxy | Out-Null
    if (Test-Path -LiteralPath $EnvFile) {
        $lines = @(Get-Content -LiteralPath $EnvFile -Encoding UTF8 |
                   Where-Object { $_ -notmatch '^\s*(HTTP_PROXY|HTTPS_PROXY|ALL_PROXY|NO_PROXY)\s*=' })
        [IO.File]::WriteAllLines($EnvFile, $lines, $Utf8NoBom)
    }
}

# 切到代理：写入三层代理配置
function Set-ProxyManaged([string]$ProxyUrl) {
    if (-not (Test-Path -LiteralPath $CodexHome)) { New-Item -ItemType Directory -Path $CodexHome -Force | Out-Null }
    $uri = [Uri]$ProxyUrl
    $ph = $uri.Host
    $pp = $uri.Port

    # 1) ~/.codex/.env（只在首次托管时备份，避免反复生成备份）
    $bakPath = Join-Path $CodexHome '.env.bak-skydive-fix-original'
    $lines = @()
    if (Test-Path -LiteralPath $EnvFile) {
        if (-not (Test-Path -LiteralPath $bakPath)) { Copy-Item -LiteralPath $EnvFile -Destination $bakPath -Force }
        $lines = @(Get-Content -LiteralPath $EnvFile -Encoding UTF8)
    } else {
        [IO.File]::WriteAllText($bakPath, '', $Utf8NoBom)
    }
    $lines = @($lines | Where-Object { $_ -notmatch '^\s*(HTTP_PROXY|HTTPS_PROXY|ALL_PROXY|NO_PROXY)\s*=' })
    $lines += 'HTTP_PROXY="' + $ProxyUrl + '"'
    $lines += 'HTTPS_PROXY="' + $ProxyUrl + '"'
    $lines += 'ALL_PROXY="' + $ProxyUrl + '"'
    $lines += 'NO_PROXY="' + $NoProxy + '"'
    [IO.File]::WriteAllLines($EnvFile, $lines, $Utf8NoBom)

    # 2) config.toml 失效本地端点覆盖
    if (Test-Path -LiteralPath $TomlFile) {
        $tomlLines = @(Get-Content -LiteralPath $TomlFile -Encoding UTF8)
        $bad = @($tomlLines | Where-Object { $_ -match '^\s*#?\s*(openai_base_url|base_url)\s*=' -and $_ -match '127\.0\.0\.1|localhost' })
        if ($bad.Count -gt 0) {
            $tomlBak = Join-Path $CodexHome 'config.toml.bak-skydive-fix-original'
            if (-not (Test-Path -LiteralPath $tomlBak)) { Copy-Item -LiteralPath $TomlFile -Destination $tomlBak -Force }
            $tomlLines = @($tomlLines | ForEach-Object {
                if ($_ -match '^\s*#?\s*(openai_base_url|base_url)\s*=' -and $_ -match '127\.0\.0\.1|localhost') {
                    if ($_ -match '^\s*#') { $_ } else { '# ' + $_ }
                } else { $_ }
            })
            [IO.File]::WriteAllLines($TomlFile, $tomlLines, $Utf8NoBom)
        }
    }

    # 3) WinHTTP 代理
    netsh winhttp import proxy source=ie | Out-Null
    $winhttp = netsh winhttp show proxy
    if ($winhttp -notmatch [regex]::Escape($ph + ':' + $pp)) {
        netsh winhttp set proxy proxy-server=($ph + ':' + $pp) bypass-list='localhost;127.*;192.168.*;10.*;<local>' | Out-Null
    }

    # 4) 用户级环境变量（Skydive 等独立进程依赖此项）
    [Environment]::SetEnvironmentVariable('HTTP_PROXY', $ProxyUrl, 'User')
    [Environment]::SetEnvironmentVariable('HTTPS_PROXY', $ProxyUrl, 'User')
    [Environment]::SetEnvironmentVariable('ALL_PROXY', $ProxyUrl, 'User')
    [Environment]::SetEnvironmentVariable('NO_PROXY', $NoProxy, 'User')
}

function Install-WatchTask([string]$ScriptPath) {
    if (-not $ScriptPath) { return $false }
    $tr = '"' + $ScriptPath + '" -WatchOnce'
    try {
        schtasks /Create /TN $TaskName /TR $tr /SC MINUTE /MO 1 /RL HIGHEST /F 2>$null | Out-Null
        return ($LASTEXITCODE -eq 0)
    } catch { return $false }
}

function Remove-WatchTask {
    try { schtasks /Delete /TN $TaskName /F 2>$null | Out-Null } catch {}
}

# ============================================================
# 看门狗单次执行：静默，仅在代理状态翻转时改动配置
# ============================================================
if ($WatchOnce) {
    $st = Read-State
    if (-not $st) { exit 0 }
    $proxyUrl = [string]$st.proxy
    $mode = [string]$st.mode
    $source = [string]$st.source
    if (-not $proxyUrl) { exit 0 }
    try { $uri = [Uri]$proxyUrl } catch { exit 0 }

    $sysProxy = Get-SystemProxy
    $sysEnabled = ($sysProxy -ne '')
    $alive = Test-PortFast $uri.Host $uri.Port
    $online = $alive -and ($source -eq 'manual' -or $sysEnabled)

    if ($online -and $mode -ne 'managed') {
        Set-ProxyManaged $proxyUrl
        Save-State $proxyUrl 'managed' $source
        Write-Log ("代理恢复，已切回代理模式: " + $proxyUrl)
    } elseif (-not $online -and $mode -eq 'managed') {
        Set-ProxyDirect
        Save-State $proxyUrl 'direct' $source
        Write-Log '代理已关闭，已自动清除代理并恢复直连'
    }
    exit 0
}

# ============================================================
# 交互模式
# ============================================================
Write-Host ''
Write-Host '========================================================' -ForegroundColor White
Write-Host '  Skydive-fix  -  ChatGPT / Codex / Skydive 假断线修复补丁' -ForegroundColor White
Write-Host '========================================================' -ForegroundColor White
Write-Host ''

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

# ---------- 卸载 ----------
if ($Uninstall) {
    Write-Step '卸载补丁并恢复直连'
    Remove-WatchTask
    Write-OK '已移除自动看门狗任务'
    Set-ProxyDirect
    Write-OK '已清除用户级环境变量、重置 WinHTTP、清理 .codex\.env 代理行'
    $tomlBak = Join-Path $CodexHome 'config.toml.bak-skydive-fix-original'
    if (Test-Path -LiteralPath $tomlBak) {
        Copy-Item -LiteralPath $tomlBak -Destination $TomlFile -Force
        Write-OK '已恢复 config.toml'
    }
    if (Test-Path -LiteralPath $StateFile) { Remove-Item -LiteralPath $StateFile -Force }
    Write-Warn '请重启 ChatGPT / Skydive 使回退生效。'
    Write-Host ''
    exit 0
}

# ---------- 手动切直连 ----------
if ($Direct) {
    Write-Step '切换到直连模式（清除全部补丁代理设置）'
    Set-ProxyDirect
    $st = Read-State
    $base = if ($st -and $st.proxy) { [string]$st.proxy } else { Get-SystemProxy }
    $srcMode = if ($st -and $st.source) { [string]$st.source } else { 'system' }
    Save-State $base 'direct' $srcMode
    Write-OK '已恢复直连，不影响其他软件；代理重新开启后看门狗会自动恢复代理模式'
    Write-Host ''
    exit 0
}

# ---------- 1. 确定代理地址 ----------
$Source = 'system'
$TargetProxy = $Proxy.Trim().TrimEnd('/')
if ($TargetProxy) { $Source = 'manual' } else { $TargetProxy = Get-SystemProxy }
if (-not $TargetProxy) {
    Write-Warn '未检测到系统代理。'
    $TargetProxy = Read-Host '请输入代理地址（例如 http://192.168.1.30:7890，留空则保持直连）'
    $TargetProxy = $TargetProxy.Trim().TrimEnd('/')
    if ($TargetProxy) { $Source = 'manual' }
}
if (-not $TargetProxy) {
    Set-ProxyDirect
    Save-State '' 'direct' 'system'
    if (-not $NoWatch) { Install-WatchTask $env:SF_SCRIPT | Out-Null }
    Write-OK '当前无代理，已保持直连，不会影响任何软件。'
    Write-Host ''
    exit 0
}
if ($TargetProxy -notmatch '^https?://') { $TargetProxy = 'http://' + $TargetProxy }
$Uri = [Uri]$TargetProxy
Write-Step ("目标代理: " + $TargetProxy)

# ---------- 2. 代理未开启时自动保持直连，绝不写入死代理 ----------
$alive = Test-PortFast $Uri.Host $Uri.Port
if (-not $alive) {
    Write-Warn ('代理 ' + $Uri.Host + ':' + $Uri.Port + ' 当前未开启，跳过代理写入，保持直连。')
    Set-ProxyDirect
    Save-State $TargetProxy 'direct' $Source
    if (-not $NoWatch) { Install-WatchTask $env:SF_SCRIPT | Out-Null }
    Write-OK '已确保三层代理全部为直连，不影响其他软件；代理开启后会自动切回。'
    Write-Host ''
    exit 0
}
Write-OK '代理端口可连接'

# ---------- 3. 写入三层代理 ----------
Write-Step '修复 ~/.codex\.env 与 config.toml ...'
Set-ProxyManaged $TargetProxy
Write-OK '代理配置已写入（.env / WinHTTP / 用户环境变量）'

# ---------- 4. 实测 ChatGPT ----------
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

Save-State $TargetProxy 'managed' $Source

# ---------- 5. 安装看门狗（代理关闭时自动恢复直连） ----------
if ($NoWatch) {
    Write-Warn '已跳过看门狗安装（-NoWatch）。'
} else {
    Write-Step '安装自动降级看门狗（每分钟检测一次）...'
    if (Install-WatchTask $env:SF_SCRIPT) {
        Write-OK '已安装：代理关闭时自动清除代理恢复直连，代理开启后自动恢复'
    } else {
        Write-Warn '看门狗安装失败，可手动运行 Skydive-fix.cmd -Direct 切回直连'
    }
}

# ---------- 6. 重启相关进程 ----------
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
if ($NoWatch) {
    Write-Host '  修复完成！未装看门狗，关闭代理后请运行 Skydive-recover.cmd 或 -Direct 恢复直连。' -ForegroundColor Green
} else {
    Write-Host '  修复完成！关闭代理会自动恢复直连，不影响其他软件。' -ForegroundColor Green
}
Write-Host '  一键恢复：Skydive-recover.cmd    手动直连：-Direct    卸载：-Uninstall' -ForegroundColor Green
Write-Host '========================================================' -ForegroundColor Green
Write-Host ''
exit 0
