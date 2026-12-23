# StreamMenu_MSC.ps1 - By TyRaS-SW
# External streamer menu for TachyCapture (WPF GUI, IPC over named pipe)
# Requires mpv launched with --input-ipc-server=\\.\pipe\tachycapture-socket
# Translations: EXTAPP_<lang>.dat (keys "02_")

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

# ============================================================
# Native interop
# ============================================================
# Temp files of this tool (including the C# compiled below) go to portable_config\temp\tools\<PID>; see data\modules\msc_temp.ps1.
try { if ($PSScriptRoot) { . (Join-Path $PSScriptRoot '..\modules\msc_temp.ps1') } } catch { }
# Taskbar icon helper (data\modules\msc_taskbar_icon.ps1): window icon + AppID/relaunch icon, used by Enable-MscTaskbarIcon before ShowDialog.
try { if ($PSScriptRoot) { foreach ($mscTb in @((Join-Path $PSScriptRoot '..\modules\msc_taskbar_icon.ps1'), (Join-Path $PSScriptRoot 'data\modules\msc_taskbar_icon.ps1'), (Join-Path $PSScriptRoot 'modules\msc_taskbar_icon.ps1'), (Join-Path $PSScriptRoot 'msc_taskbar_icon.ps1'))) { if (Test-Path -LiteralPath $mscTb) { . $mscTb; break } } } } catch { }
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public class StreamMenuNative {
    [DllImport("shell32.dll", SetLastError = true)]
    public static extern void SetCurrentProcessExplicitAppUserModelID(
        [MarshalAs(UnmanagedType.LPWStr)] string AppID);

    [DllImport("user32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern IntPtr LoadImage(IntPtr hinst, string lpszName, uint uType,
                                          int cxDesired, int cyDesired, uint fuLoad);

    public const uint IMAGE_ICON      = 1;
    public const uint LR_LOADFROMFILE = 0x00000010;
    public const uint LR_DEFAULTSIZE  = 0x00000040;
    public const uint WM_SETICON      = 0x0080;
    public const int  ICON_SMALL      = 0;
    public const int  ICON_BIG        = 1;

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool IsIconic(IntPtr hWnd);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool BringWindowToTop(IntPtr hWnd);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, IntPtr ProcessId);

    [DllImport("kernel32.dll")]
    public static extern uint GetCurrentThreadId();

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);

    public const int SW_RESTORE = 9;
    public const int SW_SHOW    = 5;

    public static bool BringProcessToForeground(string processName) {
        try {
            System.Diagnostics.Process[] procs =
                System.Diagnostics.Process.GetProcessesByName(processName);
            foreach (var p in procs) {
                IntPtr h = p.MainWindowHandle;
                if (h == IntPtr.Zero) continue;
                if (IsIconic(h)) ShowWindow(h, SW_RESTORE);

                IntPtr fg = GetForegroundWindow();
                if (fg == h) return true;

                uint fgThread     = GetWindowThreadProcessId(fg, IntPtr.Zero);
                uint targetThread = GetWindowThreadProcessId(h, IntPtr.Zero);
                uint curThread    = GetCurrentThreadId();

                if (fgThread     != curThread) AttachThreadInput(curThread, fgThread,     true);
                if (targetThread != curThread) AttachThreadInput(curThread, targetThread, true);

                BringWindowToTop(h);
                ShowWindow(h, SW_SHOW);
                bool ok = SetForegroundWindow(h);

                if (targetThread != curThread) AttachThreadInput(curThread, targetThread, false);
                if (fgThread     != curThread) AttachThreadInput(curThread, fgThread,     false);

                return ok;
            }
        } catch { }
        return false;
    }
}
"@

