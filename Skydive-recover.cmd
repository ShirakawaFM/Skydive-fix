@echo off
chcp 65001 >nul
setlocal
title Skydive-fix 网络恢复程序
set "SF_SCRIPT=%~f0"
set "SF_ARGS=%*"
powershell -NoProfile -STA -ExecutionPolicy Bypass -Command "$src=[IO.File]::ReadAllText($env:SF_SCRIPT,[Text.Encoding]::UTF8); $m=[regex]::Match($src,'(?s)#POWERSHELL_BEGIN#\r?\n(.*)'); if(-not $m.Success){Write-Host '恢复程序文件不完整，请重新下载。' -ForegroundColor Red; exit 1}; $tmp=Join-Path $env:TEMP ('Skydive-recover-'+[guid]::NewGuid().ToString('N')+'.ps1'); [IO.File]::WriteAllText($tmp,$m.Groups[1].Value,(New-Object Text.UTF8Encoding $true)); try{ $a=@(); if($env:SF_ARGS -and $env:SF_ARGS.Trim()){ $a=$env:SF_ARGS.Trim() -split '\s+' }; & $tmp @a; exit $LASTEXITCODE } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }"
exit /b %ERRORLEVEL%

#POWERSHELL_BEGIN#
param([switch]$Silent)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$CodexHome = Join-Path $env:USERPROFILE '.codex'
$EnvFile   = Join-Path $CodexHome '.env'
$StateFile = Join-Path $CodexHome '.skydive-fix-state.json'
$TaskName  = 'Skydive-fix-Watch'
$Utf8NoBom = New-Object Text.UTF8Encoding $false

function Invoke-Recover {
    $done = New-Object System.Collections.Generic.List[string]

    # 1) 清除用户级代理环境变量
    foreach ($n in @('HTTP_PROXY','HTTPS_PROXY','ALL_PROXY','NO_PROXY')) {
        [Environment]::SetEnvironmentVariable($n, $null, 'User')
    }
    $done.Add('[OK] 已清除用户级 HTTP_PROXY / HTTPS_PROXY / ALL_PROXY / NO_PROXY')

    # 2) 重置 WinHTTP 代理
    try {
        netsh winhttp reset proxy 2>$null | Out-Null
        $done.Add('[OK] 已重置 WinHTTP 代理为直连')
    } catch {
        $done.Add('[!] WinHTTP 重置失败，请手动运行 netsh winhttp reset proxy')
    }

    # 3) 清理 ~/.codex/.env 中的代理行
    if (Test-Path -LiteralPath $EnvFile) {
        $lines = @(Get-Content -LiteralPath $EnvFile -Encoding UTF8 |
                   Where-Object { $_ -notmatch '^\s*(HTTP_PROXY|HTTPS_PROXY|ALL_PROXY|NO_PROXY)\s*=' })
        [IO.File]::WriteAllLines($EnvFile, $lines, $Utf8NoBom)
        $done.Add('[OK] 已移除 ~/.codex\.env 中的代理配置行')
    } else {
        $done.Add('[OK] ~/.codex\.env 不存在，无需处理')
    }

    # 4) 移除自动看门狗（防止代理状态变化后又被改回去）
    try {
        schtasks /Delete /TN $TaskName /F 2>$null | Out-Null
        $done.Add('[OK] 已移除自动降级看门狗')
    } catch {
        $done.Add('[!] 看门狗移除被跳过（若仍存在可手动删除计划任务 ' + $TaskName + '）')
    }

    # 5) 更新状态文件
    if (Test-Path -LiteralPath $StateFile) {
        try {
            $st = Get-Content -LiteralPath $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json
            $obj = [ordered]@{ proxy = [string]$st.proxy; mode = 'direct'; source = [string]$st.source; updated = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') }
            [IO.File]::WriteAllText($StateFile, ($obj | ConvertTo-Json -Depth 3), $Utf8NoBom)
        } catch {}
    }

    return ($done -join "`r`n")
}

# ---------- 管理员权限 ----------
$IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $IsAdmin) {
    if ($Silent) { Write-Host 'NEED_ADMIN'; exit 1 }
    try {
        Start-Process -FilePath $env:SF_SCRIPT -ArgumentList $env:SF_ARGS -Verb RunAs
        exit 0
    } catch {
        [System.Windows.Forms.MessageBox]::Show(
            '需要管理员权限才能重置 WinHTTP 代理。请右键本文件选择"以管理员身份运行"。',
            '权限不足', 'OK', 'Warning') | Out-Null
        exit 1
    }
}

if ($Silent) {
    Write-Host (Invoke-Recover)
    exit 0
}

# ---------- 注意事项 ----------
$notices = @(
    '1. 本程序用于"关闭代理后网络异常、其他软件连不上网"时的一键恢复。',
    '2. 点击【立即恢复】会撤销 Skydive-fix 写入的全部代理设置：用户级环境变量、WinHTTP 代理、~/.codex\.env 代理行。',
    '3. 恢复后所有软件回到直连状态；需要代理才能访问的网站（如 ChatGPT、GitHub 等）可能暂时打不开，请重新开启代理软件。',
    '4. 恢复不会卸载你的代理软件，也不会改动浏览器自身的代理开关（那由代理软件自己管理）。',
    '5. 恢复不会删除登录凭据、auth.json、对话记录、历史文件或任何个人数据。',
    '6. 恢复会一并移除自动看门狗，避免代理状态变化后又被自动改回代理模式。',
    '7. 已经打开的 ChatGPT / Codex / Skydive 窗口需要重新打开一次，才会加载新的直连配置。',
    '8. 恢复后若想重新启用 Skydive-fix 的代理修复，双击运行 Skydive-fix.cmd 即可。',
    '9. 本程序需要管理员权限，点击后会弹出系统 UAC 提示，请点"是"。',
    '10. 如果恢复后网络仍有问题，请检查代理软件、路由器或联系网络管理员；本程序只负责撤销补丁的代理改动。'
)

