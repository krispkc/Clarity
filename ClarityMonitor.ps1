# Clarity 背景小幫手（開機後執行，右下角會有 Clarity 圖示）
#  1. 自動安裝追蹤：保留一份「最近的系統快照」；新程式裝好時比對出它新增的所有東西，存成追蹤紀錄
#  2. 外部移除偵測：程式不是用 Clarity 刪的（例如在 Windows 設定裡解除安裝），會掃描殘留並提醒你清掉
# 省電設計：最低優先順序、每 10 秒只看一下解除安裝清單（約 10 毫秒）、快照 15 分鐘才更新一次、閒置時釋放記憶體
# -Once：只做一次初始化就結束；-Test：獨立測試模式（不理會手動追蹤、不顯示圖示，處理完一件事就結束，最多 3 分鐘）
param([switch]$Once, [switch]$Test)

$mutexName = 'Local\Clarity.AutoTrack'
if ($Test) { $mutexName += '.Test' }
$mutex = New-Object System.Threading.Mutex($false, $mutexName)
if (-not $mutex.WaitOne(0)) { exit }   # 已經有一個在跑

# 背景程式用最低優先順序，你在用電腦時完全讓開
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'Idle' } catch { }

$script:CorePath = Join-Path $PSScriptRoot 'CleanerCore.ps1'
. $script:CorePath
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
if ($Test) { $script:PendingSnap = Join-Path $env:TEMP 'clarity-test-no-pending.txt'; $script:TestEnd = (Get-Date).AddMinutes(3) }

$script:LogFile = Join-Path $env:LOCALAPPDATA 'Clarity\monitor.log'
function Write-Log([string]$Text) {
    try {
        New-Item -ItemType Directory -Force -Path (Split-Path $script:LogFile) | Out-Null
        if ((Test-Path $script:LogFile) -and (Get-Item $script:LogFile).Length -gt 512KB) { Remove-Item $script:LogFile -Force }
        Add-Content -LiteralPath $script:LogFile -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Text" -Encoding UTF8
    } catch { }
}
function Clear-Memory {
    [GC]::Collect(); [GC]::WaitForPendingFinalizers()
    try { [void][Cleaner.Native]::EmptyWorkingSet([Diagnostics.Process]::GetCurrentProcess().Handle) } catch { }
}

