# Clarity 解除安裝
param([switch]$Quiet, [switch]$FromTemp, [switch]$KeepData, [switch]$RemoveData)
Add-Type -AssemblyName PresentationFramework
$dest = Join-Path $env:LOCALAPPDATA 'Programs\Clarity'

# 要刪掉自己所在的資料夾，先複製到暫存資料夾再執行
if (-not $FromTemp) {
    $tmp = Join-Path $env:TEMP "clarity-uninstall-$PID.ps1"
    Copy-Item -LiteralPath $PSCommandPath -Destination $tmp -Force
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$tmp`"", '-FromTemp')
    if ($Quiet) { $a += '-Quiet' }; if ($KeepData) { $a += '-KeepData' }; if ($RemoveData) { $a += '-RemoveData' }
    Start-Process powershell.exe -ArgumentList $a
    exit
}

if (-not $Quiet) {
    $r = [Windows.MessageBox]::Show('要解除安裝 Clarity 嗎？', 'Clarity', 'YesNo', 'Question')
    if ($r -ne 'Yes') { Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue; exit }
}

# 關掉 Clarity 和背景監控，拿掉開機啟動
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
    Where-Object { "$($_.CommandLine)" -match 'ClarityApp\.ps1|ClarityMonitor\.ps1' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Remove-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'Clarity AutoTrack' -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 500

foreach ($l in @(
        (Join-Path ([Environment]::GetFolderPath('Programs')) 'Clarity.lnk'),
        (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Clarity.lnk'))) {
    Remove-Item -LiteralPath $l -Force -ErrorAction SilentlyContinue
}
Remove-Item -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Clarity' -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue }

# 備份和追蹤紀錄預設留著（裡面有可以復原的東西）
$data = @((Join-Path $env:LOCALAPPDATA 'Clarity'), (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Clarity')) | Where-Object { Test-Path -LiteralPath $_ }
$wipe = $RemoveData
if ($data -and -not $Quiet -and -not $KeepData -and -not $RemoveData) {
    $wipe = ([Windows.MessageBox]::Show("也刪除備份和追蹤紀錄嗎？`n刪了就不能再復原之前清掉的東西。", 'Clarity', 'YesNo', 'Question', 'No') -eq 'Yes')
}
if ($wipe) { foreach ($d in $data) { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue } }

if (-not $Quiet) { [Windows.MessageBox]::Show('Clarity 已移除。', 'Clarity', 'OK', 'Information') | Out-Null }
Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