# ---------- 窗口 ----------
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Skydive-fix · 网络恢复程序'
$form.Size = New-Object System.Drawing.Size(760, 660)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.MinimizeBox = $false
$form.BackColor = [System.Drawing.Color]::FromArgb(246, 248, 251)
$form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5)

$header = New-Object System.Windows.Forms.Panel
$header.Dock = 'Top'
$header.Height = 78
$header.BackColor = [System.Drawing.Color]::FromArgb(24, 59, 110)
$form.Controls.Add($header)

$title = New-Object System.Windows.Forms.Label
$title.Text = '网络恢复程序'
$title.ForeColor = [System.Drawing.Color]::White
$title.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 18, [System.Drawing.FontStyle]::Bold)
$title.Location = New-Object System.Drawing.Point(24, 12)
$title.AutoSize = $true
$header.Controls.Add($title)

$subtitle = New-Object System.Windows.Forms.Label
$subtitle.Text = '关闭代理后网络异常？请阅读下方注意事项，然后点击「立即恢复」'
$subtitle.ForeColor = [System.Drawing.Color]::FromArgb(205, 225, 255)
$subtitle.Location = New-Object System.Drawing.Point(24, 46)
$subtitle.AutoSize = $true
$header.Controls.Add($subtitle)

$warn = New-Object System.Windows.Forms.Label
$warn.Text = '⚠ 请先阅读以下注意事项，再执行恢复'
$warn.ForeColor = [System.Drawing.Color]::FromArgb(168, 88, 0)
$warn.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 11, [System.Drawing.FontStyle]::Bold)
$warn.Location = New-Object System.Drawing.Point(24, 94)
$warn.AutoSize = $true
$form.Controls.Add($warn)

$box = New-Object System.Windows.Forms.RichTextBox
$box.Location = New-Object System.Drawing.Point(24, 126)
$box.Size = New-Object System.Drawing.Size(694, 388)
$box.ReadOnly = $true
$box.BorderStyle = 'FixedSingle'
$box.BackColor = [System.Drawing.Color]::White
$box.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5)
$box.Padding = New-Object System.Windows.Forms.Padding -ArgumentList 10,10,10,10
$box.Text = ($notices -join "`r`n`r`n")
$form.Controls.Add($box)

$cta = New-Object System.Windows.Forms.Label
$cta.Text = '网络有问题？请务必点击下方【立即恢复】完成恢复，不要直接关闭窗口。'
$cta.ForeColor = [System.Drawing.Color]::FromArgb(178, 34, 34)
$cta.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10, [System.Drawing.FontStyle]::Bold)
$cta.Location = New-Object System.Drawing.Point(24, 526)
$cta.AutoSize = $true
$form.Controls.Add($cta)

$btn = New-Object System.Windows.Forms.Button
$btn.Text = '立即恢复（清除代理，回到直连）'
$btn.Size = New-Object System.Drawing.Size(320, 48)
$btn.Location = New-Object System.Drawing.Point(24, 558)
$btn.BackColor = [System.Drawing.Color]::FromArgb(22, 139, 84)
$btn.ForeColor = [System.Drawing.Color]::White
$btn.FlatStyle = 'Flat'
$btn.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 11, [System.Drawing.FontStyle]::Bold)
$btn.UseVisualStyleBackColor = $false
$btn.Cursor = 'Hand'
$form.Controls.Add($btn)

$recovered = $false
$btn.Add_Click({
    $btn.Enabled = $false
    $btn.Text = '正在恢复...'
    [System.Windows.Forms.Application]::DoEvents()
    try {
        $result = Invoke-Recover
        $script:recovered = $true
        [System.Windows.Forms.MessageBox]::Show(
            '恢复完成！全部补丁代理设置已清除，网络已回到直连。' + "`r`n`r`n" + $result + "`r`n`r`n" +
            '提示：请重新打开 ChatGPT / Skydive 窗口；需要代理时请重新开启代理软件，或运行 Skydive-fix.cmd。',
            '恢复成功', 'OK', 'Information') | Out-Null
        $form.Close()
    } catch {
        $btn.Enabled = $true
        $btn.Text = '立即恢复（清除代理，回到直连）'
        [System.Windows.Forms.MessageBox]::Show('恢复失败：' + $_.Exception.Message, '错误', 'OK', 'Error') | Out-Null
    }
})

$form.Add_FormClosing({
    param($s, $e)
    if (-not $script:recovered) {
        $r = [System.Windows.Forms.MessageBox]::Show(
            '你还没有点击【立即恢复】！' + "`r`n" +
            '如果关闭代理后网络仍有问题，直接关闭窗口不会解决，请返回点击「立即恢复」。' + "`r`n`r`n" +
            '确定要直接关闭吗？',
            '尚未执行恢复', 'YesNo', 'Warning', 'Button2')
        if ($r -ne 'Yes') { $e.Cancel = $true }
    }
})

$form.AcceptButton = $btn
[System.Windows.Forms.Application]::Run($form)
exit 0