function Reset-Baseline {
    $script:Base = Get-SystemSnapshot
    $script:BaseAt = Get-Date
    $script:Keys = Get-UninstallKeySet
    $script:Info = Get-UninstallInfoMap
    $script:Dirs = Get-WatchedProgramDirs   # 程式資料夾：直接被刪掉也要知道
    Clear-Memory
}
# 路徑 A、B 是同一個或其中一個在另一個裡面
function Test-SameTree([string]$A, [string]$B) {
    if (-not $A -or -not $B) { return $false }
    $a = $A.TrimEnd('\'); $b = $B.TrimEnd('\')
    $a -ieq $b -or $a.StartsWith("$b\", [StringComparison]::OrdinalIgnoreCase) -or $b.StartsWith("$a\", [StringComparison]::OrdinalIgnoreCase)
}

Reset-Baseline
# 舊備份：開機時清一次，之後每天一次
function Invoke-BackupPrune {
    $script:LastPrune = Get-Date
    try { $n = Remove-OldBackups; if ($n) { Write-Log "清掉 $n 筆舊備份" } } catch { }
}
if (-not $Test) { Invoke-BackupPrune }
$script:NewSince = $null
$script:LastInstaller = [datetime]::MinValue
$script:Manual = $false
$script:Gone = @{}          # 被移除、等待掃描殘留的程式：key → 資訊
$script:Scan = $null        # 正在背景掃描的工作
$script:LastAlert = $null
Write-Log "啟動，快照 $($script:Base.Count) 筆，解除安裝紀錄 $($script:Keys.Count) 筆"
if ($Once) { 'baseline ok'; exit }

# --- 右下角圖示 ---
$icon = New-Object System.Windows.Forms.NotifyIcon
try { $icon.Icon = New-Object System.Drawing.Icon (Join-Path $PSScriptRoot 'Clarity.ico') } catch { $icon.Icon = [System.Drawing.SystemIcons]::Application }
$icon.Text = 'Clarity：背景追蹤中'
$icon.Visible = -not $Test
function Open-Clarity([string[]]$Extra = @()) {
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', "`"$(Join-Path $PSScriptRoot 'ClarityApp.ps1')`"") + $Extra
    Start-Process powershell.exe -WindowStyle Hidden -ArgumentList $a
}
$menu = New-Object System.Windows.Forms.ContextMenuStrip
[void]$menu.Items.Add('開啟 Clarity', $null, { Open-Clarity })
[void]$menu.Items.Add('暫停背景追蹤（到下次開機）', $null, {
        Write-Log '使用者暫停'
        $icon.Visible = $false
        [System.Windows.Forms.Application]::Exit()
    })
$icon.ContextMenuStrip = $menu
$icon.Add_DoubleClick({ Open-Clarity })
# 點通知：直接開啟 Clarity 並掃描那個程式的殘留
$icon.Add_BalloonTipClicked({
        $a = $script:LastAlert
        if ($a) { Open-Clarity @('-CleanName', "`"$($a.Name -replace '"', '')`"", '-CleanKeywords', "`"$($a.Keywords -replace '"', '')`"", '-CleanKey', "`"$($a.Key)`"", '-CleanLocation', "`"$("$($a.Location)".TrimEnd('\') -replace '"', '')`"", '-CleanKind', "`"$($a.Kind)`"") }
        else { Open-Clarity }
    })

# --- 程式被移除：等解除安裝跑完，在背景掃描殘留 ---
function Start-LeftoverScan($Entry) {
    $ps = [powershell]::Create()
    [void]$ps.AddScript(". '$($script:CorePath -replace "'", "''")'`n" + {
            $e = $args[0]
            $kw = @((Get-KeywordList $e.Keywords).Keywords)
            $t = Find-InstallTrack $e.Name $e.Key
            $ex = @(Get-TrackedLeftovers $t)
            if (-not $kw.Count -and -not $ex.Count -and -not $e.Location) { return }
            # 大型資料夾、共用的東西、開機服務不算進提醒；依名稱找到的雖然預設不勾，還是要提醒
            @(Find-Leftovers $kw $ex @($e.Location) | Where-Object { -not $_.Big -and $_.Kind -ne 'Process' -and -not "$($_.Note)".StartsWith('需要你確認') })
        }.ToString())
    [void]$ps.AddArgument($Entry)
    $script:Scan = @{ PS = $ps; H = $ps.BeginInvoke(); Entry = $Entry }
    Write-Log "掃描「$($Entry.Name)」的殘留…"
}
function Complete-LeftoverScan {
    $s = $script:Scan
    $script:Scan = $null
    $items = @()
    try { $items = @($s.PS.EndInvoke($s.H)) } catch { Write-Log "掃描失敗：$($_.Exception.Message)" }
    $s.PS.Dispose()
    $e = $s.Entry
    $items = @($items | Where-Object { $_ })
    if (-not $items.Count) { Write-Log "「$($e.Name)」沒有殘留"; Clear-Memory; return }
    $size = ($items | Measure-Object Size -Sum).Sum
    $alert = [pscustomobject]@{
        Key = $e.Key; Name = $e.Name; Keywords = $e.Keywords; Location = "$($e.Location)"; Kind = "$($e.Kind)"; Count = $items.Count; Size = [long]$size
        SizeText = (Format-Size $size); Date = (Get-Date).ToString('yyyy-MM-dd HH:mm')
    }
    Add-LeftoverAlert $alert
    $script:LastAlert = $alert
    Write-Log "「$($e.Name)」留下 $($items.Count) 項（$($alert.SizeText)）"
    $sz = ''
    if ($size -gt 0) { $sz = "（$($alert.SizeText)）" }
    $how = switch ("$($e.Kind)") { 'DIR' { '程式資料夾被刪掉了，但還留下' } 'STEAM' { '從 Steam 移除後還留下' } 'EPIC' { '從 Epic 移除後還留下' } 'APPX' { '從 Store 移除後還留下' } default { '解除安裝後還留下' } }
    if (-not $Test) { $icon.ShowBalloonTip(10000, "「$($e.Name)」還沒刪乾淨", "$how $($items.Count) 項$sz。點這裡用 Clarity 清掉。", 'Warning') }
    Clear-Memory
}

# --- 每 10 秒檢查一次（約 10 毫秒） ---
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 10000
$timer.Add_Tick({
        try {
            if ($Test -and (Get-Date) -gt $script:TestEnd) { Write-Log '測試逾時'; [System.Windows.Forms.Application]::Exit(); return }
            # 背景掃描完成了嗎
            if ($script:Scan -and $script:Scan.H.IsCompleted) {
                Complete-LeftoverScan
                if ($Test) { [System.Windows.Forms.Application]::Exit() }
                return
            }
            # 使用者正在手動追蹤：交給手動流程，結束後重新拍快照
            if (Test-Path -LiteralPath $script:PendingSnap) { $script:Manual = $true; return }
            if ($script:Manual) { $script:Manual = $false; Reset-Baseline; return }

            $now = Get-Date
            if (Test-InstallerRunning) { $script:LastInstaller = $now }
            $quiet = ($now - $script:LastInstaller).TotalSeconds -ge 20
            $cur = Get-UninstallKeySet
            $added = @($cur | Where-Object { -not $script:Keys.Contains($_) })
            $removed = @($script:Keys | Where-Object { -not $cur.Contains($_) })
            # 直接被刪掉的程式資料夾（外接硬碟沒插著的不算）
            $goneDirs = @($script:Dirs.Values | Where-Object { -not [IO.Directory]::Exists($_.Path) -and [IO.Directory]::Exists([IO.Path]::GetPathRoot($_.Path)) })

            # ---- 有程式被移除：解除安裝、Steam、Epic、Store App，或資料夾直接被刪 ----
            if ($removed.Count -or $goneDirs.Count) {
                $curInfo = Get-UninstallInfoMap
                $curBase = @($curInfo.Values | ForEach-Object { Get-BaseName $_.Name })
                $removedLocs = @()
                foreach ($k in $removed) {
                    $inf = $script:Info[$k]
                    if (-not $inf) { continue }
                    if ($inf.Location) { $removedLocs += $inf.Location }
                    if (-not (Test-AlertWorthy $inf.Name)) { continue }
                    if (Test-ClarityBusy $k) { Write-Log "「$($inf.Name)」是 Clarity 自己移除的，略過"; continue }
                    # 同名的新版本出現了 → 是更新，不是移除
                    if ($curBase -contains (Get-BaseName $inf.Name)) { Write-Log "「$($inf.Name)」是更新，略過"; continue }
                    $kind = 'UNINSTALL'; if ($k -match '^(EPIC|STEAM|APPX)\|') { $kind = $matches[1] }
                    $script:Gone[$k] = [pscustomobject]@{ Key = $k; Name = $inf.Name; Keywords = (Get-ProgramKeywords $inf.Name $inf.Location); Since = $now; Location = $inf.Location; Kind = $kind }
                    Write-Log "偵測到移除（$kind）：$($inf.Name)"
                }
                foreach ($d in $goneDirs) {
                    [void]$script:Dirs.Remove($d.Path.ToLower())
                    $p = $d.Path
                    # 跟上面被移除的程式是同一個 → 不重複提醒
                    if (@($removedLocs | Where-Object { Test-SameTree $p $_ }).Count) { continue }
                    # 裡面的子資料夾也一起不見了 → 只提醒子資料夾那個（名稱比較準）
                    if (@($goneDirs | Where-Object { $_.Path.StartsWith("$p\", [StringComparison]::OrdinalIgnoreCase) }).Count) { continue }
                    if (Test-ClarityRemoved $p) { Write-Log "「$($d.Name)」的資料夾是 Clarity 刪的，略過"; continue }
                    if (-not (Test-AlertWorthy $d.Name)) { continue }
                    $script:Gone[$d.Key] = [pscustomobject]@{ Key = $d.Key; Name = $d.Name; Keywords = (Get-ProgramKeywords $d.Name $p); Since = $now; Location = $p; Kind = 'DIR' }
                    Write-Log "偵測到程式資料夾被刪：$($d.Name)（$p）"
                }
                $script:Keys = $cur
                $script:Info = $curInfo
            }
            # 解除安裝程式跑完、而且至少過了 20 秒才掃（一次一個；更新程式常常先刪再裝回來）
            $ready = @($script:Gone.Values | Where-Object { ($now - $_.Since).TotalSeconds -ge 20 } | Select-Object -First 1)
            if ($ready.Count -and $quiet -and -not $script:Scan) {
                $e = $ready[0]
                $script:Gone.Remove($e.Key)
                if ($e.Kind -eq 'DIR') {
                    # 資料夾又出現了 → 是更新或重新安裝
                    if ([IO.Directory]::Exists($e.Location)) { Write-Log "「$($e.Name)」的資料夾又出現了（更新），略過"; return }
                    # 同名的資料夾出現在別的地方 → 是搬家，不是刪除
                    $leaf = Split-Path $e.Location -Leaf
                    $moved = @((Get-WatchedProgramDirs).Values | Where-Object { (Split-Path $_.Path -Leaf) -ieq $leaf }).Count
                    if ($moved) { Write-Log "「$($e.Name)」搬到別的地方了，略過"; return }
                }
                Start-LeftoverScan $e
                return
            }

            # ---- 有新程式裝好 ----
            if ($added.Count -and -not $script:NewSince) {
                $script:NewSince = $now
                Write-Log "偵測到新程式：$($added -join ', ')"
            }
            if ($script:NewSince) {
                # 等安裝程式結束 20 秒（最多等 15 分鐘），再拍「安裝後」快照
                if (-not ($quiet -or ($now - $script:NewSince).TotalMinutes -ge 15)) { return }
                $after = Get-SystemSnapshot
                $r = Complete-InstallTrack $script:Base $after
                $items = @($r.Items)
                # Epic 的遊戲沒有 Windows 安裝紀錄，名字從 Epic 自己的紀錄拿
                if (-not @($r.DisplayNames).Count) {
                    $nowInfo = Get-UninstallInfoMap
                    $epic = @($added | Where-Object { $_ -match '^(EPIC|STEAM|APPX)\|' -and $nowInfo[$_] } | ForEach-Object { $nowInfo[$_].Name })
                    if ($epic.Count) { $r | Add-Member -Force NoteProperty DisplayNames $epic; $r | Add-Member -Force NoteProperty Name $epic[0] }
                }
                if ($items.Count -and @($r.DisplayNames).Count) {
                    [void](Save-InstallTrack $r.Name $r $items -Auto)
                    Write-Log "已記錄「$($r.Name)」 $($items.Count) 項"
                    if (-not $Test) {
                        $script:LastAlert = $null
                        $icon.ShowBalloonTip(6000, 'Clarity 已記錄安裝', "「$($r.Name)」安裝時新增了 $($items.Count) 項。之後移除時會照這份紀錄清乾淨。", 'Info')
                    }
                } else {
                    Write-Log '新增的只有共用元件或沒有可記錄的項目，略過'
                }
                $script:Base = $after; $script:BaseAt = $now; $script:Keys = Get-UninstallKeySet; $script:Info = Get-UninstallInfoMap; $script:Dirs = Get-WatchedProgramDirs; $script:NewSince = $null
                Clear-Memory
                if ($Test) { [System.Windows.Forms.Application]::Exit() }
                return
            }
            if ($removed.Count) { Reset-Baseline; return }
            # 沒在安裝時，每 15 分鐘更新一次快照（約 0.25 秒）
            if (-not $Test -and $script:LastPrune -and ($now - $script:LastPrune).TotalHours -ge 24) { Invoke-BackupPrune }
            $age = ($now - $script:BaseAt).TotalMinutes
            if (($age -ge 15 -and $quiet) -or $age -ge 120) { Reset-Baseline }
        } catch { Write-Log "錯誤：$($_.Exception.Message)" }
    })
$timer.Start()
[System.Windows.Forms.Application]::Run()
$timer.Stop()
$icon.Visible = $false
$icon.Dispose()
$mutex.ReleaseMutex()
