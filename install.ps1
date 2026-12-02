# Clarity 安裝程式：裝到 %LOCALAPPDATA%\Programs\Clarity（只裝給目前使用者，不用系統管理員權限）
param([switch]$Quiet)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework
$src = $PSScriptRoot
$dest = Join-Path $env:LOCALAPPDATA 'Programs\Clarity'
$files = 'ClarityApp.ps1', 'CleanerCore.ps1', 'ClarityMonitor.ps1', 'ClarityMonitor.vbs', 'Clarity.ico', 'Clarity.png', 'uninstall.ps1', 'version.txt', 'repo.txt'
$Version = (Get-Content -LiteralPath (Join-Path $src 'version.txt') -TotalCount 1 -ErrorAction SilentlyContinue)
if ($Version) { $Version = $Version.Trim() } else { $Version = '1.0.0' }

try {
    foreach ($f in $files) { if (-not (Test-Path -LiteralPath (Join-Path $src $f))) { throw "安裝檔不完整，少了 $f" } }

    # 先關掉正在跑的 Clarity 和背景監控，才能覆蓋檔案
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { "$($_.CommandLine)" -match 'ClarityApp\.ps1|ClarityMonitor\.ps1' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Milliseconds 300

    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    foreach ($f in $files) { Copy-Item -LiteralPath (Join-Path $src $f) -Destination (Join-Path $dest $f) -Force }

    # 捷徑：開始功能表＋桌面
    $sh = New-Object -ComObject WScript.Shell
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $links = @(
        (Join-Path ([Environment]::GetFolderPath('Programs')) 'Clarity.lnk'),
        (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Clarity.lnk'))
    foreach ($l in $links) {
        $k = $sh.CreateShortcut($l)
        $k.TargetPath = $ps
        $k.Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$dest\ClarityApp.ps1`""
        $k.WorkingDirectory = $dest
        $k.IconLocation = "$dest\Clarity.ico,0"
        $k.WindowStyle = 7
        $k.Description = 'Clarity'
        $k.Save()
    }

    # 登記到「設定 > 應用程式」，可以從那裡解除安裝
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Clarity'
    New-Item -Path $key -Force | Out-Null
    $size = [int]((Get-ChildItem -LiteralPath $dest -File | Measure-Object Length -Sum).Sum / 1KB)
    $vals = @{
        DisplayName = 'Clarity'; DisplayVersion = $Version; Publisher = 'Clarity'
        DisplayIcon = "$dest\Clarity.ico"; InstallLocation = $dest
        UninstallString = "`"$ps`" -NoProfile -ExecutionPolicy Bypass -File `"$dest\uninstall.ps1`""
        InstallDate = (Get-Date -Format 'yyyyMMdd')
    }
    foreach ($n in $vals.Keys) { Set-ItemProperty -Path $key -Name $n -Value $vals[$n] }
    foreach ($n in 'NoModify', 'NoRepair') { New-ItemProperty -Path $key -Name $n -Value 1 -PropertyType DWord -Force | Out-Null }
    New-ItemProperty -Path $key -Name EstimatedSize -Value $size -PropertyType DWord -Force | Out-Null

    # 之前有開自動追蹤的話，把背景監控指到新位置並重新啟動
    $run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    if ((Get-ItemProperty -LiteralPath $run -ErrorAction SilentlyContinue).'Clarity AutoTrack') {
        Set-ItemProperty -LiteralPath $run -Name 'Clarity AutoTrack' -Value "wscript.exe `"$dest\ClarityMonitor.vbs`""
        Start-Process explorer.exe -ArgumentList "`"$dest\ClarityMonitor.vbs`""   # 透過檔案總管啟動，才會用一般權限跑
    }

    if (-not $Quiet) {
        $r = [Windows.MessageBox]::Show("Clarity 裝好了，要現在打開嗎？", 'Clarity', 'YesNo', 'Information')
        if ($r -eq 'Yes') { Start-Process explorer.exe -ArgumentList "`"$($links[0])`"" }
    }
    exit 0
} catch {
    if (-not $Quiet) { [Windows.MessageBox]::Show("安裝失敗：$($_.Exception.Message)", 'Clarity', 'OK', 'Error') | Out-Null }
    exit 1
}