$script:ShortcutCreatorLoaded = $false
function Initialize-ShortcutCreator {
    if ($script:ShortcutCreatorLoaded) { return }
    Add-Type -TypeDefinition @"
    using System;
    using System.Runtime.InteropServices;
    using System.Text;

    public static class ShortcutCreator {
        [ComImport, Guid("00021401-0000-0000-C000-000000000046")]
        private class ShellLink { }

        [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("000214F9-0000-0000-C000-000000000046")]
        private interface IShellLink {
            void GetPath([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder pszFile, int cchMaxPath, out IntPtr pfd, int fFlags);
            void GetIDList(out IntPtr ppidl);
            void SetIDList(IntPtr pidl);
            void GetDescription([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder pszName, int cchMaxName);
            void SetDescription([MarshalAs(UnmanagedType.LPWStr)] string pszName);
            void GetWorkingDirectory([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder pszDir, int cchMaxPath);
            void SetWorkingDirectory([MarshalAs(UnmanagedType.LPWStr)] string pszDir);
            void GetArguments([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder pszArgs, int cchMaxPath);
            void SetArguments([MarshalAs(UnmanagedType.LPWStr)] string pszArgs);
            void GetHotkey(out short pwHotkey);
            void SetHotkey(short wHotkey);
            void GetShowCmd(out int piShowCmd);
            void SetShowCmd(int iShowCmd);
            void GetIconLocation([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder pszIconPath, int cchIconPath, out int piIcon);
            void SetIconLocation([MarshalAs(UnmanagedType.LPWStr)] string pszIconPath, int iIcon);
            void SetRelativePath([MarshalAs(UnmanagedType.LPWStr)] string pszPathRel, int dwReserved);
            void Resolve(IntPtr hwnd, int fFlags);
            void SetPath([MarshalAs(UnmanagedType.LPWStr)] string pszFile);
        }

        [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("0000010B-0000-0000-C000-000000000046")]
        private interface IPersistFile {
            void GetClassID(out Guid pClassID);
            void IsDirty();
            void Load([MarshalAs(UnmanagedType.LPWStr)] string pszFileName, int dwMode);
            void Save([MarshalAs(UnmanagedType.LPWStr)] string pszFileName, bool fRemember);
            void SaveCompleted([MarshalAs(UnmanagedType.LPWStr)] string pszFileName);
            void GetCurFile([MarshalAs(UnmanagedType.LPWStr)] out string ppszFileName);
        }

        public static bool Create(string lnkPath, string targetPath, string arguments,
                                  string workingDir, string iconPath, int iconIndex, string description) {
            try {
                Type shellLinkType = Type.GetTypeFromCLSID(new Guid("00021401-0000-0000-C000-000000000046"));
                object shellLink = Activator.CreateInstance(shellLinkType);
                IShellLink link = (IShellLink)shellLink;
                IPersistFile persist = (IPersistFile)shellLink;

                link.SetPath(targetPath);
                if (!string.IsNullOrEmpty(arguments)) link.SetArguments(arguments);
                if (!string.IsNullOrEmpty(workingDir)) link.SetWorkingDirectory(workingDir);
                if (!string.IsNullOrEmpty(iconPath)) link.SetIconLocation(iconPath, iconIndex);
                if (!string.IsNullOrEmpty(description)) link.SetDescription(description);

                persist.Save(lnkPath, true);
                Marshal.ReleaseComObject(shellLink);
                return true;
            } catch {
                return false;
            }
        }
    }
"@
    $script:ShortcutCreatorLoaded = $true
}

try {
    [StreamMenuNative]::SetCurrentProcessExplicitAppUserModelID("TyRaS-SW.TachyCapture.StreamMenu")
} catch { }

# ============================================================
# Single instance guard
# ============================================================
$script:SingleInstanceMutex = $null
try {
    $createdNew = $false
    $script:SingleInstanceMutex = New-Object System.Threading.Mutex(
        $true, "TachyCapture_StreamMenu_SingleInstance", [ref]$createdNew)
    if (-not $createdNew) { exit 0 }
} catch { }

# ============================================================
# Paths
# ============================================================
$script:RootDir      = (Get-Item (Join-Path $PSScriptRoot "..\..")).FullName
# Import settings from an older layout before reading them
if (-not (Test-Path (Join-Path $script:RootDir "user\.migrated3"))) {
    try { & (Join-Path $script:RootDir "data\modules\msc_migrate.ps1") -Root $script:RootDir } catch {}
}
$script:MenuConfPath = Join-Path $script:RootDir "menu.conf"
$script:LangDir      = Join-Path $script:RootDir "data/lang"
$script:OSDLangFile  = Join-Path $script:RootDir "user\OSDLang.dat"
$script:LangListFile = Join-Path $script:LangDir "language_list.dat"
$script:IconPath     = Join-Path $script:RootDir "data\icon\stmenumsc.ico"
$script:ToolsDir     = Join-Path $script:RootDir "tools"
$script:VbsPath      = Join-Path $script:ToolsDir "MSC_StreamMenu.vbs"

# ============================================================
# Language system
# ============================================================
function Get-CurrentLanguage {
    if (-not (Test-Path $script:OSDLangFile)) { return "en" }
    try {
        $content = [System.IO.File]::ReadAllText($script:OSDLangFile, [System.Text.Encoding]::UTF8)
        $content = $content.Trim().TrimStart([char]0xFEFF)
        if ($content -eq "") { return "en" }
        return $content
    } catch { return "en" }
}

function Set-CurrentLanguage {
    param([string]$Lang)
    try {
        [System.IO.File]::WriteAllText($script:OSDLangFile, $Lang, (New-Object System.Text.UTF8Encoding($false)))
        return $true
    } catch { return $false }
}

function Get-AvailableLanguages {
    $defaults = @("en")
    if (-not (Test-Path $script:LangListFile)) { return $defaults }
    $langs = @()
    try {
        foreach ($line in [System.IO.File]::ReadAllLines($script:LangListFile, [System.Text.Encoding]::UTF8)) {
            $clean = $line.Trim().TrimStart([char]0xFEFF)
            if ($clean -ne "" -and -not $clean.StartsWith("#")) { $langs += $clean }
        }
    } catch { }
    if ($langs.Count -eq 0) { return $defaults }
    return $langs
}

$script:LangDict = @{}
$script:CurrentLang = "en"

function Load-LangDict {
    param([string]$Lang)
    $script:LangDict = @{}
    foreach ($l in @($Lang, "en")) {
        $file = Join-Path $script:LangDir "EXTAPP_$l.dat"
        if (-not (Test-Path $file)) { continue }
        try {
            $content = [System.IO.File]::ReadAllText($file, [System.Text.Encoding]::UTF8)
            foreach ($line in ($content -split "`r?`n")) {
                $line = $line.Trim().TrimStart([char]0xFEFF)
                if ($line -eq "" -or $line.StartsWith("#")) { continue }
                $eq = $line.IndexOf("=")
                if ($eq -lt 1) { continue }
                $k = $line.Substring(0, $eq).Trim()
                $v = $line.Substring($eq + 1).Trim()
                if (-not $script:LangDict.ContainsKey($k)) { $script:LangDict[$k] = $v }
            }
        } catch { }
    }
}

# Resolve a translation key.
# Keys used by this app are stored as "02_<Key>"; "shared_<Key>" is also accepted for
# texts moved to the shared block. If nothing matches, the raw key is returned so the
# UI still shows something instead of an empty string.
function T {
    param([string]$Key)
    if ($script:LangDict.ContainsKey($Key)) { return $script:LangDict[$Key] }
    if ($Key -match '^\d\d_(.+)$') {
        $base = $Matches[1]
        foreach ($k in @("shared_$base", "SHARED_$base", $base)) {
            if ($script:LangDict.ContainsKey($k)) { return $script:LangDict[$k] }
        }
    }
    return $Key
}

function Get-OSDMessage {
    param([string]$Key)
    $lang = Get-CurrentLanguage
    $msgFile = Join-Path $script:LangDir "OSDMSG_$lang.dat"
    if (-not (Test-Path $msgFile)) { $msgFile = Join-Path $script:LangDir "OSDMSG_en.dat" }
    if (-not (Test-Path $msgFile)) { return $Key }
    try {
        $content = [System.IO.File]::ReadAllText($msgFile, [System.Text.Encoding]::UTF8)
        foreach ($line in ($content -split "`r?`n")) {
            $line = $line.Trim()
            if ($line -eq "" -or $line.StartsWith("#")) { continue }
            $eq = $line.IndexOf("=")
            if ($eq -lt 1) { continue }
            $k = $line.Substring(0, $eq).Trim()
            $v = $line.Substring($eq + 1).Trim()
            if ($k -eq $Key) { return $v }
        }
    } catch { }
    return $Key
}

# ============================================================
# menu.conf parser (handles the CROPS section)
# ============================================================
function Get-MenuItems {
    param([string]$MenuFile, [string]$RootKeyword)
    $items = [System.Collections.ArrayList]::new()
    if (-not (Test-Path $MenuFile)) { return $items }
    . (Join-Path $script:RootDir 'data\modules\msc_menu.ps1')
    $lines = Get-MscMenuLines $script:RootDir $MenuFile
    $inSection = $false
    foreach ($rawLine in $lines) {
        if ([string]::IsNullOrWhiteSpace($rawLine)) { continue }
        $rest = $rawLine; $lead = ""
        while ($rest.Length -gt 0 -and ($rest[0] -eq ' ' -or $rest[0] -eq "`t")) {
            $lead += $rest[0]; $rest = $rest.Substring(1)
        }
        
        if ($lead.Length -eq 0) {
            $isHeader = $false
            $header = ""
            if ($rest -match "([A-Z][A-Z\s]+)\s*$") {
                $header = $matches[1].Trim()
                $isHeader = $true
            }
            
            if ($isHeader) {
                if ($header -eq $RootKeyword) {
                    $inSection = $true
                } elseif ($inSection -and $RootKeyword -eq "CROPS" -and ($header -eq "NSO" -or $header -eq "Special")) {
                    # Keep the CROPS section active so its NSO and Special subsections are read
                    $inSection = $true
                } else {
                    $inSection = $false
                }
            } else {
                $inSection = $false
            }
            continue
        }
        
        if (-not $inSection) { continue }
        $parts = $rest -split "`t"
        if ($parts.Count -lt 2) { continue }
        $label = $parts[0].Trim()
        $command = $parts[1].Trim()
        $disabled = $false
        for ($j = 2; $j -lt $parts.Count; $j++) {
            if ($parts[$j].Trim() -eq "disabled=true") { $disabled = $true }
        }
        if ($disabled) { continue }
        if ([string]::IsNullOrEmpty($command)) { continue }
        [void]$items.Add([PSCustomObject]@{ Label = $label; Command = $command })
    }
    return ,$items
}

# ============================================================
# mpv command string parsers
# ============================================================
function Split-MpvCommands {
    param([string]$CommandText)
    $commands = [System.Collections.ArrayList]::new()
    if ([string]::IsNullOrEmpty($CommandText)) { return ,$commands }
    $current = ""; $inQuotes = $false
    for ($i = 0; $i -lt $CommandText.Length; $i++) {
        $c = $CommandText[$i]
        if ($c -eq '"') { $inQuotes = -not $inQuotes; $current += $c }
        elseif ($c -eq ';' -and -not $inQuotes) {
            if ($current.Trim() -ne "") { [void]$commands.Add($current.Trim()) }
            $current = ""
        } else { $current += $c }
    }
    if ($current.Trim() -ne "") { [void]$commands.Add($current.Trim()) }
    return ,$commands
}

function Split-MpvArgs {
    param([string]$CommandText)
    $out = [System.Collections.ArrayList]::new()
    if ([string]::IsNullOrEmpty($CommandText)) { return ,$out }
    $current = ""; $inQuotes = $false; $hadToken = $false
    foreach ($c in $CommandText.ToCharArray()) {
        if ($c -eq '"') { $inQuotes = -not $inQuotes; $hadToken = $true }
        elseif (($c -eq ' ' -or $c -eq "`t") -and -not $inQuotes) {
            if ($hadToken) { [void]$out.Add($current); $current = ""; $hadToken = $false }
        } else { $current += $c; $hadToken = $true }
    }
    if ($hadToken) { [void]$out.Add($current) }
    return ,$out
}

# ============================================================
# JSON helpers
# ============================================================
function ConvertTo-JsonString {
    param([string]$S)
    if ($null -eq $S) { return "" }
    $S = $S.Replace('\', '\\').Replace('"', '\"')
    $S = $S.Replace("`r", '\r').Replace("`n", '\n').Replace("`t", '\t')
    return $S
}

function Build-MpvPayload {
    param([string[]]$Command, [int]$RequestId)
    $parts = [System.Collections.ArrayList]::new()
    foreach ($arg in $Command) {
        [void]$parts.Add('"' + (ConvertTo-JsonString $arg) + '"')
    }
    $cmdJson = "[" + ($parts -join ",") + "]"
    return '{"command":' + $cmdJson + ',"request_id":' + $RequestId + '}'
}

# ============================================================
# IPC (named pipe to mpv)
# ============================================================
$script:PipeName    = "tachycapture-socket"
$script:Pipe        = $null
$script:Reader      = $null
$script:Writer      = $null
$script:PendingRead = $null
$script:RequestId   = 0
$script:Props       = @{}
$script:PendingGets = @{}
$script:Connected   = $false

function Send-Raw {
    param([string[]]$Command)
    if (-not $script:Pipe -or -not $script:Writer) { return }
    try {
        $script:RequestId++
        $payload = Build-MpvPayload -Command $Command -RequestId $script:RequestId
        $script:Writer.WriteLine($payload)
    } catch { $script:Connected = $false }
}

function Send-MpvCommandString {
    param([string]$CommandString)
    if (-not (Connect-Mpv)) { return 0 }
    $commands = Split-MpvCommands -CommandText $CommandString
    $sentCount = 0
    foreach ($cmd in $commands) {
        $parts = Split-MpvArgs -CommandText $cmd
        if (@($parts).Count -gt 0) { Send-Raw $parts; $sentCount++ }
    }
    return $sentCount
}

function Send-GetProperty {
    param([string]$PropName)
    if (-not $script:Pipe -or -not $script:Writer) { return }
    try {
        $script:RequestId++
        $myId = $script:RequestId
        $script:PendingGets[$myId] = $PropName
        $payload = Build-MpvPayload -Command @("get_property", $PropName) -RequestId $myId
        $script:Writer.WriteLine($payload)
    } catch { $script:Connected = $false }
}

function Close-MpvConnection {
    $script:Connected = $false
    if ($script:Pipe) { try { $script:Pipe.Dispose() } catch { } }
    $script:Pipe        = $null
    $script:Reader      = $null
    $script:Writer      = $null
    $script:PendingRead = $null
    $script:PendingGets = @{}
}

function Connect-Mpv {
    if ($script:Pipe -and $script:Pipe.IsConnected) { return $true }
    if ($script:Pipe) { Close-MpvConnection }
    try {
        $p = New-Object System.IO.Pipes.NamedPipeClientStream(
            ".", $script:PipeName,
            [System.IO.Pipes.PipeDirection]::InOut,
            [System.IO.Pipes.PipeOptions]::Asynchronous)
        $p.Connect(100)
        $script:Pipe   = $p
        $script:Reader = New-Object System.IO.StreamReader($p)
        $script:Writer = New-Object System.IO.StreamWriter($p)
        $script:Writer.AutoFlush = $true
        $script:Connected = $true

        # Real-time subscription to volume and audio boost changes
        Send-Raw @("observe_property", 1, "volume")
        Send-Raw @("observe_property", 2, "user-data/audio-boost")
        # Recording / lock / OSD state also arrive as events, so the poll timer
        # only needs to re-read them now and then as a safety net.
        Send-Raw @("observe_property", 3, "user-data/is_recording")
        Send-Raw @("observe_property", 4, "user-data/is_processing")
        Send-Raw @("observe_property", 5, "user-data/menu_locked")
        Send-Raw @("observe_property", 6, "osd-duration")
        # Which backend is running (WASAPI plugin or ffplay) and, for ffplay, its volume.
        Send-Raw @("observe_property", 7, "user-data/audio-active-mode")
        Send-Raw @("observe_property", 8, "user-data/audio-volume")
        # Picture Settings bars (ids 9-13, same properties as the in-mpv panel) and the
        # Signal Info state, so changes made from mpv show up here at once.
        $obsId = 9
        foreach ($propName in $script:PicPropNames) { Send-Raw @("observe_property", $obsId, $propName); $obsId++ }
        Send-Raw @("observe_property", 14, "user-data/signal_hud")
        # === FIX 2/3: preset state (slot + values per device) published by picture_panel.lua ===
        Send-Raw @("observe_property", 15, "user-data/picture_presets")
        Send-Raw @("observe_property", 16, "user-data/picture_device_key")

        # === FIX 2/3: force an immediate read of the five picture properties. ===
        # observe_property does not always send the current value when the property has
        # not changed since it was registered (mpv only sends the initial value on some
        # versions), and picture_panel.lua may have applied saved per-device values before
        # this menu connected. get_property is the reliable way to get the real 1:1 state.
        foreach ($propName in $script:PicPropNames) { Send-GetProperty $propName }
        # Same for the preset list: read it once right now so the buttons reflect the
        # saved state even if the observe_property event is not delivered.
        Send-GetProperty "user-data/picture_presets"
        Send-GetProperty "user-data/picture_device_key"

        try { $script:PendingRead = $script:Reader.ReadLineAsync() }
        catch { $script:PendingRead = $null }
        return $true
    } catch {
        Close-MpvConnection
        return $false
    }
}

function Send-Mpv {
    param([string[]]$Command)
    if (-not (Connect-Mpv)) { return }
    Send-Raw $Command
    if ($script:Connected -and $script:StatusText.Text -ne (T "02_Connected")) {
        Set-Status (T "02_Connected") $green
    }
}

# ============================================================
# Palette (Original StreamMenu Colors)
# ============================================================
$bgPanel  = "#141A22"
$bgCard   = "#1A222C"
$bgBorder = "#2B3644"
$textHi   = "#F2F5F8"
$textNorm = "#B7C5D4"
$textDim  = "#8296AB"
$amber    = "#D9A441"
$blue     = "#4A9EFF"
$green    = "#35D07F"
$red      = "#FF4B52"

$ICON_LOCK   = 0xE72E
$ICON_UNLOCK = 0xE785
$ICON_HIDE   = 0xED1A
$ICON_VIEW   = 0xE7B3
$ICON_CAMERA = 0xE722
$ICON_RECORD = 0xE7C8
$ICON_TRASH  = 0xE74D
$ICON_OPEN   = 0xE8E5
$ICON_CLOSE  = 0xE711
$ICON_LINK   = 0xE71B
$ICON_FOLDER = 0xE8B7
$ICON_VIDEO  = 0xE714
$ICON_PHOTO  = 0xE91B
$ICON_COPY   = 0xE8C8
$ICON_CHEVRON_DOWN = 0xE70D
$ICON_CHEVRON_UP   = 0xE70E

# ============================================================
# XAML (Custom Title Bar + Rounded Corners, Original Colors)
# ============================================================
$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="TachyCapture - Stream Menu"
        Width="580" SizeToContent="Height" MaxHeight="1400" MinHeight="600"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        WindowStartupLocation="CenterScreen"
        ResizeMode="CanMinimize"
        Foreground="$textNorm"
        FontFamily="Segoe UI Variable Text, Segoe UI, Yu Gothic UI, Meiryo UI"
        UseLayoutRounding="True"
        TextOptions.TextFormattingMode="Display">
    <Window.Resources>

        <!-- Rounded Button Base -->
        <Style x:Key="BaseButton" TargetType="Button">
            <Setter Property="Background" Value="$bgCard"/>
            <Setter Property="Foreground" Value="$textHi"/>
            <Setter Property="BorderBrush" Value="$bgBorder"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Padding" Value="8,10"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="{TemplateBinding Padding}"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="$blue"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="$amber"/>
                                <Setter Property="Foreground" Value="#000000"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Bd" Property="Opacity" Value="0.4"/></Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="Button" BasedOn="{StaticResource BaseButton}"/>

        <!-- Title Bar Buttons (Focus MPV, EN) -->
        <Style x:Key="TitleBarButton" TargetType="Button">
            <Setter Property="Background" Value="$bgCard"/>
            <Setter Property="Foreground" Value="$textHi"/>
            <Setter Property="BorderBrush" Value="$bgBorder"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="$blue"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="$amber"/>
                                <Setter Property="Foreground" Value="#000000"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Ghost Button for Window Controls (Min, X) -->
        <Style x:Key="BtnGhost" TargetType="Button">
            <Setter Property="Foreground" Value="$textDim"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="6">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="$bgCard"/>
                                <Setter Property="Foreground" Value="$textHi"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="BtnGhostClose" TargetType="Button" BasedOn="{StaticResource BtnGhost}">
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="6">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#C0392B"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Specialized Buttons -->
        <Style x:Key="CloseMpvButton" TargetType="Button" BasedOn="{StaticResource BaseButton}">
            <Setter Property="BorderBrush" Value="$red"/>
            <Setter Property="BorderThickness" Value="2"/>
            <Setter Property="FontWeight" Value="Bold"/>
        </Style>
        <Style x:Key="OpenMpvButton" TargetType="Button" BasedOn="{StaticResource BaseButton}">
            <Setter Property="BorderBrush" Value="$green"/>
            <Setter Property="BorderThickness" Value="2"/>
            <Setter Property="FontWeight" Value="Bold"/>
        </Style>

        <Style x:Key="DangerToggle" TargetType="Button" BasedOn="{StaticResource BaseButton}">
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Padding" Value="6,12"/>
            <Setter Property="BorderBrush" Value="$red"/>
            <Setter Property="BorderThickness" Value="2"/>
            <Setter Property="FontWeight" Value="Bold"/>
        </Style>

        <Style x:Key="ApplyButton" TargetType="Button" BasedOn="{StaticResource BaseButton}">
            <Setter Property="Background" Value="$blue"/>
            <Setter Property="Foreground" Value="#000000"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Padding" Value="6,6"/>
            <Setter Property="BorderBrush" Value="$blue"/>
        </Style>

        <Style x:Key="LockNormal" TargetType="Button" BasedOn="{StaticResource BaseButton}">
            <Setter Property="BorderBrush" Value="#FFFFFF"/>
            <Setter Property="BorderThickness" Value="1.5"/>
            <Setter Property="FontSize" Value="15"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="Padding" Value="8,14"/>
        </Style>
        <Style x:Key="LockActive" TargetType="Button" BasedOn="{StaticResource BaseButton}">
            <Setter Property="Background" Value="$amber"/>
            <Setter Property="Foreground" Value="#000000"/>
            <Setter Property="BorderBrush" Value="#FFFFFF"/>
            <Setter Property="BorderThickness" Value="2"/>
            <Setter Property="FontSize" Value="17"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="Padding" Value="8,14"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="{TemplateBinding Padding}"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="#E8B855"/></Trigger>
                            <Trigger Property="IsPressed" Value="True"><Setter TargetName="Bd" Property="Background" Value="#C89430"/></Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="OSDNormal" TargetType="Button" BasedOn="{StaticResource BaseButton}">
            <Setter Property="BorderBrush" Value="#FFFFFF"/>
            <Setter Property="BorderThickness" Value="1.5"/>
            <Setter Property="FontSize" Value="15"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="Padding" Value="8,14"/>
        </Style>
        <Style x:Key="OSDActive" TargetType="Button" BasedOn="{StaticResource BaseButton}">
            <Setter Property="Background" Value="$blue"/>
            <Setter Property="Foreground" Value="#000000"/>
            <Setter Property="BorderBrush" Value="#FFFFFF"/>
            <Setter Property="BorderThickness" Value="2"/>
            <Setter Property="FontSize" Value="17"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="Padding" Value="8,14"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="{TemplateBinding Padding}"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="#6ABAFF"/></Trigger>
                            <Trigger Property="IsPressed" Value="True"><Setter TargetName="Bd" Property="Background" Value="#3A8EEF"/></Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="ToggleNormal" TargetType="Button" BasedOn="{StaticResource BaseButton}">
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Padding" Value="6,12"/>
        </Style>
        <Style x:Key="ToggleActive" TargetType="Button" BasedOn="{StaticResource BaseButton}">
            <Setter Property="Background" Value="$amber"/>
            <Setter Property="Foreground" Value="#000000"/>
            <Setter Property="BorderBrush" Value="#FFC857"/>
            <Setter Property="BorderThickness" Value="2"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="Padding" Value="6,12"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="{TemplateBinding Padding}"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="#E8B855"/></Trigger>
                            <Trigger Property="IsPressed" Value="True"><Setter TargetName="Bd" Property="Background" Value="#C89430"/></Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Row button that is "on" (Signal Info): ToggleActive colours, same size as the other row buttons -->
        <Style x:Key="RowActive" TargetType="Button" BasedOn="{StaticResource BaseButton}">
            <Setter Property="Background" Value="$amber"/>
            <Setter Property="Foreground" Value="#000000"/>
            <Setter Property="BorderBrush" Value="#FFC857"/>
            <Setter Property="BorderThickness" Value="2"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="{TemplateBinding Padding}"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="#E8B855"/></Trigger>
                            <Trigger Property="IsPressed" Value="True"><Setter TargetName="Bd" Property="Background" Value="#C89430"/></Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="PosButton" TargetType="Button" BasedOn="{StaticResource BaseButton}">
            <Setter Property="FontFamily" Value="Segoe UI Symbol"/>
            <Setter Property="FontSize" Value="20"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="Padding" Value="0"/>
            <Setter Property="MinWidth" Value="42"/>
            <Setter Property="MinHeight" Value="34"/>
        </Style>

        <!-- ComboBox -->
        <Style TargetType="ComboBox">
            <Setter Property="Background" Value="$bgCard"/>
            <Setter Property="Foreground" Value="$textHi"/>
            <Setter Property="BorderBrush" Value="$bgBorder"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Height" Value="30"/>
            <Setter Property="MaxDropDownHeight" Value="280"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBox">
                        <Grid>
                            <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="8">
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="22"/>
                                    </Grid.ColumnDefinitions>
                                    <ContentPresenter Grid.Column="0" Margin="10,0,0,0" VerticalAlignment="Center" HorizontalAlignment="Left"
                                                      Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"
                                                      ContentStringFormat="{TemplateBinding SelectionBoxItemStringFormat}" IsHitTestVisible="False"/>
                                    <Path Grid.Column="1" HorizontalAlignment="Center" VerticalAlignment="Center" Data="M 0 0 L 4 4 L 8 0 Z" Fill="$textHi"/>
                                </Grid>
                            </Border>
                            <ToggleButton x:Name="ToggleButton" Focusable="False" Background="Transparent" ClickMode="Press"
                                          IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
                                <ToggleButton.Template><ControlTemplate TargetType="ToggleButton"><Border Background="Transparent"/></ControlTemplate></ToggleButton.Template>
                            </ToggleButton>
                            <Popup x:Name="PART_Popup" AllowsTransparency="True" Placement="Bottom" Focusable="False" IsOpen="{TemplateBinding IsDropDownOpen}">
                                <Border Background="$bgCard" BorderBrush="$bgBorder" BorderThickness="1" CornerRadius="8" MinWidth="{TemplateBinding ActualWidth}" MaxHeight="{TemplateBinding MaxDropDownHeight}">
                                    <ScrollViewer><StackPanel IsItemsHost="True"/></ScrollViewer>
                                </Border>
                            </Popup>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="$blue"/></Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="ComboBoxItem">
            <Setter Property="Background" Value="$bgCard"/>
            <Setter Property="Foreground" Value="$textHi"/>
            <Setter Property="Padding" Value="8,6"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBoxItem">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Left" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsSelected" Value="True"><Setter TargetName="Bd" Property="Background" Value="$bgBorder"/><Setter Property="Foreground" Value="$textHi"/></Trigger>
                            <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="Bd" Property="Background" Value="$blue"/><Setter Property="Foreground" Value="#000000"/></Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Slider -->
        <Style TargetType="Slider">
            <Setter Property="Height" Value="26"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Slider">
                        <Grid>
                            <Border Height="4" CornerRadius="2" Background="$bgCard" VerticalAlignment="Center"/>
                            <Track x:Name="PART_Track">
                                <Track.DecreaseRepeatButton><RepeatButton Command="Slider.DecreaseLarge" Opacity="0" Focusable="False"/></Track.DecreaseRepeatButton>
                                <Track.Thumb>
                                    <Thumb Width="16" Height="16" Focusable="False">
                                        <Thumb.Template><ControlTemplate TargetType="Thumb"><Ellipse Fill="$amber"/></ControlTemplate></Thumb.Template>
                                    </Thumb>
                                </Track.Thumb>
                                <Track.IncreaseRepeatButton><RepeatButton Command="Slider.IncreaseLarge" Opacity="0" Focusable="False"/></Track.IncreaseRepeatButton>
                            </Track>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <DataTemplate x:Key="MenuConfItemTemplate">
            <TextBlock Text="{Binding Label}"/>
        </DataTemplate>

    </Window.Resources>

    <Border CornerRadius="16" Background="$bgPanel" BorderBrush="$bgBorder" BorderThickness="1">
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="46"/>
                <RowDefinition Height="*"/>
            </Grid.RowDefinitions>

            <!-- Custom Title Bar -->
            <Grid x:Name="titleBar" Grid.Row="0" Background="Transparent">
                <StackPanel Orientation="Horizontal" Margin="20,0,0,0" VerticalAlignment="Center">
                <Grid Width="18" Height="18" Margin="0,0,10,0">
                    <Border x:Name="titleIconPlaceholder" CornerRadius="5">
                        <Border.Background>
                            <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                                <GradientStop Color="$blue" Offset="0"/>
                                <GradientStop Color="$green" Offset="1"/>
                            </LinearGradientBrush>
                        </Border.Background>
                    </Border>
                    <Image x:Name="titleIconImage" Stretch="Uniform" Visibility="Collapsed"/>
                </Grid>
                    <TextBlock x:Name="HeaderTitle" Text="STREAM MENU" FontSize="12" FontWeight="SemiBold" Foreground="$textNorm" VerticalAlignment="Center"/>
                </StackPanel>
                
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,10,0">
                    <Button x:Name="BtnFocusMpv" Style="{StaticResource TitleBarButton}" Padding="10,4" Margin="0,0,6,0" FontSize="11.5" FontWeight="SemiBold"/>
                    <Button x:Name="BtnLanguage" Content="EN" Style="{StaticResource TitleBarButton}" Width="46" Height="28" FontSize="11.5" FontWeight="SemiBold" Margin="0,0,6,0"/>
                    <Button x:Name="BtnMin" Style="{StaticResource BtnGhost}" Width="38" Height="28" FontFamily="Segoe MDL2 Assets" FontSize="10" Content="&#xE921;"/>
                    <Button x:Name="BtnX" Style="{StaticResource BtnGhostClose}" Width="38" Height="28" FontFamily="Segoe MDL2 Assets" FontSize="10" Content="&#xE8BB;"/>
                </StackPanel>
            </Grid>

            <!-- Main Content -->
            <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Margin="0,0,0,15">
                <Grid Margin="18,4,18,15">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>

                    <StackPanel Grid.Row="0" Margin="0,0,0,18">
                        <TextBlock x:Name="HeaderSubtitle" Text="External control for TachyCapture" FontSize="11" Foreground="$textDim"/>
                    </StackPanel>

                    <StackPanel Grid.Row="1" Margin="0,0,0,14">
                        <Grid Margin="0,0,0,6">
                            <TextBlock x:Name="VolumeLabel" Text="VOLUME" FontSize="11" FontWeight="Bold" Foreground="$textHi"/>
                            <TextBlock x:Name="VolumeValue" Text="100%" FontSize="14" FontWeight="Bold" Foreground="$amber" HorizontalAlignment="Right"/>
                        </Grid>
                        <Slider x:Name="VolumeSlider" Minimum="0" Maximum="100" Value="100" TickFrequency="5" IsSnapToTickEnabled="True"/>
                    </StackPanel>

                    <StackPanel Grid.Row="2" Margin="0,0,0,20">
                        <Grid Margin="0,0,0,6">
                            <TextBlock x:Name="BoostLabel" Text="AUDIO BOOST" FontSize="11" FontWeight="Bold" Foreground="$textHi"/>
                            <TextBlock x:Name="BoostValue" Text="100%" FontSize="14" FontWeight="Bold" Foreground="$amber" HorizontalAlignment="Right"/>
                        </Grid>
                        <Slider x:Name="BoostSlider" Minimum="100" Maximum="400" Value="100" TickFrequency="25" IsSnapToTickEnabled="True"/>
                    </StackPanel>

                    <Border x:Name="RecStatusBorder" Grid.Row="3" Margin="0,0,0,18"
                            Background="#2A1416" BorderBrush="$red" BorderThickness="1"
                            CornerRadius="8" Padding="12,10" Visibility="Collapsed">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                            </Grid.RowDefinitions>
                            <TextBlock x:Name="RecLabelText" Grid.Row="0" Text="REC" Foreground="$red" FontSize="13" FontWeight="Bold" TextWrapping="Wrap"/>
                            <Grid x:Name="RecProgressGrid" Grid.Row="1" Margin="0,8,0,0" Height="6">
                                <Border Background="#3A1A1E" CornerRadius="3"/>
                                <Border x:Name="RecProgressFill" Background="$red" CornerRadius="3" HorizontalAlignment="Left" Width="0"/>
                            </Grid>
                            <TextBlock x:Name="RecHintText" Grid.Row="2" Margin="0,8,0,0" FontSize="11" Foreground="$amber" TextWrapping="Wrap"/>
                        </Grid>
                    </Border>

                    <Border Grid.Row="4" Height="1" Background="$bgBorder" Margin="0,0,0,14"/>

                    <UniformGrid Grid.Row="5" Columns="2" Margin="0,0,0,14">
                        <Button x:Name="BtnLockMenu" Margin="0,0,6,0" Style="{StaticResource LockNormal}"/>
                        <Button x:Name="BtnHideOSD" Margin="6,0,0,0" Style="{StaticResource OSDNormal}"/>
                    </UniformGrid>

                    <UniformGrid Grid.Row="6" Columns="2" Margin="0,0,0,14">
                        <Button x:Name="BtnOpenMpv"  Margin="0,0,6,0" Style="{StaticResource OpenMpvButton}"/>
                        <Button x:Name="BtnCloseMpv" Margin="6,0,0,0" Style="{StaticResource CloseMpvButton}"/>
                    </UniformGrid>

                    <UniformGrid Grid.Row="7" Columns="3" Margin="0,0,0,6">
                        <Button x:Name="BtnScreenshot"     Margin="0,0,4,0"/>
                        <Button x:Name="BtnScreenshotClip" Margin="4,0,4,0"/>
                        <Button x:Name="BtnRecord"         Margin="4,0,0,0"/>
                    </UniformGrid>

                    <UniformGrid Grid.Row="8" Columns="3" Margin="0,0,0,6">
                        <Button x:Name="BtnNextMonitor" Margin="0,0,4,0"/>
                        <Button x:Name="BtnInfo"        Margin="4,0,4,0"/>
                        <Button x:Name="BtnSignal"      Margin="4,0,0,0"/>
                    </UniformGrid>

                    <!-- === FIX 1: Picture Settings button in bold === -->
                    <UniformGrid Grid.Row="9" Columns="2" Margin="0,0,0,6">
                        <Button x:Name="BtnPicture" Margin="0,0,6,0" FontWeight="Bold"/>
                        <Button x:Name="BtnShowASS" Margin="6,0,0,0" FontWeight="Bold"/>
                    </UniformGrid>

                    <StackPanel x:Name="PicturePanel" Grid.Row="10" Margin="0,6,0,14" Visibility="Collapsed">
    <Border Height="1" Background="$bgBorder" Margin="0,0,0,12"/>
    <Grid Margin="0,0,0,8">
        <TextBlock x:Name="PictureTitle" Text="PICTURE SETTINGS" FontSize="11" FontWeight="Bold" Foreground="$textHi" VerticalAlignment="Center"/>
        <Button x:Name="BtnPictureReset" HorizontalAlignment="Right" Padding="12,2" MinHeight="24" FontSize="11" Style="{StaticResource ToggleNormal}"/>
    </Grid>

    <!-- === FIX 4: 70% bars / 30% presets, presets stacked vertically like the sketch === -->
    <Grid>
        <Grid.ColumnDefinitions>
            <ColumnDefinition Width="7*"/>
            <ColumnDefinition Width="3*"/>
        </Grid.ColumnDefinitions>

        <!-- Left column: the five bars + their reset buttons -->
        <StackPanel Grid.Column="0" Margin="0,0,10,0">
            <StackPanel Margin="0,0,0,6">
                <Grid Margin="0,0,0,2">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="PicBrightnessLabel" Grid.Column="0" Text="BRIGHTNESS" FontSize="11" FontWeight="Bold" Foreground="$textHi" VerticalAlignment="Center"/>
                    <TextBlock x:Name="PicBrightnessValue" Grid.Column="1" Text="0" FontSize="14" FontWeight="Bold" Foreground="$amber" VerticalAlignment="Center" Margin="0,0,8,0"/>
                    <Button x:Name="PicBrightnessReset" Grid.Column="2" Content="&#x21BA;" Width="26" Height="22" Padding="0" FontFamily="Segoe UI Symbol" FontSize="14" Style="{StaticResource ToggleNormal}"/>
                </Grid>
                <Slider x:Name="PicBrightness" Minimum="-100" Maximum="100" Value="0" TickFrequency="1" SmallChange="1" LargeChange="5" IsSnapToTickEnabled="True"/>
            </StackPanel>
            <StackPanel Margin="0,0,0,6">
                <Grid Margin="0,0,0,2">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="PicContrastLabel" Grid.Column="0" Text="CONTRAST" FontSize="11" FontWeight="Bold" Foreground="$textHi" VerticalAlignment="Center"/>
                    <TextBlock x:Name="PicContrastValue" Grid.Column="1" Text="0" FontSize="14" FontWeight="Bold" Foreground="$amber" VerticalAlignment="Center" Margin="0,0,8,0"/>
                    <Button x:Name="PicContrastReset" Grid.Column="2" Content="&#x21BA;" Width="26" Height="22" Padding="0" FontFamily="Segoe UI Symbol" FontSize="14" Style="{StaticResource ToggleNormal}"/>
                </Grid>
                <Slider x:Name="PicContrast" Minimum="-100" Maximum="100" Value="0" TickFrequency="1" SmallChange="1" LargeChange="5" IsSnapToTickEnabled="True"/>
            </StackPanel>
            <StackPanel Margin="0,0,0,6">
                <Grid Margin="0,0,0,2">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="PicSaturationLabel" Grid.Column="0" Text="SATURATION" FontSize="11" FontWeight="Bold" Foreground="$textHi" VerticalAlignment="Center"/>
                    <TextBlock x:Name="PicSaturationValue" Grid.Column="1" Text="0" FontSize="14" FontWeight="Bold" Foreground="$amber" VerticalAlignment="Center" Margin="0,0,8,0"/>
                    <Button x:Name="PicSaturationReset" Grid.Column="2" Content="&#x21BA;" Width="26" Height="22" Padding="0" FontFamily="Segoe UI Symbol" FontSize="14" Style="{StaticResource ToggleNormal}"/>
                </Grid>
                <Slider x:Name="PicSaturation" Minimum="-100" Maximum="100" Value="0" TickFrequency="1" SmallChange="1" LargeChange="5" IsSnapToTickEnabled="True"/>
            </StackPanel>
            <StackPanel Margin="0,0,0,6">
                <Grid Margin="0,0,0,2">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="PicGammaLabel" Grid.Column="0" Text="GAMMA" FontSize="11" FontWeight="Bold" Foreground="$textHi" VerticalAlignment="Center"/>
                    <TextBlock x:Name="PicGammaValue" Grid.Column="1" Text="0" FontSize="14" FontWeight="Bold" Foreground="$amber" VerticalAlignment="Center" Margin="0,0,8,0"/>
                    <Button x:Name="PicGammaReset" Grid.Column="2" Content="&#x21BA;" Width="26" Height="22" Padding="0" FontFamily="Segoe UI Symbol" FontSize="14" Style="{StaticResource ToggleNormal}"/>
                </Grid>
                <Slider x:Name="PicGamma" Minimum="-100" Maximum="100" Value="0" TickFrequency="1" SmallChange="1" LargeChange="5" IsSnapToTickEnabled="True"/>
            </StackPanel>
            <StackPanel Margin="0,0,0,2">
                <Grid Margin="0,0,0,2">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="PicHueLabel" Grid.Column="0" Text="HUE" FontSize="11" FontWeight="Bold" Foreground="$textHi" VerticalAlignment="Center"/>
                    <TextBlock x:Name="PicHueValue" Grid.Column="1" Text="0" FontSize="14" FontWeight="Bold" Foreground="$amber" VerticalAlignment="Center" Margin="0,0,8,0"/>
                    <Button x:Name="PicHueReset" Grid.Column="2" Content="&#x21BA;" Width="26" Height="22" Padding="0" FontFamily="Segoe UI Symbol" FontSize="14" Style="{StaticResource ToggleNormal}"/>
                </Grid>
                <Slider x:Name="PicHue" Minimum="-100" Maximum="100" Value="0" TickFrequency="1" SmallChange="1" LargeChange="5" IsSnapToTickEnabled="True"/>
            </StackPanel>
        </StackPanel>

        <!-- Right column: presets, exactly like the sketch (1/2/3 on top, Save 1/2/3 at the bottom) -->
        <Grid Grid.Column="1">
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>
            <TextBlock x:Name="PicPresetsLabel" Grid.Row="0" Text="PRESETS" FontSize="11" FontWeight="Bold" Foreground="$textHi" Margin="0,0,0,6"/>
            <StackPanel Grid.Row="1">
                <Button x:Name="BtnPicPreset1" Margin="0,0,0,5" Style="{StaticResource ToggleNormal}" FontSize="11" Padding="4,8"/>
                <Button x:Name="BtnPicPreset2" Margin="0,0,0,5" Style="{StaticResource ToggleNormal}" FontSize="11" Padding="4,8"/>
                <Button x:Name="BtnPicPreset3" Margin="0,0,0,5" Style="{StaticResource ToggleNormal}" FontSize="11" Padding="4,8"/>
            </StackPanel>
            <StackPanel Grid.Row="2">
                <Button x:Name="BtnPicSave1" Margin="0,0,0,5" Style="{StaticResource ToggleNormal}" FontSize="10" Padding="4,6"/>
                <Button x:Name="BtnPicSave2" Margin="0,0,0,5" Style="{StaticResource ToggleNormal}" FontSize="10" Padding="4,6"/>
                <Button x:Name="BtnPicSave3" Margin="0,0,0,0" Style="{StaticResource ToggleNormal}" FontSize="10" Padding="4,6"/>
            </StackPanel>
        </Grid>
    </Grid>
</StackPanel>

                    <UniformGrid Grid.Row="11" Columns="4" Margin="0,0,0,14">
                        <Button x:Name="BtnAutoICC"    Margin="0,0,4,0" Style="{StaticResource ToggleNormal}"/>
                        <Button x:Name="BtnFullscreen" Margin="4,0,4,0" Style="{StaticResource ToggleNormal}"/>
                        <Button x:Name="BtnOnTop"      Margin="4,0,4,0" Style="{StaticResource ToggleNormal}"/>
                        <Button x:Name="BtnClean"      Margin="4,0,0,0" Style="{StaticResource DangerToggle}"/>
                    </UniformGrid>

                    <Grid Grid.Row="12" Margin="0,0,0,14">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/>
                        </Grid.ColumnDefinitions>
                        <Grid Grid.Column="0" Margin="0,0,14,0">
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                            </Grid.RowDefinitions>
                            <TextBlock Grid.Row="0" x:Name="WindowPositionLabel" Text="WINDOW POSITION" FontSize="11" FontWeight="Bold" Foreground="$textHi" Margin="0,0,0,4"/>
                            <UniformGrid Grid.Row="1" Columns="3" Rows="3">
                                <Button x:Name="BtnPosNW" Content="&#x2196;" Margin="1" Style="{StaticResource PosButton}"/>
                                <Button x:Name="BtnPosN"  Content="&#x2191;" Margin="1" Style="{StaticResource PosButton}"/>
                                <Button x:Name="BtnPosNE" Content="&#x2197;" Margin="1" Style="{StaticResource PosButton}"/>
                                <Button x:Name="BtnPosW"  Content="&#x2190;" Margin="1" Style="{StaticResource PosButton}"/>
                                <Button x:Name="BtnPosC"  Content="&#x25A0;" Margin="1" Style="{StaticResource PosButton}"/>
                                <Button x:Name="BtnPosE"  Content="&#x2192;" Margin="1" Style="{StaticResource PosButton}"/>
                                <Button x:Name="BtnPosSW" Content="&#x2199;" Margin="1" Style="{StaticResource PosButton}"/>
                                <Button x:Name="BtnPosS"  Content="&#x2193;" Margin="1" Style="{StaticResource PosButton}"/>
                                <Button x:Name="BtnPosSE" Content="&#x2198;" Margin="1" Style="{StaticResource PosButton}"/>
                            </UniformGrid>
                            <StackPanel Grid.Row="2" VerticalAlignment="Top">
                                <Button x:Name="BtnFillScreen" Margin="1,5,1,0" Height="30" Padding="6,0" Style="{StaticResource ToggleNormal}"/>
                                <Button x:Name="BtnFitFull" Margin="1,27,1,0" Height="30" Padding="6,0" Style="{StaticResource ToggleNormal}"/>
                            </StackPanel>
                        </Grid>
                        <Grid Grid.Column="1" VerticalAlignment="Top">
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
                            </Grid.RowDefinitions>
                            <TextBlock Grid.Row="0" x:Name="ShaderLabel" Text="SHADER" FontSize="11" FontWeight="Bold" Foreground="$textHi" Margin="0,0,0,4"/>
                            <Grid Grid.Row="1" Margin="0,0,0,8">
                                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                                <ComboBox x:Name="ComboShaders" Grid.Column="0" Margin="0,0,6,0" ItemTemplate="{StaticResource MenuConfItemTemplate}" VerticalAlignment="Top"/>
                                <Button x:Name="BtnApplyShaders" Grid.Column="1" MinWidth="64" VerticalAlignment="Top" Style="{StaticResource ApplyButton}"/>
                            </Grid>
                            <TextBlock Grid.Row="2" x:Name="ShapesLabel" Text="SHAPES" FontSize="11" FontWeight="Bold" Foreground="$textHi" Margin="0,0,0,4"/>
                            <Grid Grid.Row="3" Margin="0,0,0,8">
                                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                                <ComboBox x:Name="ComboShapes" Grid.Column="0" Margin="0,0,6,0" ItemTemplate="{StaticResource MenuConfItemTemplate}" VerticalAlignment="Top"/>
                                <Button x:Name="BtnApplyShapes" Grid.Column="1" MinWidth="64" VerticalAlignment="Top" Style="{StaticResource ApplyButton}"/>
                            </Grid>
                            <TextBlock Grid.Row="4" x:Name="CropsLabel" Text="CROPS" FontSize="11" FontWeight="Bold" Foreground="$textHi" Margin="0,0,0,4"/>
                            <Grid Grid.Row="5" Margin="0,0,0,8">
                                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                                <ComboBox x:Name="ComboCrops" Grid.Column="0" Margin="0,0,6,0" ItemTemplate="{StaticResource MenuConfItemTemplate}" VerticalAlignment="Top"/>
                                <Button x:Name="BtnApplyCrops" Grid.Column="1" MinWidth="64" VerticalAlignment="Top" Style="{StaticResource ApplyButton}"/>
                            </Grid>
                            <TextBlock Grid.Row="6" x:Name="BezelsLabel" Text="BEZELS" FontSize="11" FontWeight="Bold" Foreground="$textHi" Margin="0,0,0,4"/>
                            <Grid Grid.Row="7">
                                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                                <ComboBox x:Name="ComboBezels" Grid.Column="0" Margin="0,0,6,0" ItemTemplate="{StaticResource MenuConfItemTemplate}" VerticalAlignment="Top"/>
                                <Button x:Name="BtnApplyBezels" Grid.Column="1" MinWidth="64" VerticalAlignment="Top" Style="{StaticResource ApplyButton}"/>
                            </Grid>
                        </Grid>
                    </Grid>

                    <UniformGrid Grid.Row="13" Columns="2" Margin="0,0,0,6">
                        <Button x:Name="BtnOpenRecordings"  Margin="0,0,6,0"/>
                        <Button x:Name="BtnOpenScreenshots" Margin="6,0,0,0"/>
                    </UniformGrid>

                    <UniformGrid Grid.Row="14" Columns="2" Margin="0,0,0,14">
                        <Button x:Name="BtnCreateShortcut" Margin="0,0,6,0"/>
                        <Button x:Name="BtnOpenTools"      Margin="6,0,0,0"/>
                    </UniformGrid>

                    <!-- Status & Log -->
                    <Grid Grid.Row="15" Margin="0,10,0,0">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>
                        <StackPanel Grid.Row="0" Orientation="Horizontal" HorizontalAlignment="Left" Margin="0,0,0,4">
                            <Ellipse x:Name="StatusDot" Width="8" Height="8" Fill="$red" VerticalAlignment="Center" Margin="0,0,8,0"/>
                            <TextBlock x:Name="StatusText" Text="Connecting..." FontSize="11" Foreground="$textDim" VerticalAlignment="Center"/>
                        </StackPanel>
                        <TextBlock x:Name="LogText" Grid.Row="1" Text="" FontSize="11" Foreground="$amber" HorizontalAlignment="Left" TextTrimming="CharacterEllipsis"/>
                    </Grid>
                </Grid>
            </ScrollViewer>
        </Grid>
    </Border>
</Window>
"@

try {
    $sr = New-Object System.IO.StringReader($xaml)
    $xmlReader = [System.Xml.XmlReader]::Create($sr)
    $window = [Windows.Markup.XamlReader]::Load($xmlReader)
} catch {
    [System.Windows.MessageBox]::Show("Failed to load UI: $_", "Error")
    exit 1
}

# Never taller than the work area: with the Picture Settings bars open the menu can be long,
# and the ScrollViewer takes over instead of the window running off the screen.
$window.MaxHeight = [Math]::Max($window.MinHeight, [Math]::Min(1400, [System.Windows.SystemParameters]::WorkArea.Height - 8))

# ============================================================
# Window icon (title bar + taskbar)
# ============================================================
$script:AppIcon = $null
if (Test-Path $script:IconPath) {
    try {
        $stream = [System.IO.File]::OpenRead($script:IconPath)
        try {
            $decoder = New-Object System.Windows.Media.Imaging.IconBitmapDecoder (
                $stream,
                [System.Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat,
                [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
            )
            $frames = @($decoder.Frames)
            if ($frames.Count -gt 0) {
                # Frame closest to 32x32: sharp in the taskbar and in the 18 px title bar
                $best = $frames | Sort-Object { [math]::Abs($_.PixelWidth - 32) } | Select-Object -First 1
                if ($best.CanFreeze) { $best.Freeze() }
                $script:AppIcon = $best
                $window.Icon = $best
            }
        } finally { $stream.Dispose() }
    } catch { }
}

function Apply-TaskbarIcon {
    if (-not (Test-Path $script:IconPath)) { return }
    try {
        $helper = New-Object System.Windows.Interop.WindowInteropHelper($window)
        $hwnd = $helper.Handle
        if ($hwnd -eq [IntPtr]::Zero) { return }
        $flags = [StreamMenuNative]::LR_LOADFROMFILE -bor [StreamMenuNative]::LR_DEFAULTSIZE
        $hBig = [StreamMenuNative]::LoadImage(
            [IntPtr]::Zero, $script:IconPath,
            [StreamMenuNative]::IMAGE_ICON, 0, 0, $flags)
        $hSmall = [StreamMenuNative]::LoadImage(
            [IntPtr]::Zero, $script:IconPath,
            [StreamMenuNative]::IMAGE_ICON, 16, 16,
            [StreamMenuNative]::LR_LOADFROMFILE)
        if ($hBig -ne [IntPtr]::Zero) {
            [void][StreamMenuNative]::SendMessage($hwnd, [StreamMenuNative]::WM_SETICON,
                [IntPtr][StreamMenuNative]::ICON_BIG, $hBig)
        }
        if ($hSmall -ne [IntPtr]::Zero) {
            [void][StreamMenuNative]::SendMessage($hwnd, [StreamMenuNative]::WM_SETICON,
                [IntPtr][StreamMenuNative]::ICON_SMALL, $hSmall)
        }
    } catch { }
}

# ============================================================
# Element references
# ============================================================
$script:TitleBar            = $window.FindName("titleBar")
$script:BtnMin              = $window.FindName("BtnMin")
$script:BtnX                = $window.FindName("BtnX")
$script:TitleIconPlaceholder = $window.FindName("titleIconPlaceholder")
$script:TitleIconImage       = $window.FindName("titleIconImage")

$script:HeaderTitle         = $window.FindName("HeaderTitle")
$script:HeaderSubtitle      = $window.FindName("HeaderSubtitle")
$script:BtnLanguage         = $window.FindName("BtnLanguage")
$script:VolumeLabel         = $window.FindName("VolumeLabel")
$script:BoostLabel          = $window.FindName("BoostLabel")
$script:WindowPositionLabel = $window.FindName("WindowPositionLabel")
$script:ShaderLabel         = $window.FindName("ShaderLabel")
$script:ShapesLabel         = $window.FindName("ShapesLabel")
$script:CropsLabel          = $window.FindName("CropsLabel")
$script:BezelsLabel         = $window.FindName("BezelsLabel")
$script:VolumeSlider        = $window.FindName("VolumeSlider")
$script:VolumeValue         = $window.FindName("VolumeValue")
$script:BoostSlider         = $window.FindName("BoostSlider")
$script:BoostValue          = $window.FindName("BoostValue")
$script:StatusDot           = $window.FindName("StatusDot")
$script:StatusText          = $window.FindName("StatusText")
$script:LogText             = $window.FindName("LogText")
$script:RecStatusBorder     = $window.FindName("RecStatusBorder")
$script:RecLabelText        = $window.FindName("RecLabelText")
$script:RecProgressGrid     = $window.FindName("RecProgressGrid")
$script:RecProgressFill     = $window.FindName("RecProgressFill")
$script:RecHintText         = $window.FindName("RecHintText")
$script:LockButton          = $window.FindName("BtnLockMenu")
$script:OSDButton           = $window.FindName("BtnHideOSD")
$script:BtnScreenshot       = $window.FindName("BtnScreenshot")
$script:BtnRecord           = $window.FindName("BtnRecord")
$script:BtnInfo             = $window.FindName("BtnInfo")
$script:BtnClean            = $window.FindName("BtnClean")
$script:BtnShowASS          = $window.FindName("BtnShowASS")
$script:BtnOpenMpv          = $window.FindName("BtnOpenMpv")
$script:BtnCloseMpv         = $window.FindName("BtnCloseMpv")
$script:BtnOpenRecordings   = $window.FindName("BtnOpenRecordings")
$script:BtnOpenScreenshots  = $window.FindName("BtnOpenScreenshots")
$script:BtnCreateShortcut   = $window.FindName("BtnCreateShortcut")
$script:BtnOpenTools        = $window.FindName("BtnOpenTools")
$script:BtnApplyShaders     = $window.FindName("BtnApplyShaders")
$script:BtnApplyShapes      = $window.FindName("BtnApplyShapes")
$script:BtnApplyCrops       = $window.FindName("BtnApplyCrops")
$script:BtnApplyBezels      = $window.FindName("BtnApplyBezels")
$script:TglAutoICC          = $window.FindName("BtnAutoICC")
$script:TglFullscreen       = $window.FindName("BtnFullscreen")
$script:TglOnTop            = $window.FindName("BtnOnTop")
$script:TglFitFull          = $window.FindName("BtnFitFull")
$script:TglFillScreen       = $window.FindName("BtnFillScreen")
$script:ComboShaders        = $window.FindName("ComboShaders")
$script:ComboShapes         = $window.FindName("ComboShapes")
$script:ComboCrops          = $window.FindName("ComboCrops")
$script:ComboBezels         = $window.FindName("ComboBezels")
$script:BtnFocusMpv         = $window.FindName("BtnFocusMpv")
$script:BtnScreenshotClip   = $window.FindName("BtnScreenshotClip")
$script:BtnSignal           = $window.FindName("BtnSignal")
$script:BtnPicture          = $window.FindName("BtnPicture")
$script:PicturePanel        = $window.FindName("PicturePanel")
$script:PictureTitle        = $window.FindName("PictureTitle")
$script:BtnPictureReset     = $window.FindName("BtnPictureReset")

# === FIX 4: references for the preset UI ===
$script:PicPresetsLabel  = $window.FindName("PicPresetsLabel")
$script:PicPresetButtons = @(
    $window.FindName("BtnPicPreset1"),
    $window.FindName("BtnPicPreset2"),
    $window.FindName("BtnPicPreset3")
)
$script:PicSaveButtons = @(
    $window.FindName("BtnPicSave1"),
    $window.FindName("BtnPicSave2"),
    $window.FindName("BtnPicSave3")
)

# Picture Settings bars: one row per mpv property (same five as picture_panel.lua).
$script:PicRows = @()
foreach ($def in @(
        @{ Prop = "brightness"; Name = "Brightness"; Key = "02_PicBrightness" },
        @{ Prop = "contrast";   Name = "Contrast";   Key = "02_PicContrast" },
        @{ Prop = "saturation"; Name = "Saturation"; Key = "02_PicSaturation" },
        @{ Prop = "gamma";      Name = "Gamma";      Key = "02_PicGamma" },
        @{ Prop = "hue";        Name = "Hue";        Key = "02_PicHue" })) {
    $row = [pscustomobject]@{
        Prop   = $def.Prop
        Key    = $def.Key
        Label  = $window.FindName("Pic$($def.Name)Label")
        Value  = $window.FindName("Pic$($def.Name)Value")
        Slider = $window.FindName("Pic$($def.Name)")
        Reset  = $window.FindName("Pic$($def.Name)Reset")
    }
    $row.Slider.Tag = $def.Prop
    $row.Reset.Tag  = $def.Prop
    $script:PicRows += $row
}
$script:PicPropNames = @($script:PicRows | ForEach-Object { $_.Prop })

$script:StyleLockNormal = $window.FindResource("LockNormal")
$script:StyleLockActive = $window.FindResource("LockActive")
$script:StyleOSDNormal  = $window.FindResource("OSDNormal")
$script:StyleOSDActive  = $window.FindResource("OSDActive")
$script:StyleTglNormal  = $window.FindResource("ToggleNormal")
$script:StyleTglActive  = $window.FindResource("ToggleActive")
$script:StyleRowNormal  = $window.FindResource("BaseButton")
$script:StyleRowActive  = $window.FindResource("RowActive")

# ============================================================
# State
# ============================================================
$script:LastSliderTouch     = [DateTime]::MinValue
$script:IsUpdatingFromPoll  = $false
# Volume the user last sent from the slider, and when. For VolSettleMs afterwards a
# different value coming back from mpv is treated as a transient (see Sync-AudioSliders).
$script:VolSentValue        = $null
$script:VolSentAt           = [DateTime]::MinValue
$script:VolVerifyPending    = $false
$script:VolSettleMs         = 1500
$script:LastRecState        = $null
$script:LastProcState       = $null
$script:DoneUntil           = [DateTime]::MinValue
$script:DoneLabelText       = "Finished!"
$script:RecLabelTemplate    = "REC"
$script:LastLockState       = $null
$script:LastOSDState        = $null
$script:LastAutoICC         = $null
$script:LastFullscr         = $null
$script:LastOnTop           = $null
$script:LastFitFull         = $null
$script:LastFillScreen      = $null
$script:LogClearAt          = $null
$script:PollTickCounter     = 0
$script:LastLockBool        = $false
$script:LastOSDHidden       = $false
$script:LastSignalHud       = $null
$script:PictureOpen         = $false
$script:IsUpdatingPicture   = $false
$script:PicLastTouch        = [DateTime]::MinValue
$script:PicPending          = @{}

$script:LastLockClick = [DateTime]::MinValue
$script:LastOSDClick  = [DateTime]::MinValue
$script:LastIccClick  = [DateTime]::MinValue
$script:LastFsClick   = [DateTime]::MinValue
$script:LastOtClick   = [DateTime]::MinValue
$script:LastFitClick  = [DateTime]::MinValue
$script:LastFs2Click  = [DateTime]::MinValue
$script:LastSigClick  = [DateTime]::MinValue
$script:ClickGuardMs  = 1500

# ============================================================
# Helpers
# ============================================================
$script:BrushCache = @{}
function Get-Brush {
    param([string]$Color)
    if (-not $script:BrushCache.ContainsKey($Color)) {
        $b = New-Object System.Windows.Media.SolidColorBrush (
            [System.Windows.Media.ColorConverter]::ConvertFromString($Color))
        $b.Freeze()
        $script:BrushCache[$Color] = $b
    }
    return $script:BrushCache[$Color]
}

function Set-Status {
    param([string]$Text, [string]$Color)
    if ($script:StatusText.Text -ne $Text) { $script:StatusText.Text = $Text }
    $b = Get-Brush $Color
    if (-not [object]::ReferenceEquals($script:StatusDot.Fill, $b)) { $script:StatusDot.Fill = $b }
}

function Set-Log {
    param([string]$Text)
    $ts = (Get-Date).ToString("HH:mm:ss")
    $script:LogText.Text = "[$ts] $Text"
    $script:LogClearAt = (Get-Date).AddSeconds(8)
}

function FormatTime {
    param([double]$Seconds)
    if ($null -eq $Seconds) { return "00:00" }
    $s = [Math]::Max(0, [int]$Seconds)
    return "{0:00}:{1:00}" -f ([int]($s / 60)), ($s % 60)
}

function New-IconText {
    param([int]$IconCode, [string]$Label)
    $sp = New-Object System.Windows.Controls.StackPanel
    $sp.Orientation = [System.Windows.Controls.Orientation]::Horizontal
    $sp.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center
    $icon = New-Object System.Windows.Controls.TextBlock
    $icon.FontFamily = New-Object System.Windows.Media.FontFamily("Segoe MDL2 Assets, Segoe UI Symbol")
    $icon.Text = [string][char]$IconCode
    $icon.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    $icon.Margin = New-Object System.Windows.Thickness(0,0,8,0)
    $icon.FontSize = 15
    [void]$sp.Children.Add($icon)
    $txt = New-Object System.Windows.Controls.TextBlock
    $txt.Text = $Label
    $txt.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    $txt.FontFamily = New-Object System.Windows.Media.FontFamily("Segoe UI")
    [void]$sp.Children.Add($txt)
    return $sp
}

function Set-ToggleButtonState {
    param([System.Windows.Controls.Button]$Button, [bool]$On, [string]$LabelOn, [string]$LabelOff)
    $target = if ($On) { $LabelOn } else { $LabelOff }
    if (($Button.Content -as [string]) -ne $target) { $Button.Content = $target }
    $style = if ($On) { $script:StyleTglActive } else { $script:StyleTglNormal }
    if ($Button.Style -ne $style) { $Button.Style = $style }
}

function Set-LockButtonState {
    param([bool]$Locked)
    $script:LastLockBool = $Locked
    if ($Locked) {
        $script:LockButton.Content = New-IconText -IconCode $ICON_UNLOCK -Label (T "02_UnlockMenu")
        $script:LockButton.Style = $script:StyleLockActive
    } else {
        $script:LockButton.Content = New-IconText -IconCode $ICON_LOCK -Label (T "02_LockMenu")
        $script:LockButton.Style = $script:StyleLockNormal
    }
}

function Set-OSDButtonState {
    param([bool]$Hidden)
    $script:LastOSDHidden = $Hidden
    if ($Hidden) {
        $script:OSDButton.Content = New-IconText -IconCode $ICON_VIEW -Label (T "02_ShowOSD")
        $script:OSDButton.Style = $script:StyleOSDActive
    } else {
        $script:OSDButton.Content = New-IconText -IconCode $ICON_HIDE -Label (T "02_HideOSD")
        $script:OSDButton.Style = $script:StyleOSDNormal
    }
}

function Refresh-AllTexts {
    $script:HeaderTitle.Text = T "02_StreamMenuTitle"
    $script:HeaderSubtitle.Text = T "02_StreamMenuSubtitle"
    $script:BtnLanguage.Content = $script:CurrentLang.ToUpper()

    $script:VolumeLabel.Text = T "02_Volume"
    $script:BoostLabel.Text = T "02_AudioBoost"

    Set-LockButtonState -Locked $script:LastLockBool
    Set-OSDButtonState -Hidden $script:LastOSDHidden

    $script:BtnScreenshot.Content = New-IconText -IconCode $ICON_CAMERA -Label (T "02_Screenshot")
    $script:BtnRecord.Content     = New-IconText -IconCode $ICON_RECORD -Label (T "02_Record")
    $script:BtnClean.Content      = New-IconText -IconCode $ICON_TRASH  -Label (T "02_CleanALL")
    $script:BtnOpenMpv.Content    = New-IconText -IconCode $ICON_OPEN   -Label (T "02_OpenMPV")
    $script:BtnCloseMpv.Content   = New-IconText -IconCode $ICON_CLOSE  -Label (T "02_CloseMPV")
    $script:BtnCreateShortcut.Content = New-IconText -IconCode $ICON_LINK   -Label (T "02_CreateShortcut")
    $script:BtnOpenTools.Content      = New-IconText -IconCode $ICON_FOLDER -Label (T "02_OpenTools")
    $script:BtnOpenRecordings.Content  = New-IconText -IconCode $ICON_VIDEO -Label (T "02_OpenRecordings")
    $script:BtnOpenScreenshots.Content = New-IconText -IconCode $ICON_PHOTO -Label (T "02_OpenScreenshots")

    $script:BtnScreenshotClip.Content = New-IconText -IconCode $ICON_COPY -Label (T "02_ScreenshotClipboard")
    $script:BtnScreenshotClip.ToolTip = T "02_ScreenshotClipboardTip"
    $script:BtnSignal.Content  = T "02_SignalInfo"
    Update-PictureButton
    $script:PictureTitle.Text  = T "02_PictureSettingsTitle"
    $script:BtnPictureReset.Content = T "02_PicResetAll"
    foreach ($row in $script:PicRows) {
        $row.Label.Text    = T $row.Key
        $row.Reset.ToolTip = T "02_PicResetRow"
    }

    # === FIX 4: preset labels ===
    $script:PicPresetsLabel.Text = T "02_PicPresets"
    for ($i = 0; $i -lt 3; $i++) {
        $n = $i + 1
        $script:PicPresetButtons[$i].Content = "$(T '02_PicPreset') $n"
        $script:PicSaveButtons[$i].Content   = "$(T '02_PicSave') $n"
    }

    $script:BtnInfo.Content    = T "02_InfoStream"
    $window.FindName("BtnNextMonitor").Content = New-IconText -IconCode 0xE7F4 -Label (T "02_NextMonitor")
    $script:BtnShowASS.Content = T "02_ShowMenu"
    $script:BtnFocusMpv.Content = T "02_FocusMPV"

    Set-ToggleButtonState -Button $script:TglAutoICC    -On ($script:Props["icc-profile-auto"] -eq $true) `
        -LabelOn (T "02_AutoICCOn")    -LabelOff (T "02_AutoICC")
    Set-ToggleButtonState -Button $script:TglFullscreen -On ($script:Props["fullscreen"] -eq $true) `
        -LabelOn (T "02_FullscreenOn") -LabelOff (T "02_Fullscreen")
    Set-ToggleButtonState -Button $script:TglOnTop      -On ($script:Props["ontop"] -eq $true) `
        -LabelOn (T "02_OnTopOn")      -LabelOff (T "02_OnTop")
    Set-ToggleButtonState -Button $script:TglFitFull    -On ($script:Props["user-data/bezel_fit"] -eq "fill") `
        -LabelOn (T "02_FitFullOn")    -LabelOff (T "02_FitFull")
    Set-ToggleButtonState -Button $script:TglFillScreen -On ($script:Props["keepaspect"] -eq $false) `
        -LabelOn (T "02_FillScreenOn") -LabelOff (T "02_FillScreen")

    $script:WindowPositionLabel.Text = T "02_WindowPosition"
    $script:ShaderLabel.Text = T "02_Shader"
    $script:ShapesLabel.Text = T "02_Shapes"
    $script:CropsLabel.Text  = T "02_Crops"
    $script:BezelsLabel.Text = T "02_Bezels"
    $script:BtnApplyShaders.Content = T "02_Apply"
    $script:BtnApplyShapes.Content  = T "02_Apply"
    $script:BtnApplyCrops.Content   = T "02_Apply"
    $script:BtnApplyBezels.Content  = T "02_Apply"
}

function Populate-Combos {
    $script:ComboShaders.ItemsSource = Get-MenuItems -MenuFile $script:MenuConfPath -RootKeyword "SHADERS"
    $script:ComboShaders.SelectedIndex = -1
    $script:ComboShapes.ItemsSource  = Get-MenuItems -MenuFile $script:MenuConfPath -RootKeyword "SHAPES"
    $script:ComboShapes.SelectedIndex = -1
    $script:ComboCrops.ItemsSource   = Get-MenuItems -MenuFile $script:MenuConfPath -RootKeyword "CROPS"
    $script:ComboCrops.SelectedIndex = -1
    $script:ComboBezels.ItemsSource  = Get-MenuItems -MenuFile $script:MenuConfPath -RootKeyword "BEZELS"
    $script:ComboBezels.SelectedIndex = -1
}

# ============================================================
# Window dragging and controls
# ============================================================
$script:TitleBar.Add_MouseLeftButtonDown({ try { $window.DragMove() } catch {} })
$script:BtnMin.Add_Click({ $window.WindowState = 'Minimized' })
$script:BtnX.Add_Click({ $window.Close() })

# ============================================================
# Slider handlers
# ============================================================
# The volume lives in a different place depending on the audio backend that mpv
# STARTED with (audio_mode.lua publishes it): the WASAPI plugin uses mpv's own
# "volume"; with ffplay the real volume is ffplay's, which audio_mode.lua mirrors
# in user-data/audio-volume.
function Test-FfplayMode {
    return ($script:Props["user-data/audio-active-mode"] -eq "ffplay")
}
function Get-VolumeProp {
    if (Test-FfplayMode) { return "user-data/audio-volume" }
    return "volume"
}

# Moves the volume / boost sliders to what mpv reports. Called from the poll timer
# and, so changes made elsewhere show up at once, from the pipe reader.
function Sync-AudioSliders {
    $now = [DateTime]::Now
    # Right after the user touches a slider, the slider is the source of truth.
    if (($now - $script:LastSliderTouch).TotalMilliseconds -lt 900) { return }
    $script:IsUpdatingFromPoll = $true
    try {
        $vol = $script:Props[(Get-VolumeProp)]
        if ($null -ne $vol) {
            $vInt = [int]$vol
            $settling = ($null -ne $script:VolSentValue) -and
                        (($now - $script:VolSentAt).TotalMilliseconds -lt $script:VolSettleMs)
            # While settling, a different value is an in-flight command or the read-back of
            # an older step: keep the user's value.
            if (-not ($settling -and $vInt -ne $script:VolSentValue)) {
                if ([Math]::Abs($vInt - [int]$script:VolumeSlider.Value) -ge 1) {
                    $script:VolumeSlider.Value = $vInt
                }
                if ($script:VolumeValue.Text -ne "$vInt%") { $script:VolumeValue.Text = "$vInt%" }
            }
        }
        $boost = $script:Props["user-data/audio-boost"]
        if ($null -ne $boost) {
            $bInt = [int]$boost
            if ([Math]::Abs($bInt - [int]$script:BoostSlider.Value) -ge 1) {
                $script:BoostSlider.Value = $bInt
            }
            if ($script:BoostValue.Text -ne "$bInt%") { $script:BoostValue.Text = "$bInt%" }
        }
    } finally { $script:IsUpdatingFromPoll = $false }
}

$script:VolumeTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:VolumeTimer.Interval = [TimeSpan]::FromMilliseconds(60)
$script:VolumeTimer.Add_Tick({
    $script:VolumeTimer.Stop()
    $v = [int]$script:VolumeSlider.Value
    if (Test-FfplayMode) {
        # ffplay mode: audio_mode.lua forwards it to ffplay (set_property would only
        # change mpv's own, silent, volume).
        Send-Mpv @("script-message-to", "audio_mode", "audio-volume-set", "$v") | Out-Null
    } else {
        Send-Mpv @("set_property", "volume", $v) | Out-Null
    }
    $script:VolSentValue     = $v
    $script:VolSentAt        = [DateTime]::Now
    $script:VolVerifyPending = $true
    if ($script:VolumeValue.Text -ne "$v%") { $script:VolumeValue.Text = "$v%" }
})

$script:VolumeSlider.Add_ValueChanged({
    if ($script:IsUpdatingFromPoll) { return }
    $script:LastSliderTouch = [DateTime]::Now
    $script:VolumeValue.Text = "$([int]$script:VolumeSlider.Value)%"
    $script:VolumeTimer.Stop()
    $script:VolumeTimer.Start()
})

$script:BoostTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:BoostTimer.Interval = [TimeSpan]::FromMilliseconds(80)
$script:BoostTimer.Add_Tick({
    $script:BoostTimer.Stop()
    $b = [int]$script:BoostSlider.Value
    Send-Mpv @("script-message-to", "audio_mode", "audio-boost-set", "$b") | Out-Null
    if ($script:BoostValue.Text -ne "$b%") { $script:BoostValue.Text = "$b%" }
})

$script:BoostSlider.Add_ValueChanged({
    if ($script:IsUpdatingFromPoll) { return }
    $script:LastSliderTouch = [DateTime]::Now
    $script:BoostValue.Text = "$([int]$script:BoostSlider.Value)%"
    $script:BoostTimer.Stop()
    $script:BoostTimer.Start()
})

# ============================================================
# Picture Settings bars (brightness / contrast / saturation / gamma / hue)
# ============================================================
# The bars drive the same mpv properties as the in-mpv panel (CTRL+5). Values go through
# picture_panel.lua ("picture-set"), which also saves them per capture device, so what
# is set here is kept the next time mpv starts. Changes made in mpv come back through
# observe_property (see Connect-Mpv) and move the bars.
$script:PicturePanelFile = Join-Path $script:RootDir "user\menu\stream_picture_open.txt"
$script:FitTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:FitTimer.Interval = [TimeSpan]::FromMilliseconds(80)
$script:FitTimer.Add_Tick({
    $script:FitTimer.Stop()
    # The window grows downwards when the bars open: keep it inside the screen.
    $wa = [System.Windows.SystemParameters]::WorkArea
    $cx = $window.Left + ($window.ActualWidth / 2)
    if ($cx -lt $wa.Left -or $cx -gt $wa.Right) { return }   # on another monitor: leave it alone
    $bottom = $window.Top + $window.ActualHeight
    if ($bottom -gt $wa.Bottom) { $window.Top = [Math]::Max($wa.Top, $wa.Bottom - $window.ActualHeight) }
    if ($window.Top -lt $wa.Top) { $window.Top = $wa.Top }
})

function Format-PictureValue {
    param([int]$Value)
    return ('{0:+#;-#;0}' -f $Value)
}

function Get-PictureOpenSetting {
    try {
        if (Test-Path -LiteralPath $script:PicturePanelFile) {
            $v = [System.IO.File]::ReadAllText($script:PicturePanelFile).Trim().TrimStart([char]0xFEFF).Trim()
            return ($v -eq "yes")
        }
    } catch { }
    return $false
}

function Save-PictureOpenSetting {
    param([bool]$Open)
    try {
        $v = if ($Open) { "yes" } else { "no" }
        [System.IO.File]::WriteAllText($script:PicturePanelFile, $v, (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
}

function Update-PictureButton {
    $icon = if ($script:PictureOpen) { $ICON_CHEVRON_UP } else { $ICON_CHEVRON_DOWN }
    $script:BtnPicture.Content = New-IconText -IconCode $icon -Label (T "02_PictureSettings")
}

function Set-PicturePanelState {
    param([bool]$Open, [bool]$Persist = $true)
    $script:PictureOpen = $Open
    $script:PicturePanel.Visibility = if ($Open) { "Visible" } else { "Collapsed" }
    Update-PictureButton
    if ($Persist) { Save-PictureOpenSetting $Open }
    $script:FitTimer.Stop()
    $script:FitTimer.Start()
}

function Set-SignalButtonState {
    param([bool]$On)
    $script:LastSignalHud = $On
    $style = if ($On) { $script:StyleRowActive } else { $script:StyleRowNormal }
    if ($script:BtnSignal.Style -ne $style) { $script:BtnSignal.Style = $style }
}

# Sends the values that changed since the last tick (at most one message per property).
function Send-PicturePending {
    $batch = $script:PicPending
    $script:PicPending = @{}
    foreach ($prop in @($batch.Keys)) {
        Send-Mpv @("script-message-to", "picture_panel", "picture-set", [string]$prop, [string]$batch[$prop]) | Out-Null
    }
}

$script:PicTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:PicTimer.Interval = [TimeSpan]::FromMilliseconds(60)
$script:PicTimer.Add_Tick({
    $script:PicTimer.Stop()
    Send-PicturePending
})

function Queue-PictureValue {
    param([string]$Prop, [int]$Value)
    $script:PicPending[$Prop] = $Value
    # Not restarted on every change: while a bar is being dragged mpv still gets a live
    # update every 60 ms instead of only when the mouse pauses.
    if (-not $script:PicTimer.IsEnabled) { $script:PicTimer.Start() }
}

# Moves a bar from code (reset button, mouse wheel) and queues the value for mpv.
function Set-PictureRow {
    param($Row, [int]$Value)
    $Value = [Math]::Max(-100, [Math]::Min(100, $Value))
    $script:IsUpdatingPicture = $true
    try {
        $Row.Slider.Value = $Value
        $Row.Value.Text = Format-PictureValue $Value
    } finally { $script:IsUpdatingPicture = $false }
    $script:PicLastTouch = [DateTime]::Now
    Queue-PictureValue $Row.Prop $Value
}

function Get-PictureRow {
    param([string]$Prop)
    foreach ($row in $script:PicRows) { if ($row.Prop -eq $Prop) { return $row } }
    return $null
}

# Moves the bars to what mpv reports. Called from the poll timer and from the pipe reader.
function Sync-PictureSliders {
    # Right after the user touches a bar, the bar is the source of truth.
    if (([DateTime]::Now - $script:PicLastTouch).TotalMilliseconds -lt 900) { return }
    $script:IsUpdatingPicture = $true
    try {
        foreach ($row in $script:PicRows) {
            if ($row.Slider.IsMouseCaptureWithin) { continue }   # being dragged
            $v = $script:Props[$row.Prop]
            if ($null -eq $v) { continue }
            # === FIX 3: same rounding as picture_panel.lua (math.floor(v + 0.5)) ===
            $n = [int][Math]::Floor([double]$v + 0.5)
            if ([int]$row.Slider.Value -ne $n) { $row.Slider.Value = $n }
            $text = Format-PictureValue $n
            if ($row.Value.Text -ne $text) { $row.Value.Text = $text }
        }
    } finally { $script:IsUpdatingPicture = $false }
}

foreach ($row in $script:PicRows) {
    $row.Slider.Add_ValueChanged({
        param($sender, $e)
        if ($script:IsUpdatingPicture) { return }
        $script:PicLastTouch = [DateTime]::Now
        $n = [int][Math]::Round($sender.Value)
        $r = Get-PictureRow ([string]$sender.Tag)
        if ($r) { $r.Value.Text = Format-PictureValue $n }
        Queue-PictureValue ([string]$sender.Tag) $n
    })
    # Mouse wheel over a bar: 2 steps per notch, like the in-mpv panel.
    $row.Slider.Add_PreviewMouseWheel({
        param($sender, $e)
        $r = Get-PictureRow ([string]$sender.Tag)
        if ($r) {
            $step = if ($e.Delta -gt 0) { 2 } else { -2 }
            Set-PictureRow $r ([int][Math]::Round($sender.Value) + $step)
        }
        $e.Handled = $true
    })
    $row.Reset.Add_Click({
        param($sender, $e)
        $r = Get-PictureRow ([string]$sender.Tag)
        if ($r) { Set-PictureRow $r 0 }
    })
}

$script:BtnPictureReset.Add_Click({
    foreach ($row in $script:PicRows) { Set-PictureRow $row 0 }
    Set-Log (T "02_PicResetDone")
})

$script:BtnPicture.Add_Click({
    Set-PicturePanelState -Open (-not $script:PictureOpen)
})

# === FIX 4: presets 1/2/3 (load) and save 1/2/3 ===
# The preset file lives on the Lua side (picture_presets.txt, per capture device, key
# computed from msc_paths.lua, which PowerShell cannot read). So load/save are forwarded
# to picture_panel.lua, and the Lua side publishes the resulting preset list back as
# user-data/picture_presets; Sync-PicPresetHighlight below uses that to mark the slot
# whose values match the current bars.
for ($i = 0; $i -lt 3; $i++) {
    $n = $i + 1
    $script:PicPresetButtons[$i].Tag = $n
    $script:PicSaveButtons[$i].Tag   = $n
    $script:PicPresetButtons[$i].Add_Click({
        param($sender, $e)
        $slot = [int]$sender.Tag
        Send-Mpv @("script-message-to", "picture_panel", "picture-load-preset", "$slot") | Out-Null
        Set-Log "$(T '02_PicPresetLoaded') $slot"
    })
    $script:PicSaveButtons[$i].Add_Click({
        param($sender, $e)
        $slot = [int]$sender.Tag
        Send-Mpv @("script-message-to", "picture_panel", "picture-save-preset", "$slot") | Out-Null
        Set-Log "$(T '02_PicPresetSaved') $slot"
    })
}

# Parses user-data/picture_presets ("slot\tb\tc\ts\tg\th;...") and highlights the slot
# whose five values match the current bars (same rule as the in-mpv panel: all five
# values must match for the slot to count as active).
function Sync-PicPresetHighlight {
    $raw = $script:Props["user-data/picture_presets"]
    $presets = @{}
    if ($raw) {
        foreach ($part in ($raw -split ';')) {
            $f = $part -split "`t"
            if ($f.Count -ge 6) {
                $slot = [int]$f[0]
                $presets[$slot] = @([int]$f[1], [int]$f[2], [int]$f[3], [int]$f[4], [int]$f[5])
            }
        }
    }
    $cur = @()
    foreach ($row in $script:PicRows) {
        $v = $script:Props[$row.Prop]
        if ($null -ne $v) { $cur += [int][Math]::Floor([double]$v + 0.5) } else { $cur += 0 }
    }
    for ($i = 0; $i -lt 3; $i++) {
        $n = $i + 1
        $active = $false
        if ($presets.ContainsKey($n)) {
            $p = $presets[$n]
            $active = $true
            for ($j = 0; $j -lt 5; $j++) {
                if ($p[$j] -ne $cur[$j]) { $active = $false; break }
            }
        }
        $btn = $script:PicPresetButtons[$i]
        $style = if ($active) { $script:StyleTglActive } else { $script:StyleTglNormal }
        if ($btn.Style -ne $style) { $btn.Style = $style }
    }
}

# ============================================================
# Button handlers
# ============================================================
# Same as CTRL+3 / "Take Window Screenshot" (msc_overlay.lua): the whole window, HDR-corrected,
# with the menu hidden first. The folder and format come from Setup (screenshot_tools.lua).
$window.FindName("BtnScreenshot").Add_Click({
    Send-Mpv @("script-message", "msc-window-screenshot") | Out-Null
    Set-Status (T "02_Screenshot") $green
    Set-Log (T "02_ScreenshotSaved")
})

# Same as CTRL+C: window screenshot straight to the Windows clipboard (nothing is saved).
$window.FindName("BtnScreenshotClip").Add_Click({
    Send-Mpv @("script-message", "msc-window-screenshot", "clipboard") | Out-Null
    Set-Status (T "02_ScreenshotClipboard") $green
    Set-Log (T "02_ScreenshotCopied")
})

$window.FindName("BtnRecord").Add_Click({
    if ($script:Props["user-data/is_processing"] -eq $true) {
        Set-Log (Get-OSDMessage "autocompress_wait_processing")
        return
    }
    Send-Mpv @("script-message-to", "autocompress", "force-toggle-record") | Out-Null
    Set-Status (T "02_RecordToggled") $green
})

$window.FindName("BtnClean").Add_Click({
    Send-Mpv @("script-message", "clear-bezel", "silent") | Out-Null
    Send-Mpv @("script-message", "clear-crop", "silent") | Out-Null
    Send-Mpv @("script-message", "clear-addon-shaders", "silent") | Out-Null
    Send-Mpv @("vf", "set", "") | Out-Null
    Send-Mpv @("change-list", "glsl-shaders", "clr", "") | Out-Null
    Send-Mpv @("set_property", "deband", "no") | Out-Null
    Send-Mpv @("set_property", "user-data/active_shader", "none") | Out-Null
    Send-Mpv @("set_property", "user-data/active_shape", "none") | Out-Null
    Send-Mpv @("set_property", "video-rotate", 0) | Out-Null
    Send-Mpv @("set_property", "border", "no") | Out-Null
    Send-Mpv @("set_property", "title-bar", "no") | Out-Null
    Send-Mpv @("set_property", "ontop", "no") | Out-Null
    Send-Mpv @("set_property", "video-aspect-override", "16:9") | Out-Null
    Set-Status (T "02_CleanALL") $green
    Set-Log (T "02_CleanALLApplied")
})

$window.FindName("BtnLockMenu").Add_Click({
    Send-Mpv @("script-message", "toggle-menu-lock") | Out-Null
    $now = -not $script:LastLockBool
    Set-LockButtonState -Locked $now
    $script:LastLockState = $now
    $script:Props["user-data/menu_locked"] = $now
    $script:LastLockClick = [DateTime]::Now
})

$window.FindName("BtnHideOSD").Add_Click({
    Send-Mpv @("script-message", "toggle-osd") | Out-Null
    $now = -not $script:LastOSDHidden
    Set-OSDButtonState -Hidden $now
    $script:LastOSDState = $now
    $script:Props["osd-duration"] = if ($now) { 0.0 } else { 1000.0 }
    $script:LastOSDClick = [DateTime]::Now
})

$window.FindName("BtnAutoICC").Add_Click({
    Send-Mpv @("cycle", "icc-profile-auto") | Out-Null
    $current = ($script:Props["icc-profile-auto"] -eq $true)
    $now = -not $current
    Set-ToggleButtonState -Button $script:TglAutoICC -On $now `
        -LabelOn (T "02_AutoICCOn") -LabelOff (T "02_AutoICC")
    $script:LastAutoICC = $now
    $script:Props["icc-profile-auto"] = $now
    $script:LastIccClick = [DateTime]::Now
})

$window.FindName("BtnFullscreen").Add_Click({
    Send-Mpv @("cycle", "fullscreen") | Out-Null
    $current = ($script:Props["fullscreen"] -eq $true)
    $now = -not $current
    Set-ToggleButtonState -Button $script:TglFullscreen -On $now `
        -LabelOn (T "02_FullscreenOn") -LabelOff (T "02_Fullscreen")
    $script:LastFullscr = $now
    $script:Props["fullscreen"] = $now
    $script:LastFsClick = [DateTime]::Now
})

$window.FindName("BtnOnTop").Add_Click({
    Send-Mpv @("cycle", "ontop") | Out-Null
    $current = ($script:Props["ontop"] -eq $true)
    $now = -not $current
    Set-ToggleButtonState -Button $script:TglOnTop -On $now `
        -LabelOn (T "02_OnTopOn") -LabelOff (T "02_OnTop")
    $script:LastOnTop = $now
    $script:Props["ontop"] = $now
    $script:LastOtClick = [DateTime]::Now
})

$window.FindName("BtnFillScreen").Add_Click({
    Send-Mpv @("cycle-values", "keepaspect", "yes", "no") | Out-Null
    $on = -not ($script:LastFillScreen -eq $true)
    $script:LastFillScreen = $on
    $script:Props["keepaspect"] = (-not $on)
    Set-ToggleButtonState -Button $script:TglFillScreen -On $on `
        -LabelOn (T "02_FillScreenOn") -LabelOff (T "02_FillScreen")
    $script:LastFs2Click = [DateTime]::Now
})

$window.FindName("BtnFitFull").Add_Click({
    Send-Mpv @("script-message", "bezel-fill-toggle") | Out-Null
    $now = ($script:LastFitFull -ne "fill")
    Set-ToggleButtonState -Button $script:TglFitFull -On $now `
        -LabelOn (T "02_FitFullOn") -LabelOff (T "02_FitFull")
    $script:LastFitFull = if ($now) { "fill" } else { "fit" }
    $script:Props["user-data/bezel_fit"] = $script:LastFitFull
    $script:LastFitClick = [DateTime]::Now
})

$window.FindName("BtnFocusMpv").Add_Click({
    Send-Mpv @("set_property", "window-minimized", "no") | Out-Null
    $ok = [StreamMenuNative]::BringProcessToForeground("mpv")
    if ($ok) {
        Set-Status (T "02_MPVFocused") $green
        Set-Log    (T "02_MPVFocused")
    } else {
        Set-Log (T "02_MPVFocusFailed")
    }
})

$window.FindName("BtnShowASS").Add_Click({
    Send-Mpv @("script-message", "toggle-overlay") | Out-Null
    Set-Status (T "02_ASSMenuToggled") $green
})

$window.FindName("BtnNextMonitor").Add_Click({
    Send-Mpv @("script-message", "msc-next-monitor") | Out-Null
    Set-Status (T "02_NextMonitor") $green
})

$window.FindName("BtnInfo").Add_Click({
    Send-Mpv @("script-message", "toggle-stats") | Out-Null
    Set-Status (T "02_InfoToggled") $green
})

$window.FindName("BtnSignal").Add_Click({
    Send-Mpv @("script-message", "toggle-signal-hud") | Out-Null
    $now = -not ($script:Props["user-data/signal_hud"] -eq "yes")
    Set-SignalButtonState -On $now
    $script:Props["user-data/signal_hud"] = if ($now) { "yes" } else { "no" }
    $script:LastSigClick = [DateTime]::Now
    Set-Status (T "02_SignalToggled") $green
})

$window.FindName("BtnPosNW").Add_Click({ Send-Mpv @("script-message", "set-position", "0", "0")     | Out-Null; Set-Log (T "02_PosTopLeft") })
$window.FindName("BtnPosN").Add_Click({  Send-Mpv @("script-message", "set-position", "50", "0")    | Out-Null; Set-Log (T "02_PosTopCenter") })
$window.FindName("BtnPosNE").Add_Click({ Send-Mpv @("script-message", "set-position", "100", "0")   | Out-Null; Set-Log (T "02_PosTopRight") })
$window.FindName("BtnPosW").Add_Click({  Send-Mpv @("script-message", "set-position", "0", "50")    | Out-Null; Set-Log (T "02_PosCenterLeft") })
$window.FindName("BtnPosC").Add_Click({  Send-Mpv @("script-message", "set-position", "50", "50")   | Out-Null; Set-Log (T "02_PosCenter") })
$window.FindName("BtnPosE").Add_Click({  Send-Mpv @("script-message", "set-position", "100", "50")  | Out-Null; Set-Log (T "02_PosCenterRight") })
$window.FindName("BtnPosSW").Add_Click({ Send-Mpv @("script-message", "set-position", "0", "100")   | Out-Null; Set-Log (T "02_PosBottomLeft") })
$window.FindName("BtnPosS").Add_Click({  Send-Mpv @("script-message", "set-position", "50", "100")  | Out-Null; Set-Log (T "02_PosBottomCenter") })
$window.FindName("BtnPosSE").Add_Click({ Send-Mpv @("script-message", "set-position", "100", "100") | Out-Null; Set-Log (T "02_PosBottomRight") })

# Folder chosen in Setup (user\menu\<file>.txt), or the default folder of the program.
# Same rules as msc_paths.custom_dir() in Lua, which is what mpv itself uses to save there:
# absolute path only, no invalid characters, "/" accepted, trailing "\" ignored.
function Get-ChosenFolder([string]$File, [string]$Default) {
    try {
        $p = Join-Path $script:RootDir "user\menu\$File"
        if (Test-Path -LiteralPath $p) {
            $v = [System.IO.File]::ReadAllText($p).Trim().TrimStart([char]0xFEFF).Trim()
            if ($v -match '^([A-Za-z]:[\\/]|\\\\)' -and $v -notmatch '[<>"|?*]') {
                $v = $v.Replace('/', '\').TrimEnd('\')
                if ($v.Length -eq 2) { $v += '\' }   # "D:" -> "D:\" (drive root)
                return $v
            }
        }
    } catch { }
    return (Join-Path $script:RootDir $Default)
}

# Opens the folder in Explorer. Like "open-folder" in screenshot_tools.lua, a folder that does
# not exist yet (nothing saved so far) is created; if that fails (unplugged drive...) the
# "not found" message is shown.
function Open-FolderInExplorer {
    param([string]$Path, [string]$OpenedKey, [string]$NotFoundKey)
    try {
        if (-not (Test-Path -LiteralPath $Path)) {
            [void](New-Item -ItemType Directory -Path $Path -Force -ErrorAction Stop)
        }
        Start-Process -FilePath "explorer.exe" -ArgumentList "`"$Path`""
        Set-Log (T $OpenedKey)
    } catch {
        Set-Log (T $NotFoundKey)
    }
}

$window.FindName("BtnOpenRecordings").Add_Click({
    Open-FolderInExplorer (Get-ChosenFolder "records_dir.txt" "_record") "02_OpenedRecordings" "02_RecordingsNotFound"
})

$window.FindName("BtnOpenScreenshots").Add_Click({
    Open-FolderInExplorer (Get-ChosenFolder "screenshots_dir.txt" "_screenshots") "02_OpenedScreenshots" "02_ScreenshotsNotFound"
})

$window.FindName("BtnCreateShortcut").Add_Click({
    try {
        Initialize-ShortcutCreator
        if (-not (Test-Path $script:ToolsDir)) {
            [void](New-Item -ItemType Directory -Path $script:ToolsDir -Force)
        }
        $vbsContent = @'
' TachyCapture - starts 'streammenu' hidden through the shared host script (mscl_tool.lua).
' Paths come from this file's own location, so it works from any working directory.
Set fso = CreateObject("Scripting.FileSystemObject")
Set objShell = CreateObject("WScript.Shell")
objShell.CurrentDirectory = fso.GetParentFolderName(WScript.ScriptFullName)
rootDir = fso.GetParentFolderName(fso.GetParentFolderName(WScript.ScriptFullName))
objShell.Run """" & rootDir & "\mpv.exe"" --script=""" & rootDir & "\data\script\mscl_tool.lua"" --script-opts=skip=1,tool=streammenu", 0, False
'@
        [System.IO.File]::WriteAllText($script:VbsPath, $vbsContent, [System.Text.Encoding]::ASCII)

        $desktop = [Environment]::GetFolderPath("Desktop")
        $lnkPath = Join-Path $desktop "TachyCapture Stream Menu.lnk"

        $wscriptExe = Join-Path $env:SystemRoot "System32\wscript.exe"
        $vbsFull = (Get-Item $script:VbsPath).FullName
        $arguments = '"' + $vbsFull + '"'

        $iconForShortcut = $null
        if (Test-Path $script:IconPath) {
            $iconForShortcut = (Get-Item $script:IconPath).FullName
        }

        $ok = [ShortcutCreator]::Create(
            $lnkPath, $wscriptExe, $arguments, $script:RootDir,
            $iconForShortcut, 0, "TachyCapture Stream Menu")

        if ($ok) {
            Set-Status (T "02_ShortcutCreated") $green
            Set-Log (T "02_ShortcutCreated")
        } else {
            Set-Log (T "02_ShortcutFailed")
        }
    } catch {
        Set-Log ((T "02_ShortcutFailed") + ": " + $_.Exception.Message)
    }
})

$window.FindName("BtnOpenTools").Add_Click({
    # Opens the TOOLS launcher (all the tools in one window), same command as TachyCapture_TOOLS_LAUNCHER.vbs.
    $mpv  = Join-Path $script:RootDir "mpv.exe"
    $tool = Join-Path $script:RootDir "data\script\mscl_tool.lua"
    if ((Test-Path -LiteralPath $mpv) -and (Test-Path -LiteralPath $tool)) {
        try {
            Start-Process -FilePath $mpv -ArgumentList "--script=`"$tool`"", "--script-opts=skip=1,tool=launcher" -WorkingDirectory $script:RootDir -WindowStyle Hidden
            Set-Log (T "02_OpenedTools")
        } catch {
            Set-Log ((T "02_ToolsNotFound") + ": " + $_.Exception.Message)
        }
    } else {
        Set-Log (T "02_ToolsNotFound")
    }
})

$window.FindName("BtnOpenMpv").Add_Click({
    # Same start as the desktop shortcut: a bare mpv.exe. scripts\tachycapture.lua then runs the
    # single-instance checks and starts data\modules\TachyCapture.bat (which opens the IPC pipe).
    $mpv = Join-Path $script:RootDir "mpv.exe"
    if (Test-Path $mpv) {
        Start-Process -FilePath $mpv -WorkingDirectory $script:RootDir
        Set-Log (T "02_LaunchedMPV")
    } else { Set-Log (T "02_MPVNotFound") }
})

$window.FindName("BtnCloseMpv").Add_Click({
    if (-not $script:Connected) {
        Set-Log (T "02_MPVClosed")
        Set-Status (T "02_MPVClosed") $red
        return
    }
    $isRec  = $script:Props["user-data/is_recording"]
    $isProc = $script:Props["user-data/is_processing"]
    if ($isRec -eq $true -or $isProc -eq $true) {
        Set-Log (T "02_CannotCloseWhileRecording")
        return
    }
    Send-Mpv @("quit") | Out-Null
    Set-Log (T "02_MPVClosed")
    Set-Status (T "02_MPVClosed") $red
})

$window.FindName("BtnApplyShaders").Add_Click({
    $item = $script:ComboShaders.SelectedItem
    if ($null -eq $item) { Set-Log (T "02_NoShaderSelected"); return }
    $n = Send-MpvCommandString $item.Command
    Set-Log "$(T '02_AppliedShader') ($n): $($item.Label)"
})

$window.FindName("BtnApplyShapes").Add_Click({
    $item = $script:ComboShapes.SelectedItem
    if ($null -eq $item) { Set-Log (T "02_NoShapeSelected"); return }
    $n = Send-MpvCommandString $item.Command
    Set-Log "$(T '02_AppliedShape') ($n): $($item.Label)"
})

$window.FindName("BtnApplyCrops").Add_Click({
    $item = $script:ComboCrops.SelectedItem
    if ($null -eq $item) { Set-Log (T "02_NoCropSelected"); return }
    $n = Send-MpvCommandString $item.Command
    Set-Log "$(T '02_AppliedCrop') ($n): $($item.Label)"
})

$window.FindName("BtnApplyBezels").Add_Click({
    $item = $script:ComboBezels.SelectedItem
    if ($null -eq $item) { Set-Log (T "02_NoBezelSelected"); return }
    $n = Send-MpvCommandString $item.Command
    Set-Log "$(T '02_AppliedBezel') ($n): $($item.Label)"
})

$window.FindName("BtnLanguage").Add_Click({
    $avail = Get-AvailableLanguages
    if ($avail.Count -eq 0) { return }
    $cur = Get-CurrentLanguage
    $idx = [array]::IndexOf($avail, $cur)
    if ($idx -lt 0) { $idx = -1 }
    $next = $avail[($idx + 1) % $avail.Count]
    if (-not (Set-CurrentLanguage -Lang $next)) {
        Set-Log "Could not write OSDLang.dat"
        return
    }
    $script:CurrentLang = $next
    Load-LangDict $next
    Refresh-AllTexts
    Send-Mpv @("script-message", "reload-lang") | Out-Null
    Send-Mpv @("script-message", "reload-osd-messages") | Out-Null
    Set-Status (T "shared_LanguageChanged") $green
    Set-Log "$(T 'shared_LanguageChanged'): $($next.ToUpper())"
})

$window.Add_KeyDown({
    param($s, $e)
    if ($e.Key -eq [System.Windows.Input.Key]::Escape) { $window.Close() }
})

# ============================================================
# Pipe reader timer (batch drain, regex parser)
# ============================================================
$script:PipeTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:PipeTimer.Interval = [TimeSpan]::FromMilliseconds(30)
$script:PipeTimer.Add_Tick({
    for ($i = 0; $i -lt 200; $i++) {
        if (-not $script:PendingRead) { return }
        if (-not $script:PendingRead.IsCompleted) { return }
        try {
            $line = $script:PendingRead.Result
            if ($null -eq $line) {
                Close-MpvConnection
                return
            }

            $reqId = $null; $evt = $null; $name = $null; $err = $null
            $m = [regex]::Match($line, '"request_id"\s*:\s*(\d+)')
            if ($m.Success) { $reqId = [int]$m.Groups[1].Value }
            $m = [regex]::Match($line, '"event"\s*:\s*"([^"]+)"')
            if ($m.Success) { $evt = $m.Groups[1].Value }
            $m = [regex]::Match($line, '"error"\s*:\s*"([^"]+)"')
            if ($m.Success) { $err = $m.Groups[1].Value }

            if ($evt -eq "property-change") {
                $m = [regex]::Match($line, '"name"\s*:\s*"([^"]+)"')
                if ($m.Success) { $name = $m.Groups[1].Value }
                if ($name) {
                    $dm = [regex]::Match($line, '"data"\s*:\s*(".*?"|true|false|null|-?[\d\.eE\+\-]+)')
                    if ($dm.Success) {
                        $raw = $dm.Groups[1].Value
                        if ($raw -eq 'true') { $v = $true }
                        elseif ($raw -eq 'false') { $v = $false }
                        elseif ($raw -eq 'null') { $v = $null }
                        elseif ($raw.StartsWith('"')) { $v = $raw.Substring(1, $raw.Length - 2) }
                        else { $v = [double]$raw }
                        $script:Props[$name] = $v
                        if ($name -eq "volume" -or $name -eq "user-data/audio-volume" -or
                            $name -eq "user-data/audio-boost" -or $name -eq "user-data/audio-active-mode") {
                            try { Sync-AudioSliders } catch {}
                        }
                        elseif ($script:PicPropNames -contains $name) {
                            try { Sync-PictureSliders } catch {}
                        }
                        # === FIX 4: preset list changed on the Lua side ===
                        elseif ($name -eq "user-data/picture_presets") {
                            try { Sync-PicPresetHighlight } catch {}
                        }
                    }
                }
            }
            elseif ($null -ne $reqId -and $script:PendingGets.ContainsKey($reqId)) {
                $prop = $script:PendingGets[$reqId]
                $script:PendingGets.Remove($reqId)
                if ($err -eq "success") {
                    $dm = [regex]::Match($line, '"data"\s*:\s*(".*?"|true|false|null|-?[\d\.eE\+\-]+)')
                    if ($dm.Success) {
                        $raw = $dm.Groups[1].Value
                        if ($raw -eq 'true') { $v = $true }
                        elseif ($raw -eq 'false') { $v = $false }
                        elseif ($raw -eq 'null') { $v = $null }
                        elseif ($raw.StartsWith('"')) { $v = $raw.Substring(1, $raw.Length - 2) }
                        else { $v = [double]$raw }
                        $script:Props[$prop] = $v
                        # A get_property response for picture props must move the bars too,
                        # not only the observe_property events (see the FIX 2/3 note in
                        # Connect-Mpv).
                        if ($script:PicPropNames -contains $prop) {
                            try { Sync-PictureSliders } catch {}
                        }
                        elseif ($prop -eq "user-data/picture_presets") {
                            try { Sync-PicPresetHighlight } catch {}
                        }
                    }
                }
            }

            $script:PendingRead = $script:Reader.ReadLineAsync()
        } catch {
            Close-MpvConnection
            return
        }
    }
})

# ============================================================
# UI poll timer
# ============================================================
$script:PollTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:PollTimer.Interval = [TimeSpan]::FromMilliseconds(500)
$script:PollTimer.Add_Tick({
    if ($script:LogClearAt -and (Get-Date) -gt $script:LogClearAt) {
        $script:LogText.Text = ""
        $script:LogClearAt = $null
    }

    if (-not $script:Connected) { Connect-Mpv | Out-Null }
    if (-not $script:Connected) {
        Set-Status (T "02_Disconnected") $red

        if ($script:Props["user-data/is_recording"] -eq $true -or
            $script:Props["user-data/is_processing"] -eq $true) {
            $script:Props["user-data/is_recording"] = $false
            $script:Props["user-data/is_processing"] = $false
            $script:LastRecState  = $null
            $script:LastProcState = $null
        }
        if ($script:RecStatusBorder.Visibility -ne "Collapsed") {
            $script:RecStatusBorder.Visibility = "Collapsed"
        }
        return
    }

    $script:PollTickCounter++
    $slowPoll = ($script:PollTickCounter % 4) -eq 0

    # Volume and boost are cheap and the user watches them, so they are re-read every
    # tick. The other properties arrive as observe_property events (see Connect-Mpv)
    # and are only re-read every 4th tick (2 s) as a safety net.
    Send-GetProperty (Get-VolumeProp)
    Send-GetProperty "user-data/audio-boost"
    if ($slowPoll) {
        Send-GetProperty "user-data/audio-active-mode"
        Send-GetProperty "user-data/is_recording"
        Send-GetProperty "user-data/is_processing"
        Send-GetProperty "user-data/menu_locked"
        Send-GetProperty "osd-duration"
        # === FIX 2/3: re-read the five picture properties as a safety net ===
        foreach ($p in $script:PicPropNames) { Send-GetProperty $p }
        # Preset list and device key as well (they change when the capture device does).
        Send-GetProperty "user-data/picture_presets"
        Send-GetProperty "user-data/picture_device_key"
    }

    if ($script:Props["user-data/is_recording"] -eq $true) {
        Send-GetProperty "user-data/record_elapsed_seconds"
        Send-GetProperty "user-data/record_target_seconds"
    }

    if ($slowPoll) {
        Send-GetProperty "icc-profile-auto"
        Send-GetProperty "fullscreen"
        Send-GetProperty "ontop"
        Send-GetProperty "user-data/bezel_fit"
        Send-GetProperty "keepaspect"
    }

    # The volume the user chose has settled: assume it is right, then confirm with mpv.
    if ($script:VolVerifyPending -and
        (([DateTime]::Now - $script:VolSentAt).TotalMilliseconds -ge $script:VolSettleMs)) {
        $script:VolVerifyPending = $false
        $script:Props[(Get-VolumeProp)] = $script:VolSentValue
        Send-GetProperty (Get-VolumeProp)
    }

    Sync-AudioSliders
    Sync-PictureSliders
    # Preset highlight follows the current bars; cheap to recompute (3 slots, 5 numbers).
    try { Sync-PicPresetHighlight } catch {}

    $locked = $script:Props["user-data/menu_locked"]
    if ($null -ne $locked -and $locked -ne $script:LastLockState) {
        if (((Get-Date) - $script:LastLockClick).TotalMilliseconds -gt $script:ClickGuardMs) {
            Set-LockButtonState -Locked ($locked -eq $true)
            $script:LastLockState = $locked
        }
    }

    $osdDur = $script:Props["osd-duration"]
    if ($null -ne $osdDur) {
        $osdHidden = ([double]$osdDur -eq 0)
        if ($osdHidden -ne $script:LastOSDState) {
            if (((Get-Date) - $script:LastOSDClick).TotalMilliseconds -gt $script:ClickGuardMs) {
                Set-OSDButtonState -Hidden $osdHidden
                $script:LastOSDState = $osdHidden
            }
        }
    }

    $icc = $script:Props["icc-profile-auto"]
    if ($null -ne $icc -and $icc -ne $script:LastAutoICC) {
        if (((Get-Date) - $script:LastIccClick).TotalMilliseconds -gt $script:ClickGuardMs) {
            Set-ToggleButtonState -Button $script:TglAutoICC -On ($icc -eq $true) `
                -LabelOn (T "02_AutoICCOn") -LabelOff (T "02_AutoICC")
            $script:LastAutoICC = $icc
        }
    }
    $fs = $script:Props["fullscreen"]
    if ($null -ne $fs -and $fs -ne $script:LastFullscr) {
        if (((Get-Date) - $script:LastFsClick).TotalMilliseconds -gt $script:ClickGuardMs) {
            Set-ToggleButtonState -Button $script:TglFullscreen -On ($fs -eq $true) `
                -LabelOn (T "02_FullscreenOn") -LabelOff (T "02_Fullscreen")
            $script:LastFullscr = $fs
        }
    }
    $ot = $script:Props["ontop"]
    if ($null -ne $ot -and $ot -ne $script:LastOnTop) {
        if (((Get-Date) - $script:LastOtClick).TotalMilliseconds -gt $script:ClickGuardMs) {
            Set-ToggleButtonState -Button $script:TglOnTop -On ($ot -eq $true) `
                -LabelOn (T "02_OnTopOn") -LabelOff (T "02_OnTop")
            $script:LastOnTop = $ot
        }
    }
    $fit = $script:Props["user-data/bezel_fit"]
    if ($null -ne $fit -and $fit -ne $script:LastFitFull) {
        if (((Get-Date) - $script:LastFitClick).TotalMilliseconds -gt $script:ClickGuardMs) {
            Set-ToggleButtonState -Button $script:TglFitFull -On ($fit -eq "fill") `
                -LabelOn (T "02_FitFullOn") -LabelOff (T "02_FitFull")
            $script:LastFitFull = $fit
        }
    }
    $keep = $script:Props["keepaspect"]
    if ($null -ne $keep) {
        $on = ($keep -eq $false)
        if ($on -ne $script:LastFillScreen) {
            if (((Get-Date) - $script:LastFs2Click).TotalMilliseconds -gt $script:ClickGuardMs) {
                $script:LastFillScreen = $on
                Set-ToggleButtonState -Button $script:TglFillScreen -On $on `
                    -LabelOn (T "02_FillScreenOn") -LabelOff (T "02_FillScreen")
            }
        }
    }

    $sig = $script:Props["user-data/signal_hud"]
    if ($null -ne $sig) {
        $on = ($sig -eq "yes")
        if ($on -ne $script:LastSignalHud) {
            if (((Get-Date) - $script:LastSigClick).TotalMilliseconds -gt $script:ClickGuardMs) {
                Set-SignalButtonState -On $on
            }
        }
    }

    $isRec  = $script:Props["user-data/is_recording"]
    $isProc = $script:Props["user-data/is_processing"]

    if ($null -ne $isRec) {
        if ($null -eq $script:LastRecState) {
            $script:LastRecState = $isRec
        } elseif ($isRec -ne $script:LastRecState) {
            if ($isRec -eq $true) {
                $script:RecLabelTemplate = Get-OSDMessage "autocompress_recording_label"
                Set-Log (Get-OSDMessage "autocompress_recording_label")
            } else {
                Set-Log (Get-OSDMessage "autocompress_finishing_label")
            }
            $script:LastRecState = $isRec
        }
    }
    if ($null -ne $isProc) {
        if ($null -eq $script:LastProcState) {
            $script:LastProcState = $isProc
        } elseif ($isProc -ne $script:LastProcState) {
            if ($isProc -eq $false) {
                $script:DoneLabelText = Get-OSDMessage "autocompress_done_label"
                $script:DoneUntil = (Get-Date).AddSeconds(5)
                Set-Log (Get-OSDMessage "autocompress_done_label")
            }
            $script:LastProcState = $isProc
        }
    }

    if ($isRec -eq $true) {
        $elapsed = 0.0; $target = 0.0
        if ($null -ne $script:Props["user-data/record_elapsed_seconds"]) {
            $elapsed = [double]$script:Props["user-data/record_elapsed_seconds"]
        }
        if ($null -ne $script:Props["user-data/record_target_seconds"]) {
            $target = [double]$script:Props["user-data/record_target_seconds"]
        }
        $label = $script:RecLabelTemplate; if (-not $label) { $label = "REC" }
        $newText = "$label  $(FormatTime $elapsed) / $(FormatTime $target)"
        if ($script:RecLabelText.Text -ne $newText) { $script:RecLabelText.Text = $newText }
        $hint = T "02_RecordingHintClose"
        if ($script:RecHintText.Text -ne $hint) { $script:RecHintText.Text = $hint }
        $pct = 0.0
        if ($target -gt 0) { $pct = $elapsed / $target }
        if ($pct -lt 0) { $pct = 0 }
        if ($pct -gt 1) { $pct = 1 }
        $gridW = $script:RecProgressGrid.ActualWidth
        if ($gridW -gt 0) {
            $newW = [int]($gridW * $pct)
            if ([int]$script:RecProgressFill.Width -ne $newW) { $script:RecProgressFill.Width = $newW }
        }
        if ($script:RecProgressGrid.Visibility -ne "Visible") { $script:RecProgressGrid.Visibility = "Visible" }
        if ($script:RecStatusBorder.Visibility -ne "Visible")   { $script:RecStatusBorder.Visibility = "Visible" }
    }
    elseif ($isProc -eq $true) {
        $newText = Get-OSDMessage "autocompress_finishing_label"
        if ($script:RecLabelText.Text -ne $newText) { $script:RecLabelText.Text = $newText }
        $hint = T "02_ProcessingHintClose"
        if ($script:RecHintText.Text -ne $hint) { $script:RecHintText.Text = $hint }
        if ($script:RecProgressGrid.Visibility -ne "Collapsed") { $script:RecProgressGrid.Visibility = "Collapsed" }
        if ($script:RecStatusBorder.Visibility -ne "Visible")   { $script:RecStatusBorder.Visibility = "Visible" }
    }
    elseif ((Get-Date) -lt $script:DoneUntil) {
        if ($script:RecLabelText.Text -ne $script:DoneLabelText) {
            $script:RecLabelText.Text = $script:DoneLabelText
        }
        if ($script:RecHintText.Text -ne "") { $script:RecHintText.Text = "" }
        if ($script:RecProgressGrid.Visibility -ne "Collapsed") { $script:RecProgressGrid.Visibility = "Collapsed" }
        if ($script:RecStatusBorder.Visibility -ne "Visible")   { $script:RecStatusBorder.Visibility = "Visible" }
    }
    else {
        if ($script:RecStatusBorder.Visibility -ne "Collapsed") {
            $script:RecStatusBorder.Visibility = "Collapsed"
        }
    }

    Set-Status (T "02_Connected") $green
})

# ============================================================
# Show window
# ============================================================
$window.Add_Loaded({
    Apply-TaskbarIcon

    # Icon in the top title bar (the taskbar is already covered by $window.Icon and Apply-TaskbarIcon)
    if ($script:AppIcon) {
        $script:TitleIconImage.Source = $script:AppIcon
        $script:TitleIconImage.Visibility = [System.Windows.Visibility]::Visible
        $script:TitleIconPlaceholder.Visibility = [System.Windows.Visibility]::Collapsed
    }

    $script:CurrentLang = Get-CurrentLanguage
    Load-LangDict $script:CurrentLang
    Refresh-AllTexts
    Set-PicturePanelState -Open (Get-PictureOpenSetting) -Persist $false

    Connect-Mpv | Out-Null
    Populate-Combos
    $script:PipeTimer.Start()
    $script:PollTimer.Start()
})

$window.Add_Closed({
    $script:Connected = $false
    $script:PipeTimer.Stop()
    $script:PollTimer.Stop()
    $script:VolumeTimer.Stop()
    $script:BoostTimer.Stop()
    $script:FitTimer.Stop()
    if ($script:PicTimer.IsEnabled) { $script:PicTimer.Stop(); try { Send-PicturePending } catch { } }
    if ($script:Pipe) { try { $script:Pipe.Dispose() } catch { } }
})

$window.Add_Closing({
    param($s, $e)
    if (-not $script:Connected) { return }

    $isRec  = $script:Props["user-data/is_recording"]
    $isProc = $script:Props["user-data/is_processing"]
    if ($isRec -eq $true -or $isProc -eq $true) {
        $e.Cancel = $true
        Set-Log (T "02_CannotCloseWhileRecording")
    }
})

# ============================================================
# Window hook: pause timers during drag
# ============================================================
$window.Add_SourceInitialized({
    $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle
    $source = [System.Windows.Interop.HwndSource]::FromHwnd($hwnd)
    $source.AddHook([System.Windows.Interop.HwndSourceHook]{
        param($h, $msg, $wParam, $lParam, [ref]$handled)
        if ($msg -eq 0x0231) {
            if ($script:PipeTimer) { $script:PipeTimer.Stop() }
            if ($script:PollTimer) { $script:PollTimer.Stop() }
        } elseif ($msg -eq 0x0232) {
            if ($script:Connected) {
                if ($script:PipeTimer) { $script:PipeTimer.Start() }
                if ($script:PollTimer) { $script:PollTimer.Start() }
            }
        }
        return [IntPtr]::Zero
    })
})

try { Enable-MscTaskbarIcon -Window $window -IconCandidates @((Join-Path $script:RootDir 'data\icon\stmenumsc.ico')) -Name 'TachyCapture Stream Menu' -ScriptPath $PSCommandPath } catch { }
$window.ShowDialog() | Out-Null