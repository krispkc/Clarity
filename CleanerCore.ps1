# Clarity — 核心功能（介面與背景工作共用）
# 功能：徹底移除程式殘留、電腦健檢、開機啟動項管理、空間分析

if (-not ('Cleaner.Item' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
namespace Cleaner {
    public class Item {
        public bool Selected { get; set; }
        public string Type { get; set; }
        public string Target { get; set; }
        public long Size { get; set; }
        public string SizeText { get; set; }
        public string Note { get; set; }
        public string Kind { get; set; }
        public string Key { get; set; }
        public string Name { get; set; }
        public bool Big { get; set; }
    }
    public class Result {
        public string Type { get; set; }
        public string Target { get; set; }
        public string Status { get; set; }
        public string Message { get; set; }
        public string Kind { get; set; }
        public string Key { get; set; }
        public string Name { get; set; }
    }
    public class Uninstaller {
        public string Name { get; set; }
        public string Publisher { get; set; }
        public string Command { get; set; }
        public string Location { get; set; }
        public string RegKey { get; set; }
    }
    public class Program {
        public string Name { get; set; }
        public string Publisher { get; set; }
        public string Version { get; set; }
        public string InstallDate { get; set; }
        public long Size { get; set; }
        public string SizeText { get; set; }
        public string Location { get; set; }
        public string Command { get; set; }
        public string Source { get; set; }
        public string Keywords { get; set; }
        public string IconPath { get; set; }
        public string Initial { get; set; }
        public string RegKey { get; set; }
        public bool Orphan { get; set; }
        public bool Tracked { get; set; }
        public bool HasIcon { get { return !String.IsNullOrEmpty(IconPath); } }
    }
    public class StartupEntry {
        public bool Enabled { get; set; }
        public bool Original { get; set; }
        public string Name { get; set; }
        public string Command { get; set; }
        public string Scope { get; set; }
        public string ApprovedKey { get; set; }
        public string ValueName { get; set; }
    }
    public class SizeRow {
        public string Name { get; set; }
        public string Path { get; set; }
        public long Size { get; set; }
        public string SizeText { get; set; }
        public double Bar { get; set; }
    }
    public class Check {
        public string Category { get; set; }
        public string Title { get; set; }
        public string Value { get; set; }
        public string Detail { get; set; }
        public string Status { get; set; }
        public string Fix { get; set; }
        public string FixLabel { get; set; }
        public double Percent { get; set; }
        public bool HasBar { get { return Percent >= 0; } }
        public bool HasFix { get { return !String.IsNullOrEmpty(Fix); } }
    }
    public static class Native {
        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        public static extern bool MoveFileEx(string existing, string newName, int flags);
        [DllImport("kernel32.dll")]
        public static extern IntPtr GetConsoleWindow();
        [DllImport("user32.dll")]
        public static extern bool ShowWindow(IntPtr h, int cmd);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        public static extern uint PrivateExtractIcons(string file, int index, int cx, int cy, IntPtr[] icons, int[] ids, uint n, uint flags);
        [DllImport("user32.dll")]
        public static extern bool DestroyIcon(IntPtr h);
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
        public static extern int SetCurrentProcessExplicitAppUserModelID(string id);
        [DllImport("psapi.dll")]
        public static extern bool EmptyWorkingSet(IntPtr process);

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct SHFILEOPSTRUCT {
            public IntPtr hwnd; public uint wFunc; public string pFrom; public string pTo; public ushort fFlags;
            public bool fAnyOperationsAborted; public IntPtr hNameMappings; public string lpszProgressTitle;
        }
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
        static extern int SHFileOperation(ref SHFILEOPSTRUCT op);
        // 移到資源回收筒；太大放不進回收筒時 Windows 會先詢問
        public static int Recycle(string path) {
            var op = new SHFILEOPSTRUCT();
            op.wFunc = 3; // FO_DELETE
            op.pFrom = path + "\0\0";
            op.fFlags = 0x0040 | 0x0010 | 0x0004 | 0x0400 | 0x4000; // ALLOWUNDO|NOCONFIRMATION|SILENT|NOERRORUI|WANTNUKEWARNING
            return SHFileOperation(ref op);
        }
    }
    public static class Fs {
        // 計算資料夾大小，不會跟著連結（junction / symlink）跑到別的地方
        public static long DirSize(string path) {
            long total = 0;
            var stack = new Stack<string>();
            stack.Push(path);
            while (stack.Count > 0) {
                string d = stack.Pop();
                DirectoryInfo di;
                try { di = new DirectoryInfo(d); } catch { continue; }
                try { foreach (var f in di.EnumerateFiles()) { try { total += f.Length; } catch { } } } catch { }
                try {
                    foreach (var s in di.EnumerateDirectories()) {
                        if ((s.Attributes & FileAttributes.ReparsePoint) == 0) stack.Push(s.FullName);
                    }
                } catch { }
            }
            return total;
        }
    }
}
'@
}

# ============================================================
# 共用小工具
# ============================================================
function Format-Size([double]$Bytes) {
    if ($Bytes -ge 1TB) { return '{0:N2} TB' -f ($Bytes / 1TB) }
    if ($Bytes -ge 1GB) { return '{0:N1} GB' -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return '{0:N1} MB' -f ($Bytes / 1MB) }
    if ($Bytes -ge 1KB) { return '{0:N0} KB' -f ($Bytes / 1KB) }
    if ($Bytes -gt 0) { return "$([long]$Bytes) B" }
    return '—'
}

function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-RegValues([string]$Key) {
    $p = Get-ItemProperty -LiteralPath $Key -ErrorAction SilentlyContinue
    if (-not $p) { return @() }
    @($p.PSObject.Properties | Where-Object { $_.Name -notin 'PSPath', 'PSParentPath', 'PSChildName', 'PSDrive', 'PSProvider', '(default)' })
}

$script:ApprovedKeys = @(
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run',
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32',
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'
)

# ============================================================
# 關鍵字檢查：太短或太常見的字會誤刪其他程式，直接擋掉
# ============================================================
$script:BlockedWords = @(
    'windows', 'microsoft', 'system', 'system32', 'syswow64', 'program', 'programs', 'program files', 'files',
    'common', 'common files', 'users', 'user', 'admin', 'administrator', 'appdata', 'local', 'locallow', 'roaming',
    'temp', 'tmp', 'data', 'programdata', 'driver', 'drivers', 'service', 'services', 'update', 'updates',
    'software', 'classes', 'default', 'public', 'shared', 'nvidia', 'amd', 'intel', 'realtek', 'google', 'apple',
    'app', 'apps', 'application', 'applications', 'game', 'games', 'desktop', 'documents', 'downloads', 'packages',
    'cache', 'config', 'settings', 'setup', 'install', 'installer', 'launcher', 'client', 'runtime', 'framework',
    '.net', 'dotnet', 'visual', 'studio', 'office', 'edge', 'explorer', 'shell', 'policies', 'current', 'version',
    'currentversion', 'run', 'uninstall', 'start menu', 'startup', 'win', 'win32', 'win64', 'x86', 'x64', 'bin',
    'lib', 'logs', 'log', 'help', 'tools', 'tool', 'host', 'helper', 'store', 'security', 'defender', 'network'
)

function Get-KeywordList([string]$Text) {
    $ok = New-Object System.Collections.Generic.List[string]
    $warn = New-Object System.Collections.Generic.List[string]
    foreach ($raw in ($Text -split '[,，、;；]')) {
        $k = $raw.Trim().Trim('"').Trim()
        if (-not $k) { continue }
        $min = 3
        if ($k -notmatch '^[\x00-\x7F]+$') { $min = 2 }
        if ($k.Length -lt $min) { $warn.Add("「$k」太短，容易誤刪其他程式，已略過。"); continue }
        if ($script:BlockedWords -contains $k.ToLower()) { $warn.Add("「$k」是系統或常見名稱，會誤刪其他程式，已略過。"); continue }
        if (-not $ok.Contains($k)) { $ok.Add($k) }
    }
    [pscustomobject]@{ Keywords = $ok.ToArray(); Warnings = $warn.ToArray() }
}

function Get-KeywordRegex([string[]]$Keywords) {
    ($Keywords | ForEach-Object { [regex]::Escape($_) }) -join '|'
}

# ============================================================
# 保護清單：這些路徑本身永遠不會被刪
# ============================================================
function Get-ProtectedPaths {
    $list = @(
        "$env:SystemDrive\", $env:windir, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramW6432, $env:ProgramData,
        "$env:SystemDrive\Users", $env:USERPROFILE, "$env:USERPROFILE\AppData", $env:APPDATA, $env:LOCALAPPDATA,
        "$env:USERPROFILE\AppData\LocalLow", $env:PUBLIC, $env:TEMP, "$env:LOCALAPPDATA\Temp",
        "$env:ProgramFiles\Common Files", "${env:ProgramFiles(x86)}\Common Files", "$env:LOCALAPPDATA\Programs",
        "$env:USERPROFILE\Downloads", "$env:USERPROFILE\Saved Games", "$env:USERPROFILE\OneDrive"
    )
    foreach ($f in 'Desktop', 'MyDocuments', 'StartMenu', 'CommonStartMenu', 'Programs', 'CommonPrograms', 'Startup',
        'CommonStartup', 'CommonDesktopDirectory', 'MyMusic', 'MyPictures', 'MyVideos', 'CommonDocuments') {
        $list += [Environment]::GetFolderPath($f)
    }
    $list | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\').ToLower() } | Select-Object -Unique
}
$script:ProtectedPaths = @(Get-ProtectedPaths)
$script:AppFolder = $PSScriptRoot

function Test-SafePath([string]$Path) {
    if (-not $Path) { return $false }
    $n = $Path.TrimEnd('\').ToLower()
    if ($n -match '^[a-z]:$') { return $false }
    if ($script:ProtectedPaths -contains $n) { return $false }
    $win = $env:windir.TrimEnd('\').ToLower()
    # Windows 資料夾裡唯一允許的：Installer 快取裡的單一安裝檔，或某個產品的圖示資料夾
    if ($n -match ('^' + [regex]::Escape("$win\installer\") + '([^\\]+\.(msi|msp)|\{[0-9a-f-]{36}\})$')) { return $true }
    if ($n -eq $win -or $n.StartsWith("$win\")) { return $false }
    if ($script:AppFolder) {
        $app = $script:AppFolder.TrimEnd('\').ToLower()
        if ($app -eq $n -or $app.StartsWith("$n\")) { return $false }   # 不刪到 Clarity 自己
    }
    return $true
}

# 名稱看起來像殘留、但其實是其他還在用的程式要用的位置：預設不勾選並提醒
$script:SharedHints = @(
    @('(?i)\\Epic\\UnrealEngineLauncher$', 'Epic Games 啟動器用它記錄已安裝的遊戲，刪掉後 Epic 會找不到遊戲'),
    @('(?i)\\Epic Games\\Launcher$', '這是 Epic Games 啟動器本體'),
    @('(?i)\\steamapps(\\|$)', '這是 Steam 遊戲庫'),
    @('(?i)\\Steam$', '這是 Steam 本體與遊戲庫'),
    @('(?i)\\Epic Games$', '裡面可能有其他 Epic 遊戲')
)

# ------------------------------------------------------------
# 開機禁區：開機、登入、系統核心要用的登錄檔位置。不管是哪條掃描規則找到的，刪除時一律擋下。
# （刪除前最後一道防線，掃描規則寫錯也不會刪到這裡）
# ------------------------------------------------------------
# 把各種寫法統一成 HKLM\… / HKCU\…，並去掉 WOW6432Node（32 位元的分身一樣保護）
function ConvertTo-RegNorm([string]$Path) {
    $p = "$Path".Trim().TrimEnd('\') -replace '^Registry::', ''
    $p = $p -replace '^(?i)(HKEY_LOCAL_MACHINE|HKLM:?)(\\|$)', 'HKLM$2' -replace '^(?i)(HKEY_CURRENT_USER|HKCU:?)(\\|$)', 'HKCU$2'
    $p = $p -replace '^(?i)(HKEY_CLASSES_ROOT|HKCR:?)(\\|$)', 'HKLM\SOFTWARE\Classes$2'
    $p = $p -replace '^(?i)HKEY_USERS\\[^\\]+_Classes(\\|$)', 'HKCU\Software\Classes$1' -replace '^(?i)HKEY_USERS\\S-1-5-[\d-]+(\\|$)', 'HKCU$1'
    ($p -replace '(?i)\\WOW6432Node(?=\\|$)', '').ToLower()
}
$script:BootTrees = New-Object System.Collections.Generic.List[string]       # 這些位置本身和底下全部都不刪
$script:BootContainers = New-Object 'System.Collections.Generic.HashSet[string]'   # 這些「大目錄」本身不刪，底下個別程式的項目可以刪
& {
    $sw = @('hklm\software', 'hkcu\software')
    $cls = @('hklm\software\classes', 'hkcu\software\classes')
    foreach ($t in 'hklm\system', 'hklm\bcd00000000', 'hklm\sam', 'hklm\security', 'hklm\hardware', 'hklm\software\policies', 'hkcu\software\policies',
        'hklm\software\microsoft\cryptography', 'hklm\software\microsoft\windows defender', 'hklm\software\microsoft\windows nt\currentversion\profilelist',
        'hklm\software\microsoft\windows nt\currentversion\image file execution options', 'hklm\software\microsoft\windows nt\currentversion\svchost',
        'hklm\software\microsoft\windows nt\currentversion\fonts', 'hklm\software\microsoft\windows nt\currentversion\fontsubstitutes',
        'hklm\software\microsoft\windows nt\currentversion\drivers32', 'hklm\software\microsoft\windows\currentversion\component based servicing',
        'hklm\software\microsoft\windows\currentversion\windowsupdate', 'hklm\software\microsoft\windows\currentversion\setup',
        'hklm\software\microsoft\windows\currentversion\authentication') { $script:BootTrees.Add($t) }
    foreach ($s in $sw) {
        foreach ($t in 'microsoft\windows nt\currentversion\winlogon', 'microsoft\windows nt\currentversion\windows', 'microsoft\windows\currentversion\policies',
            'microsoft\windows\currentversion\explorer\shell folders', 'microsoft\windows\currentversion\explorer\user shell folders') { $script:BootTrees.Add("$s\$t") }
        foreach ($c in '', 'microsoft', 'microsoft\windows', 'microsoft\windows nt', 'microsoft\windows nt\currentversion', 'microsoft\windows\currentversion',
            'microsoft\windows\currentversion\run', 'microsoft\windows\currentversion\runonce', 'microsoft\windows\currentversion\uninstall',
            'microsoft\windows\currentversion\app paths', 'microsoft\windows\currentversion\explorer', 'microsoft\windows\currentversion\shell extensions',
            'microsoft\windows\currentversion\shell extensions\approved', 'microsoft\windows\currentversion\installer', 'microsoft\windows\currentversion\explorer\fileexts',
            'microsoft\windows\currentversion\explorer\startupapproved', 'microsoft\windows\currentversion\explorer\startupapproved\run',
            'microsoft\windows\currentversion\explorer\startupapproved\run32', 'microsoft\windows\currentversion\explorer\startupapproved\startupfolder',
            'registeredapplications', 'clients', 'classes') { $script:BootContainers.Add(("$s\$c").TrimEnd('\')) | Out-Null }
    }
    foreach ($c in $cls) {
        # 執行檔、捷徑這些基本檔案類型壞掉，連程式都打不開
        foreach ($t in 'exefile', 'lnkfile', 'batfile', 'cmdfile', 'comfile', 'piffile', 'scrfile', '.exe', '.lnk', '.bat', '.cmd', '.com', '.dll', '.sys',
            '.msi', 'msi.package', '.reg', 'regfile', 'folder\shell\open', 'directory\shell\open', 'drive\shell\open') { $script:BootTrees.Add("$c\$t") }
        foreach ($t in 'clsid', 'interface', 'typelib', 'appid', '*', 'allfilesystemobjects', 'directory', 'directory\background', 'folder', 'drive',
            'desktopbackground', 'systemfileassociations', 'applications', 'installer', 'local settings', 'mime', 'libraryfolder', 'libraryfolder\background') { $script:BootContainers.Add("$c\$t") | Out-Null }
    }
}
# 回傳不能刪的原因；可以刪回傳 $null。-Value：刪的是這個位置裡的一個值（大目錄裡的值可以刪，例如 Run 裡的某個開機項）
function Get-RegBlockReason([string]$Path, [switch]$Value) {
    $n = ConvertTo-RegNorm $Path
    if ($n -notmatch '^hk(lm|cu)(\\|$)') { return '不認得的登錄檔位置' }
    foreach ($t in $script:BootTrees) { if ($n -eq $t -or $n.StartsWith("$t\")) { return '這是開機或登入必要的系統設定，為了安全不會刪除' } }
    if ($Value) { return $null }
    if ($script:BootContainers.Contains($n)) { return '這是系統的大目錄，只能刪它底下個別程式的項目' }
    # 右鍵選單、開啟方式這些「容器」本身
    if ($n -match '\\(shell|shellex|contextmenuhandlers|dragdrophandlers|propertysheethandlers|openwithprogids|openwithlist|command)$') { return '這是系統的大目錄，只能刪它底下個別程式的項目' }
    $null
}

# 服務的程式檔位置（驅動程式常寫成 \SystemRoot\… 或 System32\…）
function Get-ServiceImage([string]$Name) {
    $k = Get-RegSub ([Microsoft.Win32.Registry]::LocalMachine) "SYSTEM\CurrentControlSet\Services\$Name"
    if (-not $k) { return $null }
    try {
        $img = "$($k.GetValue('ImagePath', '', 'DoNotExpandEnvironmentNames'))"
        @{ Image = $img; Type = [int]("0$($k.GetValue('Type'))"); Start = [int]("0$($k.GetValue('Start'))") }
    } finally { $k.Close() }
}
function Resolve-ServicePath([string]$Img) {
    $p = [Environment]::ExpandEnvironmentVariables("$Img".Trim())
    $p = $p -replace '^\\\?\?\\', '' -replace '^(?i)\\SystemRoot\\', "$env:windir\" -replace '^(?i)(system32|syswow64)\\', "$env:windir\`$1\"
    $exe = Get-ExePathFromCommand $p
    if (-not $exe -and $p -match '^([a-zA-Z]:\\[^"]+?\.(sys|exe|dll))') { $exe = $matches[1] }
    $exe
}
# Windows 內建的服務、驅動程式：一律不刪（回傳原因）
$script:CriticalServices = @('WinDefend', 'WdNisSvc', 'WdNisDrv', 'WdFilter', 'WdBoot', 'Sense', 'SecurityHealthService', 'wscsvc', 'MpsSvc', 'mpsdrv',
    'BFE', 'EventLog', 'RpcSs', 'RpcEptMapper', 'DcomLaunch', 'LSM', 'SamSs', 'Winmgmt', 'TrustedInstaller', 'msiserver', 'CryptSvc', 'gpsvc', 'ProfSvc')
function Get-ServiceBlockReason([string]$Name) {
    if ($script:CriticalServices -contains $Name) { return 'Windows 的安全或核心服務，不會刪除' }
    $s = Get-ServiceImage $Name
    if (-not $s) { return $null }
    $img = "$($s.Image)"
    # Windows Defender 等系統元件放在 ProgramData\Microsoft、Program Files\Windows …
    $exp = [Environment]::ExpandEnvironmentVariables($img).Trim('"')
    foreach ($root in @("$env:ProgramData\Microsoft\", "$env:ProgramFiles\Windows Defender", "$env:ProgramFiles\Windows Defender Advanced Threat Protection", "$env:ProgramFiles\Common Files\microsoft shared\")) {
        if ($exp.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { return 'Windows 的系統元件，不會刪除' }
    }
    if ($img -match '(?i)\\svchost\.exe') { return 'Windows 內建的服務，不會刪除' }
    $exe = Resolve-ServicePath $img
    if (-not $exe -and $s.Type -in 1, 2, 8) { return '找不到這個驅動程式的檔案位置，為了安全不刪除' }
    if ($exe -and (Test-SystemFile $exe)) { return 'Windows 內建的服務或驅動程式，不會刪除' }
    $null
}
# 開機時就會載入的驅動程式、服務：刪錯最容易藍屏，預設不勾
function Get-ServiceBootInfo([string]$Name) {
    $s = Get-ServiceImage $Name
    if (-not $s) { return $null }
    if ($s.Type -in 1, 2, 8) {
        if ($s.Start -in 0, 1) { return '這是開機時就會載入的驅動程式' }
        return '這是驅動程式'
    }
    if ($s.Start -in 0, 1) { return '這是開機時就會啟動的系統層服務' }
    $null
}

function Test-SafeRegKey([string]$Key) {
    $parts = $Key.TrimEnd('\') -split '\\'
    if ($parts.Count -lt 3) { return $false }
    $leaf = $parts[-1].ToLower()
    if ($script:BlockedWords -contains $leaf) { return $false }
    if ($leaf -in 'microsoft', 'wow6432node', 'classes', 'policies', 'windows', 'clients', 'registeredapplications') { return $false }
    if (Get-RegBlockReason $Key) { return $false }
    return $true
}

# ============================================================
# 徹底移除：找官方解除安裝程式
# ============================================================
$script:UninstallRoots = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall'
)

function Get-MatchingUninstallKeys([string]$Rx) {
    foreach ($root in $script:UninstallRoots) {
        foreach ($k in (Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
            $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
            if (-not $p) { continue }
            if ("$($p.DisplayName)|$($k.PSChildName)|$($p.Publisher)" -match $Rx) {
                [pscustomobject]@{ Key = $k; Props = $p }
            }
        }
    }
}

function Find-Uninstallers([string[]]$Keywords) {
    $rx = Get-KeywordRegex $Keywords
    foreach ($m in (Get-MatchingUninstallKeys $rx)) {
        $p = $m.Props
        $cmd = $p.UninstallString
        if (-not $cmd) { $cmd = $p.QuietUninstallString }
        if (-not $cmd) { continue }
        $name = $p.DisplayName
        if (-not $name) { $name = $m.Key.PSChildName }
        New-Object Cleaner.Uninstaller -Property @{
            Name = "$name"; Publisher = "$($p.Publisher)"; Command = "$cmd"; Location = "$($p.InstallLocation)"; RegKey = $m.Key.Name
        }
    }
}

# ============================================================
# 徹底移除：列出所有已安裝的程式
# ============================================================
function Get-ProgramKeywords([string]$Name, [string]$Location) {
    $cands = @()
    $n = $Name -replace '\(.*?\)', '' -replace '\s+-\s+v?[\d\.]+.*$', '' -replace '\s+v?\d+(\.\d+)+.*$', ''
    $n = $n.Trim(' ', '-', ',', '.')
    if ($n) { $cands += $n }
    if ($Location) {
        $leaf = Split-Path -Path $Location.TrimEnd('\') -Leaf
        if ($leaf -and $leaf -notmatch '^[\d\.]+$') { $cands += $leaf }
    }
    $out = @()
    foreach ($c in $cands) { if (-not ($out | Where-Object { $_ -ieq $c })) { $out += $c } }
    (Get-KeywordList ($out -join ', ')).Keywords -join ', '
}

# --- 程式圖示：從程式本身抽出來，存成 PNG 快取 ---
$script:IconCache = Join-Path $env:LOCALAPPDATA 'Clarity\icons'

function Get-Initial([string]$Name) {
    $n = $Name.Trim()
    if (-not $n) { return '?' }
    $n.Substring(0, 1).ToUpper()
}

function Save-IconPng([string]$Src, [int]$Index) {
    try {
        $fi = Get-Item -LiteralPath $Src -Force -ErrorAction Stop
        $key = "$Src|$Index|$($fi.LastWriteTimeUtc.Ticks)".ToLower()
        $md5 = [Security.Cryptography.MD5]::Create()
        $hash = -join ($md5.ComputeHash([Text.Encoding]::UTF8.GetBytes($key)) | ForEach-Object { $_.ToString('x2') })
        $out = Join-Path $script:IconCache "$hash.png"
        if (Test-Path -LiteralPath $out) { return $out }
        New-Item -ItemType Directory -Force -Path $script:IconCache | Out-Null
        Add-Type -AssemblyName System.Drawing
        $bmp = $null
        if ($Src -match '(?i)\.ico$') {
            try { $ic = New-Object System.Drawing.Icon($Src, 64, 64); $bmp = $ic.ToBitmap(); $ic.Dispose() } catch { }
        }
        if (-not $bmp) {
            $h = New-Object IntPtr[] 1
            $ids = New-Object int[] 1
            $n = [Cleaner.Native]::PrivateExtractIcons($Src, $Index, 64, 64, $h, $ids, 1, 0)
            if ($n -ge 1 -and $n -lt 1000 -and $h[0] -ne [IntPtr]::Zero) {
                $ic = [System.Drawing.Icon]::FromHandle($h[0])
                $bmp = $ic.ToBitmap()
                [void][Cleaner.Native]::DestroyIcon($h[0])
            }
        }
        if (-not $bmp) {
            $ic = [System.Drawing.Icon]::ExtractAssociatedIcon($Src)
            if ($ic) { $bmp = $ic.ToBitmap(); $ic.Dispose() }
        }
        if (-not $bmp) { return $null }
        $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
        return $out
    } catch { return $null }
}

function Get-ProgramIcon([string]$DisplayIcon, [string]$Location, [string]$Name, [string]$UninstallCmd) {
    # 1. 程式自己登記的圖示
    if ($DisplayIcon) {
        $s = [Environment]::ExpandEnvironmentVariables($DisplayIcon).Trim()
        $idx = 0
        if ($s -match '^(.*?),\s*(-?\d+)$') { $s = $matches[1]; $idx = [int]$matches[2] }
        $s = $s.Trim('"', ' ')
        if ($s -and (Test-Path -LiteralPath $s -PathType Leaf)) {
            $r = Save-IconPng $s $idx
            if ($r) { return $r }
        }
    }
    # 2. 安裝資料夾裡最像主程式的 .exe
    if ($Location -and (Test-Path -LiteralPath $Location -PathType Container)) {
        $exes = @(Get-ChildItem -LiteralPath $Location -Filter *.exe -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notmatch '(?i)unins|uninst|setup|updat|crash|report|redist|vc_|dxsetup|helper' })
        if ($exes.Count) {
            $words = @($Name -split '[\s\-_\.\(\)]+' | Where-Object { $_.Length -ge 3 })
            $best = $exes | Sort-Object @{ Expression = { $b = $_.BaseName; - @($words | Where-Object { $b -match [regex]::Escape($_) }).Count } }, @{ Expression = { - $_.Length } } |
                Select-Object -First 1
            $r = Save-IconPng $best.FullName 0
            if ($r) { return $r }
        }
    }
    # 3. 解除安裝程式本身的圖示（最後手段）
    $exe = $null
    if ($UninstallCmd -match '^"([^"]+\.exe)"') { $exe = $matches[1] } elseif ($UninstallCmd -match '^(\S+\.exe)') { $exe = $matches[1] }
    if ($exe -and $exe -notmatch '(?i)msiexec' -and (Test-Path -LiteralPath $exe -PathType Leaf)) { return (Save-IconPng $exe 0) }
    return $null
}

# 大型資料夾（例如遊戲）的大小算一次就記住，資料夾沒變就不再重算，讓清單更新更快
$script:SizeCacheFile = Join-Path $env:LOCALAPPDATA 'Clarity\sizes.csv'
$script:SizeCache = $null
function Get-CachedDirSize([string]$Path) {
    if ($null -eq $script:SizeCache) {
        $script:SizeCache = @{}
        if (Test-Path -LiteralPath $script:SizeCacheFile) {
            foreach ($row in (Import-Csv -LiteralPath $script:SizeCacheFile -Encoding UTF8 -ErrorAction SilentlyContinue)) {
                $script:SizeCache[$row.Path] = $row
            }
        }
    }
    $stamp = "$((Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue).LastWriteTimeUtc.Ticks)"
    $hit = $script:SizeCache[$Path]
    if ($hit -and $hit.Stamp -eq $stamp -and ((Get-Date) - [datetime]$hit.Saved).TotalDays -lt 3) { return [long]$hit.Size }
    $size = [Cleaner.Fs]::DirSize($Path)
    $script:SizeCache[$Path] = [pscustomobject]@{ Path = $Path; Stamp = $stamp; Size = $size; Saved = (Get-Date).ToString('o') }
    try {
        New-Item -ItemType Directory -Force -Path (Split-Path $script:SizeCacheFile) | Out-Null
        $script:SizeCache.Values | Export-Csv -LiteralPath $script:SizeCacheFile -NoTypeInformation -Encoding UTF8
    } catch { }
    $size
}

function Get-InstalledPrograms {
    $list = New-Object System.Collections.Generic.List[object]
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($root in $script:UninstallRoots) {
        $scope = '所有使用者'
        if ($root -like 'HKCU:*') { $scope = '目前使用者' }
        foreach ($k in (Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
            $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
            if (-not $p -or -not $p.DisplayName) { continue }
            if ($p.SystemComponent -eq 1 -or $p.ParentKeyName -or "$($p.ReleaseType)" -match 'Update|Hotfix') { continue }
            $name = "$($p.DisplayName)".Trim()
            if (-not $seen.Add("$name|$($p.DisplayVersion)")) { continue }
            $loc = "$($p.InstallLocation)".Trim('"', ' ')
            $size = 0
            if ($p.EstimatedSize) { $size = [long]$p.EstimatedSize * 1KB }
            elseif ($loc -and (Test-SafePath $loc) -and (Test-Path -LiteralPath $loc)) { $size = Get-CachedDirSize $loc }
            # 程式本體不在了，只剩 Windows 的程式清單紀錄
            $uexe = $null
            $uc = "$($p.UninstallString)"
            if ($uc -match '^"([^"]+\.exe)"') { $uexe = $matches[1] } elseif ($uc -match '^(\S+\.exe)') { $uexe = $matches[1] }
            $orphan = ($loc -and -not (Test-Path -LiteralPath $loc)) -or
                ($uexe -and $uexe -notmatch '(?i)msiexec|rundll32' -and -not (Test-Path -LiteralPath $uexe))
            if ($orphan) { $size = 0 }
            $date = ''
            if ("$($p.InstallDate)" -match '^(\d{4})(\d{2})(\d{2})') { $date = "$($matches[1])-$($matches[2])-$($matches[3])" }
            $cmd = $p.UninstallString
            if (-not $cmd) { $cmd = $p.QuietUninstallString }
            $src = '桌面程式'
            if ("$cmd" -match 'steam://') { $src = 'Steam' }
            $list.Add((New-Object Cleaner.Program -Property @{
                        Name = $name; Publisher = "$($p.Publisher)"; Version = "$($p.DisplayVersion)"; InstallDate = $date
                        Size = $size; SizeText = (Format-Size $size); Location = $loc; Command = "$cmd"; Source = $src
                        Keywords = (Get-ProgramKeywords $name $loc)
                        IconPath = (Get-ProgramIcon $p.DisplayIcon $loc $name "$cmd"); Initial = (Get-Initial $name)
                        RegKey = $k.Name; Orphan = [bool]$orphan
                    }))
        }
    }
    # Epic Games 的遊戲不會登記在 Windows 的程式清單裡，另外讀
    $man = Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Manifests'
    foreach ($f in (Get-ChildItem -LiteralPath $man -Filter *.item -ErrorAction SilentlyContinue)) {
        try {
            $j = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
            if (-not $j.DisplayName -or -not $seen.Add("$($j.DisplayName)|")) { continue }
            $loc = "$($j.InstallLocation)"
            $size = 0
            $orphan = -not ($loc -and (Test-Path -LiteralPath $loc))
            if (-not $orphan) { $size = Get-CachedDirSize $loc }
            $list.Add((New-Object Cleaner.Program -Property @{
                        Name = "$($j.DisplayName)"; Publisher = 'Epic Games 商店'; Version = "$($j.AppVersionString)"; InstallDate = ''
                        Size = $size; SizeText = (Format-Size $size); Location = $loc; Command = ''; Source = 'Epic Games'
                        Keywords = (Get-ProgramKeywords "$($j.DisplayName)" $loc)
                        IconPath = (Get-ProgramIcon '' $loc "$($j.DisplayName)" ''); Initial = (Get-Initial "$($j.DisplayName)")
                        RegKey = ''; Orphan = $orphan
                    }))
        } catch { }
    }
    # 有安裝追蹤紀錄的程式打上標記
    $tracks = @(Get-InstallTracks)
    if ($tracks.Count) {
        foreach ($p in $list) {
            foreach ($t in $tracks) {
                if (Test-TrackMatch $t $p.Name $p.RegKey) { $p.Tracked = $true; break }
            }
        }
    }
    $list | Sort-Object Name
}

# ============================================================
# 徹底移除：掃描所有殘留
# ============================================================
# 每種項目的唯一識別（用來去除重複）
function Get-ItemId($It) {
    switch ($It.Kind) {
        { $_ -in 'RunValue', 'RegValue', 'PathEntry' } { return "$($It.Kind)|$($It.Key)|$($It.Name)" }
        { $_ -in 'Service', 'Firewall' } { return "$($It.Kind)|$($It.Name)" }
        default { return "$($It.Kind)|$($It.Target)" }
    }
}

# $Extra：安裝追蹤記下來、而且現在還在的項目，會跟關鍵字掃描的結果合併
# $InstallDirs：解除安裝前就知道的安裝資料夾（登錄紀錄被官方解除安裝刪掉後就查不到了）
# $OwnKey：這次要移除的程式的解除安裝機碼；只有它和它的安裝資料夾預設勾
function Find-Leftovers([string[]]$Keywords, [object[]]$Extra = @(), [string[]]$InstallDirs = @(), [string]$OwnKey = '') {
    $found = New-Object System.Collections.Generic.List[object]
    $seen = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::OrdinalIgnoreCase)
    $rx = $null   # 沒有關鍵字時保持空的（不要讀到呼叫端的同名變數）
    # 路徑統一成完整、反斜線、沒有結尾斜線，C:/A/ 和 C:\A 才會被當成同一個。
    # 只收完整路徑：「.」「C:」這種相對寫法會被解析成目前資料夾，一律不要
    function ConvertTo-FullPath([string]$P) {
        $P = "$P".Trim().Trim('"')
        if ($P -notmatch '^([A-Za-z]:[\\/]|[\\/]{2}[^\\/])') { return '' }
        try { $P = [IO.Path]::GetFullPath($P) } catch { return '' }
        $P = $P.TrimEnd('\')
        if ($P.StartsWith('\\') -and $P -notmatch '^\\\\[^\\]+\\[^\\]+\\[^\\]') { return '' }   # \\server\share 本身是整個分享區，不算
        $P
    }
    function ConvertTo-NormPath([string]$P) { (ConvertTo-FullPath $P).ToLower() }
    foreach ($e in @($Extra)) {
        if (-not $e) { continue }
        if ($e.Kind -in 'File', 'Folder') { $fp = ConvertTo-FullPath $e.Target; if ($fp) { $e.Target = $fp } }
        $id = Get-ItemId $e
        if (-not $seen.ContainsKey($id)) { $seen[$id] = $e; $found.Add($e) }
    }
    # 其他還裝著的程式用到的資料夾：安裝資料夾跟它們重疊（共用、上下層）就不預設勾
    $others = @(foreach ($root in $script:UninstallRoots) {
            foreach ($k in (Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
                if ($OwnKey -and $k.Name -ieq $OwnKey) { continue }
                $l = ConvertTo-NormPath $k.GetValue('InstallLocation')
                if ($l.Length -gt 3) { $l }
            }
        }
        # Steam、Epic 的遊戲不一定有解除安裝紀錄
        foreach ($a in @(Get-SteamApps)) { $l = ConvertTo-NormPath $a.Dir; if ($l.Length -gt 3) { $l } }
        foreach ($f in @(Get-ChildItem -LiteralPath $script:EpicManifestDir -Filter *.item -File -ErrorAction SilentlyContinue)) {
            try { $l = ConvertTo-NormPath ((Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json).InstallLocation); if ($l.Length -gt 3) { $l } } catch { }
        })
    # 檔案、資料夾跟其他程式的安裝位置重疊（相同、包含它、在它裡面）：不勾，標成 Big，背景提醒也不算
    function Set-SharedFlags {
        foreach ($x in $found) {
            if ($x.Kind -notin 'File', 'Folder') { continue }
            $n = ConvertTo-NormPath $x.Target
            if ($n.Length -le 3) { continue }
            foreach ($o in $others) {
                if ($o -eq $n -or $o.StartsWith("$n\") -or $n.StartsWith("$o\")) {
                    $x.Selected = $false; $x.Big = $true; $x.Note = '⚠ 其他程式也在用這個位置，預設不勾'; break
                }
            }
        }
    }
    function Add-InstallDir([string]$Dir, [bool]$Sel) {
        $Dir = ConvertTo-FullPath $Dir   # 跟追蹤紀錄、名稱掃描的寫法一致才去得了重
        if ($Dir.Length -le 3 -or -not (Test-Path -LiteralPath $Dir)) { return }
        # 安裝位置有時被填成 D:\Tools 這種上層資料夾：資料夾名稱要對得上程式名稱才預設勾
        if ($Sel -and (-not $rx -or (Split-Path -Path $Dir -Leaf) -notmatch $rx)) { $Sel = $false }
        $i = Get-Item -LiteralPath $Dir -Force -ErrorAction SilentlyContinue
        if ($i) { Add-FsFound $i '安裝資料夾' $Sel }   # 共用的話最後 Set-SharedFlags 會改成不勾
    }
    # 只靠名稱比對到的預設不勾；程式自己的解除安裝紀錄和安裝資料夾才預設勾
    function Add-Found($Type, $Kind, $Target, $Note, $Key, $Name, $Id, [bool]$Sel = $false) {
        $it = New-Object Cleaner.Item -Property @{
            Type = $Type; Kind = $Kind; Target = "$Target"; Note = "$Note"; Key = "$Key"; Name = "$Name"; Selected = $Sel
        }
        $id = Get-ItemId $it
        if ($seen.ContainsKey($id)) {
            if ($Sel) { $seen[$id].Selected = $true }   # 先被名稱找到、後來確認是安裝資料夾
            return
        }
        $seen[$id] = $it
        $found.Add($it)
    }
    function Add-FsFound($Info, $Type, [bool]$Sel = $false) {
        if (-not (Test-SafePath $Info.FullName)) { return }
        $kind = 'File'
        if ($Info.PSIsContainer) { $kind = 'Folder' }
        if (-not $Type) { if ($kind -eq 'Folder') { $Type = '資料夾' } else { $Type = '檔案' } }
        Add-Found $Type $kind $Info.FullName ("修改於 " + $Info.LastWriteTime.ToString('yyyy-MM-dd')) '' '' '' $Sel
    }
    if (-not @($Keywords).Count) {
        foreach ($d in @($InstallDirs)) { if ($d) { Add-InstallDir "$d".Trim('"') $true } }
        Set-SharedFlags
        return Complete-LeftoverItems $found
    }
    $rx = Get-KeywordRegex $Keywords

    # 1. 執行中的程式
    foreach ($p in (Get-Process)) {
        if ($p.Id -eq $PID) { continue }
        $path = $null
        try { $path = $p.Path } catch { }
        if ($p.ProcessName -match $rx -or ($path -and $path -match $rx)) {
            Add-Found '執行中的程式' 'Process' "$($p.ProcessName)（PID $($p.Id)）" $path '' "$($p.Id)"
        }
    }

    # 2. 服務與驅動程式
    $svcNames = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($s in (Get-CimInstance Win32_Service -ErrorAction SilentlyContinue)) {
        if ("$($s.Name)|$($s.DisplayName)|$($s.PathName)" -match $rx) {
            [void]$svcNames.Add($s.Name)
            Add-Found 'Windows 服務' 'Service' "$($s.DisplayName)（$($s.Name)）" $s.PathName '' $s.Name
        }
    }
    foreach ($s in (Get-CimInstance Win32_SystemDriver -ErrorAction SilentlyContinue)) {
        if ("$($s.Name)|$($s.DisplayName)|$($s.PathName)" -match $rx -and $svcNames.Add($s.Name)) {
            Add-Found '驅動程式' 'Service' "$($s.DisplayName)（$($s.Name)）" $s.PathName '' $s.Name
        }
    }
    foreach ($k in (Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Services' -ErrorAction SilentlyContinue)) {
        if ($k.PSChildName -match $rx -and $svcNames.Add($k.PSChildName)) {
            Add-Found 'Windows 服務' 'Service' $k.PSChildName '已損壞的服務紀錄' '' $k.PSChildName
        }
    }

    # 3. 排程工作
    foreach ($t in (Get-ScheduledTask -ErrorAction SilentlyContinue)) {
        $act = ($t.Actions | ForEach-Object { "$($_.Execute) $($_.Arguments)" }) -join ' '
        if ("$($t.TaskName)|$($t.TaskPath)|$act" -match $rx) {
            Add-Found '排程工作' 'Task' "$($t.TaskPath)$($t.TaskName)" $act $t.TaskPath $t.TaskName
        }
    }

    # 4. 防火牆規則
    $rules = @()
    $rules += @(Get-NetFirewallRule -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -match $rx -or "$($_.Group)" -match $rx })
    $rules += @(Get-NetFirewallApplicationFilter -All -ErrorAction SilentlyContinue | Where-Object { $_.Program -match $rx } | Get-NetFirewallRule -ErrorAction SilentlyContinue)
    foreach ($r in ($rules | Where-Object { $_ } | Sort-Object Name -Unique)) {
        $dir = '輸入'
        if ("$($r.Direction)" -eq 'Outbound') { $dir = '輸出' }
        Add-Found '防火牆規則' 'Firewall' "$($r.DisplayName)" "$dir 規則" '' $r.Name $r.Name
    }

    # 5. 開機啟動項
    $runKeys = @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\RunOnce'
    )
    foreach ($rk in $runKeys) {
        foreach ($v in (Get-RegValues $rk)) {
            if ($v.Name -match $rx -or "$($v.Value)" -match $rx) {
                Add-Found '開機啟動項' 'RunValue' $v.Name "$($v.Value)" $rk $v.Name "$rk|$($v.Name)"
            }
        }
    }
    foreach ($ak in $script:ApprovedKeys) {
        foreach ($v in (Get-RegValues $ak)) {
            if ($v.Name -match $rx) { Add-Found '啟動項紀錄' 'RunValue' $v.Name $ak $ak $v.Name "$ak|$($v.Name)" }
        }
    }

    # 6. 登錄檔
    $regSkip = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($s in 'HKEY_CURRENT_USER\Software\Classes', 'HKEY_LOCAL_MACHINE\SOFTWARE\Classes',
        'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node', 'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Classes') { [void]$regSkip.Add($s) }
    function Search-Reg($Path, $Depth) {
        foreach ($k in (Get-ChildItem -LiteralPath $Path -ErrorAction SilentlyContinue)) {
            if ($k.PSChildName -match $rx) {
                if (Test-SafeRegKey $k.Name) { Add-Found '登錄檔' 'Registry' $k.Name '' $k.Name '' }
            } elseif ($Depth -gt 1 -and -not $regSkip.Contains($k.Name)) {
                Search-Reg $k.PSPath ($Depth - 1)
            }
        }
    }
    Search-Reg 'HKCU:\Software' 2
    Search-Reg 'HKLM:\SOFTWARE' 2
    Search-Reg 'HKLM:\SOFTWARE\WOW6432Node' 2
    Search-Reg 'HKCU:\Software\Classes' 1
    Search-Reg 'HKLM:\SOFTWARE\Classes' 1
    Search-Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths' 1
    Search-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths' 1
    $dirList = New-Object System.Collections.Generic.List[object]
    foreach ($d in @($InstallDirs)) { if ($d) { $dirList.Add(@("$d".Trim('"'), $true)) } }
    foreach ($m in (Get-MatchingUninstallKeys $rx)) {
        $dn = $m.Props.DisplayName
        if (-not $dn) { $dn = $m.Key.PSChildName }
        # 名稱相符不代表是同一套（同公司產品、名稱相近），只有這次的目標才預設勾
        $own = [bool]$OwnKey -and $m.Key.Name -ieq $OwnKey -and "$($m.Props.DisplayName)|$($m.Key.PSChildName)" -match $rx
        Add-Found '登錄檔' 'Registry' $m.Key.Name "解除安裝紀錄：$dn" $m.Key.Name '' '' $own
        if ($m.Props.InstallLocation) { $dirList.Add(@("$($m.Props.InstallLocation)".Trim('"'), [bool]$own)) }
    }

    # 7. 檔案與資料夾
    $fsSkip = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($s in @($env:windir, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, "$env:SystemDrive\Users")) {
        if ($s) { [void]$fsSkip.Add($s.TrimEnd('\')) }
    }
    function Search-Fs($Path, $Depth) {
        foreach ($c in (Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue)) {
            if ($c.Name -match $rx) {
                Add-FsFound $c
            } elseif ($Depth -gt 1 -and $c.PSIsContainer -and -not ($c.Attributes -band [IO.FileAttributes]::ReparsePoint) -and
                -not $fsSkip.Contains($c.FullName.TrimEnd('\')) -and $c.Name -notlike '$*' -and $c.Name -ne 'System Volume Information') {
                Search-Fs $c.FullName ($Depth - 1)
            }
        }
    }
    $fsRoots = @(
        @($env:ProgramFiles, 2), @(${env:ProgramFiles(x86)}, 2), @("$env:ProgramFiles\Common Files", 1),
        @("${env:ProgramFiles(x86)}\Common Files", 1), @($env:ProgramData, 2), @($env:LOCALAPPDATA, 2), @($env:APPDATA, 2),
        @("$env:USERPROFILE\AppData\LocalLow", 2), @("$env:LOCALAPPDATA\Programs", 1), @($env:USERPROFILE, 1),
        @([Environment]::GetFolderPath('MyDocuments'), 2), @("$env:USERPROFILE\Saved Games", 1), @("$env:USERPROFILE\Downloads", 1),
        @($env:PUBLIC, 2), @($env:TEMP, 1),
        @([Environment]::GetFolderPath('Programs'), 2), @([Environment]::GetFolderPath('CommonPrograms'), 2)
    )
    foreach ($r in $fsRoots) { if ($r[0] -and (Test-Path -LiteralPath $r[0])) { Search-Fs $r[0] $r[1] } }
    foreach ($d in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
        if ($d.Used -or $d.Free) { Search-Fs $d.Root 2 }
    }
    foreach ($d in $dirList) { Add-InstallDir $d[0] $d[1] }

    # 8. 捷徑（名稱或指向的程式符合都算）
    $shell = $null
    try { $shell = New-Object -ComObject WScript.Shell } catch { }
    $lnkRoots = @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('CommonDesktopDirectory'),
        [Environment]::GetFolderPath('StartMenu'), [Environment]::GetFolderPath('CommonStartMenu'),
        "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch")
    foreach ($root in ($lnkRoots | Where-Object { $_ -and (Test-Path -LiteralPath $_) })) {
        foreach ($f in (Get-ChildItem -LiteralPath $root -Recurse -Force -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.lnk', '.url' })) {
            $tgt = ''
            if ($f.Extension -eq '.lnk' -and $shell) {
                try { $s = $shell.CreateShortcut($f.FullName); $tgt = "$($s.TargetPath) $($s.Arguments)".Trim() } catch { }
            } elseif ($f.Extension -eq '.url') {
                $line = Select-String -LiteralPath $f.FullName -Pattern '^URL=' -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($line) { $tgt = $line.Line.Substring(4) }
            }
            if ($f.Name -match $rx -or $tgt -match $rx) {
                if (Test-SafePath $f.FullName) { Add-Found '捷徑' 'File' $f.FullName "→ $tgt" '' '' }
            }
        }
    }

    # 9. Epic 啟動器的安裝紀錄（.item 檔名是亂碼，要看內容）。只抓「安裝資料夾已經不在」的過期紀錄，避免弄壞還裝著的遊戲
    $man = Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Manifests'
    foreach ($f in (Get-ChildItem -LiteralPath $man -Filter *.item -File -ErrorAction SilentlyContinue)) {
        try {
            $j = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
            $loc = "$($j.InstallLocation)"
            if ($loc -and (Test-Path -LiteralPath $loc)) { continue }
            if ("$($j.DisplayName)" -match $rx -or "$($j.AppName)" -match $rx) {
                if (Test-SafePath $f.FullName) { Add-Found 'Epic 安裝紀錄' 'File' $f.FullName "「$($j.DisplayName)」的過期紀錄（安裝資料夾已不存在）" '' '' }
            }
        } catch { }
    }

    Set-SharedFlags
    Complete-LeftoverItems $found
}

# 整理：移除「已經包含在上層資料夾/登錄機碼裡」的項目，計算大小，標出要特別注意的項目
function Complete-LeftoverItems($Items) {
    $found = @($Items | ForEach-Object { $_ })
    $regItems = @($found | Where-Object { $_.Kind -eq 'Registry' } | Sort-Object { $_.Target.Length })
    # 子項目併進上層；但上層沒勾、子項目有勾時保留子項目，不然要勾整個上層才清得到
    $regKept = New-Object System.Collections.Generic.List[object]
    $regDrop = New-Object 'System.Collections.Generic.HashSet[object]'
    foreach ($it in $regItems) {
        $t = $it.Target.TrimEnd('\').ToLower()
        $isChild = $false
        foreach ($k in $regKept) { if ($t.StartsWith("$($k[0])\") -and ($k[1].Selected -or -not $it.Selected)) { $isChild = $true; break } }
        if ($isChild) { [void]$regDrop.Add($it) } else { $regKept.Add(@($t, $it)) }
    }
    $found = @($found | Where-Object { -not $regDrop.Contains($_) })
    $fsItems = @($found | Where-Object { $_.Kind -in 'File', 'Folder' } | Sort-Object { $_.Target.Length })
    $kept = New-Object System.Collections.Generic.List[object]
    $drop = New-Object 'System.Collections.Generic.HashSet[object]'
    $parentOf = @{}
    foreach ($it in $fsItems) {
        $t = $it.Target.TrimEnd('\').ToLower()
        $isChild = $false
        foreach ($k in $kept) { if ($t.StartsWith("$($k[0])\") -and ($k[1].Selected -or -not $it.Selected)) { $isChild = $true; $parentOf[$it] = $k[1]; break } }
        if ($isChild) { [void]$drop.Add($it) } elseif ($it.Kind -eq 'Folder') { $kept.Add(@($t, $it)) }
    }
    $final = @($found | Where-Object { -not $drop.Contains($_) })

    $finish = { param($list) foreach ($it in $list) {
        if ($it.Kind -eq 'Folder') {
            $info = Get-Item -LiteralPath $it.Target -Force -ErrorAction SilentlyContinue
            if ($info -and ($info.Attributes -band [IO.FileAttributes]::ReparsePoint)) { $it.Size = 0; $it.Note = '資料夾連結（只會刪除連結本身）' }
            else { $it.Size = [Cleaner.Fs]::DirSize($it.Target) }
        } elseif ($it.Kind -eq 'File') {
            $info = Get-Item -LiteralPath $it.Target -Force -ErrorAction SilentlyContinue
            if ($info) { $it.Size = $info.Length }
        }
        $it.SizeText = if ($it.Kind -in 'File', 'Folder') { Format-Size $it.Size } else { '' }
        if ($it.Size -ge 5GB) {
            $it.Big = $true
            $it.Selected = $false
            $it.Note = "⚠ 超過 5 GB，預設不勾，請先確認內容"
        }
        foreach ($h in $script:SharedHints) {
            if ($it.Target -match $h[0]) { $it.Big = $true; $it.Selected = $false; $it.Note = "⚠ $($h[1])，預設不勾選" }
        }
        # 開機時就會載入的驅動程式、服務：刪錯最容易藍屏，讓使用者自己決定
        if ($it.Kind -eq 'Service') {
            $b = Get-ServiceBootInfo $it.Name
            if ($b) { $it.Selected = $false; $it.Note = "需要你確認：$b，刪錯可能無法開機・$($it.Note)" }
        }
    } }
    & $finish $final
    # 上層後來因為太大或共用變成不勾的話，原本有勾的子項目要放回來
    $back = @($drop | Where-Object { $_.Selected -and $parentOf[$_] -and -not $parentOf[$_].Selected })
    if ($back.Count) { & $finish $back; $final += $back }
    # 刪除時一定會被擋下的（開機禁區、Windows 內建服務），掃描結果就不列出來
    $final = @($final | Where-Object {
            $i = $_   # switch 裡的 $_ 會變成 Kind，先存起來
            switch ($i.Kind) {
                'Registry' { -not (Get-RegBlockReason $i.Key) }
                { $_ -in 'RegValue', 'RunValue' } { -not (Get-RegBlockReason $i.Key -Value) }
                'Service' { -not (Get-ServiceBlockReason $i.Name) }
                'PathEntry' { -not (Get-PathEntryBlockReason $i.Key $i.Name) }
                default { $true }
            }
        })

    $order = @('Process', 'Service', 'Task', 'Firewall', 'RunValue', 'RegValue', 'PathEntry', 'Registry', 'File', 'Folder')
    $final | Sort-Object @{ Expression = { [array]::IndexOf($order, $_.Kind) } }, Target
}

# ============================================================
# 整機掃描：不用知道程式名稱，找出整台電腦裡「主人已經不在」的殘留
#   孤立資料夾／登錄檔、失效的開機項／服務／排程／捷徑／防火牆規則、過期的解除安裝紀錄、空資料夾
# ============================================================
if (-not ('Cleaner.RegTime' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32;
using Microsoft.Win32.SafeHandles;
namespace Cleaner {
    public static class RegTime {
        [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
        static extern int RegQueryInfoKey(SafeRegistryHandle hKey, IntPtr c, IntPtr cc, IntPtr r, IntPtr sk, IntPtr msk, IntPtr mc,
            IntPtr v, IntPtr mvn, IntPtr mv, IntPtr sd, out long ft);
        public static DateTime LastWrite(RegistryKey k) {
            long ft;
            try { if (RegQueryInfoKey(k.Handle, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero,
                    IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, out ft) == 0) return DateTime.FromFileTime(ft); } catch { }
            return DateTime.MinValue;
        }
    }
}
'@
}

function ConvertTo-NameToken([string]$Text) { ($Text.ToLower() -replace '[^\p{L}\p{Nd}]', '') }

# 系統、驅動程式、開發工具和多個程式共用的名稱：永遠不當成孤立殘留
$script:OrphanSkip = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
foreach ($n in @(
        'Microsoft', 'Windows', 'Packages', 'Temp', 'Tmp', 'Programs', 'Comms', 'ConnectedDevicesPlatform', 'D3DSCache', 'CrashDumps',
        'Publishers', 'VirtualStore', 'History', 'Application Data', 'PlaceholderTileLogoFolder', 'IsolatedStorage', 'ElevatedDiagnostics',
        'PeerDistRepub', 'Package Cache', 'PackageManagement', 'SoftwareDistribution', 'USOPrivate', 'USOShared', 'ssh', 'OpenSSH',
        'regid.1991-06.com.microsoft', 'WindowsHolographicDevices', 'Desktop', 'Documents', 'Start Menu', 'Templates', 'Favorites',
        'Default', 'Public', 'Classes', 'Policies', 'Wow6432Node', 'Clients', 'RegisteredApplications', 'ODBC', 'Description', 'Hardware',
        'SAM', 'Security', 'System', 'Setup', 'OEM', 'Partner', 'DefaultUserEnvironment', 'CVSM', 'IM Providers', 'AppDataLow',
        'SyncIntegrationClients', 'Netscape', 'MozillaPlugins', 'Mozilla', 'Google', 'Chromium', 'Apple', 'Apple Inc.', 'Apple Computer, Inc.',
        'Adobe', 'Oracle', 'JavaSoft', 'Java', 'Python', 'Git', 'GitForWindows', 'npm', 'npm-cache', 'pnpm', 'yarn', 'NuGet', 'pip', 'pypoetry',
        'uv', 'node-gyp', 'go-build', 'deno', 'bun', 'cargo', 'rustup', 'dotnet', '.NET', 'Clarity', 'Claude', 'AnthropicClaude', 'Anthropic',
        'Squirrel', 'SquirrelTemp', 'CEF', 'CefSharp', 'Electron', 'UnrealEngine', 'UnrealEngineLauncher', 'CrashReportClient', 'Unity',
        'Unity Technologies', 'InstallShield', 'InstallShield Installation Information', 'Installer', 'Uninstall Information',
        'Downloaded Installations', 'Common Files', 'Common', 'Reference Assemblies', 'MSBuild', 'Windows Kits', 'Windows Defender',
        'Windows Defender Advanced Threat Protection', 'Windows Mail', 'Windows Media Player', 'Windows NT', 'Windows Photo Viewer',
        'Windows Sidebar', 'WindowsApps', 'WindowsPowerShell', 'ModifiableWindowsApps', 'Internet Explorer', 'Microsoft.NET',
        'Microsoft Update Health Tools', 'VulkanRT', 'Vulkan', 'Khronos', 'DirectX', 'OpenAL', 'PhysX', 'Mesa', 'fontconfig', 'gtk-3.0',
        'Diagnostics', 'Crashpad', 'GPUCache', 'Comms', 'dbg', 'Windows App Certification Kit', 'NVIDIA', 'NVIDIA Corporation', 'AMD',
        'ATI', 'ATI Technologies', 'Intel', 'Realtek', 'Dolby', 'Waves Audio', 'Conexant', 'Synaptics', 'Elantech', 'ELAN', 'Logitech',
        'Qualcomm', 'Broadcom', 'MediaTek', 'Killer Networking', 'Rivet Networks', 'Wacom', 'Alps', 'IDT', 'Tobii', 'ASUS', 'ASUSTeK',
        'ASUSTeK COMPUTER INC.', 'MSI', 'Gigabyte', 'Dell', 'HP', 'Hewlett-Packard', 'Lenovo', 'Acer', 'Samsung', 'Huawei', 'Razer',
        'Corsair', 'SteelSeries', 'Valve', 'Steam', 'Epic', 'Epic Games', 'EpicGamesLauncher', 'Battle.net', 'Blizzard Entertainment',
        'Package', 'regid', 'chocolatey', 'scoop', 'WinGet', 'Sysinternals', 'VS Revo Group', 'Toolbox', 'Logs', 'Cache', 'Caches',
        'DXCache', 'GLCache', 'ComputeCache', 'ShaderCache', 'Backup', 'Data', 'UserData', 'User Data', 'Profiles', 'Settings',
        'UnrealBuildTool', 'Live++', 'EpicOnlineServices', 'Steamworks Shared', 'Steam Controller Configs', 'EasyAntiCheat',
        'EasyAntiCheat_EOS', 'BattlEye', 'AntiCheatExpert', 'Vanguard', 'AGEIA Technologies', 'ASIO', 'AUEP', 'Macrovision', 'FLEXnet',
        'Whesvc', 'Install Options', 'Wow6432Node', 'Bluetooth', 'Audio', 'Drivers', 'Driver', 'QtProject', 'Trolltech',
        'Thrustmaster', 'Fanatec', 'MOZA', 'Elgato', 'Wooting', 'HyperX', 'Turtle Beach'
    )) { [void]$script:OrphanSkip.Add((ConvertTo-NameToken $n)) }

# 指令裡的程式路徑（只回傳完整路徑；像 cmd.exe 這種沒有路徑的不算）
function Get-ExePathFromCommand([string]$Cmd) {
    if (-not $Cmd) { return $null }
    $c = [Environment]::ExpandEnvironmentVariables($Cmd.Trim())
    $p = $null
    if ($c -match '^"([^"]+)"') { $p = $matches[1] }
    elseif ($c -match '^(.+?\.(exe|com|bat|cmd|ps1|vbs|js|lnk|msc))(\s|$)') { $p = $matches[1] }
    else { $p = ($c -split '\s+')[0] }
    if ($p -notmatch '^[a-zA-Z]:\\') { return $null }
    $p
}
# 路徑不存在（外接硬碟沒插著不算）
function Test-MissingPath([string]$Path) {
    if (-not $Path) { return $false }
    try { $root = [IO.Path]::GetPathRoot($Path) } catch { return $false }
    if (-not $root -or -not [IO.Directory]::Exists($root)) { return $false }
    -not ([IO.File]::Exists($Path) -or [IO.Directory]::Exists($Path))
}
# Windows 自己的檔案、Store App 的檔案（看不到也不代表不在），一律當作沒問題
function Test-SystemFile([string]$Path) {
    $Path.ToLower().StartsWith($env:windir.ToLower() + '\') -or $Path -match '(?i)\\WindowsApps\\'
}
# 元件檔真的不在了：32 位元程式的登記常寫 %ProgramFiles%（Clarity 是 64 位元，看到的是另一個資料夾），兩邊都找不到才算
function Test-DeadFile([string]$Path) {
    if (-not $Path -or $Path -notmatch '^[a-zA-Z]:\\' -or (Test-SystemFile $Path) -or -not (Test-MissingPath $Path)) { return $false }
    $pf = "$env:ProgramFiles".TrimEnd('\'); $px = "${env:ProgramFiles(x86)}".TrimEnd('\')
    if ($pf -and $px) {
        foreach ($pair in @(@($pf, $px), @($px, $pf))) {
            if ($Path.StartsWith("$($pair[0])\", [StringComparison]::OrdinalIgnoreCase)) {
                $alt = $pair[1] + $Path.Substring($pair[0].Length)
                if ([IO.File]::Exists($alt) -or [IO.Directory]::Exists($alt)) { return $false }
            }
        }
    }
    $true
}

# COM 元件登記一天內才寫入的可能正在安裝，不動（測試時可以設成 0）
$script:ComMinAgeDays = 1
# PATH 環境變數：只處理這兩個位置；Windows 自己的路徑、判斷不出來的一律不動
$script:PathScopes = @('HKCU:\Environment', 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment')
function ConvertTo-PathNorm([string]$E) { [Environment]::ExpandEnvironmentVariables("$E".Trim().Trim('"')).TrimEnd('\') }
function Get-PathEntryBlockReason([string]$Key, [string]$Entry) {
    if ($script:PathScopes -notcontains $Key) { return '不認得的環境變數位置' }
    $t = "$Entry".Trim()
    if (-not $t) { return '空的路徑' }
    if ($t -match '(?i)%(systemroot|windir|systemdrive)%') { return 'Windows 系統的路徑，不會刪除' }
    $x = ConvertTo-PathNorm $t
    if ($x -match '%') { return '路徑裡有不認得的變數，判斷不出來，不會刪除' }
    if ($x -notmatch '^[a-zA-Z]:\\.') { return '不是完整路徑，不刪' }
    if (Test-SystemFile "$x\x") { return 'Windows 系統的路徑，不會刪除' }
    $null
}
# 有些工具裝好時就把資料夾加進 PATH，等第一次用到才建立（例如 npm 的全域套件）：工具還在就不算失效
function Test-CommandExists([string[]]$Names, [string[]]$Files) {
    foreach ($f in $Files) { if ($f -and [IO.File]::Exists($f)) { return $true } }
    foreach ($n in $Names) { if (Get-Command $n -CommandType Application -ErrorAction SilentlyContinue) { return $true } }
    $false
}
function Test-OnDemandPathEntry([string]$Path) {
    $p = $Path.TrimEnd('\')
    $node = { Test-CommandExists @('node.exe') @("$env:ProgramFiles\nodejs\node.exe", "${env:ProgramFiles(x86)}\nodejs\node.exe") }
    if ($p -ieq "$env:APPDATA\npm" -or $p -ieq "$env:LOCALAPPDATA\pnpm" -or $p -ieq "$env:LOCALAPPDATA\Yarn\bin" -or $p -like "$env:LOCALAPPDATA\Yarn\*") { return (& $node) }
    if ($p -ieq "$env:USERPROFILE\.dotnet\tools") { return (Test-CommandExists @('dotnet.exe') @("$env:ProgramFiles\dotnet\dotnet.exe")) }
    if ($p -ieq "$env:USERPROFILE\go\bin") { return (Test-CommandExists @('go.exe') @("$env:ProgramFiles\Go\bin\go.exe")) }
    if ($p -match '(?i)\\AppData\\Roaming\\Python\\Python\d+\\Scripts$') { return (Test-CommandExists @('python.exe', 'py.exe') @("$env:windir\py.exe", "$env:LOCALAPPDATA\Programs\Python\Launcher\py.exe")) }
    $false
}
# 從 PATH 拿掉一段：資料夾不在 → 全部拿掉；資料夾還在（重複的）→ 留第一個
function Remove-PathEntry([string]$Raw, [string]$Entry) {
    $target = ConvertTo-PathNorm $Entry
    $keepFirst = [IO.Directory]::Exists($target)
    $kept = New-Object System.Collections.Generic.List[string]
    $removed = @(); $index = -1; $seenOne = $false; $present = 0
    foreach ($s in ($Raw -split ';')) {
        if (-not $s.Trim()) { continue }   # 多餘的分號順便拿掉
        if ((ConvertTo-PathNorm $s) -ieq $target) {
            $present++
            if ($keepFirst -and -not $seenOne) { $seenOne = $true; $kept.Add($s); continue }
            if ($index -lt 0) { $index = $kept.Count }
            $removed += $s
            continue
        }
        $kept.Add($s)
    }
    $before = ''
    if ($index -gt 0) { $before = $kept[$index - 1] }   # 復原時放回「原本前面那一段」的後面
    @{ Value = ($kept -join ';'); Removed = $removed; Index = $index; Before = $before; Present = $present }
}
# 告訴其他程式 PATH 改了（新開的視窗馬上生效）
function Send-EnvironmentChanged {
    try {
        if (-not ('Cleaner.EnvNotify' -as [type])) {
            Add-Type -Namespace Cleaner -Name EnvNotify -MemberDefinition '[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr h, uint msg, UIntPtr w, string l, uint flags, uint timeout, out UIntPtr result);'
        }
        $r = [UIntPtr]::Zero
        [void][Cleaner.EnvNotify]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, 'Environment', 2, 3000, [ref]$r)
    } catch { }
}
# 登錄檔路徑（HKCU:\…、HKLM:\…、HKEY_…）→ .NET 的 RegistryKey；權限不足時會丟出錯誤
function Open-RegPath([string]$Path, [switch]$Writable, [switch]$Create) {
    $p = $Path -replace '^Registry::', ''
    $base = $null; $sub = ''
    if ($p -match '^(HKCU:|HKEY_CURRENT_USER)\\?(.*)$') { $base = [Microsoft.Win32.Registry]::CurrentUser; $sub = $matches[2] }
    elseif ($p -match '^(HKLM:|HKEY_LOCAL_MACHINE)\\?(.*)$') { $base = [Microsoft.Win32.Registry]::LocalMachine; $sub = $matches[2] }
    elseif ($p -match '^HKEY_CLASSES_ROOT\\?(.*)$') { $base = [Microsoft.Win32.Registry]::ClassesRoot; $sub = $matches[1] }
    if (-not $base) { return $null }
    if ($Create) { return $base.CreateSubKey($sub) }
    $base.OpenSubKey($sub, [bool]$Writable)
}
function Get-RegSub($Base, [string]$Sub) {
    try { $Base.OpenSubKey($Sub) } catch { $null }
}
# COM 元件登記的程式檔（沒有完整路徑的回傳 $null）
function Get-ComServerFile($Key) {
    foreach ($srv in 'InprocServer32', 'LocalServer32') {
        $s = Get-RegSub $Key $srv
        if (-not $s) { continue }
        $v = "$($s.GetValue(''))"; $s.Close()
        if ($srv -eq 'LocalServer32') { $f = Get-ExePathFromCommand $v } else { $f = [Environment]::ExpandEnvironmentVariables($v.Trim().Trim('"')) }
        if ($f -notmatch '^[a-zA-Z]:\\') { return $null }
        return $f
    }
    $null
}
# 右鍵選單外掛用的元件有沒有問題：回傳 @{ Why; DeadKeys }；沒問題或不確定回傳 $null
function Get-ComProblem([string]$Clsid) {
    $any = $false; $dead = @(); $file = ''
    foreach ($r in @(@([Microsoft.Win32.Registry]::CurrentUser, "Software\Classes\CLSID\$Clsid"), @([Microsoft.Win32.Registry]::CurrentUser, "Software\Classes\WOW6432Node\CLSID\$Clsid"),
            @([Microsoft.Win32.Registry]::LocalMachine, "SOFTWARE\Classes\CLSID\$Clsid"), @([Microsoft.Win32.Registry]::LocalMachine, "SOFTWARE\Classes\WOW6432Node\CLSID\$Clsid"))) {
        $k = Get-RegSub $r[0] $r[1]
        if (-not $k) { continue }
        $any = $true
        $f = Get-ComServerFile $k
        $name = $k.Name; $k.Close()
        if ($f -and (Test-DeadFile $f)) { $dead += $name; $file = $f } else { return $null }   # 有一份還能用就算沒問題
    }
    if ($any) { return @{ Why = "元件檔已經不在：$file"; DeadKeys = $dead } }
    # Store App 用另一種方式登記元件
    $pk = Get-RegSub ([Microsoft.Win32.Registry]::ClassesRoot) "PackagedCom\ClassIndex\$Clsid"
    if ($pk) { $pk.Close(); return $null }
    @{ Why = '對應的元件已經不在（程式已經移除）'; DeadKeys = @() }
}
# Windows Installer 把產品代碼存成「打亂順序」的 32 碼，這裡轉回 {xxxxxxxx-xxxx-…} 格式
function ConvertFrom-PackedGuid([string]$P) {
    if ($P -notmatch '^[0-9A-Fa-f]{32}$') { return $null }
    $r = { param($s) -join ($s.ToCharArray()[($s.Length - 1)..0]) }
    $pair = { param($s) -join (0..($s.Length / 2 - 1) | ForEach-Object { $s[2 * $_ + 1]; $s[2 * $_] }) }
    '{' + (& $r $P.Substring(0, 8)) + '-' + (& $r $P.Substring(8, 4)) + '-' + (& $r $P.Substring(12, 4)) + '-' +
    (& $pair $P.Substring(16, 4)) + '-' + (& $pair $P.Substring(20, 12)) + '}'
}
# 目前裝著的 Windows Installer 產品，和還有人用的安裝檔（讀不到時回傳 $null，呼叫的人就整段跳過）
function Get-InstallerUsage {
    $codes = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $packages = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $bundles = New-Object System.Collections.Generic.List[string]
    foreach ($root in $script:UninstallRoots) {
        foreach ($k in (Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
            if ($k.PSChildName -match '^\{[0-9A-Fa-f-]{36}\}$') { [void]$codes.Add($k.PSChildName) }
            $b = "$($k.GetValue('BundleCachePath'))"
            if ($b) { $bundles.Add($b) }
        }
    }
    $ud = Get-RegSub ([Microsoft.Win32.Registry]::LocalMachine) 'SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\UserData'
    if (-not $ud) { return $null }
    try {
        foreach ($sid in $ud.GetSubKeyNames()) {
            $pr = Get-RegSub $ud "$sid\Products"
            if ($pr) {
                foreach ($pc in $pr.GetSubKeyNames()) {
                    $g = ConvertFrom-PackedGuid $pc
                    if ($g) { [void]$codes.Add($g) }
                    $ip = Get-RegSub $pr "$pc\InstallProperties"
                    if ($ip) { $lp = "$($ip.GetValue('LocalPackage'))"; if ($lp) { [void]$packages.Add($lp) }; $ip.Close() }
                }
                $pr.Close()
            }
            $pa = Get-RegSub $ud "$sid\Patches"
            if ($pa) {
                foreach ($pc in $pa.GetSubKeyNames()) {
                    $k = Get-RegSub $pa $pc
                    if ($k) { $lp = "$($k.GetValue('LocalPackage'))"; if ($lp) { [void]$packages.Add($lp) }; $k.Close() }
                }
                $pa.Close()
            }
        }
    } finally { $ud.Close() }
    # 另外兩個登記產品的地方（電腦層級、每個使用者自己的）
    foreach ($pair in @(@([Microsoft.Win32.Registry]::LocalMachine, 'SOFTWARE\Classes\Installer\Products'), @([Microsoft.Win32.Registry]::CurrentUser, 'Software\Microsoft\Installer\Products'))) {
        $k = Get-RegSub $pair[0] $pair[1]
        if ($k) { foreach ($pc in $k.GetSubKeyNames()) { $g = ConvertFrom-PackedGuid $pc; if ($g) { [void]$codes.Add($g) } }; $k.Close() }
    }
    if ($packages.Count -lt 1 -or $codes.Count -lt 1) { return $null }   # 什麼都讀不到：不可能，代表權限不夠
    @{ Codes = $codes; Packages = $packages; Bundles = $bundles }
}

# 一個 ProgID（或 Applications\xxx.exe）的「開啟」指令是不是全都指向已經不在的程式
#   回傳 'missing'（根本沒有這個 ProgID）、'dead'（指向的程式都不在了，$script:DeadExe 是其中一個）或 'ok'
function Get-ProgIdState([string]$Prog, $ClassRoots, $Names) {
    if ($Names -and -not $Names.Contains($Prog)) { return 'missing' }
    $exes = 0
    foreach ($cr in $ClassRoots) {
        $sh = Get-RegSub $cr[0] "$($cr[1])\$Prog\shell"
        if (-not $sh) { continue }
        try {
            foreach ($vn in $sh.GetSubKeyNames()) {
                $v = Get-RegSub $sh $vn
                if (-not $v) { continue }
                $ech = "$($v.GetValue('ExplorerCommandHandler'))"
                $c = Get-RegSub $v 'command'
                $v.Close()
                if ($ech) { if ($c) { $c.Close() }; return 'ok' }
                if (-not $c) { continue }
                $cmd = "$($c.GetValue(''))"; $de = "$($c.GetValue('DelegateExecute'))"; $c.Close()
                if ($de) { return 'ok' }
                if (-not $cmd) { continue }
                $exe = Get-ExePathFromCommand $cmd
                if (-not $exe -or (Test-SystemFile $exe) -or -not (Test-MissingPath $exe)) { return 'ok' }
                $script:DeadExe = $exe; $exes++
            }
        } finally { $sh.Close() }
    }
    if ($exes) { 'dead' } else { 'ok' }
}
# 資料夾裡有幾個檔案、最近一次被寫入是什麼時候（最多看 3000 項，避免太慢）
function Get-FolderActivity([string]$Path, [int]$Max = 3000) {
    $latest = [IO.Directory]::GetLastWriteTime($Path); $files = 0; $n = 0
    $stack = New-Object System.Collections.Stack
    $stack.Push($Path)
    while ($stack.Count -and $n -lt $Max) {
        $d = $stack.Pop()
        try {
            foreach ($e in [IO.Directory]::EnumerateFileSystemEntries($d)) {
                $n++
                if ($n -ge $Max) { break }
                $a = [IO.File]::GetAttributes($e)
                if ($a -band [IO.FileAttributes]::Directory) { if (-not ($a -band [IO.FileAttributes]::ReparsePoint)) { $stack.Push($e) } }
                else {
                    $files++
                    $t = [IO.File]::GetLastWriteTime($e)
                    if ($files -eq 1 -or $t -gt $latest) { $latest = $t }   # 只看檔案（資料夾的時間在刪東西時也會變）
                }
            }
        } catch { }
    }
    [pscustomobject]@{ Files = $files; Latest = $latest; Truncated = ($n -ge $Max) }
}
# 資料夾裡有沒有程式檔（.exe / .dll / .sys）
function Test-HasBinaries([string]$Path, [int]$Max = 6000) {
    $n = 0
    $stack = New-Object System.Collections.Stack
    $stack.Push($Path)
    while ($stack.Count -and $n -lt $Max) {
        $d = $stack.Pop()
        try {
            foreach ($e in [IO.Directory]::EnumerateFileSystemEntries($d)) {
                $n++
                if ($e -match '(?i)\.(exe|dll|sys)$') { return $true }
                $a = [IO.File]::GetAttributes($e)
                if (($a -band [IO.FileAttributes]::Directory) -and -not ($a -band [IO.FileAttributes]::ReparsePoint)) { $stack.Push($e) }
            }
        } catch { }
    }
    $n -ge $Max   # 太大看不完的當作有
}
# Steam 遊戲庫（steamapps 資料夾）
function Get-SteamLibraries {
    $sp = $null
    try { $sp = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction Stop).SteamPath } catch { }
    if (-not $sp) { try { $sp = (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam' -ErrorAction Stop).InstallPath } catch { } }
    if (-not $sp) { return @() }
    $libs = @($sp -replace '/', '\')
    $vdf = Join-Path $libs[0] 'steamapps\libraryfolders.vdf'
    if ([IO.File]::Exists($vdf)) {
        foreach ($m in [regex]::Matches([IO.File]::ReadAllText($vdf), '"path"\s+"([^"]+)"')) { $libs += ($m.Groups[1].Value -replace '\\\\', '\') }
    }
    @($libs | ForEach-Object { Join-Path $_ 'steamapps' } | Where-Object { [IO.Directory]::Exists($_) } | Sort-Object -Unique)
}
# Microsoft Store App：已安裝的套件家族名稱（Packages 資料夾就是用這個命名）
function Get-AppxFamilies {
    $set = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $names = New-Object System.Collections.Generic.List[string]
    $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\Repository\Packages')
    if ($k) {
        foreach ($full in $k.GetSubKeyNames()) {
            $p = $full -split '_'
            if ($p.Count -ge 5) { [void]$set.Add("$($p[0])_$($p[-1])"); $names.Add($p[0]) }
            $s = $k.OpenSubKey($full)
            if ($s) { $dn = "$($s.GetValue('DisplayName'))"; if ($dn -and $dn -notmatch '^@|ms-resource') { $names.Add($dn) }; $s.Close() }
        }
        $k.Close()
    }
    [pscustomobject]@{ Families = $set; Names = $names }
}

# 「還有主人」的名稱：已安裝的程式、遊戲、Store App、執行中的程式、服務…
function Get-OwnerIndex {
    $prod = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $pub = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $deadKeys = New-Object System.Collections.Generic.List[object]
    $user = ConvertTo-NameToken $env:USERNAME
    $win = $env:windir.ToLower()
    function Add-Tok($Set, [string]$Text) {
        $t = ConvertTo-NameToken $Text
        if ($t.Length -ge 3 -and $t -ne $user) { [void]$Set.Add($t) }
    }
    function Add-Name([string]$Name) {
        if (-not $Name) { return }
        Add-Tok $prod $Name
        Add-Tok $prod (Get-BaseName $Name)
        foreach ($w in ($Name -split '[\s\-_\.:\(\)\[\]]+')) { if ($w.Length -ge 5 -and $script:BlockedWords -notcontains $w.ToLower()) { Add-Tok $prod $w } }
    }
    # 公司名稱：完整名稱、去掉 Inc. / Pte. Ltd. / Technology 之類的字尾、第一個字（例如 ZULER TECHNOLOGY PTE. LTD. → zuler）
    function Add-Company([string]$Name) {
        if (-not $Name -or $Name -match '(?i)^microsoft') { return }
        Add-Tok $pub $Name
        $core = $Name
        for ($i = 0; $i -lt 4; $i++) {
            $core = ($core -replace '(?i)[,\.\s]+(inc|ltd|llc|pte|plc|corp|corporation|co|company|gmbh|ag|bv|kk|s\.?a|limited|software|games|studios?|entertainment|interactive|technology|technologies|tech|labs?|group|holdings)\.?\s*$', '').Trim()
        }
        Add-Tok $pub $core
        $first = ($core -split '[\s,\.\-]+')[0]
        if ($first.Length -ge 5 -and $script:BlockedWords -notcontains $first.ToLower() -and -not $script:OrphanSkip.Contains((ConvertTo-NameToken $first))) { Add-Tok $pub $first }
    }
    function Add-PathToks([string]$Path) {
        if (-not $Path -or $Path.ToLower().StartsWith($win)) { return }
        foreach ($seg in @($Path.TrimEnd('\') -split '\\' | Select-Object -Skip 1)) { Add-Tok $prod $seg }
    }

    # 1. Windows 的程式清單（程式本體已經不在的紀錄不算，另外列成「過期紀錄」）
    foreach ($pair in @(@([Microsoft.Win32.Registry]::LocalMachine, 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'),
            @([Microsoft.Win32.Registry]::LocalMachine, 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'),
            @([Microsoft.Win32.Registry]::CurrentUser, 'Software\Microsoft\Windows\CurrentVersion\Uninstall'))) {
        $k = $null
        try { $k = $pair[0].OpenSubKey($pair[1]) } catch { }
        if (-not $k) { continue }
        foreach ($n in $k.GetSubKeyNames()) {
            $s = $null
            try { $s = $k.OpenSubKey($n) } catch { }
            if (-not $s) { continue }
            $dn = "$($s.GetValue('DisplayName'))".Trim()
            $loc = "$($s.GetValue('InstallLocation'))".Trim('"', ' ')
            $uexe = Get-ExePathFromCommand "$($s.GetValue('UninstallString'))"
            $icon = Get-ExePathFromCommand (("$($s.GetValue('DisplayIcon'))" -split ',')[0])
            $sys = [bool]$s.GetValue('SystemComponent')
            $p = "$($s.GetValue('Publisher'))"
            $s.Close()
            $dead = $dn -and -not $sys -and (
                (($loc -and (Test-MissingPath $loc)) -or ($uexe -and $uexe -notmatch '(?i)msiexec|rundll32' -and (Test-MissingPath $uexe))) -and
                -not ($icon -and -not (Test-MissingPath $icon) -and -not $icon.ToLower().StartsWith($win)))
            if ($dead) {
                $deadKeys.Add([pscustomobject]@{ Key = "$($pair[0].Name)\$($pair[1])\$n"; Name = $dn })
                continue
            }
            Add-Name $dn
            if ($n -notmatch '^\{?[0-9A-Fa-f\-]{30,}\}?$') { Add-Tok $prod $n }
            Add-Company $p
            Add-PathToks $loc
            if ($uexe) { Add-PathToks (Split-Path $uexe) }
            if ($icon) { Add-PathToks (Split-Path $icon) }
        }
        $k.Close()
    }
    # 2. Epic 遊戲
    foreach ($f in [IO.Directory]::GetFiles($script:EpicManifestDir, '*.item')) {
        try {
            $j = [IO.File]::ReadAllText($f, [Text.Encoding]::UTF8) | ConvertFrom-Json
            if ($j.InstallLocation -and [IO.Directory]::Exists("$($j.InstallLocation)")) { Add-Name "$($j.DisplayName)"; Add-Tok $prod "$($j.AppName)"; Add-PathToks "$($j.InstallLocation)" }
        } catch { }
    }
    # 3. Steam 遊戲
    foreach ($lib in (Get-SteamLibraries)) {
        foreach ($acf in [IO.Directory]::GetFiles($lib, 'appmanifest_*.acf')) {
            $t = [IO.File]::ReadAllText($acf)
            if ($t -match '"name"\s+"([^"]+)"') { Add-Name $matches[1] }
            if ($t -match '"installdir"\s+"([^"]+)"') { Add-Tok $prod $matches[1] }
        }
    }
    # 4. Store App
    $appx = Get-AppxFamilies
    foreach ($n in $appx.Names) { Add-Name $n; foreach ($part in ($n -split '\.')) { if ($part.Length -ge 5) { Add-Tok $prod $part } } }
    # 5. 正在執行的程式、服務
    # 程式檔裡寫的公司和產品名稱（例如 MathType.exe 的公司是 Design Science）
    function Add-FileInfo([string]$Exe) {
        try {
            $vi = [Diagnostics.FileVersionInfo]::GetVersionInfo($Exe)
            Add-Company $vi.CompanyName
            if ($vi.ProductName -and $vi.ProductName -notmatch '(?i)^microsoft') { Add-Name $vi.ProductName }
        } catch { }
    }
    foreach ($p in [Diagnostics.Process]::GetProcesses()) {
        Add-Tok $prod $p.ProcessName
        try { if ($p.MainModule) { $f = $p.MainModule.FileName; if (-not $f.ToLower().StartsWith($win)) { Add-PathToks (Split-Path $f); Add-FileInfo $f } } } catch { }
    }
    foreach ($s in (Get-CimInstance Win32_Service -ErrorAction SilentlyContinue)) {
        Add-Tok $prod $s.Name   # 連 Windows 自己的服務名稱也算（例如 Whesvc）
        $exe = Get-ExePathFromCommand "$($s.PathName)"
        if ($exe -and -not (Test-MissingPath $exe) -and -not $exe.ToLower().StartsWith($win)) { Add-Name "$($s.DisplayName)"; Add-Tok $prod $s.Name; Add-PathToks (Split-Path $exe) }
    }
    # 6. Program Files 裡有程式檔的資料夾（免安裝版的程式也算）
    $emptyProg = New-Object System.Collections.Generic.List[string]
    $prodDirs = New-Object System.Collections.Generic.List[string]
    foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, "$env:LOCALAPPDATA\Programs") | Where-Object { $_ } | Sort-Object -Unique) {
        if (-not [IO.Directory]::Exists($root)) { continue }
        foreach ($d in [IO.Directory]::GetDirectories($root)) {
            if ([IO.File]::GetAttributes($d) -band [IO.FileAttributes]::ReparsePoint) { continue }
            if (Test-HasBinaries $d) {
                Add-Tok $prod (Split-Path $d -Leaf)
                $exes = New-Object System.Collections.Generic.List[string]
                try { foreach ($x in [IO.Directory]::GetFiles($d, '*.exe')) { if ($exes.Count -lt 3) { $exes.Add($x) } } } catch { }
                try {
                    foreach ($c in [IO.Directory]::GetDirectories($d)) {
                        Add-Tok $prod (Split-Path $c -Leaf)
                        if ($exes.Count -lt 3) { try { foreach ($x in [IO.Directory]::GetFiles($c, '*.exe')) { if ($exes.Count -lt 3) { $exes.Add($x) } } } catch { } }
                    }
                } catch { }
                foreach ($x in $exes) { Add-FileInfo $x }
                $prodDirs.Add($d)
            } else { $emptyProg.Add($d) }
        }
    }
    $all = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $all.UnionWith($prod); $all.UnionWith($pub)
    $long = @($all | Where-Object { $_.Length -ge 5 } | Sort-Object Length -Descending | ForEach-Object { [regex]::Escape($_) })
    $rx = $null
    if ($long.Count) { $rx = New-Object regex (($long -join '|'), [Text.RegularExpressions.RegexOptions]::CultureInvariant) }
    [pscustomobject]@{
        Prod = $prod; Pub = $pub; All = $all; Joined = ('|' + (@($all) -join '|') + '|'); Rx = $rx
        DeadKeys = $deadKeys; NoBinaryDirs = $emptyProg; ProgDirs = @($prodDirs | ForEach-Object { "$_\" }); Appx = $appx
    }
}

# 這個名稱有沒有主人？（不確定時一律當作有，寧可漏抓也不誤刪）
function Test-Owned($Index, [string]$Name) {
    $t = ConvertTo-NameToken $Name
    if ($t.Length -lt 4) { return $true }
    if (Test-SkipName $Name) { return $true }
    if ($t -match '^[0-9a-f]{8,}$' -or $Name -match '^\{?[0-9A-Fa-f]{8}-') { return $true }   # 亂碼名稱看不出是誰的
    if ($Index.All.Contains($t)) { return $true }
    # 開頭就是某個程式的名稱（例如 LINE → LINE Corporation、LineCall）
    for ($l = 4; $l -lt $t.Length; $l++) { if ($Index.All.Contains($t.Substring(0, $l))) { return $true } }
    if ($t.Length -ge 5 -and $Index.Joined.Contains($t)) { return $true }
    if ($Index.Rx -and $Index.Rx.IsMatch($t)) { return $true }
    $false
}
# 系統、驅動程式、共用元件的名稱（開頭符合也算，例如 AsusProArt、AMDLOG）
function Test-SkipName([string]$Name) {
    $t = ConvertTo-NameToken $Name
    if ($script:OrphanSkip.Contains($t) -or $script:BlockedWords -contains $Name.ToLower()) { return $true }
    for ($l = 3; $l -lt $t.Length; $l++) { if ($script:OrphanSkip.Contains($t.Substring(0, $l))) { return $true } }
    $false
}
# 名稱只是「公司名稱」（例如 Ubisoft），底下要一個一個產品分開看（系統和驅動程式的不看）
function Test-PublisherOnly($Index, [string]$Name) {
    if (Test-SkipName $Name) { return $false }
    $t = ConvertTo-NameToken $Name
    $Index.Pub.Contains($t) -and -not $Index.Prod.Contains($t)
}
# 登錄檔裡有沒有指向「還在的程式」（例如 MathType 的設定指向 Program Files 裡的 MathType.exe）
function Test-KeyPointsToProgram($Key, [string[]]$ProgDirs) {
    $n = 0
    $stack = New-Object System.Collections.Stack
    $stack.Push(@($Key, 0))
    while ($stack.Count -and $n -lt 400) {
        $e = $stack.Pop(); $k = $e[0]
        foreach ($vn in $k.GetValueNames()) {
            $n++
            $v = $k.GetValue($vn)
            if ($v -isnot [string] -or $v -notmatch '[a-zA-Z]:\\') { continue }
            $raw = [Environment]::ExpandEnvironmentVariables($v.Trim().Trim('"'))
            # 整個值就是一個存在的資料夾（路徑裡有空白，例如 C:\Program Files\DeskIn\drivers）
            if ($raw -match '^[a-zA-Z]:\\' -and [IO.Directory]::Exists($raw) -and -not $raw.ToLower().StartsWith($env:windir.ToLower())) {
                $rl = $raw.TrimEnd('\').ToLower() + '\'
                if (@($ProgDirs | Where-Object { $rl.StartsWith($_.ToLower()) }).Count -or (Test-HasBinaries $raw 2000)) { return $true }
            }
            $p = Get-ExePathFromCommand $v
            if (-not $p -and $v -match '([a-zA-Z]:\\[^"*?<>|]+)') { $p = $matches[1].Trim() }
            if (-not $p) { continue }
            $pl = $p.ToLower()
            if ($pl.StartsWith($env:windir.ToLower())) { continue }
            if (($pl -match '\.(exe|dll)$' -and [IO.File]::Exists($p)) -or (@($ProgDirs | Where-Object { $pl.StartsWith($_.ToLower()) }).Count -and (-not (Test-MissingPath $p)))) { return $true }
        }
        if ($e[1] -lt 2) {
            foreach ($cn in $k.GetSubKeyNames()) { try { $c = $k.OpenSubKey($cn); if ($c) { $stack.Push(@($c, $e[1] + 1)) } } catch { } }
        }
    }
    $false
}

function Find-OrphanLeftovers {
    $found = New-Object System.Collections.Generic.List[object]
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $recent = (Get-Date).AddDays(-3)
    # 最近被移除的程式（背景小幫手記下來的）：它們的殘留就算剛寫入過也直接勾
    $goneNames = @()
    foreach ($a in (Get-LeftoverAlerts)) { foreach ($k in @((Get-KeywordList "$($a.Keywords)").Keywords)) { $t = ConvertTo-NameToken $k; if ($t.Length -ge 4) { $goneNames += $t } } }
    function Get-GoneName([string]$Path) {
        $t = ConvertTo-NameToken (Split-Path $Path -Leaf)
        foreach ($g in $goneNames) { if ($t -eq $g -or $t.Contains($g) -or $g.Contains($t)) { return $g } }
        $null
    }
    function Add-Found($Type, $Kind, $Target, $Note, $Key, $Name, [bool]$Sel = $true) {
        $it = New-Object Cleaner.Item -Property @{
            Type = $Type; Kind = $Kind; Target = "$Target"; Note = "$Note"; Key = "$Key"; Name = "$Name"; Selected = $Sel
        }
        if ($seen.Add((Get-ItemId $it))) { $found.Add($it) }
    }
    # 孤立資料夾：最近 7 天還有東西寫入的，代表可能還有程式在用，預設不勾
    function Add-OrphanDir([string]$Path, [string]$Why) {
        if (-not (Test-SafePath $Path)) { return }
        if ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint) { return }
        $a = Get-FolderActivity $Path
        if ($a.Files -eq 0 -and -not $a.Truncated) { Add-Found '空資料夾' 'Folder' $Path '裡面沒有任何檔案' '' ''; return }
        $when = $a.Latest.ToString('yyyy-MM-dd')
        if (Get-GoneName $Path) { Add-Found '孤立資料夾' 'Folder' $Path "最近解除安裝的程式留下的・最後使用 $when" '' ''; return }
        # 只靠名稱推測的，一律不預設勾選，讓使用者確認
        if ($a.Latest -gt $recent) { Add-Found '孤立資料夾' 'Folder' $Path "需要你確認：$Why・$when 還有寫入，可能還有程式在用" '' '' $false }
        else { Add-Found '孤立資料夾' 'Folder' $Path "需要你確認：$Why・最後使用 $when" '' '' $false }
    }
    function Add-OrphanKey($Key, [string]$Why) {
        if (-not (Test-SafeRegKey $Key.Name)) { return }
        if (Test-KeyPointsToProgram $Key $idx.ProgDirs) { return }   # 設定裡指向還在的程式 → 有主人
        $latest = [Cleaner.RegTime]::LastWrite($Key)
        try { foreach ($c in $Key.GetSubKeyNames()) { $s = $Key.OpenSubKey($c); if ($s) { $t = [Cleaner.RegTime]::LastWrite($s); if ($t -gt $latest) { $latest = $t }; $s.Close() } } } catch { }
        $when = ''
        if ($latest -gt [datetime]::MinValue) { $when = $latest.ToString('yyyy-MM-dd') }
        if (Get-GoneName $Key.Name) { Add-Found '孤立登錄檔' 'Registry' $Key.Name '最近解除安裝的程式留下的' $Key.Name ''; return }
        if ($latest -gt $recent) { Add-Found '孤立登錄檔' 'Registry' $Key.Name "需要你確認：$Why・$when 還有寫入，可能還有程式在用" $Key.Name '' $false }
        else { $w = "需要你確認：$Why"; if ($when) { $w += "・最後使用 $when" }; Add-Found '孤立登錄檔' 'Registry' $Key.Name $w $Key.Name '' $false }
    }

    $idx = Get-OwnerIndex
    $why = '找不到對應的已安裝程式'

    # 1. 過期的解除安裝紀錄（程式本體已經不在）
    foreach ($d in $idx.DeadKeys) { Add-Found '過期的安裝紀錄' 'Registry' $d.Key "「$($d.Name)」已經不在了，只剩紀錄" $d.Key '' }

    # 2. 孤立資料夾：AppData、ProgramData
    foreach ($root in @($env:APPDATA, $env:LOCALAPPDATA, "$env:USERPROFILE\AppData\LocalLow", $env:ProgramData)) {
        if (-not $root -or -not [IO.Directory]::Exists($root)) { continue }
        foreach ($d in [IO.Directory]::GetDirectories($root)) {
            $leaf = Split-Path $d -Leaf
            if ($leaf.StartsWith('.')) { continue }
            if (-not (Test-Owned $idx $leaf)) { Add-OrphanDir $d $why; continue }
            if (Test-PublisherOnly $idx $leaf) {
                try { foreach ($c in [IO.Directory]::GetDirectories($d)) { $cl = Split-Path $c -Leaf; if (-not (Test-Owned $idx $cl)) { Add-OrphanDir $c "$why（$leaf 底下）" } } } catch { }
            }
        }
    }
    # 3. Program Files 裡已經沒有任何程式檔的資料夾
    foreach ($d in $idx.NoBinaryDirs) {
        if (-not (Test-Owned $idx (Split-Path $d -Leaf))) { Add-OrphanDir $d '裡面已經沒有程式，只剩設定或紀錄' }
    }
    # 4. Steam 遊戲資料夾，但 Steam 已經沒有這款遊戲
    foreach ($lib in (Get-SteamLibraries)) {
        $dirs = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach ($acf in [IO.Directory]::GetFiles($lib, 'appmanifest_*.acf')) { if ([IO.File]::ReadAllText($acf) -match '"installdir"\s+"([^"]+)"') { [void]$dirs.Add($matches[1]) } }
        $common = Join-Path $lib 'common'
        if ([IO.Directory]::Exists($common)) {
            foreach ($d in [IO.Directory]::GetDirectories($common)) {
                if (-not $dirs.Contains((Split-Path $d -Leaf)) -and -not (Test-SkipName (Split-Path $d -Leaf))) { Add-Found 'Steam 遊戲殘留' 'Folder' $d 'Steam 已經沒有這款遊戲，只剩資料夾' '' '' }
            }
        }
    }
    # 5. Epic 遊戲資料夾，但 Epic 已經沒有這款遊戲；以及過期的 Epic 安裝紀錄
    $epicLocs = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($f in [IO.Directory]::GetFiles($script:EpicManifestDir, '*.item')) {
        try {
            $j = [IO.File]::ReadAllText($f, [Text.Encoding]::UTF8) | ConvertFrom-Json
            $loc = "$($j.InstallLocation)".TrimEnd('\')
            if ($loc) { [void]$epicLocs.Add($loc) }
            if ($loc -and (Test-MissingPath $loc)) { Add-Found 'Epic 安裝紀錄' 'File' $f "「$($j.DisplayName)」的過期紀錄（遊戲已經不在）" '' '' }
        } catch { }
    }
    foreach ($eg in @("$env:ProgramFiles\Epic Games", "${env:ProgramFiles(x86)}\Epic Games")) {
        if (-not [IO.Directory]::Exists($eg)) { continue }
        foreach ($d in [IO.Directory]::GetDirectories($eg)) {
            $leaf = Split-Path $d -Leaf
            if ($leaf -in 'Launcher', 'DirectXRedist', 'Epic Online Services' -or $epicLocs.Contains($d)) { continue }
            Add-Found 'Epic 遊戲殘留' 'Folder' $d 'Epic 已經沒有這款遊戲，只剩資料夾' '' '' $false
        }
    }
    # 6. Store App 移除後留下的資料（Packages 資料夾）
    $pk = Join-Path $env:LOCALAPPDATA 'Packages'
    if ($idx.Appx.Families.Count -gt 20 -and [IO.Directory]::Exists($pk)) {
        foreach ($d in [IO.Directory]::GetDirectories($pk)) {
            $leaf = Split-Path $d -Leaf
            # 只看真的 Store App 資料夾（名稱_13 碼發行者代號）；瀏覽器沙箱、系統的不看
            if ($leaf -notmatch '^[^_]+_[a-z0-9]{13}$') { continue }
            if ($leaf -match '^(Microsoft|MicrosoftWindows|Windows|MicrosoftCorporationII)[\.\-]' -or $leaf -match '^[0-9a-fA-F]{8}-') { continue }
            if (-not $idx.Appx.Families.Contains($leaf)) { Add-Found 'Store App 殘留' 'Folder' $d 'Store App 已經移除，只剩它的資料' '' '' }
        }
    }

    # 7. 孤立登錄檔：HKCU\Software、HKLM\SOFTWARE
    foreach ($pair in @(@([Microsoft.Win32.Registry]::CurrentUser, 'Software'), @([Microsoft.Win32.Registry]::LocalMachine, 'SOFTWARE'),
            @([Microsoft.Win32.Registry]::LocalMachine, 'SOFTWARE\WOW6432Node'))) {
        $k = $null
        try { $k = $pair[0].OpenSubKey($pair[1]) } catch { }
        if (-not $k) { continue }
        foreach ($n in $k.GetSubKeyNames()) {
            $s = $null
            try { $s = $k.OpenSubKey($n) } catch { }
            if (-not $s) { continue }
            if (-not (Test-Owned $idx $n)) { Add-OrphanKey $s $why }
            elseif (Test-PublisherOnly $idx $n) {
                foreach ($cn in $s.GetSubKeyNames()) {
                    if (Test-Owned $idx $cn) { continue }
                    $c = $null
                    try { $c = $s.OpenSubKey($cn) } catch { }
                    if ($c) { Add-OrphanKey $c "$why（$n 底下）"; $c.Close() }
                }
            }
            $s.Close()
        }
        $k.Close()
    }
    # 8. App Paths：指向不存在的程式
    foreach ($ap in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths') {
        foreach ($k in (Get-ChildItem -LiteralPath $ap -ErrorAction SilentlyContinue)) {
            $exe = Get-ExePathFromCommand "$($k.GetValue(''))"
            if ($exe -and (Test-MissingPath $exe)) { Add-Found '失效的登錄檔' 'Registry' $k.Name "指向不存在的 $exe" $k.Name '' }
        }
    }

    # 9. 開機啟動項：指向不存在的程式；以及已經沒有對應項目的「啟用/停用」紀錄
    $runMap = [ordered]@{
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run' = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32'
    }
    foreach ($rk in $runMap.Keys) {
        $names = @()
        foreach ($v in (Get-RegValues $rk)) {
            $names += $v.Name
            $exe = Get-ExePathFromCommand "$($v.Value)"
            if ($exe -and (Test-MissingPath $exe)) { Add-Found '失效的開機項' 'RunValue' $v.Name "指向不存在的 $exe" $rk $v.Name }
        }
        foreach ($v in (Get-RegValues $runMap[$rk])) {
            # Edge 每次開啟都會自己把這筆加回來，刪了也沒用
            if ($v.Name -like 'MicrosoftEdgeAutoLaunch_*') { continue }
            if ($names -notcontains $v.Name) { Add-Found '失效的開機項' 'RunValue' $v.Name '對應的開機項已經不存在，只剩紀錄' $runMap[$rk] $v.Name }
        }
    }
    foreach ($pair in @(@([Environment]::GetFolderPath('Startup'), 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'),
            @([Environment]::GetFolderPath('CommonStartup'), 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'))) {
        foreach ($v in (Get-RegValues $pair[1])) {
            if (-not (Test-Path -LiteralPath (Join-Path $pair[0] $v.Name))) { Add-Found '失效的開機項' 'RunValue' $v.Name '啟動資料夾裡已經沒有這個項目，只剩紀錄' $pair[1] $v.Name }
        }
    }

    # 10. 服務：程式檔已經不在
    foreach ($s in (Get-CimInstance Win32_Service -ErrorAction SilentlyContinue)) {
        $exe = Get-ExePathFromCommand "$($s.PathName)"
        if ($exe -and -not $exe.ToLower().StartsWith($env:windir.ToLower()) -and (Test-MissingPath $exe)) {
            Add-Found '失效的服務' 'Service' "$($s.DisplayName)（$($s.Name)）" "程式檔已經不在：$exe" '' $s.Name
        }
    }
    # 11. 排程工作：要執行的程式已經不在
    foreach ($t in (Get-ScheduledTask -ErrorAction SilentlyContinue)) {
        if ($t.TaskPath -like '\Microsoft\*') { continue }
        foreach ($a in @($t.Actions)) {
            $exe = Get-ExePathFromCommand "`"$($a.Execute)`""
            if ($exe -and (Test-MissingPath $exe)) { Add-Found '失效的排程' 'Task' "$($t.TaskPath)$($t.TaskName)" "要執行的程式已經不在：$exe" $t.TaskPath $t.TaskName; break }
        }
    }
    # 12. 捷徑：指向不存在的程式；開始功能表裡的空資料夾
    $shell = $null
    try { $shell = New-Object -ComObject WScript.Shell } catch { }
    foreach ($root in @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('CommonDesktopDirectory'),
            [Environment]::GetFolderPath('StartMenu'), [Environment]::GetFolderPath('CommonStartMenu')) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }) {
        foreach ($f in (Get-ChildItem -LiteralPath $root -Recurse -Force -File -Filter *.lnk -ErrorAction SilentlyContinue)) {
            if (-not $shell) { break }
            $tgt = ''
            try { $tgt = "$($shell.CreateShortcut($f.FullName).TargetPath)" } catch { }
            if ($tgt -match '^[a-zA-Z]:\\' -and (Test-MissingPath $tgt) -and (Test-SafePath $f.FullName)) { Add-Found '失效的捷徑' 'File' $f.FullName "指向不存在的 $tgt" '' '' }
        }
    }
    foreach ($root in @([Environment]::GetFolderPath('Programs'), [Environment]::GetFolderPath('CommonPrograms')) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }) {
        foreach ($d in (Get-ChildItem -LiteralPath $root -Directory -Recurse -Force -ErrorAction SilentlyContinue)) {
            if ($d.Name -in 'Startup', 'Administrative Tools', 'Windows Tools', 'Accessibility', 'Accessories', 'System Tools', 'Maintenance') { continue }
            if (-not (Get-ChildItem -LiteralPath $d.FullName -Recurse -Force -File -ErrorAction SilentlyContinue | Select-Object -First 1) -and (Test-SafePath $d.FullName)) {
                Add-Found '空資料夾' 'Folder' $d.FullName '開始功能表裡的空資料夾' '' ''
            }
        }
    }
    # 13. 防火牆規則：允許的程式已經不在
    foreach ($af in (Get-NetFirewallApplicationFilter -All -ErrorAction SilentlyContinue)) {
        $exe = [Environment]::ExpandEnvironmentVariables("$($af.Program)")
        if ($exe -notmatch '^[a-zA-Z]:\\' -or -not (Test-MissingPath $exe)) { continue }
        foreach ($r in @($af | Get-NetFirewallRule -ErrorAction SilentlyContinue)) {
            Add-Found '失效的防火牆規則' 'Firewall' "$($r.DisplayName)" "允許的程式已經不在：$exe" '' $r.Name
        }
    }

    $classRoots = @(@([Microsoft.Win32.Registry]::CurrentUser, 'Software\Classes'), @([Microsoft.Win32.Registry]::LocalMachine, 'SOFTWARE\Classes'))
    $guidRx = '^\{[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\}$'
    $comCache = @{}
    function Get-ComProblemCached([string]$G) { if (-not $comCache.ContainsKey($G)) { $comCache[$G] = Get-ComProblem $G }; $comCache[$G] }

    # 14. 右鍵選單：外掛的元件已經不在，或選項要執行的程式已經不在
    $menuBases = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($b in '*', 'AllFilesystemObjects', 'Directory', 'Directory\Background', 'Folder', 'Drive', 'DesktopBackground', 'LibraryFolder\background') { [void]$menuBases.Add($b) }
    foreach ($cr in $classRoots) {
        $sfa = Get-RegSub $cr[0] "$($cr[1])\SystemFileAssociations"   # 某些檔案類型專用的選單
        if ($sfa) { foreach ($n in $sfa.GetSubKeyNames()) { [void]$menuBases.Add("SystemFileAssociations\$n") }; $sfa.Close() }
    }
    foreach ($cr in $classRoots) {
        foreach ($mb in $menuBases) {
            foreach ($hk in 'ContextMenuHandlers', 'DragDropHandlers') {
                $h = Get-RegSub $cr[0] "$($cr[1])\$mb\shellex\$hk"
                if (-not $h) { continue }
                foreach ($hn in $h.GetSubKeyNames()) {
                    $s = Get-RegSub $h $hn
                    if (-not $s) { continue }
                    $g = "$($s.GetValue(''))".Trim(); $s.Close()
                    if ($g -notmatch $guidRx) { $g = $hn }
                    if ($g -notmatch $guidRx) { continue }
                    $pr = Get-ComProblemCached $g
                    if (-not $pr) { continue }
                    $label = $hn; if ($label -match $guidRx) { $label = '未命名的外掛' }
                    Add-Found '右鍵選單殘留' 'Registry' "$($h.Name)\$hn" "右鍵選單的「$label」：$($pr.Why)" "$($h.Name)\$hn" ''
                    foreach ($dk in $pr.DeadKeys) { Add-Found '右鍵選單殘留' 'Registry' $dk "「$label」的元件登記：$($pr.Why)" $dk '' }
                }
                $h.Close()
            }
            $sh = Get-RegSub $cr[0] "$($cr[1])\$mb\shell"
            if (-not $sh) { continue }
            foreach ($vn in $sh.GetSubKeyNames()) {
                $v = Get-RegSub $sh $vn
                if (-not $v) { continue }
                $label = "$($v.GetValue('MUIVerb'))"
                if (-not $label -or $label.StartsWith('@')) { $label = "$($v.GetValue(''))" }
                if (-not $label -or $label.StartsWith('@')) { $label = $vn }
                $label = $label -replace '&', ''
                $ech = "$($v.GetValue('ExplorerCommandHandler'))".Trim()
                $c = Get-RegSub $v 'command'
                $vname = $v.Name; $v.Close()
                $cmd = ''; $de = ''
                if ($c) { $cmd = "$($c.GetValue(''))"; $de = "$($c.GetValue('DelegateExecute'))"; $c.Close() }
                $why = $null
                if ($ech -match $guidRx) { $p = Get-ComProblemCached $ech; if ($p) { $why = $p.Why } }
                elseif ($cmd -and -not $de) {
                    $exe = Get-ExePathFromCommand $cmd
                    if ($exe -and -not (Test-SystemFile $exe) -and (Test-MissingPath $exe)) { $why = "要執行的程式已經不在：$exe" }
                }
                if ($why) { Add-Found '右鍵選單殘留' 'Registry' $vname "右鍵選單的「$label」：$why" $vname '' }
            }
            $sh.Close()
        }
    }

    # 15. 檔案關聯：「開啟方式」、副檔名的預設程式、網址協定指向已經不在的程式
    $progNames = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $refs = New-Object System.Collections.Generic.List[object]
    $protocols = New-Object System.Collections.Generic.List[string]
    foreach ($cr in $classRoots) {
        $root = Get-RegSub $cr[0] $cr[1]
        if (-not $root) { continue }
        $hive = 'HKCU:\'; if ($cr[0] -eq [Microsoft.Win32.Registry]::LocalMachine) { $hive = 'HKLM:\' }
        foreach ($n in $root.GetSubKeyNames()) {
            $e = Get-RegSub $root $n
            if (-not $e) { continue }
            if ($n.StartsWith('.')) {
                $d = "$($e.GetValue(''))".Trim()
                if ($d) { $refs.Add(@{ Key = "$hive$($cr[1])\$n"; Name = ''; Prog = $d; Ext = $n; What = '預設開啟程式' }) }
                $ow = Get-RegSub $e 'OpenWithProgids'
                if ($ow) { foreach ($vn in $ow.GetValueNames()) { if ($vn) { $refs.Add(@{ Key = "$hive$($cr[1])\$n\OpenWithProgids"; Name = $vn; Prog = $vn; Ext = $n; What = '「開啟方式」清單' }) } }; $ow.Close() }
            } else {
                [void]$progNames.Add($n)
                if ($null -ne $e.GetValue('URL Protocol')) { $protocols.Add($n) }
            }
            $e.Close()
        }
        $root.Close()
    }
    # 每個使用者自己的「開啟方式」紀錄
    $fe = 'Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts'
    $fek = Get-RegSub ([Microsoft.Win32.Registry]::CurrentUser) $fe
    if ($fek) {
        foreach ($n in $fek.GetSubKeyNames()) {
            $ow = Get-RegSub $fek "$n\OpenWithProgids"
            if ($ow) { foreach ($vn in $ow.GetValueNames()) { if ($vn) { $refs.Add(@{ Key = "HKCU:\$fe\$n\OpenWithProgids"; Name = $vn; Prog = $vn; Ext = $n; What = '「開啟方式」清單' }) } }; $ow.Close() }
        }
        $fek.Close()
    }
    # 系統本身的類型、Windows 和 Store App 的 ProgID 不碰
    $progSkip = New-Object 'System.Collections.Generic.HashSet[string]' ([string[]]@('*', 'AllFilesystemObjects', 'Directory', 'Folder', 'Drive', 'DesktopBackground', 'Unknown',
            'exefile', 'lnkfile', 'batfile', 'cmdfile', 'comfile', 'scrfile', 'piffile', 'Applications', 'SystemFileAssociations', 'CLSID', 'Interface', 'TypeLib',
            'AppID', 'WOW6432Node', 'Local Settings', 'MIME', 'Network', 'Printers', 'http', 'https', 'ftp', 'mailto', 'file', 'InternetShortcut', 'LibraryFolder',
            'regfile', 'VBSFile', 'JSFile', 'txtfile', 'inffile', 'htmlfile', 'Msi.Package', 'Msi.Patch'), [StringComparer]::OrdinalIgnoreCase)
    $progState = @{}
    function Get-ProgStateCached([string]$P) {
        # 「CLSID\{…}」這種寫法是直接指向元件，不是 ProgID
        if ($progSkip.Contains($P) -or $P -match '\\' -or $P -match '^(\{|\.|AppX|ms-|Microsoft\.|Windows\.|MSEdge)') { return 'ok' }
        if (-not $progState.ContainsKey($P)) { $script:DeadExe = ''; $progState[$P] = @((Get-ProgIdState $P $classRoots $progNames), $script:DeadExe) }
        $progState[$P][0]
    }
    function Add-DeadProg([string]$P, [string]$Why) {
        foreach ($cr in $classRoots) {
            $k = Get-RegSub $cr[0] "$($cr[1])\$P"
            if ($k) { $nm = $k.Name; $k.Close(); if (Test-SafeRegKey $nm) { Add-Found '檔案關聯殘留' 'Registry' $nm $Why $nm '' } }
        }
    }
    # 副檔名指向的 ProgID
    foreach ($r in $refs) {
        $st = Get-ProgStateCached $r.Prog
        if ($st -eq 'ok') { continue }
        if ($st -eq 'dead') {
            $exe = $progState[$r.Prog][1]
            Add-DeadProg $r.Prog "「$($r.Prog)」要開啟的程式已經不在：$exe"
            $why = "$($r.Ext) 的$($r.What)指向已經移除的程式（$exe）"
        } else { $why = "$($r.Ext) 的$($r.What)指向不存在的「$($r.Prog)」" }
        $t = "$($r.Ext) → $($r.Prog)"
        Add-Found '檔案關聯殘留' 'RegValue' $t $why $r.Key $r.Name
    }
    # 網址協定（例如 zoommtg://）
    foreach ($p in $protocols) {
        if ((Get-ProgStateCached $p) -eq 'dead') { Add-DeadProg $p "網址協定「$($p):」要開啟的程式已經不在：$($progState[$p][1])" }
    }
    # 「開啟方式」裡登記的程式（Applications\xxx.exe）
    foreach ($cr in $classRoots) {
        $ak = Get-RegSub $cr[0] "$($cr[1])\Applications"
        if (-not $ak) { continue }
        foreach ($n in $ak.GetSubKeyNames()) {
            $script:DeadExe = ''
            if ((Get-ProgIdState "Applications\$n" @(, $cr) $null) -eq 'dead') {
                $nm = "$($ak.Name)\$n"
                Add-Found '檔案關聯殘留' 'Registry' $nm "「開啟方式」裡的 $n 已經不在：$($script:DeadExe)" $nm ''
            }
        }
        $ak.Close()
    }
    # 「開啟方式」顯示的程式名稱快取
    $mui = 'Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\MuiCache'
    $mk = Get-RegSub ([Microsoft.Win32.Registry]::CurrentUser) $mui
    if ($mk) {
        foreach ($vn in $mk.GetValueNames()) {
            $path = $vn -replace '\.(FriendlyAppName|ApplicationCompany)$', ''
            if ($path -notmatch '^[a-zA-Z]:\\' -or (Test-SystemFile $path) -or -not (Test-MissingPath $path)) { continue }
            Add-Found '檔案關聯殘留' 'RegValue' $vn "程式名稱的快取，程式已經不在：$path" "HKCU:\$mui" $vn
        }
        $mk.Close()
    }
    # 已登記的程式（「預設應用程式」清單），指向的設定已經不在
    foreach ($ra in @(@([Microsoft.Win32.Registry]::CurrentUser, 'Software\RegisteredApplications', 'HKCU:\'), @([Microsoft.Win32.Registry]::LocalMachine, 'SOFTWARE\RegisteredApplications', 'HKLM:\'),
            @([Microsoft.Win32.Registry]::LocalMachine, 'SOFTWARE\WOW6432Node\RegisteredApplications', 'HKLM:\'))) {
        $k = Get-RegSub $ra[0] $ra[1]
        if (-not $k) { continue }
        foreach ($vn in $k.GetValueNames()) {
            # Store App 的（AppX…）由 Windows 自己管理，舊版本留下的紀錄不碰
            if (-not $vn -or $vn -like 'AppX*') { continue }
            $cap = "$($k.GetValue($vn))".Trim('\')
            if (-not $cap -or $cap -match '^(HK|Registry)') { continue }
            $c = Get-RegSub $ra[0] $cap
            if ($c) { $c.Close(); continue }
            Add-Found '檔案關聯殘留' 'RegValue' $vn "「預設應用程式」清單裡的「$vn」，程式的設定已經不在" "$($ra[2])$($ra[1])" $vn
        }
        $k.Close()
    }

    # 16. Installer 快取：已經沒有程式在用的安裝檔、修補程式（Windows 解除安裝或更新後常常留著）
    $use = Get-InstallerUsage
    $msiDir = Join-Path $env:windir 'Installer'
    if ($use -and [IO.Directory]::Exists($msiDir)) {
        $msi = $null
        try { $msi = New-Object -ComObject WindowsInstaller.Installer } catch { }
        $dayAgo = (Get-Date).AddDays(-1)
        foreach ($f in (Get-ChildItem -LiteralPath $msiDir -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.msi', '.msp' })) {
            if ($use.Packages.Contains($f.FullName) -or $f.LastWriteTime -gt $dayAgo) { continue }   # 一天內的可能正在安裝
            $what = '安裝檔'; if ($f.Extension -eq '.msp') { $what = '更新檔' }
            $name = ''
            try { $si = $msi.SummaryInformation($f.FullName, 0); $name = "$($si.Property(3))".Trim() } catch { }
            $note = "沒有任何已安裝的程式在用這個$what"
            if ($name) { $note = "「$name」的$what，已經沒有程式在用（程式已移除或換成新版）" }
            Add-Found 'Installer 快取' 'File' $f.FullName $note '' ''
        }
        # 產品圖示資料夾（{產品代碼}）：產品已經不在
        foreach ($d in [IO.Directory]::GetDirectories($msiDir)) {
            $leaf = Split-Path $d -Leaf
            if ($leaf -match '^\{[0-9A-Fa-f-]{36}\}$' -and -not $use.Codes.Contains($leaf)) { Add-Found 'Installer 快取' 'Folder' $d '已移除程式的圖示' '' '' }
        }
        # Package Cache：安裝程式留著準備「修復」用的副本
        foreach ($pc in @("$env:ProgramData\Package Cache", "$env:LOCALAPPDATA\Package Cache")) {
            if (-not [IO.Directory]::Exists($pc)) { continue }
            foreach ($d in [IO.Directory]::GetDirectories($pc)) {
                $leaf = Split-Path $d -Leaf
                if ([IO.Directory]::GetLastWriteTime($d) -gt $dayAgo) { continue }
                if ($leaf -match '^(\{[0-9A-Fa-f-]{36}\})v') {
                    # {產品代碼}v版本：這個產品已經沒裝
                    if (-not $use.Codes.Contains($matches[1])) {
                        $f = [IO.Directory]::GetFiles($d, '*.msi') | Select-Object -First 1
                        $name = ''
                        if ($f) { try { $name = "$($msi.SummaryInformation($f, 0).Property(3))".Trim() } catch { } }
                        $note = '已經移除的程式留下的安裝副本'
                        if ($name) { $note = "「$name」已經移除（或換成新版），留下的安裝副本" }
                        Add-Found 'Installer 快取' 'Folder' $d $note '' ''
                    }
                } elseif ($leaf -match '^\{[0-9A-Fa-f-]{36}\}$') {
                    # {套件代碼}：沒有任何安裝紀錄指向它
                    $used = $use.Codes.Contains($leaf)
                    foreach ($b in $use.Bundles) { if ($b.StartsWith("$d\", [StringComparison]::OrdinalIgnoreCase)) { $used = $true; break } }
                    if (-not $used) { Add-Found 'Installer 快取' 'Folder' $d '已經移除的安裝程式留下的資料夾' '' '' }
                }
                # 其他（40 碼雜湊名稱）判斷不出是誰的，不碰
            }
        }
    }

    # 17. 失效的 COM 元件：登記的元件檔已經不在（程式移除、更新後留下的），連同它的名稱登記、執行設定、介面、型別庫
    #     同一個元件只要有一份登記還能用，就整個不動；一天內才寫入的（可能正在安裝）也不動
    $comRoots = @(
        @([Microsoft.Win32.Registry]::CurrentUser, 'Software\Classes'), @([Microsoft.Win32.Registry]::CurrentUser, 'Software\Classes\WOW6432Node'),
        @([Microsoft.Win32.Registry]::LocalMachine, 'SOFTWARE\Classes'), @([Microsoft.Win32.Registry]::LocalMachine, 'SOFTWARE\Classes\WOW6432Node'))
    $comDay = (Get-Date).AddDays(-$script:ComMinAgeDays)
    $clsAlive = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $clsDead = @{}   # CLSID → 失效的登記
    $appUse = @{}    # AppID → 還能用的元件數
    foreach ($r in $comRoots) {
        $base = Get-RegSub $r[0] "$($r[1])\CLSID"
        if (-not $base) { continue }
        foreach ($g in $base.GetSubKeyNames()) {
            if ($g -notmatch $guidRx) { continue }
            $k = Get-RegSub $base $g
            if (-not $k) { continue }
            try {
                $f = Get-ComServerFile $k
                $app = "$($k.GetValue('AppID'))".Trim()
                if (-not $f -or -not (Test-DeadFile $f) -or [Cleaner.RegTime]::LastWrite($k) -gt $comDay) {
                    [void]$clsAlive.Add($g)
                    if ($app) { $appUse[$app] = 1 + [int]$appUse[$app] }
                    continue
                }
                if (-not $clsDead.ContainsKey($g)) { $clsDead[$g] = @{ Keys = @(); Name = ''; File = $f; ProgIds = @(); AppId = '' } }
                $d = $clsDead[$g]
                $d.Keys += $k.Name
                $nm = "$($k.GetValue(''))".Trim()
                if ($nm -and -not $d.Name) { $d.Name = $nm }
                foreach ($pv in 'ProgID', 'VersionIndependentProgID') {
                    $s = Get-RegSub $k $pv
                    if ($s) { $v = "$($s.GetValue(''))".Trim(); $s.Close(); if ($v) { $d.ProgIds += $v } }
                }
                if ($app) { $d.AppId = $app }
            } finally { $k.Close() }
        }
        $base.Close()
    }
    foreach ($g in @($clsDead.Keys)) { if ($clsAlive.Contains($g)) { $clsDead.Remove($g) } }
    foreach ($g in $clsDead.Keys) {
        $d = $clsDead[$g]
        $label = $d.Name; if (-not $label) { $label = $g }
        foreach ($kn in $d.Keys) { Add-Found '失效的 COM 元件' 'Registry' $kn "「$label」的元件檔已經不在：$($d.File)" $kn '' }
        # 名稱登記（例如 Foo.Bar.1）：只刪指回這個元件、而且不兼做檔案類型的
        foreach ($p in @($d.ProgIds | Select-Object -Unique)) {
            if ($p -match '\\' -or $p.StartsWith('.')) { continue }
            foreach ($r in @($comRoots[0], $comRoots[2])) {
                $pk = Get-RegSub $r[0] "$($r[1])\$p"
                if (-not $pk) { continue }
                $c = Get-RegSub $pk 'CLSID'; $cv = ''
                if ($c) { $cv = "$($c.GetValue(''))".Trim(); $c.Close() }
                $fileType = @($pk.GetSubKeyNames() | Where-Object { $_ -in 'shell', 'shellex', 'DefaultIcon' }).Count
                $pn = $pk.Name; $pk.Close()
                if ($cv -ieq $g -and -not $fileType) { Add-Found '失效的 COM 元件' 'Registry' $pn "「$label」的名稱登記（元件已經不在）" $pn '' }
            }
        }
        # 執行設定（AppID）：沒有其他還能用的元件在用才刪
        if ($d.AppId -match $guidRx -and -not $appUse[$d.AppId]) {
            foreach ($r in $comRoots) {
                $ak = Get-RegSub $r[0] "$($r[1])\AppID\$($d.AppId)"
                if ($ak) { $an = $ak.Name; $ak.Close(); Add-Found '失效的 COM 元件' 'Registry' $an "「$label」的執行設定（元件已經不在）" $an '' }
            }
        }
    }
    # 介面：負責傳遞資料的代理元件已經不在
    if ($clsDead.Count) {
        foreach ($r in $comRoots) {
            $base = Get-RegSub $r[0] "$($r[1])\Interface"
            if (-not $base) { continue }
            foreach ($iid in $base.GetSubKeyNames()) {
                $ik = Get-RegSub $base $iid
                if (-not $ik) { continue }
                $ps = Get-RegSub $ik 'ProxyStubClsid32'; $pv = ''
                if ($ps) { $pv = "$($ps.GetValue(''))".Trim(); $ps.Close() }
                $nm = "$($ik.GetValue(''))".Trim(); $in = $ik.Name; $ik.Close()
                if ($pv -and $clsDead.ContainsKey($pv)) {
                    $lbl = $nm; if (-not $lbl) { $lbl = $iid }
                    Add-Found '失效的 COM 元件' 'Registry' $in "介面「$lbl」的代理元件已經不在" $in ''
                }
            }
            $base.Close()
        }
    }
    # 型別庫：每個版本登記的檔案都已經不在
    foreach ($r in @($comRoots[0], $comRoots[2])) {
        $base = Get-RegSub $r[0] "$($r[1])\TypeLib"
        if (-not $base) { continue }
        foreach ($g in $base.GetSubKeyNames()) {
            if ($g -notmatch $guidRx) { continue }
            $tk = Get-RegSub $base $g
            if (-not $tk) { continue }
            $files = @(); $nm = ''
            $fresh = [Cleaner.RegTime]::LastWrite($tk) -gt $comDay
            foreach ($v in $tk.GetSubKeyNames()) {
                $vk = Get-RegSub $tk $v
                if (-not $vk) { continue }
                if (-not $nm) { $nm = "$($vk.GetValue(''))".Trim() }
                foreach ($l in $vk.GetSubKeyNames()) {
                    if ($l -notmatch '^[0-9a-fA-F]+$') { continue }   # FLAGS、HELPDIR 不是檔案
                    $lk = Get-RegSub $vk $l
                    if (-not $lk) { continue }
                    foreach ($pl in 'win32', 'win64', 'arm64') {
                        $pk = Get-RegSub $lk $pl
                        if ($pk) { $files += ([Environment]::ExpandEnvironmentVariables("$($pk.GetValue(''))".Trim().Trim('"')) -replace '\\\d+$', ''); $pk.Close() }
                    }
                    $lk.Close()
                }
                $vk.Close()
            }
            $tn = $tk.Name; $tk.Close()
            $files = @($files | Where-Object { $_ })
            if ($fresh -or -not $files.Count) { continue }
            if (@($files | Where-Object { -not (Test-DeadFile $_) }).Count) { continue }
            $lbl = $nm; if (-not $lbl) { $lbl = $g }
            Add-Found '失效的 COM 元件' 'Registry' $tn "型別庫「$lbl」的檔案已經不在：$($files[0])" $tn ''
        }
        $base.Close()
    }

    # 18. PATH 環境變數：指向已經不在的資料夾、重複的路徑（Windows 自己的路徑一律不動）
    foreach ($s in @(@('使用者', $script:PathScopes[0]), @('系統', $script:PathScopes[1]))) {
        $k = $null
        try { $k = Open-RegPath $s[1] } catch { }
        if (-not $k) { continue }
        $pn = @($k.GetValueNames() | Where-Object { $_ -ieq 'Path' })[0]
        $raw = ''
        if ($pn) { $raw = "$($k.GetValue($pn, '', 'DoNotExpandEnvironmentNames'))" }
        $k.Close()
        $seenP = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach ($e in ($raw -split ';')) {
            $t = $e.Trim()
            if (-not $t) { continue }
            $x = ConvertTo-PathNorm $t
            $first = $seenP.Add($x)
            if (Get-PathEntryBlockReason $s[1] $t) { continue }
            if (Test-MissingPath $x) {
                if (Test-OnDemandPathEntry $x) { continue }   # 工具還在，資料夾只是還沒用到
                Add-Found '失效的 PATH 路徑' 'PathEntry' "$($s[0]) PATH：$x" '資料夾已經不在（程式移除時沒有拿掉）' $s[1] $t
            }
            elseif (-not $first) { Add-Found '失效的 PATH 路徑' 'PathEntry' "$($s[0]) PATH：$x" '重複的路徑（前面已經有一樣的，會保留前面那個）' $s[1] $t }
        }
    }

    # 佔空間的、明顯的放前面；小的失效紀錄放後面
    $order = @('過期的安裝紀錄', 'Installer 快取', '孤立資料夾', 'Steam 遊戲殘留', 'Epic 遊戲殘留', 'Store App 殘留', 'Epic 安裝紀錄', '孤立登錄檔',
        '失效的登錄檔', '失效的 COM 元件', '右鍵選單殘留', '檔案關聯殘留', '失效的開機項', '失效的服務', '失效的排程', '失效的捷徑', '失效的 PATH 路徑', '失效的防火牆規則', '空資料夾')
    Complete-LeftoverItems $found | Sort-Object @{ Expression = { [array]::IndexOf($order, $_.Type) } }, @{ Expression = { $_.Size }; Descending = $true }, Target
}

# ============================================================
# 安裝追蹤：安裝前後各拍一張「快照」，比對出安裝程式新增的所有東西
# ============================================================
$script:TrackDir = Join-Path $env:LOCALAPPDATA 'Clarity\tracks'
$script:PendingSnap = Join-Path $script:TrackDir 'pending.txt'

# 這些地方一直有東西在變（暫存、瀏覽器、Windows 自己），不追蹤，避免把無關的東西算進去
$script:TrackSkipNames = @('Temp', 'Microsoft', 'Packages', 'CrashDumps', 'D3DSCache', 'ConnectedDevicesPlatform', 'Clarity',
    'NVIDIA', 'NVIDIA Corporation', 'AMD', 'Comms', 'PeerDistRepub', 'Windows', '$Recycle.Bin', 'System Volume Information',
    'Config.Msi', 'WindowsApps', 'Package Cache', 'Windows Defender', 'Windows Defender Advanced Threat Protection', 'SoftwareDistribution',
    'Google', 'Mozilla', 'BraveSoftware', 'Opera Software', 'ServiceHub', 'IconCache', 'SquirrelTemp', 'pip', 'npm-cache')

function Add-SnapFs($Set, [string]$Root, [int]$Depth) {
    if (-not $Root -or -not [IO.Directory]::Exists($Root)) { return }
    $di = New-Object IO.DirectoryInfo $Root
    $entries = @()
    try { $entries = $di.GetFileSystemInfos() } catch { return }
    foreach ($e in $entries) {
        $isDir = [bool]($e.Attributes -band [IO.FileAttributes]::Directory)
        if ($isDir) {
            [void]$Set.Add("Folder|$($e.FullName)")
            $link = [bool]($e.Attributes -band [IO.FileAttributes]::ReparsePoint)
            if ($Depth -gt 1 -and -not $link -and $script:TrackSkipNames -notcontains $e.Name) { Add-SnapFs $Set $e.FullName ($Depth - 1) }
        } else {
            if ($e.Name -in 'desktop.ini', 'thumbs.db', 'ntuser.dat', 'ntuser.dat.log1', 'ntuser.dat.log2' -or $e.Name -like 'ntuser.dat*' -or $e.Extension -in '.tmp', '.log', '.etl') { continue }
            [void]$Set.Add("File|$($e.FullName)")
        }
    }
}

function Add-SnapReg($Set, [Microsoft.Win32.RegistryKey]$Hive, [string]$Path, [int]$Depth, [string[]]$Skip = @()) {
    $k = $null
    try { $k = $Hive.OpenSubKey($Path) } catch { return }
    if (-not $k) { return }
    try {
        foreach ($n in $k.GetSubKeyNames()) {
            $full = "$($Hive.Name)\$Path\$n"
            [void]$Set.Add("Registry|$full")
            if ($Depth -gt 1 -and $Skip -notcontains $n) { Add-SnapReg $Set $Hive "$Path\$n" ($Depth - 1) $Skip }
        }
    } catch { } finally { $k.Close() }
}

function Add-SnapTasks($Set, [string]$Path) {
    $k = $null
    try { $k = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree$Path") } catch { return }
    if (-not $k) { return }
    try {
        foreach ($n in $k.GetSubKeyNames()) {
            $sub = $k.OpenSubKey($n)
            if (-not $sub) { continue }
            $isTask = $sub.GetValueNames() -contains 'Id'
            $sub.Close()
            if ($isTask) { [void]$Set.Add("Task|$Path\|$n") } else { Add-SnapTasks $Set "$Path\$n" }
        }
    } catch { } finally { $k.Close() }
}

function Get-SystemSnapshot {
    $set = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    # 檔案與資料夾
    $roots = @(
        @($env:ProgramFiles, 2), @(${env:ProgramFiles(x86)}, 2), @($env:ProgramData, 2), @($env:LOCALAPPDATA, 2), @($env:APPDATA, 2),
        @("$env:USERPROFILE\AppData\LocalLow", 2), @($env:USERPROFILE, 1), @([Environment]::GetFolderPath('MyDocuments'), 1),
        @("$env:USERPROFILE\Saved Games", 1), @($env:PUBLIC, 2), @([Environment]::GetFolderPath('Desktop'), 1),
        @([Environment]::GetFolderPath('CommonDesktopDirectory'), 1), @([Environment]::GetFolderPath('Programs'), 3),
        @([Environment]::GetFolderPath('CommonPrograms'), 3), @([Environment]::GetFolderPath('Startup'), 1),
        @([Environment]::GetFolderPath('CommonStartup'), 1)
    )
    foreach ($r in $roots) { Add-SnapFs $set $r[0] $r[1] }
    foreach ($d in [IO.DriveInfo]::GetDrives()) {
        if ($d.DriveType -eq 'Fixed' -and $d.IsReady) { Add-SnapFs $set $d.RootDirectory.FullName 1 }
    }
    # 登錄檔
    $hkcu = [Microsoft.Win32.Registry]::CurrentUser
    $hklm = [Microsoft.Win32.Registry]::LocalMachine
    Add-SnapReg $set $hkcu 'Software' 2 @('Classes', 'Microsoft')
    Add-SnapReg $set $hklm 'SOFTWARE' 2 @('Classes', 'WOW6432Node', 'Microsoft')
    Add-SnapReg $set $hklm 'SOFTWARE\WOW6432Node' 2 @('Classes', 'Microsoft')
    Add-SnapReg $set $hkcu 'Software\Classes' 1
    Add-SnapReg $set $hklm 'SOFTWARE\Classes' 1
    foreach ($u in 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
        'SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths') { Add-SnapReg $set $hklm $u 1 }
    foreach ($u in 'Software\Microsoft\Windows\CurrentVersion\Uninstall', 'Software\Microsoft\Windows\CurrentVersion\App Paths') { Add-SnapReg $set $hkcu $u 1 }
    # 開機啟動項
    foreach ($rk in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\RunOnce') {
        foreach ($v in (Get-RegValues $rk)) { [void]$set.Add("RunValue|$rk|$($v.Name)") }
    }
    # 服務、驅動程式
    $sk = $hklm.OpenSubKey('SYSTEM\CurrentControlSet\Services')
    if ($sk) { foreach ($n in $sk.GetSubKeyNames()) { [void]$set.Add("Service|$n") }; $sk.Close() }
    # 排程工作
    Add-SnapTasks $set ''
    # 防火牆規則
    $fk = $hklm.OpenSubKey('SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\FirewallRules')
    if ($fk) { foreach ($n in $fk.GetValueNames()) { [void]$set.Add("Firewall|$n") }; $fk.Close() }
    , $set
}

# 開始追蹤：拍「安裝前」快照存到硬碟（Clarity 關掉或重開機也不會遺失）
function Start-InstallTrack {
    New-Item -ItemType Directory -Force -Path $script:TrackDir | Out-Null
    $snap = Get-SystemSnapshot
    $lines = New-Object 'System.Collections.Generic.List[string]'
    $lines.Add("#started=$((Get-Date).ToString('o'))")
    foreach ($s in $snap) { $lines.Add($s) }
    [IO.File]::WriteAllLines($script:PendingSnap, $lines, (New-Object Text.UTF8Encoding $true))
    $snap.Count
}

function Get-PendingTrack {
    if (-not (Test-Path -LiteralPath $script:PendingSnap)) { return $null }
    $first = Get-Content -LiteralPath $script:PendingSnap -TotalCount 1 -Encoding UTF8
    $started = $null
    if ($first -match '^#started=(.+)$') { try { $started = [datetime]::Parse($matches[1]) } catch { } }
    [pscustomobject]@{ Started = $started }
}

function Stop-InstallTrack { Remove-Item -LiteralPath $script:PendingSnap -Force -ErrorAction SilentlyContinue }

function Get-FirewallRuleLabel([string]$Id) {
    $v = $null
    try { $v = [Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\FirewallRules', $Id, $null) } catch { }
    if ("$v" -match '\|Name=([^|]+)') { return $matches[1] }
    $Id
}

# 結束追蹤：拍「安裝後」快照並比對，回傳新增的項目和推測的程式名稱
# $Before / $After 可以直接給快照（自動追蹤用）；沒給就用手動追蹤存下來的「安裝前」快照
function Complete-InstallTrack($Before, $After) {
    if ($Before) { $before = $Before } else {
        if (-not (Test-Path -LiteralPath $script:PendingSnap)) { throw '沒有進行中的安裝追蹤' }
        $before = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach ($l in [IO.File]::ReadAllLines($script:PendingSnap)) { if ($l -and -not $l.StartsWith('#')) { [void]$before.Add($l) } }
    }
    if ($After) { $after = $After } else { $after = Get-SystemSnapshot }
    $items = New-Object System.Collections.Generic.List[object]
    $names = New-Object System.Collections.Generic.List[string]
    $uninstKeys = New-Object System.Collections.Generic.List[string]
    foreach ($e in $after) {
        if ($before.Contains($e)) { continue }
        $parts = $e -split '\|'
        $kind = $parts[0]
        $it = $null
        switch ($kind) {
            'Folder' {
                if (-not (Test-SafePath $parts[1])) { break }
                $it = New-Object Cleaner.Item -Property @{ Type = '資料夾'; Kind = 'Folder'; Target = $parts[1]; Note = '安裝時新增' }
            }
            'File' {
                if (-not (Test-SafePath $parts[1])) { break }
                $t = '檔案'
                if ($parts[1] -match '\.(lnk|url)$') { $t = '捷徑' }
                $it = New-Object Cleaner.Item -Property @{ Type = $t; Kind = 'File'; Target = $parts[1]; Note = '安裝時新增' }
            }
            'Registry' {
                if (-not (Test-SafeRegKey $parts[1])) { break }
                $note = '安裝時新增'
                if ($parts[1] -match '\\CurrentVersion\\Uninstall\\') {
                    $dn = [Microsoft.Win32.Registry]::GetValue($parts[1], 'DisplayName', $null)
                    if ($dn) {
                        if ("$dn" -match '(?i)Visual C\+\+|Redistributable|\.NET|DirectX|WebView2|Runtime|Microsoft Update Health') {
                            $note = "⚠ 共用元件「$dn」，其他程式可能也在用，預設不勾選"
                        } else { $names.Add("$dn"); $note = "解除安裝紀錄：$dn" }
                    }
                    $uninstKeys.Add($parts[1])
                }
                $it = New-Object Cleaner.Item -Property @{ Type = '登錄檔'; Kind = 'Registry'; Target = $parts[1]; Key = $parts[1]; Note = $note }
            }
            'RunValue' {
                $val = (Get-ItemProperty -LiteralPath $parts[1] -Name $parts[2] -ErrorAction SilentlyContinue).($parts[2])
                $it = New-Object Cleaner.Item -Property @{ Type = '開機啟動項'; Kind = 'RunValue'; Target = $parts[2]; Key = $parts[1]; Name = $parts[2]; Note = "$val" }
            }
            'Service' {
                $img = [Microsoft.Win32.Registry]::GetValue("HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\$($parts[1])", 'ImagePath', $null)
                $it = New-Object Cleaner.Item -Property @{ Type = 'Windows 服務'; Kind = 'Service'; Target = $parts[1]; Name = $parts[1]; Note = "$img" }
            }
            'Task' {
                $it = New-Object Cleaner.Item -Property @{ Type = '排程工作'; Kind = 'Task'; Target = "$($parts[1])$($parts[2])"; Key = $parts[1]; Name = $parts[2]; Note = '安裝時新增' }
            }
            'Firewall' {
                $it = New-Object Cleaner.Item -Property @{ Type = '防火牆規則'; Kind = 'Firewall'; Target = (Get-FirewallRuleLabel $parts[1]); Name = $parts[1]; Note = '安裝時新增' }
            }
        }
        if ($it) { $it.Selected = -not "$($it.Note)".StartsWith('⚠'); $items.Add($it) }
    }
    $final = @(Complete-LeftoverItems $items)
    # 推測名稱：優先用新的解除安裝紀錄，其次用最上層的新資料夾
    $guess = ($names | Select-Object -First 1)
    if (-not $guess) {
        $f = $final | Where-Object { $_.Kind -eq 'Folder' } | Sort-Object { $_.Target.Length } | Select-Object -First 1
        if ($f) { $guess = Split-Path $f.Target -Leaf }
    }
    [pscustomobject]@{ Name = "$guess"; DisplayNames = @($names); UninstallKeys = @($uninstKeys); Items = $final }
}

# 儲存追蹤紀錄（JSON），之後「徹底移除」會用它來找殘留
function Save-InstallTrack([string]$Name, $Result, [object[]]$Items, [switch]$Auto) {
    New-Item -ItemType Directory -Force -Path $script:TrackDir | Out-Null
    $id = (Get-Date -Format 'yyyyMMdd-HHmmss')
    $rec = [ordered]@{
        Id = $id; Name = $Name; Date = (Get-Date).ToString('yyyy-MM-dd HH:mm'); Auto = [bool]$Auto
        DisplayNames = @($Result.DisplayNames); UninstallKeys = @($Result.UninstallKeys)
        Items = @($Items | ForEach-Object { [ordered]@{ Type = $_.Type; Kind = $_.Kind; Target = $_.Target; Key = $_.Key; Name = $_.Name; Note = $_.Note } })
    }
    $json = ConvertTo-Json -InputObject $rec -Depth 5
    [IO.File]::WriteAllText((Join-Path $script:TrackDir "$id.json"), $json, (New-Object Text.UTF8Encoding $true))
    if (-not $Auto) { Stop-InstallTrack }
    $id
}

# ------------------------------------------------------------
# 自動追蹤（背景監控用）
# ------------------------------------------------------------
$script:SettingsFile = Join-Path $env:LOCALAPPDATA 'Clarity\settings.json'
function Get-ClaritySettings {
    $s = $null
    try { $s = [IO.File]::ReadAllText($script:SettingsFile) | ConvertFrom-Json } catch { }
    if (-not $s) { $s = [pscustomobject]@{} }
    $s
}
function Set-ClaritySetting([string]$Name, $Value) {
    $s = Get-ClaritySettings
    $s | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force
    New-Item -ItemType Directory -Force -Path (Split-Path $script:SettingsFile) | Out-Null
    [IO.File]::WriteAllText($script:SettingsFile, (ConvertTo-Json $s), (New-Object Text.UTF8Encoding $true))
}

# ------------------------------------------------------------
# 檢查更新（從 GitHub Releases）
# repo.txt 寫 GitHub 的「帳號/專案」，例如 someone/Clarity；空的就不檢查
# ------------------------------------------------------------
$script:ClarityDir = $PSScriptRoot
function Get-ClarityVersion {
    $v = Get-Content -LiteralPath (Join-Path $script:ClarityDir 'version.txt') -TotalCount 1 -ErrorAction SilentlyContinue
    if ("$v".Trim() -match '^\d+\.\d+\.\d+$') { "$v".Trim() } else { '0.0.0' }
}
function Get-UpdateRepo {
    $r = Get-Content -LiteralPath (Join-Path $script:ClarityDir 'repo.txt') -TotalCount 1 -ErrorAction SilentlyContinue
    $r = "$r".Trim()
    if ($r -match '^[\w.-]+/[\w.-]+$') { $r } else { '' }
}
function Find-ClarityUpdate([string]$Repo = (Get-UpdateRepo), [string]$Current = (Get-ClarityVersion), [string]$AssetName = 'Clarity-Setup.exe') {
    if (-not $Repo) { return }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $r = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest" -UseBasicParsing -TimeoutSec 15 `
        -Headers @{ 'User-Agent' = 'Clarity'; Accept = 'application/vnd.github+json' }
    $tag = "$($r.tag_name)".Trim().TrimStart('v', 'V')
    if ($tag -notmatch '^\d+\.\d+\.\d+$' -or [version]$tag -le [version]$Current) { return }
    $asset = @($r.assets | Where-Object { $_.name -eq $AssetName })[0]
    if (-not $asset) { return }
    [pscustomobject]@{ Version = $tag; Url = "$($asset.browser_download_url)"; Digest = "$($asset.digest)"; Repo = $Repo }
}
# 下載新版安裝檔，回傳檔案路徑；只接受這個專案在 GitHub 上的檔案，有雜湊值就核對
function Get-ClarityUpdateFile($Update) {
    $prefix = "https://github.com/$($Update.Repo)/releases/download/"
    if (-not "$($Update.Url)".StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { throw '下載位置不對，已取消' }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $f = Join-Path $env:TEMP "Clarity-Setup-$($Update.Version).exe"
    Invoke-WebRequest -Uri $Update.Url -OutFile $f -UseBasicParsing -TimeoutSec 120 -Headers @{ 'User-Agent' = 'Clarity' }
    if ("$($Update.Digest)" -match '^sha256:([0-9a-fA-F]{64})$') {
        if ((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash -ne $Matches[1].ToUpper()) {
            Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
            throw '下載的檔案不完整，已取消'
        }
    }
    $f
}

# 目前所有「解除安裝紀錄」的位置（新程式裝好時這裡會多一筆）
function Get-UninstallKeySet {
    $set = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($pair in @(@([Microsoft.Win32.Registry]::LocalMachine, 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'),
            @([Microsoft.Win32.Registry]::LocalMachine, 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'),
            @([Microsoft.Win32.Registry]::CurrentUser, 'Software\Microsoft\Windows\CurrentVersion\Uninstall'))) {
        $k = $null
        try { $k = $pair[0].OpenSubKey($pair[1]) } catch { }
        if ($k) { foreach ($n in $k.GetSubKeyNames()) { [void]$set.Add("$($pair[0].Name)\$($pair[1])\$n") }; $k.Close() }
    }
    # Epic 的遊戲不會登記在 Windows 裡，要看 Epic 自己的安裝紀錄
    foreach ($f in [IO.Directory]::GetFiles($script:EpicManifestDir, '*.item')) { [void]$set.Add("EPIC|$f") }
    # Steam 遊戲、Store App 也各有自己的安裝紀錄
    foreach ($a in (Get-SteamApps)) { [void]$set.Add("STEAM|$($a.Id)") }
    foreach ($a in (Get-StoreApps)) { [void]$set.Add("APPX|$($a.Family)") }
    , $set
}
# Steam 裝著的遊戲（每個遊戲庫裡的 appmanifest_*.acf）
function Get-SteamApps {
    foreach ($lib in (Get-SteamLibraries)) {
        foreach ($f in [IO.Directory]::GetFiles($lib, 'appmanifest_*.acf')) {
            $id = [IO.Path]::GetFileNameWithoutExtension($f) -replace '^appmanifest_', ''
            $name = ''; $dir = ''
            try {
                $t = [IO.File]::ReadAllText($f)
                if ($t -match '"name"\s+"([^"]+)"') { $name = $matches[1] }
                if ($t -match '"installdir"\s+"([^"]+)"') { $dir = Join-Path $lib "common\$($matches[1])" }
            } catch { }
            [pscustomobject]@{ Id = $id; Name = $name; Dir = $dir }
        }
    }
}
# 使用者自己裝的 Store App（Windows 內建、Microsoft 的元件不算）
function Get-StoreApps {
    $k = Get-RegSub ([Microsoft.Win32.Registry]::CurrentUser) 'Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\Repository\Packages'
    if (-not $k) { return }
    $seen = @{}
    try {
        foreach ($full in $k.GetSubKeyNames()) {
            $p = $full -split '_'
            if ($p.Count -lt 5) { continue }
            $fam = "$($p[0])_$($p[-1])"
            if ($seen.ContainsKey($fam)) { continue }
            if ($p[0] -match '^(Microsoft|MicrosoftWindows|Windows|MicrosoftCorporationII|NcsiUwpApp|c5e2524a|E2A4F912|F46D4000|1527c705|aimgr)' -or $p[0] -match '(?i)\.(NET|VCLibs|UI\.Xaml|Services\.Store|WinAppRuntime|WindowsAppRuntime)' -or $p[0] -match '^[0-9a-f]{8}-') { continue }
            $s = Get-RegSub $k $full
            $name = ''
            if ($s) { $name = "$($s.GetValue('DisplayName'))"; $s.Close() }
            if (-not $name -or $name -match '^@|ms-resource') { $name = ($p[0] -split '\.')[-1] }   # 例如 SpotifyAB.SpotifyMusic → SpotifyMusic
            $seen[$fam] = $true
            [pscustomobject]@{ Family = $fam; Name = $name; Package = $p[0] }
        }
    } finally { $k.Close() }
}

# ------------------------------------------------------------
# 程式資料夾：直接刪資料夾（沒用解除安裝）也要偵測得到
#   來源：安裝紀錄的安裝位置、Program Files 和 LocalAppData\Programs 裡有程式的資料夾、桌面和開始功能表捷徑指向的資料夾
# ------------------------------------------------------------
function Get-WatchedProgramDirs {
    $map = @{}
    $roots = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, "$env:LOCALAPPDATA\Programs") | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') } | Select-Object -Unique
    function Add-Dir([string]$Path, [string]$Name, [string]$From) {
        if (-not $Path) { return }
        $p = $Path.Trim().Trim('"').TrimEnd('\')
        if ($p -notmatch '^[a-zA-Z]:\\.+\\?') { return }
        # 版本號資料夾（app-1.2.3、2.0.1）、bin、x64 這種子資料夾，往上一層找程式自己的資料夾（更新時常常換掉）
        while ((Split-Path $p -Leaf) -match '^((app-)?v?\d+(\.\d+)+|bin|bin64|x64|x86|win64|win32|binaries|current|application)$' -and (Split-Path $p) -match '\\.+\\') { $p = Split-Path $p }
        if (-not (Test-SafePath $p) -or (Test-SystemFile "$p\x") -or (Test-SkipName (Split-Path $p -Leaf))) { return }
        if ($roots -contains $p) { return }
        # 名稱帶 {GUID} 的（驅動程式安裝暫存，例如 NVIDIA Installer2）更新時整個換掉，不監看
        if ($p -match '\{[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-' -or $p -match '(?i)\\(Installer2|Package Cache)\\') { return }
        if (-not [IO.Directory]::Exists($p)) { return }
        $k = $p.ToLower()
        if (-not $map.ContainsKey($k)) { $map[$k] = [pscustomobject]@{ Key = "DIR|$p"; Path = $p; Name = $Name; From = $From } }
        elseif ($From -eq 'uninstall') { $map[$k].Name = $Name; $map[$k].From = $From }   # 安裝紀錄的名稱最準
    }
    foreach ($root in $script:UninstallRoots) {
        foreach ($k in (Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
            $dn = "$($k.GetValue('DisplayName'))"; $loc = "$($k.GetValue('InstallLocation'))"
            if ($dn -and $loc -and -not $k.GetValue('SystemComponent')) { Add-Dir $loc $dn 'uninstall' }
        }
    }
    foreach ($r in $roots) {
        if (-not [IO.Directory]::Exists($r)) { continue }
        foreach ($d in [IO.Directory]::GetDirectories($r)) {
            $leaf = Split-Path $d -Leaf
            if ($leaf -match '^(Microsoft|Windows|Common Files|WindowsApps|ModifiableWindowsApps|Internet Explorer|Uninstall Information|MSBuild|Reference Assemblies|dotnet|PackageManagement|WindowsPowerShell)' -or $leaf -like 'Windows *') { continue }
            if (Test-HasBinaries $d 3000) { Add-Dir $d $leaf 'folder' }
        }
    }
    $shell = $null
    try { $shell = New-Object -ComObject WScript.Shell } catch { }
    if ($shell) {
        foreach ($root in @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('CommonDesktopDirectory'), [Environment]::GetFolderPath('Programs'), [Environment]::GetFolderPath('CommonPrograms')) | Where-Object { $_ -and [IO.Directory]::Exists($_) }) {
            foreach ($f in (Get-ChildItem -LiteralPath $root -Recurse -Force -File -Filter *.lnk -ErrorAction SilentlyContinue)) {
                $t = ''
                try { $t = "$($shell.CreateShortcut($f.FullName).TargetPath)" } catch { }
                if ($t -match '(?i)^[a-z]:\\.+\.exe$' -and [IO.File]::Exists($t)) { Add-Dir (Split-Path $t) ([IO.Path]::GetFileNameWithoutExtension($f.Name)) 'shortcut' }
            }
        }
    }
    $map
}

# Clarity 自己刪掉的資料夾（背景小幫手看到它不見時不要當成「別的地方刪的」）
$script:ClarityRemovedFile = Join-Path $env:LOCALAPPDATA 'Clarity\clarity-removed.txt'
function Add-ClarityRemoved([string[]]$Paths) {
    try {
        New-Item -ItemType Directory -Force -Path (Split-Path $script:ClarityRemovedFile) | Out-Null
        $now = (Get-Date).ToString('o')
        $keep = @()
        if (Test-Path -LiteralPath $script:ClarityRemovedFile) {
            $keep = @([IO.File]::ReadAllLines($script:ClarityRemovedFile) | Where-Object { $_ -match '^([^|]+)\|' -and ((Get-Date) - [datetime]$matches[1]).TotalHours -lt 2 })
        }
        [IO.File]::WriteAllLines($script:ClarityRemovedFile, [string[]](@($keep) + @($Paths | ForEach-Object { "$now|$_" })))
    } catch { }
}
function Test-ClarityRemoved([string]$Path) {
    if (-not (Test-Path -LiteralPath $script:ClarityRemovedFile)) { return $false }
    $p = $Path.TrimEnd('\')
    foreach ($l in [IO.File]::ReadAllLines($script:ClarityRemovedFile)) {
        if ($l -notmatch '^([^|]+)\|(.+)$') { continue }
        $t = $matches[2].TrimEnd('\')
        if (((Get-Date) - [datetime]$matches[1]).TotalHours -ge 2) { continue }
        if ($p -ieq $t -or $p.StartsWith("$t\", [StringComparison]::OrdinalIgnoreCase) -or $t.StartsWith("$p\", [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    $false
}
$script:EpicManifestDir = Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Manifests'
if (-not [IO.Directory]::Exists($script:EpicManifestDir)) { $script:EpicManifestDir = Join-Path $env:TEMP 'clarity-no-epic' ; [void][IO.Directory]::CreateDirectory($script:EpicManifestDir) }

# 有沒有安裝程式正在執行（安裝期間不要更新「安裝前」的快照）
function Test-InstallerRunning {
    foreach ($p in [Diagnostics.Process]::GetProcesses()) {
        $n = $p.ProcessName
        # Windows 和驅動程式常駐的背景程式名稱裡也有 install / setup，排除掉
        if ($n -match '(?i)^(TrustedInstaller|InstallAgent|InstallAgentUserBroker|AMDInstallManager|AMDInstallUEP|SetupHost|NVDisplay\.Container)$') { continue }
        if ($n -match '(?i)^msiexec$|setup|install|^unins|_is\d*$|^is-|\.tmp$') { return $true }
    }
    $false
}

# ------------------------------------------------------------
# 外部移除偵測：程式不是用 Clarity 刪的（例如在 Windows 設定裡解除安裝）時，提醒清殘留
# ------------------------------------------------------------
$script:AlertFile = Join-Path $env:LOCALAPPDATA 'Clarity\leftover-alerts.json'
$script:BusyFile = Join-Path $env:LOCALAPPDATA 'Clarity\clarity-uninstalling.txt'

# 每一筆解除安裝紀錄的名稱和位置（程式被移除後就讀不到了，所以要先記下來）
function Get-UninstallInfoMap {
    $map = @{}
    foreach ($pair in @(@([Microsoft.Win32.Registry]::LocalMachine, 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'),
            @([Microsoft.Win32.Registry]::LocalMachine, 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'),
            @([Microsoft.Win32.Registry]::CurrentUser, 'Software\Microsoft\Windows\CurrentVersion\Uninstall'))) {
        $k = $null
        try { $k = $pair[0].OpenSubKey($pair[1]) } catch { }
        if (-not $k) { continue }
        foreach ($n in $k.GetSubKeyNames()) {
            $s = $k.OpenSubKey($n)
            if (-not $s) { continue }
            $dn = "$($s.GetValue('DisplayName'))"
            if ($dn -and -not $s.GetValue('SystemComponent') -and -not $s.GetValue('ParentKeyName')) {
                $map["$($pair[0].Name)\$($pair[1])\$n"] = [pscustomobject]@{
                    Name = $dn; Publisher = "$($s.GetValue('Publisher'))"; Location = "$($s.GetValue('InstallLocation'))".Trim('"')
                }
            }
            $s.Close()
        }
        $k.Close()
    }
    foreach ($f in [IO.Directory]::GetFiles($script:EpicManifestDir, '*.item')) {
        try {
            $j = [IO.File]::ReadAllText($f, [Text.Encoding]::UTF8) | ConvertFrom-Json
            if ($j.DisplayName) { $map["EPIC|$f"] = [pscustomobject]@{ Name = "$($j.DisplayName)"; Publisher = 'Epic Games 商店'; Location = "$($j.InstallLocation)" } }
        } catch { }
    }
    foreach ($a in (Get-SteamApps)) { if ($a.Name) { $map["STEAM|$($a.Id)"] = [pscustomobject]@{ Name = $a.Name; Publisher = 'Steam'; Location = $a.Dir } } }
    foreach ($a in (Get-StoreApps)) { $map["APPX|$($a.Family)"] = [pscustomobject]@{ Name = $a.Name; Publisher = 'Microsoft Store'; Location = '' } }
    $map
}

# 這個程式值得提醒嗎？（排除共用元件、Windows 更新）
function Test-AlertWorthy([string]$Name) {
    if (-not $Name) { return $false }
    if ($Name -match '(?i)Visual C\+\+|Redistributable|\.NET|DirectX|WebView2|Runtime|Update for|Security Update|Hotfix|\(KB\d+\)|Microsoft Update Health|Windows SDK|Language Pack') { return $false }
    $true
}

function Get-LeftoverAlerts {
    $a = @()
    try { $a = @([IO.File]::ReadAllText($script:AlertFile) | ConvertFrom-Json) } catch { }
    # 舊版存檔有時會多包一層 {"value":[...]}，攤平
    $flat = foreach ($x in $a) { if ($x -and $x.PSObject.Properties['value'] -and -not $x.Name) { $x.value } else { $x } }
    @($flat | Where-Object { $_ -and $_.Name })
}
function Save-LeftoverAlerts($List) {
    New-Item -ItemType Directory -Force -Path (Split-Path $script:AlertFile) | Out-Null
    # 一筆一筆轉成 JSON（Windows PowerShell 直接轉整個陣列時偶爾會多包一層）
    $rows = @($List | Where-Object { $_ } | ForEach-Object {
            ConvertTo-Json -Compress -InputObject ([pscustomobject]@{
                    Key = "$($_.Key)"; Name = "$($_.Name)"; Keywords = "$($_.Keywords)"; Count = [int]$_.Count
                    Size = [long]$_.Size; SizeText = "$($_.SizeText)"; Date = "$($_.Date)"
                })
        })
    [IO.File]::WriteAllText($script:AlertFile, "[$($rows -join ",`n")]", (New-Object Text.UTF8Encoding $true))
}
function Add-LeftoverAlert($Alert) {
    $list = @(Get-LeftoverAlerts | Where-Object { $_.Key -ne $Alert.Key }) + @($Alert)
    Save-LeftoverAlerts @($list | Select-Object -Last 20)
}
function Remove-LeftoverAlert([string]$Key) {
    Save-LeftoverAlerts @(Get-LeftoverAlerts | Where-Object { $_.Key -ne $Key })
}

# Clarity 自己正在解除安裝的程式（背景監控看到它消失時不要重複提醒）
function Set-ClarityBusy([string]$Key) {
    New-Item -ItemType Directory -Force -Path (Split-Path $script:BusyFile) | Out-Null
    if ($Key) { [IO.File]::WriteAllText($script:BusyFile, $Key) } else { Remove-Item -LiteralPath $script:BusyFile -Force -ErrorAction SilentlyContinue }
}
function Test-ClarityBusy([string]$Key) {
    if (-not (Test-Path -LiteralPath $script:BusyFile)) { return $false }
    $f = Get-Item -LiteralPath $script:BusyFile
    if (((Get-Date) - $f.LastWriteTime).TotalMinutes -gt 40) { return $false }
    ([IO.File]::ReadAllText($script:BusyFile).Trim() -ieq $Key)
}

# 自動追蹤的開關：開機啟動項 + 背景程式
$script:AutoTrackRunName = 'Clarity AutoTrack'
$script:RunKeyCU = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
function Get-AutoTrackProcesses {
    @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { "$($_.CommandLine)" -match 'ClarityMonitor\.ps1' })
}
function Get-AutoTrackState {
    $v = (Get-ItemProperty -LiteralPath $script:RunKeyCU -Name $script:AutoTrackRunName -ErrorAction SilentlyContinue).($script:AutoTrackRunName)
    [pscustomobject]@{ Enabled = [bool]$v; Running = (Get-AutoTrackProcesses).Count -gt 0; Command = "$v" }
}
function Set-AutoTrack([bool]$On, [string]$AppDir) {
    if ($On) {
        $vbs = Join-Path $AppDir 'ClarityMonitor.vbs'
        if (-not (Test-Path -LiteralPath $vbs)) { throw "找不到 $vbs" }
        Set-ItemProperty -LiteralPath $script:RunKeyCU -Name $script:AutoTrackRunName -Value "wscript.exe `"$vbs`""
        if (-not (Get-AutoTrackProcesses).Count) {
            # 用檔案總管開啟，背景程式就會以一般權限執行（不會繼承系統管理員權限）
            if (Test-IsAdmin) { Start-Process explorer.exe -ArgumentList "`"$vbs`"" } else { Start-Process wscript.exe -ArgumentList "`"$vbs`"" }
        }
    } else {
        Remove-ItemProperty -LiteralPath $script:RunKeyCU -Name $script:AutoTrackRunName -ErrorAction SilentlyContinue
        foreach ($p in (Get-AutoTrackProcesses)) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
    }
    Set-ClaritySetting 'AutoTrack' $On
}

function Get-InstallTracks {
    foreach ($f in (Get-ChildItem -LiteralPath $script:TrackDir -Filter '*.json' -File -ErrorAction SilentlyContinue | Sort-Object Name -Descending)) {
        try {
            $j = [IO.File]::ReadAllText($f.FullName) | ConvertFrom-Json
            [pscustomobject]@{
                Id = "$($j.Id)"; Name = "$($j.Name)"; Date = "$($j.Date)"; Count = @($j.Items).Count
                Mode = $(if ($j.Auto) { '自動' } else { '手動' })
                DisplayNames = @($j.DisplayNames); UninstallKeys = @($j.UninstallKeys); Items = @($j.Items); File = $f.FullName
            }
        } catch { }
    }
}

function Remove-InstallTrack([string]$Id) {
    Remove-Item -LiteralPath (Join-Path $script:TrackDir "$Id.json") -Force -ErrorAction SilentlyContinue
}

# 找出跟這個程式對應的追蹤紀錄（依解除安裝紀錄位置或名稱）
# 去掉版本號和括號，例如「7-Zip 26.02 (x64)」→「7-zip」，程式更新後名稱才對得上
function Get-BaseName([string]$Name) {
    $n = $Name -replace '\(.*?\)', '' -replace '\s+-\s+v?[\d\.]+.*$', '' -replace '\s+v?\d+(\.\d+)+.*$', '' -replace '\s+\d{4}$', ''
    $n.Trim(' ', '-', ',', '.').ToLower()
}
function Test-TrackMatch($Track, [string]$Name, [string]$RegKey) {
    # 1. 解除安裝紀錄的位置一樣（最準，更新後通常不變）
    if ($RegKey -and (@($Track.UninstallKeys) -contains $RegKey)) { return $true }
    if (-not $Name) { return $false }
    # 2. 名稱完全一樣
    $names = @($Track.Name) + @($Track.DisplayNames) | Where-Object { $_ }
    if ($names | Where-Object { $_ -ieq $Name }) { return $true }
    # 3. 去掉版本號後一樣——但只有在紀錄裡那個程式「已經不在」時才算（升級時舊紀錄會被換掉）。
    #    如果它還裝著，代表是可以同時安裝的不同版本（例如 Python 3.11 和 3.12），不能拿來用
    foreach ($k in @($Track.UninstallKeys)) {
        if ($k -and $k -ne $RegKey -and (Test-Path -LiteralPath "Registry::$k")) { return $false }
    }
    $b = Get-BaseName $Name
    if ($b.Length -lt 3) { return $false }
    [bool]($names | Where-Object { (Get-BaseName $_) -eq $b })
}
function Find-InstallTrack([string]$Name, [string]$RegKey) {
    $tracks = @(Get-InstallTracks)
    # 先找位置吻合的，再找名稱吻合的
    if ($RegKey) { foreach ($t in $tracks) { if ($RegKey -and (@($t.UninstallKeys) -contains $RegKey)) { return $t } } }
    foreach ($t in $tracks) { if (Test-TrackMatch $t $Name '') { return $t } }
    $null
}

# 追蹤紀錄裡「現在還存在」的項目，轉成可以刪除的清單
function Get-TrackedLeftovers($Track) {
    if (-not $Track) { return @() }
    foreach ($i in @($Track.Items)) {
        $exists = switch ($i.Kind) {
            { $_ -in 'File', 'Folder' } { Test-Path -LiteralPath $i.Target }
            'Registry' { Test-Path -LiteralPath "Registry::$($i.Key)" }
            'RunValue' { $null -ne (Get-ItemProperty -LiteralPath $i.Key -Name $i.Name -ErrorAction SilentlyContinue) }
            'Service' { Test-Path -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$($i.Name)" }
            'Task' { [bool](Get-ScheduledTask -TaskPath $i.Key -TaskName $i.Name -ErrorAction SilentlyContinue) }
            'Firewall' { $null -ne [Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\FirewallRules', $i.Name, $null) }
            default { $false }
        }
        if (-not $exists) { continue }
        $warn = "$($i.Note)".StartsWith('⚠')
        $note = "安裝追蹤記錄・$($i.Note)"
        if ($warn) { $note = "$($i.Note)" }
        New-Object Cleaner.Item -Property @{
            Type = "$($i.Type)"; Kind = "$($i.Kind)"; Target = "$($i.Target)"; Key = "$($i.Key)"; Name = "$($i.Name)"
            Note = $note; Selected = (-not $warn); Big = $warn
        }
    }
}

# ============================================================
# 徹底移除：刪除
# ============================================================
function Register-DeleteOnReboot([string]$Path) {
    $null4 = [NullString]::Value
    $ok = $true
    if (Test-Path -LiteralPath $Path -PathType Container) {
        foreach ($f in (Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue)) {
            if (-not [Cleaner.Native]::MoveFileEx($f.FullName, $null4, 4)) { $ok = $false }
        }
        $dirs = Get-ChildItem -LiteralPath $Path -Recurse -Force -Directory -ErrorAction SilentlyContinue | Sort-Object { $_.FullName.Length } -Descending
        foreach ($d in $dirs) { [void][Cleaner.Native]::MoveFileEx($d.FullName, $null4, 4) }
    }
    if (-not [Cleaner.Native]::MoveFileEx($Path, $null4, 4)) { $ok = $false }
    $ok
}

$script:BackupRoot = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Clarity\備份'

# 這次移除的備份資料夾（介面先建好，系統管理員補刪時會用同一個，紀錄才不會分成兩筆）
function New-BackupDir {
    $d = Join-Path $script:BackupRoot (Get-Date -Format 'yyyyMMdd-HHmmss')
    $i = 1
    while (Test-Path -LiteralPath $d) { $d = Join-Path $script:BackupRoot ((Get-Date -Format 'yyyyMMdd-HHmmss') + "-$i"); $i++ }
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    $d
}

# 刪登錄檔、服務之前先建立系統還原點：萬一開不了機，可以在開機修復畫面用「系統還原」回去
#   回傳 created（建好了）、recent（24 小時內已經有，Windows 一天只讓建一個）、unavailable（系統保護沒開）、noadmin
function New-SafetyRestorePoint {
    if (-not (Test-IsAdmin)) { return 'noadmin' }
    try {
        $last = Get-ComputerRestorePoint -ErrorAction Stop | Sort-Object SequenceNumber | Select-Object -Last 1
        if ($last) {
            $t = [Management.ManagementDateTimeConverter]::ToDateTime($last.CreationTime)
            if (((Get-Date) - $t).TotalHours -lt 24) { return 'recent' }
        }
    } catch { }
    try {
        $w = $null
        Checkpoint-Computer -Description 'Clarity：移除登錄檔之前' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop -WarningAction SilentlyContinue -WarningVariable w
        if ($w) { return 'recent' }
        'created'
    } catch { 'unavailable' }
}
$script:RestorePointText = @{
    created     = '已建立系統還原點。'
    recent      = '沿用 24 小時內的系統還原點。'
    unavailable = '系統保護沒開，沒有建立還原點（登錄檔仍有備份）。'
}

# 權限不足的英文/系統錯誤，統一成看得懂的中文
function Get-FriendlyError([string]$Msg) {
    if ($Msg -match 'Access is denied|access denied|拒絕存取|存取被拒|UnauthorizedAccess|不允許要求的登錄使用權|Requested registry access is not allowed|Cannot write to the registry key|無法寫入登錄機碼|0x80070005|需要系統管理員權限') {
        if (-not (Test-IsAdmin)) { return '需要系統管理員權限' }
        return '被系統拒絕（可能受保護或正在使用中）'
    }
    $Msg.Trim()
}

function Remove-Leftovers {
    param([object[]]$Items, [string]$Mode = 'Recycle', [string]$BackupDir, [string]$Title)
    if (-not $BackupDir) { $BackupDir = New-BackupDir }
    New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
    $results = New-Object System.Collections.Generic.List[object]
    $records = New-Object System.Collections.Generic.List[object]   # 復原用的紀錄
    # 同一個資料夾已經有紀錄（系統管理員補刪）：併進原本那一筆，編號接著往下
    $manPath = Join-Path $BackupDir 'manifest.json'
    $prev = $null
    if (Test-Path -LiteralPath $manPath) { try { $prev = [IO.File]::ReadAllText($manPath) | ConvertFrom-Json } catch { } }
    $script:RestoreInfo = $null
    function Add-Result($It, $Status, $Msg) {
        $results.Add((New-Object Cleaner.Result -Property @{
                    Type = $It.Type; Target = $It.Target; Status = $Status; Message = "$Msg"; Kind = $It.Kind; Key = $It.Key; Name = $It.Name
                }))
        $can = ($Status -eq '已刪除' -and "$Msg" -ne '已經不存在' -and $null -ne $script:RestoreInfo)
        $records.Add([ordered]@{
                Type = $It.Type; Kind = $It.Kind; Target = $It.Target; Key = $It.Key; Name = $It.Name
                Status = $Status; Message = "$Msg"; CanRestore = $can; Restore = $script:RestoreInfo; Restored = $false
            })
        $script:RestoreInfo = $null
    }
    $isAdmin = Test-IsAdmin
    # 會動到登錄檔或服務的，先建立系統還原點（補刪時，如果第一次沒權限建，這次再建）
    $rp = ''
    if ($prev) { $rp = "$($prev.RestorePoint)" }
    if (@($Items | Where-Object { $_.Kind -in 'Registry', 'RegValue', 'RunValue', 'PathEntry', 'Service' }).Count -and (-not $rp -or $rp -eq 'noadmin')) { $rp = New-SafetyRestorePoint }
    $order = @('Service', 'Process', 'Task', 'Firewall', 'RunValue', 'RegValue', 'PathEntry', 'Registry', 'File', 'Folder')
    $envChanged = $false
    $sorted = @($Items | Sort-Object @{ Expression = { [array]::IndexOf($order, $_.Kind) } })
    # 先告訴背景小幫手：這些資料夾是 Clarity 要刪的，不要當成「別的地方刪掉的程式」
    $planned = @($sorted | Where-Object { $_.Kind -in 'File', 'Folder' } | ForEach-Object { $_.Target })
    if ($planned.Count) { Add-ClarityRemoved $planned }
    $n = 0
    if ($prev) { $n = @($prev.Items).Count + 100 }   # 備份檔名不和第一次的撞名
    foreach ($it in $sorted) {
        $n++
        try {
            switch ($it.Kind) {
                'Service' {
                    # Windows 內建的服務、驅動程式一律不刪
                    $why = Get-ServiceBlockReason $it.Name
                    if ($why) { throw $why }
                    $bk = Join-Path $BackupDir "服務_$n.reg"
                    & reg.exe export "HKLM\SYSTEM\CurrentControlSet\Services\$($it.Name)" $bk /y 2>&1 | Out-Null
                    if (Test-Path -LiteralPath $bk) { $script:RestoreInfo = @{ Reg = $bk } }
                    Stop-Service -Name $it.Name -Force -ErrorAction SilentlyContinue
                    $out = & sc.exe delete $it.Name 2>&1
                    switch ($LASTEXITCODE) {
                        0 { Add-Result $it '已刪除' '' }
                        1060 { Add-Result $it '已刪除' '服務已經不存在' }
                        1072 { Add-Result $it '重開機後刪除' '已標記刪除，重開機後消失' }
                        5 { throw '需要系統管理員權限' }
                        default { throw "$out" }
                    }
                }
                'Process' {
                    Stop-Process -Id ([int]$it.Name) -Force -ErrorAction SilentlyContinue
                    Start-Sleep -Milliseconds 300
                    if (Get-Process -Id ([int]$it.Name) -ErrorAction SilentlyContinue) { throw '無法結束程式（可能需要系統管理員權限）' }
                    Add-Result $it '已刪除' '已結束程式'
                }
                'Task' {
                    try {
                        $xml = Export-ScheduledTask -TaskName $it.Name -TaskPath $it.Key -ErrorAction Stop
                        $bk = Join-Path $BackupDir "排程_$n.xml"
                        [IO.File]::WriteAllText($bk, $xml, [Text.Encoding]::Unicode)
                        $script:RestoreInfo = @{ Xml = $bk }
                    } catch { }
                    Unregister-ScheduledTask -TaskName $it.Name -TaskPath $it.Key -Confirm:$false -ErrorAction Stop
                    Add-Result $it '已刪除' ''
                }
                'Firewall' {
                    try {
                        $r = Get-NetFirewallRule -Name $it.Name -ErrorAction Stop
                        $af = $r | Get-NetFirewallApplicationFilter -ErrorAction SilentlyContinue
                        $pf = $r | Get-NetFirewallPortFilter -ErrorAction SilentlyContinue
                        $script:RestoreInfo = @{ Fw = @{
                                DisplayName = "$($r.DisplayName)"; Description = "$($r.Description)"; Group = "$($r.Group)"
                                Direction = "$($r.Direction)"; Action = "$($r.Action)"; Enabled = "$($r.Enabled)"; Profile = "$($r.Profile)"
                                Program = "$($af.Program)"; Protocol = "$($pf.Protocol)"; LocalPort = @($pf.LocalPort | ForEach-Object { "$_" }); RemotePort = @($pf.RemotePort | ForEach-Object { "$_" })
                            }
                        }
                    } catch { }
                    Remove-NetFirewallRule -Name $it.Name -ErrorAction Stop
                    Add-Result $it '已刪除' ''
                }
                'RunValue' {
                    $why = Get-RegBlockReason $it.Key -Value
                    if ($why) { throw $why }
                    $exists = $null -ne (Get-ItemProperty -LiteralPath $it.Key -Name $it.Name -ErrorAction SilentlyContinue)
                    if (-not $exists) { Add-Result $it '已刪除' '已經不存在'; break }
                    $regPath = $it.Key -replace '^HKCU:\\', 'HKCU\' -replace '^HKLM:\\', 'HKLM\'
                    & reg.exe export $regPath (Join-Path $BackupDir "啟動項_$n.reg") /y 2>&1 | Out-Null
                    # 記下這一個值（和它在工作管理員裡的開/關狀態），復原時只放回這一個
                    $rkObj = Get-Item -LiteralPath $it.Key
                    $approved = @{}
                    foreach ($ak in $script:ApprovedKeys) {
                        $b = (Get-ItemProperty -LiteralPath $ak -Name $it.Name -ErrorAction SilentlyContinue).($it.Name)
                        if ($b) { $approved[$ak] = [Convert]::ToBase64String([byte[]]$b) }
                    }
                    $script:RestoreInfo = @{ Value = "$($rkObj.GetValue($it.Name, $null, 'DoNotExpandEnvironmentNames'))"; ValueKind = "$($rkObj.GetValueKind($it.Name))"; Approved = $approved }
                    Remove-ItemProperty -LiteralPath $it.Key -Name $it.Name -ErrorAction Stop
                    foreach ($ak in $script:ApprovedKeys) { Remove-ItemProperty -LiteralPath $ak -Name $it.Name -ErrorAction SilentlyContinue }
                    Add-Result $it '已刪除' ''
                }
                'RegValue' {
                    # 單一個登錄檔值（名稱可能是空的＝預設值）：記下內容和類型再刪
                    $why = Get-RegBlockReason $it.Key -Value
                    if ($why) { throw $why }
                    $k = $null
                    try { $k = Open-RegPath $it.Key } catch { }
                    if (-not $k -or @($k.GetValueNames()) -notcontains $it.Name) { if ($k) { $k.Close() }; Add-Result $it '已刪除' '已經不存在'; break }
                    $vk = $k.GetValueKind($it.Name)
                    $val = $k.GetValue($it.Name, $null, 'DoNotExpandEnvironmentNames')
                    $k.Close()
                    # 前面加逗號：空的陣列才不會被 PowerShell 當成「沒有值」
                    $data = switch ("$vk") {
                        { $_ -in 'Binary', 'None' } { if ($val) { [Convert]::ToBase64String([byte[]]$val) } else { '' } }
                        'MultiString' { , [string[]]@($val | ForEach-Object { "$_" }) }
                        default { "$val" }
                    }
                    $script:RestoreInfo = @{ Value = $data; ValueKind = "$vk" }
                    $w = Open-RegPath $it.Key -Writable
                    try { $w.DeleteValue($it.Name, $true) } finally { $w.Close() }
                    Add-Result $it '已刪除' ''
                }
                'PathEntry' {
                    # PATH 裡的一段：記下整個原本的值，只拿掉這一段
                    $why = Get-PathEntryBlockReason $it.Key $it.Name
                    if ($why) { throw $why }
                    $k = $null
                    try { $k = Open-RegPath $it.Key } catch { }
                    $pn = $null
                    if ($k) { $pn = @($k.GetValueNames() | Where-Object { $_ -ieq 'Path' })[0] }
                    if (-not $pn) { if ($k) { $k.Close() }; Add-Result $it '已刪除' '已經不存在'; break }
                    $vk = $k.GetValueKind($pn)
                    $raw = "$($k.GetValue($pn, '', 'DoNotExpandEnvironmentNames'))"
                    $k.Close()
                    $r = Remove-PathEntry $raw $it.Name
                    if (-not $r.Present) { Add-Result $it '已刪除' '已經不存在'; break }
                    if (-not @($r.Removed).Count) { throw '這個資料夾現在又存在了，而且沒有重複，不會刪除' }
                    $script:RestoreInfo = @{ Value = $raw; ValueKind = "$vk"; Removed = @($r.Removed); Index = $r.Index; Before = $r.Before }
                    $w = Open-RegPath $it.Key -Writable
                    try { $w.SetValue($pn, $r.Value, $vk) } finally { $w.Close() }
                    $envChanged = $true
                    Add-Result $it '已刪除' ''
                }
                'Registry' {
                    $why = Get-RegBlockReason $it.Key
                    if ($why) { throw $why }
                    if (-not (Test-SafeRegKey $it.Key)) { throw '受保護的登錄檔位置，不會刪除' }
                    if (-not (Test-Path -LiteralPath "Registry::$($it.Key)")) { Add-Result $it '已刪除' '已經不存在'; break }
                    $bk = Join-Path $BackupDir "登錄檔_$n.reg"
                    & reg.exe export $it.Key $bk /y 2>&1 | Out-Null
                    if (Test-Path -LiteralPath $bk) { $script:RestoreInfo = @{ Reg = $bk } }
                    Remove-Item -LiteralPath "Registry::$($it.Key)" -Recurse -Force -ErrorAction Stop
                    Add-Result $it '已刪除' ''
                }
                { $_ -in 'File', 'Folder' } {
                    $p = $it.Target
                    if (-not (Test-SafePath $p)) { throw '受保護的系統路徑，不會刪除' }
                    if (-not (Test-Path -LiteralPath $p)) { Add-Result $it '已刪除' '已經不存在'; break }
                    $isDir = Test-Path -LiteralPath $p -PathType Container
                    $info = Get-Item -LiteralPath $p -Force
                    $isLink = [bool]($info.Attributes -band [IO.FileAttributes]::ReparsePoint)
                    $delErr = $null
                    try {
                        if ($Mode -eq 'Recycle' -and -not $isLink) {
                            $script:RestoreInfo = @{ Recycle = $true }
                            $rc = [Cleaner.Native]::Recycle($p)
                            if ($rc -ne 0 -and (Test-Path -LiteralPath $p)) {
                                # 資源回收筒不收（ProgramData 等位置常見，代碼 0x78）：改搬到 Clarity 的備份資料夾，一樣可以從「復原紀錄」放回去
                                $dest = Join-Path $BackupDir "檔案_$n\$(Split-Path $p -Leaf)"
                                New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
                                $moved = $false
                                try { [IO.Directory]::Move($p, $dest); $moved = $true } catch { }
                                if (-not $moved -and $isDir) {
                                    # 直接搬不動：先完整複製一份到備份資料夾，確認複製成功才刪掉原本的
                                    try {
                                        if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue }
                                        Copy-Item -LiteralPath $p -Destination $dest -Recurse -Force -ErrorAction Stop
                                        if ([Cleaner.Fs]::DirSize($dest) -lt [Cleaner.Fs]::DirSize($p)) { throw '備份不完整' }
                                        & cmd.exe /c "rd /s /q `"$p`"" 2>&1 | Out-Null
                                        if (Test-Path -LiteralPath $p) { throw '裡面有檔案正在被其他程式使用' }
                                        $moved = $true
                                    } catch {
                                        $why = $_.Exception.Message
                                        # 原本的還在：刪掉不完整的備份；原本的被刪了一部分：留著完整的備份讓使用者能救回
                                        if ((Test-Path -LiteralPath $p) -and ([Cleaner.Fs]::DirSize($dest) -lt [Cleaner.Fs]::DirSize($p))) { Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue }
                                        throw ("無法移到資源回收筒（代碼 0x{0:X}），也無法搬到備份資料夾：{1}" -f $rc, $why)
                                    }
                                }
                                if (-not $moved) { throw ("無法移到資源回收筒（代碼 0x{0:X}），可改用「永久刪除」" -f $rc) }
                                $script:RestoreInfo = @{ Moved = $dest }
                            }
                        } elseif ($isDir) {
                            & cmd.exe /c "rd /s /q `"$p`"" 2>&1 | Out-Null    # rd 不會跟著連結刪到別的地方
                        } else {
                            Remove-Item -LiteralPath $p -Force -ErrorAction Stop
                        }
                    } catch { $delErr = $_.Exception.Message }
                    if (Test-Path -LiteralPath $p) {
                        if ($Mode -eq 'Recycle' -and $delErr) { throw $delErr }
                        if ($isAdmin -and (Register-DeleteOnReboot $p)) { Add-Result $it '重開機後刪除' '檔案正在使用中，已排定重開機時刪除' }
                        elseif (-not $isAdmin) { throw '需要系統管理員權限（或檔案正在使用中）' }
                        else { throw '檔案正在使用中，無法刪除' }
                    } else { Add-Result $it '已刪除' '' }
                }
            }
        } catch {
            Add-Result $it '失敗' (Get-FriendlyError $_.Exception.Message)
        }
    }
    if ($envChanged) { Send-EnvironmentChanged }
    # 復原紀錄（「復原紀錄」頁會讀這個檔案）
    try {
        $all = New-Object System.Collections.Generic.List[object]
        if ($prev) {
            # 補刪的項目取代原本「失敗」的那一列，其他照舊
            $keyOf = { param($r) "$($r.Kind)|$($r.Target)|$($r.Key)|$($r.Name)" }
            $newKeys = @{}
            foreach ($r in $records) { $newKeys[(& $keyOf $r)] = $r }
            foreach ($o in @($prev.Items)) {
                $k = & $keyOf $o
                if ($o.Status -eq '失敗' -and $newKeys.ContainsKey($k)) { $all.Add($newKeys[$k]); $newKeys.Remove($k) } else { $all.Add($o) }
            }
            foreach ($r in $records) { if ($newKeys.ContainsKey((& $keyOf $r))) { $all.Add($r) } }
            if (-not $Title) { $Title = "$($prev.Title)" }
            if ($prev.Mode) { $Mode = "$($prev.Mode)" }
        } else { foreach ($r in $records) { $all.Add($r) } }
        if (-not $Title) { $Title = '移除項目' }
        $man = [ordered]@{
            Id = (Split-Path $BackupDir -Leaf); Title = $Title; Date = (Get-Date).ToString('yyyy-MM-dd HH:mm'); Mode = $Mode
            RestorePoint = $rp
            Items = $all.ToArray()
        }
        Save-RestoreManifest $manPath $man
        $all | ForEach-Object { [pscustomobject]@{ Status = $_.Status; Type = $_.Type; Target = $_.Target; Message = $_.Message } } |
            Export-Csv -LiteralPath (Join-Path $BackupDir '移除結果.csv') -NoTypeInformation -Encoding UTF8
    } catch { }
    # 系統還原點的結果放在最後一列（狀態「資訊」，不算在移除的項目裡）
    if ($script:RestorePointText.ContainsKey("$rp")) {
        $results.Add((New-Object Cleaner.Result -Property @{ Type = '系統還原點'; Target = ''; Status = '資訊'; Message = $script:RestorePointText["$rp"]; Kind = 'Info'; Key = ''; Name = '' }))
    }
    $results.ToArray()
}

# ============================================================
# 復原紀錄：把移除的東西放回去
# ============================================================
function Save-RestoreManifest([string]$Path, $Manifest) {
    [IO.File]::WriteAllText($Path, (ConvertTo-Json -InputObject $Manifest -Depth 6), (New-Object Text.UTF8Encoding $true))
}

# 舊備份自動清掉，避免越堆越多：
#   超過 $Days 天的整筆紀錄；已經沒有東西可以復原（全部放回、或當初就無法復原）超過 1 天的
function Remove-OldBackups([int]$Days = 30) {
    $n = 0
    $now = Get-Date
    foreach ($d in (Get-ChildItem -LiteralPath $script:BackupRoot -Directory -ErrorAction SilentlyContinue)) {
        $age = ($now - $d.CreationTime).TotalDays
        $mf = Join-Path $d.FullName 'manifest.json'
        $can = 0
        if (Test-Path -LiteralPath $mf) {
            try { $j = [IO.File]::ReadAllText($mf) | ConvertFrom-Json; $can = @($j.Items | Where-Object { $_.CanRestore -and -not $_.Restored }).Count } catch { $can = 1 }   # 讀不懂的先留著
        }
        if ($age -gt $Days -or ($can -eq 0 -and $age -gt 1)) {
            try { Remove-Item -LiteralPath $d.FullName -Recurse -Force -ErrorAction Stop; $n++ } catch { }
        }
    }
    $n
}
function Get-BackupSize {
    $s = 0
    try { if ([IO.Directory]::Exists($script:BackupRoot)) { $s = [Cleaner.Fs]::DirSize($script:BackupRoot) } } catch { }
    [long]$s
}

function Get-RestoreSessions {
    foreach ($d in (Get-ChildItem -LiteralPath $script:BackupRoot -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)) {
        $mf = Join-Path $d.FullName 'manifest.json'
        if (-not (Test-Path -LiteralPath $mf)) { continue }
        try {
            $j = [IO.File]::ReadAllText($mf) | ConvertFrom-Json
            $items = @($j.Items)
            $can = @($items | Where-Object { $_.CanRestore -and -not $_.Restored }).Count
            $done = @($items | Where-Object { $_.Restored }).Count
            $modeText = '資源回收筒'
            if ($j.Mode -eq 'Permanent') { $modeText = '永久刪除' }
            $state = "可復原 $can 項"
            if ($done -and -not $can) { $state = '已全部復原' } elseif (-not $can) { $state = '無法復原' }
            [pscustomobject]@{
                Id = "$($j.Id)"; Title = "$($j.Title)"; Date = "$($j.Date)"; Mode = "$($j.Mode)"; ModeText = $modeText
                Count = @($items | Where-Object { $_.Status -ne '失敗' }).Count; Restorable = $can; State = $state; Path = $mf
            }
        } catch { }
    }
}

# 讀出一次移除的每個項目，加上「現在能不能復原」
function Get-RestoreItems([string]$ManifestPath) {
    $j = [IO.File]::ReadAllText($ManifestPath) | ConvertFrom-Json
    $i = 0
    foreach ($it in @($j.Items)) {
        $state = ''
        if ($it.Restored) { $state = '已復原' }
        elseif ($it.Status -eq '失敗') { $state = '當時沒有刪除' }
        elseif ($it.CanRestore) { $state = '可復原' }
        elseif ($it.Status -eq '重開機後刪除') { $state = '重開機時刪除，無法復原' }
        elseif ($it.Kind -eq 'Process') { $state = '（結束程式，不需復原）' }
        elseif ($it.Message -eq '已經不存在') { $state = '當時就不存在' }
        elseif ($it.Kind -in 'File', 'Folder') { $state = '永久刪除，無法復原' }
        else { $state = '沒有備份，無法復原' }
        $can = [bool]($it.CanRestore -and -not $it.Restored)
        New-Object Cleaner.Item -Property @{
            Selected = $can; Type = "$($it.Type)"; Target = "$($it.Target)"; Kind = "$($it.Kind)"; Key = "$($it.Key)"; Name = "$($it.Name)"
            Note = $state; Size = $i; Big = (-not $can)
        }
        $i++
    }
}

# 在資源回收筒裡找這個路徑最近一次被刪掉的項目（直接讀 $I 檔，不受系統語言影響）
function Find-RecycleBinEntry([string]$Path) {
    $root = [IO.Path]::GetPathRoot($Path)
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $dir = Join-Path $root "`$Recycle.Bin\$sid"
    $best = $null
    foreach ($f in (Get-ChildItem -LiteralPath $dir -Force -File -Filter '$I*' -ErrorAction SilentlyContinue)) {
        try {
            $b = [IO.File]::ReadAllBytes($f.FullName)
            $ver = [BitConverter]::ToInt64($b, 0)
            $orig = $null
            if ($ver -eq 2) { $len = [BitConverter]::ToInt32($b, 24); $orig = [Text.Encoding]::Unicode.GetString($b, 28, [Math]::Max(0, ($len - 1) * 2)) }
            else { $orig = [Text.Encoding]::Unicode.GetString($b, 24, [Math]::Min(520, $b.Length - 24)).TrimEnd([char]0) }
            if ($orig -ine $Path.TrimEnd('\')) { continue }
            $when = [DateTime]::FromFileTime([BitConverter]::ToInt64($b, 16))
            $r = Join-Path $dir ('$R' + $f.Name.Substring(2))
            if (-not (Test-Path -LiteralPath $r)) { continue }
            if (-not $best -or $when -gt $best.When) { $best = [pscustomobject]@{ IFile = $f.FullName; RFile = $r; When = $when } }
        } catch { }
    }
    $best
}

function Restore-OneItem($It, [string]$BackupDir) {
    $info = $It.Restore
    switch ($It.Kind) {
        { $_ -in 'File', 'Folder' } {
            if (Test-Path -LiteralPath $It.Target) { throw '原來的位置已經有同名的檔案或資料夾' }
            # 資源回收筒不收的，Clarity 自己搬到備份資料夾了
            if ($info.Moved) {
                if (-not (Test-Path -LiteralPath $info.Moved)) { throw '找不到備份資料夾裡的檔案' }
                $parent = Split-Path $It.Target
                if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
                Move-Item -LiteralPath $info.Moved -Destination $It.Target -ErrorAction Stop
                return
            }
            $e = Find-RecycleBinEntry $It.Target
            if (-not $e) { throw '在資源回收筒裡找不到（可能已經清空了）' }
            $parent = Split-Path $It.Target
            if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
            Move-Item -LiteralPath $e.RFile -Destination $It.Target -ErrorAction Stop
            Remove-Item -LiteralPath $e.IFile -Force -ErrorAction SilentlyContinue
        }
        { $_ -in 'Registry', 'Service' } {
            if (-not $info.Reg -or -not (Test-Path -LiteralPath $info.Reg)) { throw '找不到登錄檔備份' }
            $out = & reg.exe import $info.Reg 2>&1
            if ($LASTEXITCODE -ne 0) {
                if (-not (Test-IsAdmin)) { throw '需要系統管理員權限' }
                throw "匯入失敗：$out"
            }
            if ($It.Kind -eq 'Service') { return '已放回，重開機後服務才會恢復' }
        }
        'RunValue' {
            if (-not (Test-Path -LiteralPath $It.Key)) { New-Item -Path $It.Key -Force | Out-Null }
            # 只刪了「啟用/停用」紀錄的話（整機掃描的失效開機項），下面放回 Approved 就好
            if ($script:ApprovedKeys -notcontains $It.Key) {
                $kind = "$($info.ValueKind)"; if (-not $kind) { $kind = 'String' }
                New-ItemProperty -LiteralPath $It.Key -Name $It.Name -Value "$($info.Value)" -PropertyType $kind -Force -ErrorAction Stop | Out-Null
            }
            if ($info.Approved) {
                foreach ($p in $info.Approved.PSObject.Properties) {
                    try { New-ItemProperty -LiteralPath $p.Name -Name $It.Name -Value ([Convert]::FromBase64String($p.Value)) -PropertyType Binary -Force -ErrorAction Stop | Out-Null } catch { }
                }
            }
        }
        'RegValue' {
            $w = Open-RegPath $It.Key -Writable
            if (-not $w) { $w = Open-RegPath $It.Key -Create }
            if (-not $w) { throw '找不到原本的登錄檔位置' }
            try {
                $kind = [Microsoft.Win32.RegistryValueKind]"$($info.ValueKind)"
                # 前面加逗號：空的陣列才不會被 PowerShell 當成「沒有值」
                $v = switch ("$kind") {
                    { $_ -in 'Binary', 'None' } { , [Convert]::FromBase64String("$($info.Value)") }
                    'MultiString' { , [string[]]@($info.Value | Where-Object { $null -ne $_ } | ForEach-Object { "$_" }) }
                    'DWord' { [int]"$($info.Value)" }
                    'QWord' { [long]"$($info.Value)" }
                    default { "$($info.Value)" }
                }
                $w.SetValue("$($It.Name)", $v, $kind)
            } finally { $w.Close() }
        }
        'PathEntry' {
            # 放回原本的位置；現在已經有的不重複加（最多加回到原本的次數）
            $w = Open-RegPath $It.Key -Writable
            if (-not $w) { throw '找不到原本的登錄檔位置' }
            try {
                $pn = @($w.GetValueNames() | Where-Object { $_ -ieq 'Path' })[0]
                $kind = [Microsoft.Win32.RegistryValueKind]"$($info.ValueKind)"
                $raw = ''
                if ($pn) { $raw = "$($w.GetValue($pn, '', 'DoNotExpandEnvironmentNames'))"; $kind = $w.GetValueKind($pn) } else { $pn = 'Path' }
                $segs = New-Object System.Collections.Generic.List[string]
                foreach ($s in ($raw -split ';')) { if ($s.Trim()) { $segs.Add($s) } }
                $ix = [int]$info.Index
                if ("$($info.Before)") {
                    # 找得到原本前面那一段就放在它後面（其他項目先放回去也不會亂掉順序）
                    for ($i = $segs.Count - 1; $i -ge 0; $i--) { if ($segs[$i] -eq "$($info.Before)") { $ix = $i + 1; break } }
                }
                if ($ix -lt 0 -or $ix -gt $segs.Count) { $ix = $segs.Count }
                foreach ($e in @($info.Removed)) {
                    $n = ConvertTo-PathNorm "$e"
                    $orig = @("$($info.Value)" -split ';' | Where-Object { $_.Trim() -and (ConvertTo-PathNorm $_) -ieq $n }).Count
                    $cur = @($segs | Where-Object { (ConvertTo-PathNorm $_) -ieq $n }).Count
                    if ($cur -ge $orig) { continue }
                    $segs.Insert($ix, "$e"); $ix++
                }
                $w.SetValue($pn, ($segs -join ';'), $kind)
            } finally { $w.Close() }
            Send-EnvironmentChanged
        }
        'Task' {
            if (-not $info.Xml -or -not (Test-Path -LiteralPath $info.Xml)) { throw '找不到排程工作的備份' }
            $xml = [IO.File]::ReadAllText($info.Xml)
            Register-ScheduledTask -TaskName $It.Name -TaskPath $It.Key -Xml $xml -Force -ErrorAction Stop | Out-Null
        }
        'Firewall' {
            $f = $info.Fw
            if (-not $f) { throw '找不到防火牆規則的備份' }
            $prm = @{ Name = $It.Name; DisplayName = $f.DisplayName; Direction = $f.Direction; Action = $f.Action; Enabled = $f.Enabled; Profile = $f.Profile; ErrorAction = 'Stop' }
            if ($f.Description) { $prm.Description = $f.Description }
            if ($f.Group) { $prm.Group = $f.Group }
            if ($f.Program -and $f.Program -ne 'Any') { $prm.Program = $f.Program }
            if ($f.Protocol -and $f.Protocol -ne 'Any') {
                $prm.Protocol = $f.Protocol
                if (@($f.LocalPort) -and "$(@($f.LocalPort)[0])" -ne 'Any') { $prm.LocalPort = @($f.LocalPort) }
                if (@($f.RemotePort) -and "$(@($f.RemotePort)[0])" -ne 'Any') { $prm.RemotePort = @($f.RemotePort) }
            }
            New-NetFirewallRule @prm | Out-Null
        }
        default { throw '這種項目無法復原' }
    }
    ''
}

# 復原一次移除裡選取的項目；$Indexes 是項目在紀錄裡的順序
function Restore-RemovedItems([string]$ManifestPath, [int[]]$Indexes) {
    $j = [IO.File]::ReadAllText($ManifestPath) | ConvertFrom-Json
    $items = @($j.Items)
    $dir = Split-Path $ManifestPath
    # 先放回資料夾和檔案，再放回登錄檔、服務、排程（跟刪除的順序相反）
    $order = @('Folder', 'File', 'Registry', 'Service', 'RunValue', 'RegValue', 'PathEntry', 'Task', 'Firewall')
    $sel = @($Indexes | Sort-Object { [array]::IndexOf($order, $items[$_].Kind) })
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($ix in $sel) {
        $it = $items[$ix]
        if (-not $it.CanRestore -or $it.Restored) { continue }
        try {
            $msg = Restore-OneItem $it $dir
            $it.Restored = $true
            $out.Add((New-Object Cleaner.Result -Property @{ Type = $it.Type; Target = $it.Target; Status = '已復原'; Message = "$msg"; Kind = $it.Kind; Key = $it.Key; Name = $it.Name }))
        } catch {
            # Key 放項目的順序，介面要改用系統管理員權限重試時用得到
            $out.Add((New-Object Cleaner.Result -Property @{ Type = $it.Type; Target = $it.Target; Status = '失敗'; Message = (Get-FriendlyError $_.Exception.Message); Kind = $it.Kind; Key = "$ix"; Name = $it.Name }))
        }
    }
    Save-RestoreManifest $ManifestPath $j
    $out.ToArray()
}

# ============================================================
# 電腦健檢
# ============================================================
function New-Check($Category, $Title, $Value, $Detail, $Status = 'ok', $Fix = '', $FixLabel = '', $Percent = -1) {
    New-Object Cleaner.Check -Property @{
        Category = $Category; Title = $Title; Value = "$Value"; Detail = "$Detail"; Status = $Status
        Fix = $Fix; FixLabel = $FixLabel; Percent = [double]$Percent
    }
}

function Get-EventCount([string]$Log, [int[]]$Ids, [string[]]$Providers, [int[]]$Levels, [datetime]$Since) {
    $total = 0
    $provList = @($Providers)
    if (-not $Providers) { $provList = @($null) }
    foreach ($pv in $provList) {
        $f = @{ LogName = $Log; StartTime = $Since }
        if ($Ids) { $f.Id = $Ids }
        if ($pv) { $f.ProviderName = $pv }
        if ($Levels) { $f.Level = $Levels }
        $total += @(Get-WinEvent -FilterHashtable $f -ErrorAction SilentlyContinue).Count
    }
    $total
}

function Get-HealthReport {
    $c = New-Object System.Collections.Generic.List[object]
    $os = Get-CimInstance Win32_OperatingSystem
    $cs = Get-CimInstance Win32_ComputerSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1

    # --- 系統 ---
    $up = (Get-Date) - $os.LastBootUpTime
    $st = 'ok'; $fix = ''; $fl = ''
    if ($up.TotalDays -ge 7) { $st = 'warn'; $fix = 'reboot'; $fl = '重新開機' }
    $upText = "已連續開機 $([math]::Floor($up.TotalDays)) 天 $($up.Hours) 小時"
    if ($st -eq 'warn') { $upText += "，建議重開機釋放資源" }
    $c.Add((New-Check '系統' 'Windows' ($os.Caption -replace '^Microsoft\s*', '') "組建 $($os.BuildNumber)・$upText" $st $fix $fl))

    $load = [int]$cpu.LoadPercentage
    $st = 'ok'
    if ($load -ge 90) { $st = 'warn' }
    $c.Add((New-Check '效能' '處理器' "使用率 $load%" (($cpu.Name -replace '\s+', ' ').Trim() + "・$($cpu.NumberOfCores) 核心 $($cpu.NumberOfLogicalProcessors) 執行緒") $st '' '' $load))

    $total = [double]$cs.TotalPhysicalMemory
    $free = [double]$os.FreePhysicalMemory * 1KB
    $pct = [math]::Round(100 * ($total - $free) / $total)
    $st = 'ok'
    if ($pct -ge 95) { $st = 'bad' } elseif ($pct -ge 85) { $st = 'warn' }
    $top = (Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 3 | ForEach-Object { "$($_.ProcessName) $(Format-Size $_.WorkingSet64)" }) -join '、'
    $c.Add((New-Check '效能' '記憶體' "已用 $pct%（剩 $(Format-Size $free)）" "共 $(Format-Size $total)・用最多：$top" $st '' '' $pct))

    $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object {
            $d = ''
            if ($_.DriverDate) { $d = "（驅動 $($_.DriverDate.ToString('yyyy-MM-dd'))）" }
            "$($_.Name)$d"
        })
    if ($gpus) { $c.Add((New-Check '系統' '顯示卡' "$($gpus.Count) 張" ($gpus -join "`n") 'info')) }

    # --- 儲存 ---
    foreach ($v in (Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' -and $_.Size -gt 0 } | Sort-Object DriveLetter)) {
        $used = 100 * ($v.Size - $v.SizeRemaining) / $v.Size
        $freePct = 100 - $used
        $st = 'ok'; $fix = 'goto-space'; $fl = '分析空間'
        if ($freePct -lt 8) { $st = 'bad' } elseif ($freePct -lt 15) { $st = 'warn' }
        $label = ''
        if ($v.FileSystemLabel) { $label = "（$($v.FileSystemLabel)）" }
        $c.Add((New-Check '儲存' "$($v.DriveLetter): 磁碟$label" "剩 $(Format-Size $v.SizeRemaining)" ("共 $(Format-Size $v.Size)・可用 {0:N0}%" -f $freePct) $st $fix $fl ([math]::Round($used))))
    }
    foreach ($d in (Get-PhysicalDisk -ErrorAction SilentlyContinue)) {
        $r = $d | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
        $parts = @("$($d.MediaType)", "$(Format-Size $d.Size)")
        $st = 'ok'
        if ("$($d.HealthStatus)" -ne 'Healthy') { $st = 'bad' }
        if ($r) {
            if ($r.Wear -ne $null) { $parts += "磨損 $($r.Wear)%"; if ($r.Wear -ge 80) { $st = 'warn' } }
            if ($r.Temperature) { $parts += "溫度 $($r.Temperature)°C"; if ($r.Temperature -ge 70 -and $st -eq 'ok') { $st = 'warn' } }
            if ($r.PowerOnHours) { $parts += "使用 $($r.PowerOnHours) 小時" }
            if ($r.ReadErrorsUncorrected -or $r.WriteErrorsUncorrected) { $st = 'bad'; $parts += "無法修正的讀寫錯誤 $($r.ReadErrorsUncorrected)/$($r.WriteErrorsUncorrected)" }
        }
        $hs = '健康'
        if ($st -eq 'bad') { $hs = "異常（$($d.HealthStatus)）" } elseif ($st -eq 'warn') { $hs = '注意' }
        $c.Add((New-Check '儲存' "硬碟：$($d.FriendlyName)" $hs ($parts -join '・') $st))
    }

    # --- 電池 ---
    $bat = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($bat) {
        $full = (Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity -ErrorAction SilentlyContinue | Select-Object -First 1).FullChargedCapacity
        $design = (Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData -ErrorAction SilentlyContinue | Select-Object -First 1).DesignedCapacity
        if ($full -and $design) {
            $h = [math]::Round(100 * $full / $design)
            $st = 'ok'
            if ($h -lt 60) { $st = 'bad' } elseif ($h -lt 80) { $st = 'warn' }
            $c.Add((New-Check '硬體' '電池健康度' "$h%" "目前電量 $($bat.EstimatedChargeRemaining)%・滿電容量是新電池的 $h%" $st '' '' $h))
        } else {
            $c.Add((New-Check '硬體' '電池' "電量 $($bat.EstimatedChargeRemaining)%" '讀不到電池健康度' 'info' '' '' $bat.EstimatedChargeRemaining))
        }
    }

    # --- 安全 ---
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        if ($mp.RealTimeProtectionEnabled) {
            $c.Add((New-Check '安全' '即時防護' '已開啟' 'Microsoft Defender 正在保護電腦' 'ok'))
        } else {
            $c.Add((New-Check '安全' '即時防護' '已關閉' '電腦目前沒有即時病毒防護' 'bad' 'open-security' '開啟 Windows 安全性'))
        }
        $age = [int]$mp.AntivirusSignatureAge
        $st = 'ok'; $fix = ''; $fl = ''
        if ($age -ge 3) { $st = 'warn'; $fix = 'defender-update'; $fl = '更新病毒碼' }
        $c.Add((New-Check '安全' '病毒定義檔' "$age 天前更新" "版本 $($mp.AntivirusSignatureVersion)" $st $fix $fl))
        $last = $mp.QuickScanEndTime
        if ($mp.FullScanEndTime -and (-not $last -or $mp.FullScanEndTime -gt $last)) { $last = $mp.FullScanEndTime }
        $st = 'ok'; $val = '從未掃描'; $det = ''
        if ($last) { $days = [math]::Floor(((Get-Date) - $last).TotalDays); $val = "$days 天前"; $det = "上次掃描：$($last.ToString('yyyy-MM-dd HH:mm'))"; if ($days -ge 7) { $st = 'warn' } } else { $st = 'warn' }
        $c.Add((New-Check '安全' '病毒掃描' $val $det $st 'defender-scan' '快速掃描'))
        $threats = @(Get-MpThreatDetection -ErrorAction SilentlyContinue | Where-Object { $_.InitialDetectionTime -gt (Get-Date).AddDays(-30) })
        if ($threats.Count) {
            $c.Add((New-Check '安全' '近 30 天偵測到的威脅' "$($threats.Count) 筆" '請到 Windows 安全性查看處理狀態' 'bad' 'open-security' '查看'))
        } else {
            $c.Add((New-Check '安全' '近 30 天偵測到的威脅' '沒有' '沒有發現病毒或惡意程式' 'ok'))
        }
    } catch {
        $c.Add((New-Check '安全' '防毒' '讀取不到' '可能使用其他防毒軟體，請確認它有開啟' 'info'))
    }
    $profiles = @(Get-NetFirewallProfile -ErrorAction SilentlyContinue)
    $off = @($profiles | Where-Object { "$($_.Enabled)" -eq 'False' })
    if ($off.Count) {
        $c.Add((New-Check '安全' '防火牆' "有 $($off.Count) 個設定檔關閉" (($off | ForEach-Object { $_.Name }) -join '、') 'bad' 'open-security' '開啟 Windows 安全性'))
    } else {
        $c.Add((New-Check '安全' '防火牆' '全部開啟' '網域、私人、公用網路都有防護' 'ok'))
    }

    # --- 穩定性（近 7 天）---
    $since = (Get-Date).AddDays(-7)
    $crash = Get-EventCount -Log 'System' -Ids 41, 6008 -Since $since
    $bsod = Get-EventCount -Log 'System' -Ids 1001 -Providers 'Microsoft-Windows-WER-SystemErrorReporting' -Since $since
    $st = 'ok'
    if ($bsod -gt 0) { $st = 'bad' } elseif ($crash -gt 0) { $st = 'warn' }
    $val = '沒有'
    if ($crash -or $bsod) { $val = "$($crash + $bsod) 次" }
    $c.Add((New-Check '穩定性' '當機與異常關機（7 天）' $val "藍白當機 $bsod 次・意外斷電或強制關機 $crash 次" $st))
    $whea = Get-EventCount -Log 'System' -Providers 'Microsoft-Windows-WHEA-Logger' -Levels 1, 2, 3 -Since $since
    $diskErr = Get-EventCount -Log 'System' -Providers 'disk', 'Ntfs', 'stornvme', 'storahci', 'volmgr' -Levels 1, 2 -Since $since
    $st = 'ok'
    if ($whea -or $diskErr) { $st = 'bad' }
    $val = '沒有'
    if ($whea -or $diskErr) { $val = "$($whea + $diskErr) 筆" }
    $c.Add((New-Check '穩定性' '硬體與磁碟錯誤（7 天）' $val "硬體錯誤 $whea 筆・磁碟錯誤 $diskErr 筆" $st))
    $apps = @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; Id = 1000; StartTime = $since } -ErrorAction SilentlyContinue |
        ForEach-Object { "$($_.Properties[0].Value)" } | Group-Object | Sort-Object Count -Descending)
    if ($apps.Count) {
        $st = 'info'
        if ($apps[0].Count -ge 5) { $st = 'warn' }
        $c.Add((New-Check '穩定性' '程式閃退（7 天）' "$(($apps | Measure-Object Count -Sum).Sum) 次" (($apps | Select-Object -First 3 | ForEach-Object { "$($_.Name) ×$($_.Count)" }) -join "`n") $st))
    } else {
        $c.Add((New-Check '穩定性' '程式閃退（7 天）' '沒有' '' 'ok'))
    }

    # --- 清理 ---
    $tempSize = [Cleaner.Fs]::DirSize($env:TEMP) + [Cleaner.Fs]::DirSize("$env:windir\Temp")
    $st = 'ok'; $fix = ''; $fl = ''
    if ($tempSize -ge 2GB) { $st = 'warn' }
    if ($tempSize -ge 100MB) { $fix = 'goto-junk'; $fl = '到垃圾清理' }
    $c.Add((New-Check '清理' '暫存檔' (Format-Size $tempSize) '「垃圾清理」還能清顯示卡、瀏覽器、Windows 更新的快取' $st $fix $fl))
    $rb = Get-RecycleBinSize
    $fix = ''; $fl = ''
    if ($rb -gt 0) { $fix = 'empty-recycle'; $fl = '清空資源回收筒' }
    $c.Add((New-Check '清理' '資源回收筒' (Format-Size $rb) '清空後就無法救回' 'info' $fix $fl))

    # --- 開機 ---
    $se = @(Get-StartupItems)
    $on = @($se | Where-Object { $_.Enabled })
    $st = 'ok'
    if ($on.Count -gt 8) { $st = 'warn' }
    $c.Add((New-Check '效能' '開機自動啟動' "$($on.Count) 個程式" (($on | Select-Object -First 6 | ForEach-Object { $_.Name }) -join '、') $st 'goto-startup' '管理'))

    # --- 更新（最慢，放最後）---
    $rebootPending = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
    (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
    if ($rebootPending) { $c.Add((New-Check '更新' '等待重新開機' '需要重開機' '有更新要重新開機才能完成' 'warn' 'reboot' '重新開機')) }
    try {
        $sess = New-Object -ComObject Microsoft.Update.Session
        $res = $sess.CreateUpdateSearcher().Search('IsInstalled=0 and IsHidden=0')
        $titles = @()
        foreach ($u in $res.Updates) { $titles += $u.Title }
        if ($titles.Count) {
            $c.Add((New-Check '更新' 'Windows Update' "$($titles.Count) 個待安裝" (($titles | Select-Object -First 4) -join "`n") 'warn' 'open-wu' '前往安裝'))
        } else {
            $c.Add((New-Check '更新' 'Windows Update' '已是最新' '' 'ok'))
        }
    } catch {
        $c.Add((New-Check '更新' 'Windows Update' '檢查失敗' '可能沒有網路，稍後再試' 'info' 'open-wu' '開啟 Windows Update'))
    }

    $c.ToArray()
}

function Invoke-Fix([string]$Id) {
    switch ($Id) {
        'empty-recycle' {
            Clear-RecycleBin -Force -ErrorAction SilentlyContinue
            return '資源回收筒已清空。'
        }
        'defender-update' {
            Update-MpSignature -ErrorAction Stop
            return '病毒定義檔已更新。'
        }
        'defender-scan' {
            Start-MpScan -ScanType QuickScan -ErrorAction Stop
            $t = @(Get-MpThreatDetection -ErrorAction SilentlyContinue | Where-Object { $_.InitialDetectionTime -gt (Get-Date).AddMinutes(-30) })
            if ($t.Count) { return "快速掃描完成，發現 $($t.Count) 筆威脅，請到 Windows 安全性查看。" }
            return '快速掃描完成，沒有發現威脅。'
        }
        default { return "不支援的動作：$Id" }
    }
}

# ============================================================
# 垃圾檔清理：只清「會自動重建」的暫存與快取，直接刪除（不放資源回收筒，放進去也只是換個地方佔空間）
#   安全原則：只清這裡寫死的資料夾「裡面」的檔案、不跟著連結走、太新的不動、使用中的自動略過
# ============================================================
if (-not ('Cleaner.Junk' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Collections.Generic;
namespace Cleaner {
    public class JunkItem {
        public bool Selected { get; set; }
        public string Id { get; set; }
        public string Group { get; set; }
        public string Name { get; set; }
        public string Note { get; set; }
        public string Warn { get; set; }
        public long Size { get; set; }
        public string SizeText { get; set; }
        public long Count { get; set; }
        public bool Admin { get; set; }
        public string Status { get; set; }
        // 畫面用的階段：空白、wait、run、done、skip、fail
        public string Phase { get; set; }
    }
    public static class Junk {
        // 回傳 [位元組, 檔案數, 略過數]
        public static long[] Measure(string root, double minHours, string pattern, bool recurse) { return Walk(root, minHours, pattern, recurse, false); }
        public static long[] Clean(string root, double minHours, string pattern, bool recurse) { return Walk(root, minHours, pattern, recurse, true); }
        // 磁碟根目錄、太短的路徑一律拒絕
        static bool Unsafe(string root) {
            if (string.IsNullOrEmpty(root)) return true;
            string full;
            try { full = Path.GetFullPath(root).TrimEnd('\\'); } catch { return true; }
            string pr = Path.GetPathRoot(full);
            if (pr == null || full.Length <= pr.TrimEnd('\\').Length + 3) return true;
            return false;
        }
        static long[] Walk(string root, double minHours, string pattern, bool recurse, bool delete) {
            long bytes = 0, files = 0, skipped = 0;
            if (Unsafe(root) || !Directory.Exists(root)) return new long[] { 0, 0, 0 };
            try { if ((File.GetAttributes(root) & FileAttributes.ReparsePoint) != 0) return new long[] { 0, 0, 0 }; } catch { return new long[] { 0, 0, 0 }; }
            DateTime limit = DateTime.UtcNow.AddHours(-minHours);
            List<string> dirs = new List<string>();
            Stack<string> stack = new Stack<string>();
            stack.Push(root);
            while (stack.Count > 0) {
                string d = stack.Pop();
                try {
                    foreach (string f in Directory.EnumerateFiles(d, string.IsNullOrEmpty(pattern) ? "*" : pattern)) {
                        try {
                            FileInfo fi = new FileInfo(f);
                            FileAttributes a = fi.Attributes;
                            if ((a & FileAttributes.ReparsePoint) != 0) continue;
                            if (fi.LastWriteTimeUtc > limit) continue;
                            long len = fi.Length;
                            if (delete) {
                                try {
                                    if ((a & FileAttributes.ReadOnly) != 0) fi.Attributes = FileAttributes.Normal;
                                    fi.Delete();
                                    bytes += len; files++;
                                } catch { skipped++; }
                            } else { bytes += len; files++; }
                        } catch { skipped++; }
                    }
                    if (recurse) {
                        foreach (string s in Directory.EnumerateDirectories(d)) {
                            try { if ((File.GetAttributes(s) & FileAttributes.ReparsePoint) != 0) continue; } catch { continue; }
                            stack.Push(s); dirs.Add(s);
                        }
                    }
                } catch { skipped++; }
            }
            if (delete) {
                // 清空的子資料夾也拿掉（最外層的資料夾本身留著，程式會用到）
                dirs.Sort((x, y) => y.Length.CompareTo(x.Length));
                foreach (string s in dirs) {
                    try {
                        if (Directory.GetCreationTimeUtc(s) > limit) continue;
                        using (IEnumerator<string> e = Directory.EnumerateFileSystemEntries(s).GetEnumerator()) { if (e.MoveNext()) continue; }
                        Directory.Delete(s, false);
                    } catch { }
                }
            }
            return new long[] { bytes, files, skipped };
        }
    }
}
'@
}

# 一個要清的位置：資料夾、只清幾小時以前的、檔名樣式、要不要往下層
function New-JunkTarget([string]$Dir, [double]$MinHours = 0, [string]$Pattern = '*', [bool]$Recurse = $true) {
    if (-not $Dir) { return }
    $t = @{ Dir = $Dir.TrimEnd('\'); MinHours = $MinHours; Pattern = $Pattern; Recurse = $Recurse }
    if (Get-JunkTargetBlock $t) { return }
    $t
}
# 整個往下清的位置不能是這些大資料夾本身（萬一環境變數被改成奇怪的值，例如 TEMP 指到使用者資料夾）
function Get-JunkTargetBlock($T) {
    $d = "$($T.Dir)".TrimEnd('\')
    if ($d -notmatch '^[a-zA-Z]:\\.+') { return '不是完整的資料夾路徑' }
    if (-not $T.Recurse -and $T.Pattern -ne '*') { return $null }   # 只清特定檔名（例如 MEMORY.DMP）
    $big = @($env:windir, "$env:windir\System32", "$env:windir\SysWOW64", $env:USERPROFILE, $env:APPDATA, $env:LOCALAPPDATA, "$env:USERPROFILE\AppData",
        "$env:USERPROFILE\AppData\LocalLow", $env:ProgramData, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:PUBLIC, (Split-Path $env:USERPROFILE),
        [Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('MyDocuments'), "$env:USERPROFILE\Downloads", [Environment]::GetFolderPath('MyPictures'),
        [Environment]::GetFolderPath('MyVideos'), [Environment]::GetFolderPath('MyMusic'), "$env:USERPROFILE\OneDrive") | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') }
    if ($big -contains $d) { return '這是重要的大資料夾，不會整個清' }
    foreach ($b in @([Environment]::GetFolderPath('MyDocuments'), [Environment]::GetFolderPath('Desktop'), "$env:USERPROFILE\OneDrive", "$env:USERPROFILE\Downloads") | Where-Object { $_ }) {
        if ($d.StartsWith("$($b.TrimEnd('\'))\", [StringComparison]::OrdinalIgnoreCase)) { return '個人檔案的資料夾，不會清' }
    }
    $null
}
# 瀏覽器：每個設定檔的 Cache、Code Cache、GPUCache（不碰密碼、Cookie、歷史紀錄、擴充功能）
function Get-BrowserCacheDirs {
    $la = $env:LOCALAPPDATA
    foreach ($b in "$la\Google\Chrome\User Data", "$la\Microsoft\Edge\User Data", "$la\BraveSoftware\Brave-Browser\User Data", "$la\Vivaldi\User Data", "$la\Chromium\User Data") {
        if (-not [IO.Directory]::Exists($b)) { continue }
        foreach ($d in [IO.Directory]::GetDirectories($b)) {
            $leaf = Split-Path $d -Leaf
            if ($leaf -notmatch '^(Default|Profile \d+|Guest Profile|System Profile)$') { continue }
            foreach ($c in 'Cache', 'Code Cache', 'GPUCache', 'DawnCache', 'DawnGraphiteCache', 'DawnWebGPUCache') { if ([IO.Directory]::Exists("$d\$c")) { "$d\$c" } }
        }
        foreach ($c in 'ShaderCache', 'GrShaderCache', 'GraphiteDawnCache') { if ([IO.Directory]::Exists("$b\$c")) { "$b\$c" } }
    }
    foreach ($o in "$la\Opera Software\Opera Stable", "$la\Opera Software\Opera GX Stable") {
        foreach ($c in 'Cache', 'Code Cache', 'GPUCache') { if ([IO.Directory]::Exists("$o\$c")) { "$o\$c" } }
    }
    $ff = "$la\Mozilla\Firefox\Profiles"
    if ([IO.Directory]::Exists($ff)) { foreach ($d in [IO.Directory]::GetDirectories($ff)) { if ([IO.Directory]::Exists("$d\cache2")) { "$d\cache2" } } }
}
# 其他程式的快取：只認 Chromium / Electron 固定格式的快取資料夾（名字叫 Cache 不代表能丟，例如聊天軟體的圖片）
function Get-AppCacheDirs {
    $skip = '^(Google|Microsoft|BraveSoftware|Vivaldi|Chromium|Opera Software|Mozilla|Packages|Temp|Clarity|Application Data|History|Temporary Internet Files)$'
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($root in @($env:APPDATA, $env:LOCALAPPDATA)) {
        if (-not $root -or -not [IO.Directory]::Exists($root)) { continue }
        foreach ($app in [IO.Directory]::GetDirectories($root)) {
            $leaf = Split-Path $app -Leaf
            if ($leaf -match $skip) { continue }
            try { if ([IO.File]::GetAttributes($app) -band [IO.FileAttributes]::ReparsePoint) { continue } } catch { continue }
            $cands = @($app)
            try { $cands += @([IO.Directory]::GetDirectories($app) | Where-Object { -not ([IO.File]::GetAttributes($_) -band [IO.FileAttributes]::ReparsePoint) }) } catch { }
            foreach ($d in $cands) {
                $found = @()
                if ([IO.Directory]::Exists("$d\Cache\Cache_Data")) { $found += "$d\Cache" }
                foreach ($c in 'Code Cache', 'GPUCache', 'DawnCache', 'DawnGraphiteCache', 'DawnWebGPUCache') { if ([IO.Directory]::Exists("$d\$c")) { $found += "$d\$c" } }
                foreach ($f in $found) { $out.Add([pscustomobject]@{ App = $leaf; Dir = $f }) }
            }
        }
    }
    $out
}

# 所有類別（$All：連目前不存在的也列，測試用）
function Get-JunkDefs([switch]$All) {
    $la = $env:LOCALAPPDATA; $w = $env:windir; $pd = $env:ProgramData
    $defs = New-Object System.Collections.Generic.List[object]
    function Add-Def($Id, $Group, $Name, $Note, $Targets, [bool]$Admin = $false, [bool]$Sel = $true, [string]$Warn = '', [string]$Special = '') {
        $defs.Add(@{ Id = $Id; Group = $Group; Name = $Name; Note = $Note; Targets = @($Targets | Where-Object { $_ }); Admin = $Admin; Sel = $Sel; Warn = $Warn; Special = $Special })
    }
    Add-Def 'user-temp' '系統' '暫存檔' '一天內的不動' @(New-JunkTarget $env:TEMP 24)
    Add-Def 'win-temp' '系統' 'Windows 暫存檔' 'Windows 和安裝程式留下的暫存檔；一天內的不動' @(New-JunkTarget "$w\Temp" 24) $true
    Add-Def 'thumb' '系統' '縮圖快取' '檔案總管的圖片縮圖，用到時會重新產生' @(New-JunkTarget "$la\Microsoft\Windows\Explorer" 0 'thumbcache_*.db' $false)
    Add-Def 'crash' '系統' '當機紀錄' '程式當掉時留下的紀錄檔和記憶體傾印' @(
        (New-JunkTarget "$la\CrashDumps"), (New-JunkTarget "$la\Microsoft\Windows\WER\ReportArchive"), (New-JunkTarget "$la\Microsoft\Windows\WER\ReportQueue"))
    Add-Def 'crash-sys' '系統' '系統當機紀錄' '藍屏和錯誤紀錄' @(
        (New-JunkTarget "$pd\Microsoft\Windows\WER\ReportArchive"), (New-JunkTarget "$pd\Microsoft\Windows\WER\ReportQueue"), (New-JunkTarget "$pd\Microsoft\Windows\WER\Temp"),
        (New-JunkTarget "$w\Minidump"), (New-JunkTarget "$w\LiveKernelReports" 0 '*.dmp'), (New-JunkTarget $w 0 'MEMORY.DMP' $false)) $true
    Add-Def 'wu' '系統' 'Windows 更新的下載檔' '已裝好的更新檔，三天內的不動' @(New-JunkTarget "$w\SoftwareDistribution\Download" 72) $true
    Add-Def 'do' '系統' '傳遞最佳化快取' 'Windows 更新分享給其他電腦用的快取' @() $true $true '' 'do'
    Add-Def 'cbs' '系統' '系統更新記錄檔' 'Windows 更新留下的舊記錄檔（壓縮過的備份）' @((New-JunkTarget "$w\Logs\CBS" 24 'CbsPersist_*' $false), (New-JunkTarget "$w\Logs\DISM" 24 '*.log.bak' $false)) $true
    Add-Def 'components' '系統' 'Windows 更新的舊元件' '被新版取代的系統元件，要幾分鐘' @() $true $false '清完後，已經裝好的 Windows 更新就不能解除安裝' 'components'
    if ($All -or @(Get-WindowsOldDirs).Count) {
        Add-Def 'winold' '系統' '舊版 Windows' '大型更新後留下的舊系統（Windows.old）' @() $true $false '刪掉後就不能退回舊版 Windows' 'winold'
    }

    $gpu = @("$la\NVIDIA\DXCache", "$la\NVIDIA\GLCache", "$env:USERPROFILE\AppData\LocalLow\NVIDIA\PerDriverVersion\DXCache", "$env:USERPROFILE\AppData\LocalLow\NVIDIA\PerDriverVersion\GLCache",
        "$la\AMD\DxCache", "$la\AMD\DxcCache", "$la\AMD\GLCache", "$la\AMD\VkCache", "$la\D3DSCache", "$la\Intel\ShaderCache")
    Add-Def 'gpu' '遊戲與顯示卡' '顯示卡著色器快取' '遊戲第一次開會重建' @($gpu | ForEach-Object { New-JunkTarget $_ })
    Add-Def 'steam-shader' '遊戲與顯示卡' 'Steam 遊戲著色器快取' '會重新下載，遊戲第一次開較慢' @(Get-SteamLibraries | ForEach-Object { New-JunkTarget "$_\shadercache" }) $false $false

    Add-Def 'browser' '瀏覽器與程式' '瀏覽器快取' '不會動密碼、Cookie、歷史紀錄' @(Get-BrowserCacheDirs | ForEach-Object { New-JunkTarget $_ })
    $apps = @(Get-AppCacheDirs)
    $names = @($apps | ForEach-Object { $_.App } | Select-Object -Unique)
    $an = ($names | Select-Object -First 4) -join '、'; if ($names.Count -gt 4) { $an += " 等 $($names.Count) 個程式" }
    $note = '程式內建瀏覽器的網頁快取，會自動重建'; if ($an) { $note = "$an 的網頁快取，會自動重建" }
    Add-Def 'app-cache' '瀏覽器與程式' '程式快取' $note @($apps | ForEach-Object { New-JunkTarget $_.Dir })
    Add-Def 'dev-cache' '瀏覽器與程式' '開發工具下載快取' 'pip、npm 等安裝套件時留下的下載檔，需要時會重新下載' @(
        (New-JunkTarget "$la\pip\Cache"), (New-JunkTarget "$la\npm-cache\_cacache"), (New-JunkTarget "$la\Yarn\Cache"), (New-JunkTarget "$la\NuGet\v3-cache"), (New-JunkTarget "$la\go-build"))
    Add-Def 'recycle' '其他' '資源回收筒' '你刪掉的檔案' @() $false $false '清空後，復原紀錄就放不回去' 'recycle'
    $defs
}

# 資源回收筒裡「被刪掉的東西」的大小：只算 $R（內容）和 $I（原本位置）開頭的，
# 不算每個資料夾都有的 desktop.ini（那是 Windows 自己的設定檔，不然永遠不會是 0）
function Get-RecycleBinSize {
    [long]$t = 0
    foreach ($s in (Get-RecycleBinFolders)) {
        try {
            foreach ($e in [IO.Directory]::EnumerateFileSystemEntries($s, '$*')) {
                $leaf = [IO.Path]::GetFileName($e)
                # $I 是「原本在哪裡」的小卡片：內容（$R）已經不在的孤兒卡片不算，Windows 自己的清空也清不掉它
                if ($leaf.StartsWith('$I') -and -not (Test-Path -LiteralPath (Join-Path $s ('$R' + $leaf.Substring(2))))) { continue }
                if ([IO.Directory]::Exists($e)) { $t += [Cleaner.Fs]::DirSize($e) } else { $t += (New-Object IO.FileInfo $e).Length }
            }
        } catch { }
    }
    $t
}
# 目前使用者讀得到的每個磁碟的資源回收筒資料夾（別的使用者的讀不到，略過）
function Get-RecycleBinFolders {
    foreach ($d in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
        $p = Join-Path $d.Root '$Recycle.Bin'
        if (-not [IO.Directory]::Exists($p)) { continue }
        try { foreach ($s in [IO.Directory]::GetDirectories($p)) { try { [void][IO.Directory]::GetFiles($s, 'desktop.ini'); $s } catch { } } } catch { }
    }
}
# 清空後還留著的孤兒卡片（內容早就不在了，沒有東西可以救回）
function Remove-OrphanRecycleInfo {
    foreach ($s in (Get-RecycleBinFolders)) {
        try {
            foreach ($f in [IO.Directory]::GetFiles($s, '$I*')) {
                $leaf = [IO.Path]::GetFileName($f)
                if (-not (Test-Path -LiteralPath (Join-Path $s ('$R' + $leaf.Substring(2))))) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
            }
        } catch { }
    }
}
# 資料夾不存在＝沒東西（算讀得到）；存在但列不出內容＝沒權限
function Test-JunkReadable([string]$Dir) {
    if (-not [IO.Directory]::Exists($Dir)) { return $true }
    try { $e = [IO.Directory]::EnumerateFileSystemEntries($Dir).GetEnumerator(); [void]$e.MoveNext(); $e.Dispose(); $true } catch { $false }
}
function Get-WindowsOldDirs { @('Windows.old', '$Windows.~BT', '$Windows.~WS') | ForEach-Object { "$env:SystemDrive\$_" } | Where-Object { [IO.Directory]::Exists($_) } }

# 掃描：每一類可以清多少
function Find-Junk {
    $admin = Test-IsAdmin
    foreach ($d in (Get-JunkDefs)) {
        $size = 0; $count = 0
        switch ($d.Special) {
            'do' { try { $size = [long](Get-DeliveryOptimizationPerfSnap -ErrorAction Stop -WarningAction SilentlyContinue).CacheSizeBytes } catch { } }
            'recycle' { $size = Get-RecycleBinSize }
            'winold' { foreach ($p in (Get-WindowsOldDirs)) { $size += [Cleaner.Fs]::DirSize($p) } }
            default { foreach ($t in $d.Targets) { $m = [Cleaner.Junk]::Measure($t.Dir, $t.MinHours, $t.Pattern, $t.Recurse); $size += $m[0]; $count += $m[1] } }
        }
        # 沒權限讀不到，不代表是空的（讀得到而且是空的，就是已經清乾淨了）
        $unknown = ($d.Admin -and -not $admin -and $size -le 0 -and -not $d.Special -and @($d.Targets | Where-Object { -not (Test-JunkReadable $_.Dir) }).Count)
        if ($size -le 0 -and -not $unknown -and $d.Special -notin 'components', 'winold') { continue }   # 沒東西可清的不列
        $note = $d.Note
        if ($d.Admin -and -not $admin) { $note = "需要權限・$note" }
        $sz = Format-Size $size
        if ($d.Special -eq 'components') { $sz = '清完才知道' } elseif ($unknown) { $sz = '需要權限' }
        New-Object Cleaner.JunkItem -Property @{
            Selected = $d.Sel; Id = $d.Id; Group = $d.Group; Name = $d.Name; Note = $note; Warn = $d.Warn
            Size = $size; SizeText = $sz; Count = $count; Admin = $d.Admin; Status = ''; Phase = ''
        }
    }
}

# 清理選取的類別；回傳每一類的結果（Freed：清掉的位元組）
function Invoke-JunkClean([string[]]$Ids) {
    $admin = Test-IsAdmin
    $defs = @{}; foreach ($d in (Get-JunkDefs)) { $defs[$d.Id] = $d }
    $sysDrive = New-Object IO.DriveInfo $env:SystemDrive
    foreach ($id in $Ids) {
        $d = $defs[$id]
        if (-not $d) { continue }
        $r = [pscustomobject]@{ Id = $id; Name = $d.Name; Freed = [long]0; Deleted = [long]0; Skipped = [long]0; Status = '已清理'; Message = '' }
        if ($d.Admin -and -not $admin) { $r.Status = '略過'; $r.Message = '需要系統管理員權限'; $r; continue }
        try {
            $before = $sysDrive.AvailableFreeSpace
            $rbBefore = 0; if ($d.Special -eq 'recycle') { $rbBefore = Get-RecycleBinSize }   # 資源回收筒可能在別的磁碟，直接算它自己
            switch ($d.Special) {
                'do' { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop }
                'recycle' {
                    try { Clear-RecycleBin -Force -ErrorAction Stop } catch { if (Get-RecycleBinSize) { throw } }   # 本來就是空的時候會報錯，不算失敗
                    Remove-OrphanRecycleInfo
                }
                'components' {
                    $p = Start-Process "$env:windir\System32\dism.exe" -ArgumentList '/Online', '/Cleanup-Image', '/StartComponentCleanup', '/Quiet' -WindowStyle Hidden -Wait -PassThru
                    if ($p.ExitCode -ne 0) { throw "Windows 清理工具回報錯誤（代碼 $($p.ExitCode)）" }
                }
                'winold' {
                    foreach ($p in (Get-WindowsOldDirs)) {
                        # 舊系統的檔案權限屬於 TrustedInstaller，要先取得擁有權才刪得掉
                        & takeown.exe /F $p /R /A /D Y 2>&1 | Out-Null
                        & icacls.exe $p /grant '*S-1-5-32-544:F' /T /C /Q 2>&1 | Out-Null
                        & cmd.exe /c "rd /s /q `"$p`"" 2>&1 | Out-Null
                        if ([IO.Directory]::Exists($p)) { $r.Message = '部分檔案正在使用中，重開機後再清一次' }
                    }
                }
                default {
                    foreach ($t in $d.Targets) {
                        if (Get-JunkTargetBlock $t) { continue }   # 刪之前再檢查一次
                        $m = [Cleaner.Junk]::Clean($t.Dir, $t.MinHours, $t.Pattern, $t.Recurse)
                        $r.Freed += $m[0]; $r.Deleted += $m[1]; $r.Skipped += $m[2]
                    }
                }
            }
            if ($d.Special -eq 'recycle') { $r.Freed = [Math]::Max([long]0, $rbBefore - (Get-RecycleBinSize)) }
            elseif ($d.Special) { $r.Freed = [Math]::Max([long]0, (New-Object IO.DriveInfo $env:SystemDrive).AvailableFreeSpace - $before) }   # DriveInfo 不會自己更新，要重新讀一次
            if ($r.Skipped -and -not $r.Message) { $r.Message = "$($r.Skipped) 個正在使用中，已略過" }
        } catch {
            $r.Status = '失敗'; $r.Message = Get-FriendlyError $_.Exception.Message
        }
        $r
    }
}

# ============================================================
# 開機啟動項
# ============================================================
function Get-ApprovedState([string]$Key, [string]$Name) {
    $v = (Get-ItemProperty -LiteralPath $Key -Name $Name -ErrorAction SilentlyContinue).$Name
    if ($v -is [byte[]] -and $v.Length -gt 0) { return (($v[0] -band 1) -eq 0) }
    return $true
}

function Get-StartupItems {
    $list = New-Object System.Collections.Generic.List[object]
    $defs = @(
        @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run', '目前使用者'),
        @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run', '所有使用者'),
        @('HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32', '所有使用者（32 位元）')
    )
    foreach ($d in $defs) {
        foreach ($v in (Get-RegValues $d[0])) {
            $en = Get-ApprovedState $d[1] $v.Name
            $list.Add((New-Object Cleaner.StartupEntry -Property @{
                        Name = $v.Name; Command = "$($v.Value)"; Scope = $d[2]; ApprovedKey = $d[1]; ValueName = $v.Name; Enabled = $en; Original = $en
                    }))
        }
    }
    $shell = $null
    try { $shell = New-Object -ComObject WScript.Shell } catch { }
    $folders = @(
        @([Environment]::GetFolderPath('Startup'), 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder', '啟動資料夾'),
        @([Environment]::GetFolderPath('CommonStartup'), 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder', '啟動資料夾（所有使用者）')
    )
    foreach ($d in $folders) {
        if (-not $d[0] -or -not (Test-Path -LiteralPath $d[0])) { continue }
        foreach ($f in (Get-ChildItem -LiteralPath $d[0] -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' })) {
            $cmd = $f.FullName
            if ($f.Extension -eq '.lnk' -and $shell) { try { $cmd = $shell.CreateShortcut($f.FullName).TargetPath } catch { } }
            $en = Get-ApprovedState $d[1] $f.Name
            $list.Add((New-Object Cleaner.StartupEntry -Property @{
                        Name = $f.BaseName; Command = "$cmd"; Scope = $d[2]; ApprovedKey = $d[1]; ValueName = $f.Name; Enabled = $en; Original = $en
                    }))
        }
    }
    $list.ToArray()
}

function Set-StartupState($Entry, [bool]$Enabled) {
    if (-not (Test-Path -LiteralPath $Entry.ApprovedKey)) { New-Item -Path $Entry.ApprovedKey -Force -ErrorAction Stop | Out-Null }
    $b = New-Object byte[] 12
    if ($Enabled) { $b[0] = 2 } else { $b[0] = 3; [BitConverter]::GetBytes((Get-Date).ToFileTime()).CopyTo($b, 4) }
    Set-ItemProperty -LiteralPath $Entry.ApprovedKey -Name $Entry.ValueName -Value $b -Type Binary -ErrorAction Stop
}

# ============================================================
# 空間分析
# ============================================================
function Get-FolderSizes([string]$Path) {
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($d in (Get-ChildItem -LiteralPath $Path -Directory -Force -ErrorAction SilentlyContinue)) {
        if ($d.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        $rows.Add((New-Object Cleaner.SizeRow -Property @{ Name = $d.Name; Path = $d.FullName; Size = [Cleaner.Fs]::DirSize($d.FullName) }))
    }
    $fileSum = (Get-ChildItem -LiteralPath $Path -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    if ($fileSum -gt 0) { $rows.Add((New-Object Cleaner.SizeRow -Property @{ Name = '（這一層的檔案）'; Path = ''; Size = [long]$fileSum })) }
    $max = ($rows | Measure-Object Size -Maximum).Maximum
    foreach ($r in $rows) {
        $r.SizeText = Format-Size $r.Size
        if ($max -gt 0) { $r.Bar = 100.0 * $r.Size / $max }
    }
    $rows | Sort-Object Size -Descending
}
