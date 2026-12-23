# Setup_MSCGUI.ps1 - By TyRaS-SW
# Setup wizard for TachyCapture (WPF, EN/ES/JP, PowerShell 5+ / Win 10-11)
# Translations: STPAPP_<lang>.dat (keys "01_"); active lang: user\OSDLang.dat

# WPF needs an STA thread: relaunch in STA if the host started us in MTA
$script:StaError = $null
if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    if ($PSCommandPath) {
        try {
            $relaunch = '-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $PSCommandPath + '"'
            Start-Process -FilePath 'powershell.exe' -ArgumentList $relaunch -ErrorAction Stop
            exit
        } catch {
            $script:StaError = $_.Exception.Message
        }
    } else {
        $script:StaError = 'The script path is unknown.'
    }
}

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

# WPF cannot run outside an STA thread: say why instead of failing later with an obscure error
if ($script:StaError) {
    [System.Windows.MessageBox]::Show(
        "Could not restart in STA mode (required by WPF):`r`n" + $script:StaError,
        "Setup", 'OK', 'Error') | Out-Null
    exit 1
}

# ============================================================
#  APPMODELID
# ============================================================
# Temp files of this tool (including the C# compiled below) go to portable_config\temp\tools\<PID>; see data\modules\msc_temp.ps1.
# True when every character of the text survives a round trip through the ANSI code page.
# csc.exe (Add-Type), WScript.Shell and .url files are ANSI based: a character such as U+2011 (non-breaking
# hyphen) in a folder name becomes '?' and the compile fails with "El nombre del directorio no es valido".
function Test-AnsiSafe([string]$text) {
    if ([string]::IsNullOrEmpty($text)) { return $true }
    try {
        $enc = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage)
        return ($enc.GetString($enc.GetBytes($text)) -ceq $text)
    } catch { return $false }
}

$script:OrigTemp = $env:TEMP
$script:OrigTmp  = $env:TMP
try { if ($PSScriptRoot) { . (Join-Path $PSScriptRoot '..\modules\msc_temp.ps1') } } catch { }
# The C# below is compiled into TEMP. If the MSC folder has characters csc cannot handle, do not use it as TEMP.
if (-not (Test-AnsiSafe $env:TEMP)) {
    $env:TEMP = $script:OrigTemp
    $env:TMP  = $script:OrigTmp
    if (-not (Test-AnsiSafe $env:TEMP)) {
        foreach ($alt in @((Join-Path $env:SystemRoot 'Temp'), (Join-Path $env:ProgramData 'MSC-temp'))) {
            try {
                if (-not (Test-Path -LiteralPath $alt)) { [void](New-Item -ItemType Directory -Force -Path $alt -ErrorAction Stop) }
                if (Test-AnsiSafe $alt) { $env:TEMP = $alt; $env:TMP = $alt; break }
            } catch { }
        }
    }
}
$script:NativeErrIcon = $null
$script:NativeErrLnk  = $null
try { Add-Type -ErrorAction Stop -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class TaskbarAppId {
    [DllImport("shell32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern int SetCurrentProcessExplicitAppUserModelID(string AppID);
}

// Sets the window icon at Win32 level (WM_SETICON). The taskbar button reads this icon;
// LoadImage picks the right frame of the .ico for the DPI of the window.
public static class WindowIconHelper {
    [DllImport("user32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    private static extern IntPtr LoadImage(IntPtr hInst, string name, uint type, int cx, int cy, uint fuLoad);
    [DllImport("user32.dll")]
    private static extern IntPtr SendMessage(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")]
    private static extern int GetSystemMetrics(int index);
    [DllImport("user32.dll")]
    private static extern int GetSystemMetricsForDpi(int index, uint dpi);
    [DllImport("user32.dll")]
    private static extern uint GetDpiForWindow(IntPtr hWnd);

    private static int Metric(int index, uint dpi) {
        if (dpi > 0) {
            try { return GetSystemMetricsForDpi(index, dpi); } catch (EntryPointNotFoundException) { }
        }
        return GetSystemMetrics(index);
    }

    public static bool Apply(IntPtr hwnd, string icoPath) {
        uint dpi = 0;
        try { dpi = GetDpiForWindow(hwnd); } catch (EntryPointNotFoundException) { }
        int big = Metric(11, dpi);     // SM_CXICON
        int small = Metric(49, dpi);   // SM_CXSMICON
        if (big <= 0) big = 32;
        if (small <= 0) small = 16;
        IntPtr hBig = LoadImage(IntPtr.Zero, icoPath, 1, big, big, 0x10);        // IMAGE_ICON, LR_LOADFROMFILE
        IntPtr hSmall = LoadImage(IntPtr.Zero, icoPath, 1, small, small, 0x10);
        if (hSmall != IntPtr.Zero) SendMessage(hwnd, 0x80, IntPtr.Zero, hSmall);  // WM_SETICON, ICON_SMALL
        if (hBig != IntPtr.Zero) SendMessage(hwnd, 0x80, new IntPtr(1), hBig);    // ICON_BIG
        return hBig != IntPtr.Zero || hSmall != IntPtr.Zero;
    }
}

// Per-window taskbar properties (AppUserModel.ID + Relaunch*). Without RelaunchIconResource the taskbar
// button of a script hosted by powershell.exe keeps showing the PowerShell icon.
public static class WindowPropsHelper {
    [StructLayout(LayoutKind.Sequential)]
    private struct PROPERTYKEY { public Guid fmtid; public uint pid; }
    [StructLayout(LayoutKind.Sequential)]
    private struct PROPVARIANT { public ushort vt; public ushort r1; public ushort r2; public ushort r3; public IntPtr p1; public IntPtr p2; }

    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99")]
    private interface IPropertyStore {
        [PreserveSig] int GetCount(out uint cProps);
        [PreserveSig] int GetAt(uint iProp, out PROPERTYKEY pkey);
        [PreserveSig] int GetValue(ref PROPERTYKEY key, out PROPVARIANT pv);
        [PreserveSig] int SetValue(ref PROPERTYKEY key, ref PROPVARIANT pv);
        [PreserveSig] int Commit();
    }

    [DllImport("shell32.dll")]
    private static extern int SHGetPropertyStoreForWindow(IntPtr hwnd, ref Guid riid, [MarshalAs(UnmanagedType.Interface)] out IPropertyStore propStore);
    [DllImport("propsys.dll", CharSet=CharSet.Unicode)]
    private static extern int InitPropVariantFromString([MarshalAs(UnmanagedType.LPWStr)] string psz, out PROPVARIANT ppropvar);
    [DllImport("ole32.dll")]
    private static extern int PropVariantClear(ref PROPVARIANT pvar);

    private static readonly Guid AppModelFmt = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3");

    private static void SetStr(IPropertyStore store, uint pid, string value) {
        if (string.IsNullOrEmpty(value)) return;
        PROPERTYKEY key = new PROPERTYKEY();
        key.fmtid = AppModelFmt;
        key.pid = pid;
        PROPVARIANT pv;
        if (InitPropVariantFromString(value, out pv) != 0) return;
        try { store.SetValue(ref key, ref pv); } finally { PropVariantClear(ref pv); }
    }

    // pids: 2 = RelaunchCommand, 3 = RelaunchIconResource, 4 = RelaunchDisplayNameResource, 5 = ID
    public static int Apply(IntPtr hwnd, string appId, string relaunchCmd, string relaunchIcon, string relaunchName) {
        Guid iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99");
        IPropertyStore store;
        int hr = SHGetPropertyStoreForWindow(hwnd, ref iid, out store);
        if (hr != 0 || store == null) return hr;
        try {
            SetStr(store, 5, appId);
            SetStr(store, 2, relaunchCmd);
            SetStr(store, 3, relaunchIcon);
            SetStr(store, 4, relaunchName);
            store.Commit();
        } finally { Marshal.ReleaseComObject(store); }
        return 0;
    }
}
"@ } catch { $script:NativeErrIcon = $_.Exception.Message }

$script:AppUserModelID = "TyRaS.TachyCapture.Setup"
try {
    [TaskbarAppId]::SetCurrentProcessExplicitAppUserModelID($script:AppUserModelID) | Out-Null
} catch {}

# ============================================================
#  NATIVE SHORTCUT CREATOR (C#)
# ============================================================
try { Add-Type -ErrorAction Stop -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class ShortcutCreator
{
    [ComImport, Guid("00021401-0000-0000-C000-000000000046")]
    private class ShellLink { }

    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("000214F9-0000-0000-C000-000000000046")]
    private interface IShellLink
    {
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
    private interface IPersistFile
    {
        void GetClassID(out Guid pClassID);
        void IsDirty();
        void Load([MarshalAs(UnmanagedType.LPWStr)] string pszFileName, int dwMode);
        void Save([MarshalAs(UnmanagedType.LPWStr)] string pszFileName, bool fRemember);
        void SaveCompleted([MarshalAs(UnmanagedType.LPWStr)] string pszFileName);
        void GetCurFile([MarshalAs(UnmanagedType.LPWStr)] out string ppszFileName);
    }

    public static void CreateShortcut(string lnkPath, string targetPath, string workingDir, string iconPath, int iconIndex = 0)
    {
        Type shellLinkType = Type.GetTypeFromCLSID(new Guid("00021401-0000-0000-C000-000000000046"));
        object shellLink = Activator.CreateInstance(shellLinkType);
        IShellLink link = (IShellLink)shellLink;
        IPersistFile persist = (IPersistFile)shellLink;

        link.SetPath(targetPath);
        link.SetWorkingDirectory(workingDir);
        if (!string.IsNullOrEmpty(iconPath))
            link.SetIconLocation(iconPath, iconIndex);

        persist.Save(lnkPath, true);
        Marshal.ReleaseComObject(shellLink);
    }
}
"@ } catch { $script:NativeErrLnk = $_.Exception.Message }

# ============================================================
#  ROOT DIRECTORY DETECTION
# ============================================================
function Get-ScriptDir {
    if ($PSCommandPath) { return (Split-Path -Parent $PSCommandPath) }
    return (Get-Location).Path
}

function Get-RootDir {
    $scriptDir = Get-ScriptDir
    if ((Split-Path $scriptDir -Leaf) -eq 'script' -and (Split-Path (Split-Path $scriptDir -Parent) -Leaf) -eq 'data') {
        return Split-Path -Parent (Split-Path -Parent $scriptDir)
    }
    return $scriptDir
}
$script:RootDir = Get-RootDir

# Global UTF8 without BOM encoding
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

# ============================================================
#  PATHS
# ============================================================
# Import settings from an older layout before reading them
if (-not (Test-Path (Join-Path $script:RootDir "user\.migrated3"))) {
    try { & (Join-Path $script:RootDir "data\modules\msc_migrate.ps1") -Root $script:RootDir } catch {}
}
$script:AudioModePath   = Join-Path $script:RootDir "user\menu\audio_mode.txt"
$script:HoverVolumePath = Join-Path $script:RootDir "user\menu\hover_volume.txt"
$script:ShotFormatPath  = Join-Path $script:RootDir "user\menu\screenshot_format.txt"
$script:PngCompPath     = Join-Path $script:RootDir "user\menu\screenshot_png_compression.txt"
$script:ShotDirPath     = Join-Path $script:RootDir "user\menu\screenshots_dir.txt"
$script:RecDirPath      = Join-Path $script:RootDir "user\menu\records_dir.txt"
$script:SaveNoDevicesPath = Join-Path $script:RootDir "user\menu\save_without_devices.txt"
$script:ShotDirValue    = ""   # "" = default folder
$script:RecDirValue     = ""

# ============================================================
#  AUDIO MODE (user\menu\audio_mode.txt)
# ============================================================
function Get-AudioModeSetting {
    if (-not (Test-Path $script:AudioModePath)) { return "plugin" }
    try {
        $content = (Get-Content $script:AudioModePath -Encoding UTF8 -Raw).Trim().ToLower()
        if ($content -eq "ffplay") { return "ffplay" }
        return "plugin"
    } catch { return "plugin" }
}

function Set-AudioModeSetting([string]$mode) {
    $dir = Split-Path -Parent $script:AudioModePath
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $value = if ($mode -eq "ffplay") { "ffplay" } else { "plugin" }
    [System.IO.File]::WriteAllText($script:AudioModePath, $value, $script:Utf8NoBom)
}

# ============================================================
#  HOVER VOLUME (user\menu\hover_volume.txt)
# ============================================================
function Get-HoverVolumeSetting {
    if (-not (Test-Path $script:HoverVolumePath)) { return "no" }
    try {
        $content = (Get-Content $script:HoverVolumePath -Encoding UTF8 -Raw).Trim().ToLower()
        if ($content -eq "yes") { return "yes" }
        return "no"
    } catch { return "no" }
}

function Set-HoverVolumeSetting([string]$value) {
    $dir = Split-Path -Parent $script:HoverVolumePath
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $v = if ($value -eq "yes") { "yes" } else { "no" }
    [System.IO.File]::WriteAllText($script:HoverVolumePath, $v, $script:Utf8NoBom)
}

# ============================================================
#  SAVE OPTIONS WITHOUT DEVICES (user\menu\save_without_devices.txt)
#  "yes" = APPLY SETUP does not require a video and an audio device. Default (no file): "no".
# ============================================================
function Get-SaveNoDevicesSetting {
    if (-not (Test-Path $script:SaveNoDevicesPath)) { return "no" }
    try {
        $content = (Get-Content $script:SaveNoDevicesPath -Encoding UTF8 -Raw).Trim().ToLower()
        if ($content -eq "yes") { return "yes" }
        return "no"
    } catch { return "no" }
}

function Set-SaveNoDevicesSetting([string]$value) {
    $dir = Split-Path -Parent $script:SaveNoDevicesPath
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $v = if ($value -eq "yes") { "yes" } else { "no" }
    [System.IO.File]::WriteAllText($script:SaveNoDevicesPath, $v, $script:Utf8NoBom)
}

# Called when the checkbox changes: the choice is remembered right away
function Save-NoDevicesChoice([bool]$on) {
    try { Set-SaveNoDevicesSetting $(if ($on) { "yes" } else { "no" }) }
    catch { Set-Status 'ErrStatus' $script:ERROR_C @($_.Exception.Message) }
}

# ============================================================
#  SCREENSHOT FORMAT (user\menu\screenshot_format.txt, screenshot_png_compression.txt)
#  Read at startup by scripts\screenshot_tools.lua. Without the files mpv.conf decides (jpg).
# ============================================================
function Get-ScreenshotFormatSetting {
    if (-not (Test-Path $script:ShotFormatPath)) { return "jpg" }
    try {
        $content = (Get-Content $script:ShotFormatPath -Encoding UTF8 -Raw).Trim().ToLower()
        if ($content -eq "png") { return "png" }
        return "jpg"
    } catch { return "jpg" }
}

function Get-PngCompressionSetting {
    if (-not (Test-Path $script:PngCompPath)) { return 7 }
    try {
        $content = (Get-Content $script:PngCompPath -Encoding UTF8 -Raw).Trim()
        $n = 0
        if ([int]::TryParse($content, [ref]$n) -and $n -ge 0 -and $n -le 9) { return $n }
        return 7
    } catch { return 7 }
}

function Set-ScreenshotSettings([string]$format, [string]$level) {
    $dir = Split-Path -Parent $script:ShotFormatPath
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $f = if ($format -eq "png") { "png" } else { "jpg" }
    $n = 0
    if (-not [int]::TryParse($level, [ref]$n) -or $n -lt 0 -or $n -gt 9) { $n = 7 }
    [System.IO.File]::WriteAllText($script:ShotFormatPath, $f, $script:Utf8NoBom)
    [System.IO.File]::WriteAllText($script:PngCompPath, [string]$n, $script:Utf8NoBom)
}

# ============================================================
#  FOLDERS (user\menu\screenshots_dir.txt, records_dir.txt)
#  One absolute path per file. No file = the default folder. Read by
#  scripts\screenshot_tools.lua and scripts\autocompress.lua (via msc_paths.custom_dir).
# ============================================================
function Get-FolderSetting([string]$path) {
    if (-not (Test-Path $path)) { return "" }
    try { return (Get-Content $path -Encoding UTF8 -Raw).Trim() } catch { return "" }
}

function Set-FolderSetting([string]$path, [string]$value) {
    if ([string]::IsNullOrWhiteSpace($value)) {
        if (Test-Path $path) { Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue }
        return
    }
    $dir = Split-Path -Parent $path
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [System.IO.File]::WriteAllText($path, $value.Trim(), $script:Utf8NoBom)
}

function Select-FolderDialog([string]$description, [string]$current) {
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = $description
    $dlg.ShowNewFolderButton = $true
    if ($current -and (Test-Path -LiteralPath $current)) { $dlg.SelectedPath = $current }
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $dlg.SelectedPath }
    return $null
}

function Update-FolderTexts {
    if ($script:ShotDirValue) { $script:tbShotDir.Text = $script:ShotDirValue } else { $script:tbShotDir.Text = (T 'S5ShotDirIsDefault') }
    if ($script:RecDirValue)  { $script:tbRecDir.Text  = $script:RecDirValue }  else { $script:tbRecDir.Text  = (T 'S5RecDirIsDefault') }
}

# ============================================================
#  LANGUAGE (STPAPP_xx.dat system, prefix "02_")
# ============================================================
$script:LangDir      = Join-Path $script:RootDir "data\lang"
$script:OSDLangFile  = Join-Path $script:RootDir "user\OSDLang.dat"
$script:LangListFile = Join-Path $script:LangDir "language_list.dat"
$script:LangPrefix   = "STPAPP"
$script:KeyPrefix    = "02_"
$script:LangDict     = @{}
$script:CurrentLang  = "en"

function Get-CurrentLanguage {
    if (-not (Test-Path $script:OSDLangFile)) { return "en" }
    try {
        $content = [System.IO.File]::ReadAllText($script:OSDLangFile, [System.Text.Encoding]::UTF8)
        $content = $content.Trim().TrimStart([char]0xFEFF).ToLower()
        if ($content -eq "") { return "en" }
        return $content
    } catch { return "en" }
}

function Set-CurrentLanguage {
    param([string]$Lang)
    try {
        if (-not (Test-Path $script:LangDir)) { New-Item -ItemType Directory -Path $script:LangDir -Force | Out-Null }
        [System.IO.File]::WriteAllText($script:OSDLangFile, $Lang, $script:Utf8NoBom)
        return $true
    } catch { return $false }
}

function Get-AvailableLanguages {
    $fallback = @("en", "es")
    if (-not (Test-Path $script:LangListFile)) { return $fallback }
    $langs = @()
    try {
        foreach ($line in [System.IO.File]::ReadAllLines($script:LangListFile, [System.Text.Encoding]::UTF8)) {
            $clean = $line.Trim().TrimStart([char]0xFEFF).ToLower()
            if ($clean -ne "" -and -not $clean.StartsWith("#")) {
                if ($langs -notcontains $clean) { $langs += $clean }
            }
        }
    } catch { }
    if ($langs.Count -eq 0) { return $fallback }
    return $langs
}

function Load-LangDict {
    param([string]$Lang)
    $script:LangDict = @{}
    foreach ($l in @($Lang, "en")) {
        $file = Join-Path $script:LangDir ($script:LangPrefix + "_" + $l + ".dat")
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
                $v = $v.Replace('`r`n', "`r`n").Replace('`n', "`n")
                if (-not $script:LangDict.ContainsKey($k)) { $script:LangDict[$k] = $v }
            }
        } catch { }
    }
}

function T {
    param([string]$Key)
    $LookupKey = if ($Key -match '^\d\d_') { $Key } else { $script:KeyPrefix + $Key }
    if ($script:LangDict.ContainsKey($LookupKey)) { return $script:LangDict[$LookupKey] }
    if ($script:LangDict.ContainsKey($Key)) { return $script:LangDict[$Key] }
    return $Key
}

function TK {
    param([string]$Key)
    return ('{T:' + $Key + '}')
}
function TKA {
    param([string]$Key, [object[]]$FmtArgs)
    return [PSCustomObject]@{ TKey = $Key; TArgs = $FmtArgs }
}

function Resolve-FmtArgs {
    param($ArgList)
    if ($null -eq $ArgList) { return ,@() }
    $out = New-Object System.Collections.ArrayList
    foreach ($a in @($ArgList)) {
        if ($a -is [string] -and $a -match '^\{T:(\w+)\}$') {
            [void]$out.Add((T $Matches[1]))
        } elseif (($null -ne $a) -and ($a -isnot [string]) -and ($null -ne $a.PSObject.Properties['TKey'])) {
            [void]$out.Add((Format-TKey $a.TKey $a.TArgs))
        } else {
            [void]$out.Add($a)
        }
    }
    return ,($out.ToArray())
}

function Format-TKey {
    param([string]$Key, $ArgList)
    $t = T $Key
    $fa = Resolve-FmtArgs $ArgList
    if (($null -ne $fa) -and ($fa.Count -gt 0)) {
        try { $t = [string]::Format($t, [object[]]$fa) } catch {}
    }
    return $t
}

function New-KeyedException {
    param([string]$Key, [object[]]$FmtArgs)
    $ex = New-Object System.Exception $Key
    $ex.Data['tkey']  = $Key
    $ex.Data['targs'] = $(if ($null -ne $FmtArgs) { $FmtArgs } else { @() })
    return $ex
}

function Get-ExceptionArg {
    param($Ex)
    $cur = $Ex
    while ($null -ne $cur) {
        try {
            if ($cur.Data.Contains('tkey')) { return (TKA $cur.Data['tkey'] $cur.Data['targs']) }
        } catch {}
        $cur = $cur.InnerException
    }
    return $Ex.Message
}

$script:CurrentLang = Get-CurrentLanguage
Load-LangDict $script:CurrentLang

# ============================================================
#  COLOR PALETTE
# ============================================================
function New-Brush([string]$hex) {
    $b = (New-Object System.Windows.Media.BrushConverter).ConvertFromString($hex)
    try { if ($b.CanFreeze) { $b.Freeze() } } catch {}
    return $b
}

$script:ACCENT3 = New-Brush '#F1A630'
$script:MUTED   = New-Brush '#828296'
$script:SUCCESS = New-Brush '#48C774'
$script:ERROR_C = New-Brush '#FF6464'

# ============================================================
#  UI PUMP (DoEvents equivalent for WPF)
# ============================================================
function Pump-Ui {
    try {
        $frame = New-Object System.Windows.Threading.DispatcherFrame
        [void][System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
            'Background',
            [System.Windows.Threading.DispatcherOperationCallback]{ param($f) $f.Continue = $false; return $null },
            $frame)
        [System.Windows.Threading.Dispatcher]::PushFrame($frame)
    } catch {}
}

function Show-Msg([string]$Text, [string]$Title, $Buttons = 'OK', $Icon = 'None') {
    try { return [System.Windows.MessageBox]::Show($script:window, $Text, $Title, $Buttons, $Icon) }
    catch { return [System.Windows.MessageBox]::Show($Text, $Title, $Buttons, $Icon) }
}

# ============================================================
#  WPF WINDOW
# ============================================================
$stylesXaml = @'
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="#262630"/>
      <Setter Property="BorderBrush" Value="#63B3ED"/>
      <Setter Property="BorderThickness" Value="0,3,0,0"/>
      <Setter Property="CornerRadius" Value="10"/>
      <Setter Property="Padding" Value="16,12,16,14"/>
    </Style>

    <Style x:Key="BtnPrimary" TargetType="Button">
      <Setter Property="Background" Value="#63B3ED"/>
      <Setter Property="Foreground" Value="#121216"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="8">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="Opacity" Value="0.9"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="bd" Property="Opacity" Value="0.75"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="bd" Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="BtnGhost" TargetType="Button">
      <Setter Property="Foreground" Value="#828296"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="8">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="#262630"/>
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
            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="8">
              <ContentPresenter x:Name="cp" HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="#FF6464"/>
                <Setter TargetName="cp" Property="TextElement.Foreground" Value="#FFFFFF"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="RadioButton">
      <Setter Property="Foreground" Value="#DCDCE6"/>
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Grid Background="Transparent">
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
              </Grid.ColumnDefinitions>
              <Border x:Name="box" Width="14" Height="14" Background="#1C1C23" BorderBrush="#828296" BorderThickness="1" CornerRadius="7" Margin="0,1,6,0" VerticalAlignment="Top">
                <Ellipse x:Name="check" Width="6" Height="6" Fill="#63B3ED" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Collapsed"/>
              </Border>
              <ContentPresenter Grid.Column="1" VerticalAlignment="Top" TextElement.Foreground="{TemplateBinding Foreground}">
                <ContentPresenter.Resources>
                  <Style TargetType="TextBlock"><Setter Property="TextWrapping" Value="Wrap"/></Style>
                </ContentPresenter.Resources>
              </ContentPresenter>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="box" Property="BorderBrush" Value="#63B3ED"/>
                <Setter TargetName="check" Property="Visibility" Value="Visible"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.45"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="#DCDCE6"/>
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Grid Background="Transparent">
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
              </Grid.ColumnDefinitions>
              <Border x:Name="box" Width="16" Height="16" Background="#1C1C23" BorderBrush="#828296" BorderThickness="1" CornerRadius="4" Margin="0,0,8,0" VerticalAlignment="Center">
                <Path x:Name="check" Data="M 0,4 L 3,7 L 8,0" Stroke="#63B3ED" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" Stretch="Uniform" Width="9" Height="8" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Collapsed"/>
              </Border>
              <ContentPresenter Grid.Column="1" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="box" Property="BorderBrush" Value="#63B3ED"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="box" Property="BorderBrush" Value="#63B3ED"/>
                <Setter TargetName="check" Property="Visibility" Value="Visible"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.45"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ComboBox">
      <Setter Property="Background" Value="#1C1C23"/>
      <Setter Property="Foreground" Value="#DCDCE6"/>
      <Setter Property="BorderBrush" Value="#828296"/>
      <Setter Property="Padding" Value="6,4"/>
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBox">
            <Grid>
              <Border x:Name="bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6"/>
              <ToggleButton x:Name="ToggleButton" Background="Transparent" BorderThickness="0" IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}" ClickMode="Press">
                <ToggleButton.Template>
                  <ControlTemplate TargetType="ToggleButton">
                    <Border Background="Transparent"/>
                  </ControlTemplate>
                </ToggleButton.Template>
              </ToggleButton>
              <ContentPresenter x:Name="ContentSite" IsHitTestVisible="False" Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}" TextElement.Foreground="{TemplateBinding Foreground}" Margin="8,0,24,0" VerticalAlignment="Center" HorizontalAlignment="Left"/>
              <TextBlock Text="&#xE70D;" FontFamily="Segoe MDL2 Assets" FontSize="10" Foreground="#828296" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,8,0" IsHitTestVisible="False"/>
              <Popup x:Name="PART_Popup" AllowsTransparency="True" Placement="Bottom" IsOpen="{TemplateBinding IsDropDownOpen}" PopupAnimation="Slide">
                <Border Background="#1C1C23" BorderBrush="#828296" BorderThickness="1" CornerRadius="6" Margin="0,2,0,0" MinWidth="{TemplateBinding ActualWidth}">
                  <ScrollViewer MaxHeight="220">
                    <ItemsPresenter/>
                  </ScrollViewer>
                </Border>
              </Popup>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ComboBoxItem">
      <Setter Property="Foreground" Value="#DCDCE6"/>
      <Setter Property="Padding" Value="8,4"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBoxItem">
            <Border x:Name="bd" Background="Transparent" Padding="{TemplateBinding Padding}">
              <ContentPresenter TextElement.Foreground="{TemplateBinding Foreground}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="#33333F"/>
              </Trigger>
              <Trigger Property="IsSelected" Value="True">
                <Setter TargetName="bd" Property="Background" Value="#63B3ED"/>
                <Setter Property="Foreground" Value="#121216"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="8"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Grid Background="Transparent">
              <Track x:Name="PART_Track" IsDirectionReversed="True">
                <Track.Thumb>
                  <Thumb>
                    <Thumb.Template>
                      <ControlTemplate TargetType="Thumb">
                        <Border Background="#4A4A5C" CornerRadius="4" Margin="2,0,2,0"/>
                      </ControlTemplate>
                    </Thumb.Template>
                  </Thumb>
                </Track.Thumb>
              </Track>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
'@

$xamlMain = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        x:Name="win" Title="" Width="1180" SizeToContent="Height"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        ResizeMode="CanMinimize" WindowStartupLocation="CenterScreen"
        FontFamily="Segoe UI Variable Text, Segoe UI" UseLayoutRounding="True">
  <Window.Resources>
__STYLES__
  </Window.Resources>

  <Grid>
    <Border CornerRadius="16" Background="#121216" BorderBrush="#262630" BorderThickness="1">
      <Grid>
        <Grid.RowDefinitions>
          <RowDefinition Height="46"/>
          <RowDefinition Height="*"/>
        </Grid.RowDefinitions>

        <!-- Title bar -->
        <Grid x:Name="titleBar" Grid.Row="0" Background="Transparent">
          <StackPanel Orientation="Horizontal" Margin="20,0,0,0" VerticalAlignment="Center">
            <Border x:Name="icoBadge" Width="18" Height="18" CornerRadius="5" Margin="0,0,10,0">
              <Border.Background>
                <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                  <GradientStop Color="#63B3ED" Offset="0"/>
                  <GradientStop Color="#48DB9B" Offset="1"/>
                </LinearGradientBrush>
              </Border.Background>
            </Border>
            <Image x:Name="icoImg" Width="18" Height="18" Margin="0,0,10,0" Visibility="Collapsed" RenderOptions.BitmapScalingMode="HighQuality"/>
            <TextBlock x:Name="lTitleBar" FontSize="12" FontWeight="SemiBold" Foreground="#828296" VerticalAlignment="Center"/>
          </StackPanel>
          <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,10,0">
            <Button x:Name="btnLang" Style="{StaticResource BtnGhost}" Foreground="#63B3ED" Width="46" Height="28" FontSize="11.5" FontWeight="Bold" Margin="0,0,8,0"/>
            <Button x:Name="btnMin" Style="{StaticResource BtnGhost}" Width="38" Height="28" FontFamily="Segoe MDL2 Assets" FontSize="10" Content="&#xE921;"/>
            <Button x:Name="btnX" Style="{StaticResource BtnGhostClose}" Width="38" Height="28" FontFamily="Segoe MDL2 Assets" FontSize="10" Content="&#xE8BB;"/>
          </StackPanel>
        </Grid>

        <!-- Content -->
        <Grid Grid.Row="1" Margin="20,0,12,14">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>

          <!-- Header -->
          <Grid Grid.Row="0" Margin="0,0,8,12">
            <StackPanel>
              <TextBlock x:Name="lAppTitle" FontSize="26" FontWeight="Bold" Foreground="#63B3ED"/>
              <TextBlock x:Name="lAppSub" FontSize="12.5" Foreground="#828296" Margin="0,2,0,0" TextWrapping="Wrap"/>
              <TextBlock x:Name="lHeaderNote" FontSize="11" Foreground="#F1A630" Margin="0,3,0,0" TextWrapping="Wrap"/>
            </StackPanel>
          </Grid>

          <!-- Cards (Grid layout for exact alignment) -->
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
            <Grid Margin="0,0,8,0">
              <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
              </Grid.RowDefinitions>
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="20"/>
                <ColumnDefinition Width="*"/>
              </Grid.ColumnDefinitions>

              <Grid Grid.Column="0">
                <Grid.RowDefinitions>
                  <RowDefinition Height="Auto"/>
                  <RowDefinition Height="Auto"/>
                  <RowDefinition Height="Auto"/>
                  <RowDefinition Height="*"/>
                </Grid.RowDefinitions>
                <Border Grid.Row="0" Margin="0,0,0,20" Padding="14,10" Style="{StaticResource Card}">
                <Grid>
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                  </Grid.ColumnDefinitions>
                  <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                  </Grid.RowDefinitions>
                  <TextBlock x:Name="lS1Title" Grid.ColumnSpan="2" FontSize="13" FontWeight="Bold" Foreground="#63B3ED" TextWrapping="Wrap" Margin="0,0,0,8"/>
                  <StackPanel Grid.Row="1" Grid.Column="0" Margin="0,0,16,0">
                    <TextBlock x:Name="lVidLbl" FontSize="11" FontWeight="Bold" Foreground="#DCDCE6" Margin="0,0,0,4"/>
                    <ComboBox x:Name="cbVideo" Height="28" FontSize="11" Margin="0,0,0,10"/>
                    <TextBlock x:Name="lAudLbl" FontSize="11" FontWeight="Bold" Foreground="#DCDCE6" Margin="0,0,0,4"/>
                    <ComboBox x:Name="cbAudio" Height="28" FontSize="11"/>
                  </StackPanel>
                  <StackPanel Grid.Row="1" Grid.Column="1" Width="180" VerticalAlignment="Top" Margin="0,18,0,0">
                    <Button x:Name="btnScan" Style="{StaticResource BtnPrimary}" Background="#63B3ED" Height="32" FontSize="12"/>
                    <TextBlock x:Name="lScanStatus" FontSize="10.5" Foreground="#828296" TextWrapping="Wrap" Margin="0,8,0,0"/>
                  </StackPanel>
                  <CheckBox x:Name="chkSaveNoDevices" Grid.Row="2" Grid.ColumnSpan="2" HorizontalAlignment="Left" Margin="0,12,0,0"/>
                </Grid>
              </Border>
                <Border Grid.Row="1" Margin="0,0,0,20" Padding="14,10" Style="{StaticResource Card}">
                <StackPanel>
                  <TextBlock x:Name="lS3Title" FontSize="13" FontWeight="Bold" Foreground="#63B3ED" TextWrapping="Wrap" Margin="0,0,0,6"/>
                  <TextBlock x:Name="lS3Note" FontSize="11.5" Foreground="#DCC882" TextWrapping="Wrap" Margin="0,0,0,10"/>
                  <RadioButton x:Name="rbShOff" GroupName="Shader" IsChecked="True" Margin="0,0,0,6"/>
                  <Grid>
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="*"/>
                      <ColumnDefinition Width="*"/>
                    </Grid.ColumnDefinitions>
                    <RadioButton x:Name="rbShOnS" Grid.Column="0" GroupName="Shader" Margin="0,0,10,0"/>
                    <RadioButton x:Name="rbShOnA" Grid.Column="1" GroupName="Shader"/>
                  </Grid>
                </StackPanel>
              </Border>
                <Border Grid.Row="2" Margin="0,0,0,20" Padding="14,10" Style="{StaticResource Card}">
                <StackPanel>
                  <TextBlock x:Name="lS4AudioTitle" FontSize="13" FontWeight="Bold" Foreground="#63B3ED" TextWrapping="Wrap" Margin="0,0,0,10"/>
                  <TextBlock x:Name="lPeriodLabel" FontSize="10.5" FontWeight="Bold" Foreground="#F1A630" TextWrapping="Wrap" Margin="0,0,0,5"/>
                  <WrapPanel Margin="0,0,0,10">
                    <RadioButton x:Name="rbPeriodMin" GroupName="Period" IsChecked="True" Margin="0,0,16,4"/>
                    <RadioButton x:Name="rbPeriodFund" GroupName="Period" Margin="0,0,16,4"/>
                    <RadioButton x:Name="rbPeriodDef" GroupName="Period" Margin="0,0,16,4"/>
                    <RadioButton x:Name="rbPeriodMax" GroupName="Period" Margin="0,0,0,4"/>
                  </WrapPanel>
                  <Grid Margin="0,0,0,10">
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="*"/>
                      <ColumnDefinition Width="200"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="lBufferSizeLabel" Grid.Column="0" FontSize="10.5" FontWeight="Bold" Foreground="#F1A630" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <ComboBox x:Name="cbBufferSize" Grid.Column="1" Height="26" FontSize="11"/>
                  </Grid>
                  <Grid>
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="*"/>
                      <ColumnDefinition Width="Auto"/>
                      <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="lZeroFillLabel" Grid.Column="0" FontSize="10.5" FontWeight="Bold" Foreground="#F1A630" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <RadioButton x:Name="rbZeroFillPop" Grid.Column="1" GroupName="ZeroFill" IsChecked="True" VerticalAlignment="Center" Margin="0,0,14,0"/>
                    <RadioButton x:Name="rbZeroFillSilence" Grid.Column="2" GroupName="ZeroFill" VerticalAlignment="Center"/>
                  </Grid>
                </StackPanel>
              </Border>
                <Border Grid.Row="3" Margin="0" Padding="14,10" Style="{StaticResource Card}">
                <StackPanel>
                  <TextBlock x:Name="lS2Title" FontSize="13" FontWeight="Bold" Foreground="#63B3ED" TextWrapping="Wrap" Margin="0,0,0,8"/>
                  <StackPanel Orientation="Horizontal">
                  <RadioButton x:Name="rbEU" GroupName="DateFmt" IsChecked="True" Margin="0,0,24,0"/>
                  <RadioButton x:Name="rbISO" GroupName="DateFmt" Margin="0,0,24,0"/>
                  <RadioButton x:Name="rbUS" GroupName="DateFmt"/>
                </StackPanel>
                </StackPanel>
              </Border>
              </Grid>
              <Grid Grid.Column="2">
                <Grid.RowDefinitions>
                  <RowDefinition Height="Auto"/>
                  <RowDefinition Height="*"/>
                </Grid.RowDefinitions>
                <Border Grid.Row="0" Margin="0,0,0,20" Padding="14,10" Style="{StaticResource Card}">
                  <StackPanel Grid.IsSharedSizeScope="True">
                    <TextBlock x:Name="lRecShotTitle" FontSize="13" FontWeight="Bold" Foreground="#63B3ED" TextWrapping="Wrap" Margin="0,0,0,10"/>
                    <Grid Margin="0,0,0,4">
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="*"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColA"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColB"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColC"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="lShotFormatLabel" Grid.Column="0" FontSize="10.5" FontWeight="Bold" Foreground="#F1A630" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <RadioButton x:Name="rbShotJpg" Grid.Column="2" GroupName="ShotFormat" IsChecked="True" VerticalAlignment="Center" Margin="0,0,14,0"/>
                    <RadioButton x:Name="rbShotPng" Grid.Column="3" GroupName="ShotFormat" VerticalAlignment="Center"/>
                  </Grid>
                  <Grid Margin="0,0,0,4">
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="*"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColA"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColB"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColC"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="lPngCompLabel" Grid.Column="0" FontSize="10.5" FontWeight="Bold" Foreground="#F1A630" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <ComboBox x:Name="cbPngCompression" Grid.Column="1" Grid.ColumnSpan="3" Height="26" FontSize="11" HorizontalAlignment="Stretch"/>
                  </Grid>
                  <StackPanel Margin="0,0,0,4">
                    <TextBlock x:Name="lShotDirLabel" FontSize="10.5" FontWeight="Bold" Foreground="#F1A630" TextWrapping="Wrap" Margin="0,0,0,3"/>
                    <Grid>
                      <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="Auto"/>
                      </Grid.ColumnDefinitions>
                      <Border Grid.Column="0" Background="#1A1A22" CornerRadius="4" Padding="8,0" Height="26">
                        <TextBlock x:Name="tbShotDir" FontSize="11" Foreground="#C8C8D8" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                      </Border>
                      <Button x:Name="btnShotDirBrowse" Grid.Column="1" Style="{StaticResource BtnPrimary}" Background="#63B3ED" Height="26" MinWidth="78" FontSize="11" Margin="6,0,0,0"/>
                      <Button x:Name="btnShotDirDefault" Grid.Column="2" Style="{StaticResource BtnPrimary}" Background="#828296" Height="26" MinWidth="78" FontSize="11" Margin="6,0,0,0"/>
                    </Grid>
                  </StackPanel>
                  <StackPanel Margin="0,0,0,4">
                    <TextBlock x:Name="lRecDirLabel" FontSize="10.5" FontWeight="Bold" Foreground="#F1A630" TextWrapping="Wrap" Margin="0,0,0,3"/>
                    <Grid>
                      <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="Auto"/>
                      </Grid.ColumnDefinitions>
                      <Border Grid.Column="0" Background="#1A1A22" CornerRadius="4" Padding="8,0" Height="26">
                        <TextBlock x:Name="tbRecDir" FontSize="11" Foreground="#C8C8D8" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                      </Border>
                      <Button x:Name="btnRecDirBrowse" Grid.Column="1" Style="{StaticResource BtnPrimary}" Background="#63B3ED" Height="26" MinWidth="78" FontSize="11" Margin="6,0,0,0"/>
                      <Button x:Name="btnRecDirDefault" Grid.Column="2" Style="{StaticResource BtnPrimary}" Background="#828296" Height="26" MinWidth="78" FontSize="11" Margin="6,0,0,0"/>
                    </Grid>
                  </StackPanel>
                  <Grid Margin="0,0,0,0">
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="*"/>
                      <ColumnDefinition Width="200"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="lS4Note" Grid.Column="0" FontSize="10.5" FontWeight="Bold" Foreground="#F1A630" TextWrapping="Wrap" VerticalAlignment="Center"/>
                    <ComboBox x:Name="cbRecTime" Grid.Column="1" Height="26" FontSize="11"/>
                  </Grid>
                  </StackPanel>
                </Border>
                <Border Grid.Row="1" Margin="0" Padding="14,10" Style="{StaticResource Card}">
                <StackPanel Grid.IsSharedSizeScope="True">
                  <TextBlock x:Name="lS5Title" FontSize="13" FontWeight="Bold" Foreground="#63B3ED" TextWrapping="Wrap" Margin="0,0,0,10"/>
                  <Grid Margin="0,0,0,4">
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="*"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColA"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColB"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColC"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="lAudioModeLabel" Grid.Column="0" FontSize="10.5" FontWeight="Bold" Foreground="#F1A630" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <RadioButton x:Name="rbAudioModeWasapi" Grid.Column="2" GroupName="AudioMode" IsChecked="True" VerticalAlignment="Center" Margin="0,0,14,0"/>
                    <RadioButton x:Name="rbAudioModeFfplay" Grid.Column="3" GroupName="AudioMode" VerticalAlignment="Center"/>
                  </Grid>
                  <Grid Margin="0,0,0,4">
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="*"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColA"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColB"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColC"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="lScLabel" Grid.Column="0" FontSize="10.5" FontWeight="Bold" Foreground="#F1A630" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <RadioButton x:Name="rbScNo" Grid.Column="2" GroupName="Shortcut" VerticalAlignment="Center" Margin="0,0,14,0"/>
                    <RadioButton x:Name="rbScYes" Grid.Column="3" GroupName="Shortcut" IsChecked="True" VerticalAlignment="Center"/>
                  </Grid>
                  <Grid Margin="0,0,0,4">
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="*"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColA"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColB"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColC"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="lIccLabel" Grid.Column="0" FontSize="10.5" FontWeight="Bold" Foreground="#F1A630" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <RadioButton x:Name="rbIccNo" Grid.Column="2" GroupName="Icc" IsChecked="True" VerticalAlignment="Center" Margin="0,0,14,0"/>
                    <RadioButton x:Name="rbIccYes" Grid.Column="3" GroupName="Icc" VerticalAlignment="Center"/>
                  </Grid>
                  <Grid Margin="0,0,0,4">
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="*"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColA"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColB"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColC"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="lOsdLabel" Grid.Column="0" FontSize="10.5" FontWeight="Bold" Foreground="#F1A630" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <RadioButton x:Name="rbOsdNo" Grid.Column="2" GroupName="Osd" IsChecked="True" VerticalAlignment="Center" Margin="0,0,14,0"/>
                    <RadioButton x:Name="rbOsdYes" Grid.Column="3" GroupName="Osd" VerticalAlignment="Center"/>
                  </Grid>
                  <Grid Margin="0,0,0,4">
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="*"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColA"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColB"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColC"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="lBorderLabel" Grid.Column="0" FontSize="10.5" FontWeight="Bold" Foreground="#F1A630" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <RadioButton x:Name="rbBorderNo" Grid.Column="1" GroupName="Border" IsChecked="True" VerticalAlignment="Center" Margin="0,0,14,0"/>
                    <RadioButton x:Name="rbBorderOnly" Grid.Column="2" GroupName="Border" VerticalAlignment="Center" Margin="0,0,14,0"/>
                    <RadioButton x:Name="rbBorderBoth" Grid.Column="3" GroupName="Border" VerticalAlignment="Center"/>
                  </Grid>
                  <Grid Margin="0,0,0,4">
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="*"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColA"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColB"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColC"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="lAutoCheckLabel" Grid.Column="0" FontSize="10.5" FontWeight="Bold" Foreground="#F1A630" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <RadioButton x:Name="rbAutoCheckNo" Grid.Column="2" GroupName="AutoCheck" IsChecked="True" VerticalAlignment="Center" Margin="0,0,14,0"/>
                    <RadioButton x:Name="rbAutoCheckYes" Grid.Column="3" GroupName="AutoCheck" VerticalAlignment="Center"/>
                  </Grid>
                  <Grid Margin="0,0,0,4">
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="*"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColA"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColB"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColC"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="lHoverVolumeLabel" Grid.Column="0" FontSize="10.5" FontWeight="Bold" Foreground="#F1A630" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <RadioButton x:Name="rbHoverVolumeNo" Grid.Column="2" GroupName="HoverVolume" IsChecked="True" VerticalAlignment="Center" Margin="0,0,14,0"/>
                    <RadioButton x:Name="rbHoverVolumeYes" Grid.Column="3" GroupName="HoverVolume" VerticalAlignment="Center"/>
                  </Grid>
                  <Grid Margin="0,0,0,0">
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="*"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColA"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColB"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColC"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="lVideoFormatLabel" Grid.Column="0" FontSize="10.5" FontWeight="Bold" Foreground="#F1A630" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <ComboBox x:Name="cbVideoFormat" Grid.Column="1" Grid.ColumnSpan="3" Height="26" FontSize="11" HorizontalAlignment="Stretch"/>
                  </Grid>
                  <Grid Margin="0,6,0,0">
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="*"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColA"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColB"/>
                      <ColumnDefinition Width="Auto" SharedSizeGroup="ColC"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="lWindowPosLabel" Grid.Column="0" FontSize="10.5" FontWeight="Bold" Foreground="#F1A630" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <DockPanel Grid.Column="1" Grid.ColumnSpan="3">
                      <Button DockPanel.Dock="Right" Margin="6,0,0,0" x:Name="btnWindowPosDefault" Style="{StaticResource BtnPrimary}" Background="#828296" Height="26" MinWidth="78" FontSize="11"/>
                      <ComboBox x:Name="cbWindowPos" Height="26" FontSize="11" HorizontalAlignment="Stretch"/>
                    </DockPanel>
                  </Grid>
                
                </StackPanel>
              </Border>
                
              </Grid>
              <Border Grid.Row="1" Grid.ColumnSpan="3" Margin="0,20,0,0" Padding="14,10" Style="{StaticResource Card}">
                <StackPanel>
                  <TextBlock x:Name="lActTitle" FontSize="13" FontWeight="Bold" Foreground="#63B3ED" Margin="0,0,0,8"/>
                  <Grid>
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="88"/>
                      <ColumnDefinition Width="*"/>
                      <ColumnDefinition Width="*"/>
                      <ColumnDefinition Width="*"/>
                    </Grid.ColumnDefinitions>
                    <ComboBox x:Name="cbMenuLang" Grid.Column="0" Height="36" FontSize="12" Margin="0,0,8,0"/>
                    <Button x:Name="btnMenuToggle" Grid.Column="1" Style="{StaticResource BtnPrimary}" Background="#F1A630" Height="36" FontSize="12" Margin="0,0,8,0"/>
                    <Button x:Name="btnDefaultOpts" Grid.Column="2" Style="{StaticResource BtnPrimary}" Background="#828296" Height="36" FontSize="12" Margin="0,0,8,0"/>
                    <Button x:Name="btnApply" Grid.Column="3" Style="{StaticResource BtnPrimary}" Background="#48DB9B" Height="36" FontSize="12"/>
                  </Grid>
                  <TextBlock x:Name="lStatus" FontSize="12" Foreground="#828296" TextWrapping="Wrap" TextAlignment="Center" MinHeight="20" Margin="0,10,0,0"/>
                </StackPanel>
              </Border>

            </Grid>
          </ScrollViewer>
        </Grid>
      </Grid>
    </Border>
  </Grid>
</Window>
'@

$xaml = $xamlMain.Replace('__STYLES__', $stylesXaml)
try {
    $window = [System.Windows.Markup.XamlReader]::Parse($xaml)
    $window.MaxHeight = [System.Windows.SystemParameters]::WorkArea.Height
} catch {
    [System.Windows.MessageBox]::Show((T 'MsgXamlError') + "`r`n" + $_.Exception.Message, (T 'MsgErrorTitle'), 'OK', 'Error') | Out-Null
    exit 1
}
$script:window = $window

# Find all controls (each one becomes a script-scope variable with the same name)
$controlNames = @(
    'titleBar','btnLang','btnMin','btnX','lTitleBar','icoBadge','icoImg','lAppTitle','lAppSub','lHeaderNote',
    'lS1Title','lVidLbl','cbVideo','lAudLbl','cbAudio','btnScan','lScanStatus','chkSaveNoDevices',
    'lS5Title','lAudioModeLabel','rbAudioModeWasapi','rbAudioModeFfplay','lScLabel','rbScNo','rbScYes',
    'lIccLabel','rbIccNo','rbIccYes','lOsdLabel','rbOsdNo','rbOsdYes','lBorderLabel','rbBorderNo',
    'rbBorderOnly','rbBorderBoth','lAutoCheckLabel','rbAutoCheckNo','rbAutoCheckYes','lHoverVolumeLabel',
    'rbHoverVolumeNo','rbHoverVolumeYes','lShotFormatLabel','rbShotJpg','rbShotPng','lPngCompLabel','cbPngCompression',
    'lShotDirLabel','tbShotDir','btnShotDirBrowse','btnShotDirDefault','lRecDirLabel','tbRecDir','btnRecDirBrowse','btnRecDirDefault',
    'lVideoFormatLabel','cbVideoFormat','lWindowPosLabel','cbWindowPos','btnWindowPosDefault','lS2Title','rbEU','rbISO','rbUS',
    'lRecShotTitle','lS4Note','cbRecTime','lS3Title','lS3Note','rbShOff','rbShOnS',
    'rbShOnA','lS4AudioTitle','lPeriodLabel','rbPeriodMin','rbPeriodFund','rbPeriodDef','rbPeriodMax',
    'lBufferSizeLabel','cbBufferSize','lZeroFillLabel','rbZeroFillPop','rbZeroFillSilence','lActTitle',
    'cbMenuLang','btnMenuToggle','btnDefaultOpts','btnApply','lStatus'
)
foreach ($n in $controlNames) { Set-Variable -Name $n -Value $window.FindName($n) -Scope Script }

# ============================================================
#  WINDOW ICON + Height Fit
# ============================================================
$script:IconPath = $null
foreach ($cand in @(
    (Join-Path $script:RootDir 'data\icon\setupmsc.ico'),
    $(if ($PSScriptRoot) { Join-Path $PSScriptRoot '..\icon\setupmsc.ico' }),
    $(if ($PSScriptRoot) { Join-Path $PSScriptRoot 'icon\setupmsc.ico' })
)) {
    if ($cand -and (Test-Path -LiteralPath $cand)) { $script:IconPath = (Resolve-Path -LiteralPath $cand).Path; break }
}
if ($script:IconPath) {
    try {
        $icoBytes = [System.IO.File]::ReadAllBytes($script:IconPath)
        $icoStream = New-Object System.IO.MemoryStream(,$icoBytes)
        $icoDecoder = New-Object System.Windows.Media.Imaging.IconBitmapDecoder($icoStream, [System.Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat, [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
        $frames = @($icoDecoder.Frames)
        if ($frames.Count -gt 0) {
            # frame closest to 32 px for the WPF icon (the Win32 icon below is the one the taskbar uses)
            $winFrame = $frames | Sort-Object { [math]::Abs($_.PixelWidth - 32) } | Select-Object -First 1
            $window.Icon = $winFrame
            $big = @($frames | Where-Object { $_.PixelWidth -ge 36 } | Sort-Object { $_.PixelWidth })
            $pick = if ($big.Count -gt 0) { $big[0] } else { ($frames | Sort-Object { $_.PixelWidth } | Select-Object -Last 1) }
            $icoImg.Source = $pick
            $icoImg.Visibility = 'Visible'
            $icoBadge.Visibility = 'Collapsed'
        }
    } catch { }
}

# Taskbar icon: WPF does not always give the taskbar button the icon of a borderless window, so the
# icon is also set at Win32 level (WM_SETICON) once the window handle exists, and again on DPI changes.
function Set-NativeWindowIcon {
    if (-not $script:IconPath) { return }
    try {
        $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($script:window)).Handle
        if ($hwnd -ne [IntPtr]::Zero) {
            [void][WindowIconHelper]::Apply($hwnd, $script:IconPath)
            # AppID + relaunch icon on the window itself: this is what makes the taskbar stop showing PowerShell's icon
            if (-not $script:WinPropsDone) {
                $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
                $cmd = ''
                if ($PSCommandPath) { $cmd = '"' + $ps + '" -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $PSCommandPath + '"' }
                if ($cmd) {
                    $hr = [WindowPropsHelper]::Apply($hwnd, $script:AppUserModelID, $cmd, ($script:IconPath + ',0'), 'TachyCapture Setup')
                    if ($hr -eq 0) { $script:WinPropsDone = $true }
                }
            }
        }
    } catch { }
}
$script:WinPropsDone = $false
$window.Add_SourceInitialized({ Set-NativeWindowIcon })
$window.Add_ContentRendered({
    Set-NativeWindowIcon
    # once more shortly after: the shell sometimes reads the icon before the window is fully shown
    try {
        $script:iconTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:iconTimer.Interval = [TimeSpan]::FromMilliseconds(500)
        $script:iconTimer.Add_Tick({ param($sender, $e) try { $sender.Stop() } catch { }; Set-NativeWindowIcon })
        $script:iconTimer.Start()
    } catch { }
})
try { $window.Add_DpiChanged({ Set-NativeWindowIcon }) } catch { }

# Never bigger than the screen work area
try {
    $wa = [System.Windows.SystemParameters]::WorkArea
    if ($window.Height -gt ($wa.Height - 16)) { $window.Height = [math]::Max(560, $wa.Height - 16) }
    if ($window.Width  -gt ($wa.Width  - 16)) { $window.Width  = [math]::Max(900, $wa.Width  - 16) }
} catch { }

# ============================================================
#  STATE + STATUS LINES
# ============================================================
$script:Closing     = $false
$script:StatusKey   = 'StatusReady'
$script:StatusArgs  = @()
$script:StatusBrush = $script:MUTED
$script:ScanKey     = $null
$script:ScanArgs    = @()
$script:ScanBrush   = $script:MUTED

function Render-Status {
    $script:lStatus.Text = Format-TKey $script:StatusKey $script:StatusArgs
    $script:lStatus.Foreground = $script:StatusBrush
}
function Set-Status([string]$Key, $Brush, [object[]]$FmtArgs) {
    $script:StatusKey   = $Key
    $script:StatusArgs  = $FmtArgs
    $script:StatusBrush = if ($Brush) { $Brush } else { $script:MUTED }
    Render-Status
}

function Render-ScanStatus {
    if ($script:ScanKey) { $script:lScanStatus.Text = Format-TKey $script:ScanKey $script:ScanArgs }
    else { $script:lScanStatus.Text = '' }
    $script:lScanStatus.Foreground = $script:ScanBrush
}
function Set-ScanStatus([string]$Key, $Brush, [object[]]$FmtArgs) {
    $script:ScanKey   = $Key
    $script:ScanArgs  = $FmtArgs
    $script:ScanBrush = if ($Brush) { $Brush } else { $script:MUTED }
    Render-ScanStatus
}

# ============================================================
#  COMBOBOXES
# ============================================================
function New-ComboItem([string]$Content, [string]$Tag) {
    $i = New-Object System.Windows.Controls.ComboBoxItem
    $i.Content = $Content
    $i.Tag = $Tag
    return $i
}

function Fill-BufferCombo {
    $idx = $script:cbBufferSize.SelectedIndex
    $script:cbBufferSize.Items.Clear()
    $opts = @( @('12','S5BufOpt1'), @('20','S5BufOpt2'), @('25','S5BufOpt3'), @('30','S5BufOpt4'), @('50','S5BufOpt5'), @('100','S5BufOpt6') )
    foreach ($o in $opts) { [void]$script:cbBufferSize.Items.Add((New-ComboItem (T $o[1]) $o[0])) }
    if ($idx -ge 0 -and $idx -lt $script:cbBufferSize.Items.Count) { $script:cbBufferSize.SelectedIndex = $idx }
    else { $script:cbBufferSize.SelectedIndex = 2 }
}

function Fill-PngCompressionCombo {
    $idx = $script:cbPngCompression.SelectedIndex
    $script:cbPngCompression.Items.Clear()
    for ($i = 0; $i -le 9; $i++) {
        $label = [string]$i
        if     ($i -eq 0) { $label = "0  (" + (T 'S5PngFastest')  + ")" }
        elseif ($i -eq 7) { $label = "7  (" + (T 'S5PngDefault')   + ")" }
        elseif ($i -eq 9) { $label = "9  (" + (T 'S5PngSmallest')  + ")" }
        [void]$script:cbPngCompression.Items.Add((New-ComboItem $label ([string]$i)))
    }
    if ($idx -ge 0 -and $idx -le 9) { $script:cbPngCompression.SelectedIndex = $idx }
    else { $script:cbPngCompression.SelectedIndex = 7 }
}

function Fill-VideoFormatCombo {
    $idx = $script:cbVideoFormat.SelectedIndex
    $script:cbVideoFormat.Items.Clear()
    foreach ($f in @('auto','mjpeg','yuyv422','nv12','i420','h264')) {
        $shown = if ($f -eq 'auto') { T 'S5VideoFormatAuto' } else { $f }
        [void]$script:cbVideoFormat.Items.Add((New-ComboItem $shown $f))
    }
    if ($idx -ge 0 -and $idx -lt $script:cbVideoFormat.Items.Count) { $script:cbVideoFormat.SelectedIndex = $idx }
    else { $script:cbVideoFormat.SelectedIndex = 0 }
}

# ---- Window position (user\window-position.dat, also written by the menu) ----
function Get-WindowPosPath { return (Join-Path $script:RootDir 'user\window-position.dat') }

# Returns 'none', 'custom' (exact place saved from the menu) or "X:Y".
function Get-WindowPosSetting {
    $path = Get-WindowPosPath
    if (Test-Path -LiteralPath $path) {
        $text = [System.IO.File]::ReadAllText($path)
        if ($text -match 'preset=(\d+):(\d+)') { return ($Matches[1] + ':' + $Matches[2]) }
        if ($text -match '(?m)^x=-?\d+') { return 'custom' }
    }
    # Saved by an older version, not migrated yet
    $mu = Read-MpvUser $script:RootDir
    if ([string]$mu['geometry'] -match '^"?(\d+)%:(\d+)%"?$') { return ($Matches[1] + ':' + $Matches[2]) }
    return 'none'
}

function Set-WindowPosSetting([string]$value) {
    $mu = Read-MpvUser $script:RootDir
    if ([string]$mu['geometry'] -match '^"?\d+%:\d+%"?$') { Set-MpvUser $script:RootDir @{ geometry = $null } }
    if ($value -eq 'custom') { return }
    $path = Get-WindowPosPath
    if ($value -eq 'none') {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force -ErrorAction Stop }
        return
    }
    [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $path))
    [System.IO.File]::WriteAllText($path, "# TachyCapture - window position`r`npreset=$value`r`n", $script:Utf8NoBom)
}

function Fill-WindowPosCombo([string]$select) {
    if (-not $select) {
        $select = if ($script:cbWindowPos.SelectedItem) { [string]$script:cbWindowPos.SelectedItem.Tag } else { 'none' }
    }
    $tags = @('none','0:0','50:0','100:0','0:50','50:50','100:50','0:100','50:100','100:100')
    if ($select -eq 'custom') { $tags += 'custom' }
    $script:cbWindowPos.Items.Clear()
    foreach ($tag in $tags) {
        $key = if ($tag -eq 'none') { 'S5PosNone' } elseif ($tag -eq 'custom') { 'S5PosCustom' } else { 'S5Pos_' + $tag.Replace(':', '_') }
        [void]$script:cbWindowPos.Items.Add((New-ComboItem (T $key) $tag))
    }
    $i = [array]::IndexOf($tags, $select)
    $script:cbWindowPos.SelectedIndex = [math]::Max($i, 0)
}

function Fill-LangCombo {
    $script:cbMenuLang.Items.Clear()
    foreach ($l in (Get-AvailableLanguages)) { [void]$script:cbMenuLang.Items.Add($l.ToUpper()) }
    Select-LangCombo $script:CurrentLang
}
function Select-LangCombo([string]$lang) {
    if (-not $script:cbMenuLang) { return }
    $lang = ("" + $lang).ToLower()
    for ($i = 0; $i -lt $script:cbMenuLang.Items.Count; $i++) {
        if ($script:cbMenuLang.Items[$i].ToString().ToLower() -eq $lang) {
            $script:cbMenuLang.SelectedIndex = $i
            return
        }
    }
    if ($script:cbMenuLang.Items.Count -gt 0 -and $script:cbMenuLang.SelectedIndex -lt 0) {
        $script:cbMenuLang.SelectedIndex = 0
    }
}

# ============================================================
#  APPLY LANGUAGE
# ============================================================
function Apply-Lang {
    $window.Title    = T 'Title'
    $lTitleBar.Text  = T 'Title'
    $btnLang.Content = $script:CurrentLang.ToUpper()

    $lAppTitle.Text   = T 'AppTitle'
    $lAppSub.Text     = T 'HeaderSub'
    $lHeaderNote.Text = T 'HeaderNote'

    $lS1Title.Text      = T 'S1Title'
    $lS5Title.Text      = T 'S5Title'
    $lS2Title.Text      = T 'S2Title'
    $lS3Title.Text      = T 'S3Title'
    $lS4AudioTitle.Text = T 'S4AudioTitle'
    $lRecShotTitle.Text = T 'RecShotTitle'
    $lActTitle.Text     = T 'ActionsTitle'

    $lVidLbl.Text    = T 'S1VidLbl'
    $lAudLbl.Text    = T 'S1AudLbl'
    $btnScan.Content = T 'S1ScanBtn'
    $chkSaveNoDevices.Content = T 'S1SaveNoDevices'
    $chkSaveNoDevices.ToolTip = T 'S1SaveNoDevicesTip'

    $rbISO.Content = T 'S2Opt1'
    $rbEU.Content  = T 'S2Opt2'
    $rbUS.Content  = T 'S2Opt3'

    $lS3Note.Text    = T 'S3Note'
    $rbShOff.Content = T 'S3No'
    $rbShOnS.Content = T 'S3Sharpen'
    $rbShOnA.Content = T 'S3AA'

    $lS4Note.Text     = T 'S4Note'
    $idx = $cbRecTime.SelectedIndex
    $cbRecTime.Items.Clear()
    $secs = 30, 60, 90, 120
    for ($i = 0; $i -lt 4; $i++) { [void]$cbRecTime.Items.Add((New-ComboItem (T ('S4Opt' + ($i + 1))) ([string]$secs[$i]))) }
    $cbRecTime.SelectedIndex = [Math]::Max(0, $idx)

    $lAudioModeLabel.Text      = T 'S5AudioModeTitle'
    $rbAudioModeWasapi.Content = T 'S5AudioModeWasapi'
    $rbAudioModeFfplay.Content = T 'S5AudioModeFfplay'
    $lScLabel.Text             = T 'S5Shortcut'
    $lIccLabel.Text            = T 'S5IccTitle'
    $lOsdLabel.Text            = T 'S5OsdTitle'
    $lBorderLabel.Text         = T 'S5BorderTitle'
    $lAutoCheckLabel.Text      = T 'S5AutoCheckTitle'
    $lHoverVolumeLabel.Text    = T 'S5HoverVolumeTitle'
    $lShotFormatLabel.Text     = T 'S5ShotFormatTitle'
    $lPngCompLabel.Text        = T 'S5PngCompTitle'
    $lShotDirLabel.Text        = T 'S5ShotDirTitle'
    $lRecDirLabel.Text         = T 'S5RecDirTitle'
    $btnShotDirBrowse.Content  = T 'S5DirBrowse'
    $btnRecDirBrowse.Content   = T 'S5DirBrowse'
    $btnShotDirDefault.Content = T 'S5DirDefault'
    $btnRecDirDefault.Content  = T 'S5DirDefault'
    Update-FolderTexts
    $lVideoFormatLabel.Text    = T 'S5VideoFormatTitle'

    $rbScNo.Content         = T 'S5No'
    $rbScYes.Content        = T 'S5Yes'
    $rbIccNo.Content        = T 'S5No'
    $rbIccYes.Content       = T 'S5Yes'
    $rbOsdNo.Content        = T 'S5No'
    $rbOsdYes.Content       = T 'S5Yes'
    $rbBorderNo.Content     = T 'S5No'
    $rbBorderOnly.Content   = T 'S5BorderOnly'
    $rbBorderBoth.Content   = T 'S5BorderBoth'
    $rbAutoCheckNo.Content  = T 'S5No'
    $rbAutoCheckYes.Content = T 'S5Yes'
    $rbHoverVolumeNo.Content  = T 'S5No'
    $rbHoverVolumeYes.Content = T 'S5Yes'
    $rbShotJpg.Content        = T 'S5ShotJpg'
    $rbShotPng.Content        = T 'S5ShotPng'

    $lPeriodLabel.Text     = T 'S5PeriodTitle'
    $rbPeriodMin.Content   = T 'S5PeriodMin'
    $rbPeriodFund.Content  = T 'S5PeriodFund'
    $rbPeriodDef.Content   = T 'S5PeriodDef'
    $rbPeriodMax.Content   = T 'S5PeriodMax'
    $lBufferSizeLabel.Text = T 'S5BufferTitle'
    $lZeroFillLabel.Text   = T 'S5ZeroFillTitle'
    $rbZeroFillPop.Content     = T 'S5ZeroPop'
    $rbZeroFillSilence.Content = T 'S5ZeroSilence'

    Fill-BufferCombo
    Fill-VideoFormatCombo
    $lWindowPosLabel.Text        = T 'S5PosTitle'
    $btnWindowPosDefault.Content = T 'S5PosDefault'
    Fill-WindowPosCombo
    Fill-PngCompressionCombo

    $btnApply.Content       = T 'ApplyBtn'
    $btnMenuToggle.Content  = T 'ApplyLangBtn'
    $btnDefaultOpts.Content = T 'BtnDefaultOpts'

    Render-ScanStatus
    Render-Status
    Select-LangCombo $script:CurrentLang
}

# ============================================================
#  FILE HELPERS
# ============================================================
# Filled while Apply runs so the final message can report what really happened
$script:ApplyWritten      = New-Object System.Collections.Generic.List[string]
$script:ApplySkipped      = New-Object System.Collections.Generic.List[string]
$script:ApplyUrlFallbacks = New-Object System.Collections.Generic.List[object]   # { Path, Reason }

function Get-RelPath([string]$path) {
    if ($path.StartsWith($script:RootDir, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $path.Substring($script:RootDir.Length).TrimStart('\')
    }
    return $path
}

# Text of an exception for the warning dialog: the real message and the HRESULT when there is one
function Get-ErrText($ex) {
    $b = $ex
    try { $b = $ex.GetBaseException() } catch { }
    $t = (([string]$b.Message) -replace '\s+', ' ').Trim()
    # the HRESULT is shown only when it is a Windows/COM code (0x8013xxxx is the generic .NET one)
    $hr = [int]$b.HResult
    if ($hr -ne 0 -and ((($hr -shr 16) -band 0xFFFF) -ne 0x8013)) { $t += ' [0x' + ('{0:X8}' -f $hr) + ']' }
    if ($t.Length -gt 200) { $t = $t.Substring(0, 200) + '...' }
    return $t
}

# Method 1: native IShellLink (C# helper at the top of this file)
function New-LnkNative([string]$dest, [string]$target, [string]$workDir, [string]$icon) {
    if (-not ('ShortcutCreator' -as [type])) {
        throw ('the native helper did not compile: ' + $script:NativeErrLnk)
    }
    [ShortcutCreator]::CreateShortcut($dest, $target, $workDir, $icon, 0)
}

# Short (8.3) form of a path when the long one is not ANSI safe and the volume has short names
function Get-AnsiSafePath([string]$path) {
    if (Test-AnsiSafe $path) { return $path }
    try {
        $fso = New-Object -ComObject Scripting.FileSystemObject
        $short = $fso.GetFile($path).ShortPath
        [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($fso)
        if ($short -and (Test-AnsiSafe $short)) { return $short }
    } catch { }
    return $path
}

# Method 2: WScript.Shell (used when the native one fails)
function New-LnkWScript([string]$dest, [string]$target, [string]$workDir, [string]$icon) {
    $sh = New-Object -ComObject WScript.Shell
    try {
        $lnk = $sh.CreateShortcut($dest)
        try {
            $lnk.TargetPath = $target
            $lnk.WorkingDirectory = $workDir
            if ($icon) { $lnk.IconLocation = $icon + ',0' }
            $lnk.Save()
        } finally { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($lnk) }
    } finally { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($sh) }
}

# Creates a .lnk: native IShellLink first, then WScript.Shell. Each attempt is checked by looking for
# the file. Only when both fail a .url file is written, and the reasons go to the warning dialog.
function Ensure-Shortcut([string]$destPath, [string]$targetExe, [string]$workingDir, [string]$iconPath) {
    # an icon file that does not exist would leave the shortcut with a blank icon
    if ($iconPath -and -not (Test-Path -LiteralPath $iconPath)) { $iconPath = '' }
    try {
        $dir = Split-Path -Parent $destPath
        if ($dir -and -not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    } catch { }

    $reasons = New-Object System.Collections.Generic.List[string]
    foreach ($method in @('IShellLink', 'WScript.Shell')) {
        if ($method -eq 'WScript.Shell') {
            $unsafe = $false
            foreach ($t in @($destPath, $targetExe, $workingDir, $iconPath)) { if (-not (Test-AnsiSafe $t)) { $unsafe = $true } }
            if ($unsafe) {
                [void]$reasons.Add('WScript.Shell: skipped (a path has characters outside the ANSI code page, e.g. a non-breaking hyphen in a folder name)')
                continue
            }
        }
        try {
            if ($method -eq 'IShellLink') { New-LnkNative $destPath $targetExe $workingDir $iconPath }
            else { New-LnkWScript $destPath $targetExe $workingDir $iconPath }
            if (Test-Path -LiteralPath $destPath) {
                # the .lnk exists: drop the .url left by an older version / a previous fallback
                try {
                    $oldUrl = [System.IO.Path]::ChangeExtension($destPath, '.url')
                    if (Test-Path -LiteralPath $oldUrl) { Remove-Item -LiteralPath $oldUrl -Force -ErrorAction SilentlyContinue }
                } catch { }
                return
            }
            [void]$reasons.Add($method + ': the file was not created')
        } catch {
            [void]$reasons.Add($method + ': ' + (Get-ErrText $_.Exception))
        }
    }

    [void]$script:ApplyUrlFallbacks.Add([pscustomobject]@{ Path = $destPath; Reason = ($reasons -join ' | ') })
    # .url files are read as ANSI: no BOM, no UTF-8. The URL is percent-encoded (UTF-8 escapes), so any
    # character in the path survives; the plain paths (icon, working dir) use the 8.3 form when needed.
    $exeUrl = $targetExe
    try { $exeUrl = ([System.Uri]$targetExe).AbsoluteUri } catch { $exeUrl = 'file:///' + $targetExe.Replace('\','/') }
    # ANSI "best fit" would silently turn U+2011 into '-' and write a path that does not exist, so a path that
    # is still not ANSI safe after trying the 8.3 form is left out instead of written wrong.
    $iconSafe = if ($iconPath) { Get-AnsiSafePath $iconPath } else { '' }
    if ($iconSafe -and -not (Test-AnsiSafe $iconSafe)) { $iconSafe = '' }
    $workSafe = Get-AnsiSafePath $workingDir
    if ($workSafe -and -not (Test-AnsiSafe $workSafe)) { $workSafe = '' }
    $urlLines = @('[InternetShortcut]', ('URL=' + $exeUrl), 'IconIndex=0')
    if ($iconSafe) { $urlLines += ('IconFile=' + $iconSafe) }
    if ($workSafe) { $urlLines += ('WorkingDirectory=' + $workSafe) }
    $urlContent = ($urlLines -join "`r`n") + "`r`n"
    $urlPath = [System.IO.Path]::ChangeExtension($destPath, '.url')
    $ansi = $null
    try { $ansi = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage) } catch { $ansi = [System.Text.Encoding]::Default }
    [System.IO.File]::WriteAllText($urlPath, $urlContent, $ansi)
}

# ============================================================
#  EVENTS
# ============================================================
$btnMin.Add_Click({ $window.WindowState = 'Minimized' })
$btnX.Add_Click({ $window.Close() })
$titleBar.Add_MouseLeftButtonDown({ try { $window.DragMove() } catch {} })
$window.Add_Closing({ $script:Closing = $true })

$btnLang.Add_Click({
    $avail = @(Get-AvailableLanguages)
    if ($avail.Count -eq 0) { return }
    $idx = -1
    for ($i = 0; $i -lt $avail.Count; $i++) { if ($avail[$i] -ieq $script:CurrentLang) { $idx = $i; break } }
    $next = $avail[($idx + 1) % $avail.Count]
    if (-not (Set-CurrentLanguage -Lang $next)) {
        Set-Status 'ErrStatus' $script:ERROR_C @((TK 'ErrLangSave'))
        return
    }
    $script:CurrentLang = $next
    Load-LangDict $next
    Apply-Lang
})

$btnMenuToggle.Add_Click({
    if ($cbMenuLang.SelectedIndex -lt 0) { return }
    $targetLang = ("" + $cbMenuLang.SelectedItem).Trim().ToLower()
    if ($targetLang -eq "") { return }
    if (-not (Set-CurrentLanguage -Lang $targetLang)) {
        Set-Status 'ErrStatus' $script:ERROR_C @((TK 'ErrLangSave'))
        return
    }
    $script:CurrentLang = $targetLang
    Load-LangDict $targetLang
    Set-Status 'MenuToLanguage' $script:SUCCESS @($targetLang.ToUpper())
    Apply-Lang
})

# ============================================================
#  SCAN DEVICES
# ============================================================
$btnScan.Add_Click({
    if ($script:ScanKey -eq 'S1Scanning') { return }
    $btnScan.IsEnabled  = $false
    $btnApply.IsEnabled = $false
    Set-ScanStatus 'S1Scanning' $script:MUTED
    Pump-Ui

    $proc = $null

    try {
        $ffplayLocal = Join-Path $script:RootDir "ffplay.exe"
        if (-not (Test-Path $ffplayLocal)) {
            throw (New-KeyedException 'ErrFfplayNotFoundRoot' @($script:RootDir))
        }
        $ffplayCmd = $ffplayLocal

        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $ffplayCmd
        $psi.Arguments = '-hide_banner -list_devices true -f dshow -i dummy'
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardError = $true
        $psi.RedirectStandardOutput = $true
        $psi.StandardOutputEncoding = $script:Utf8NoBom
        $psi.StandardErrorEncoding  = $script:Utf8NoBom

        $proc = New-Object System.Diagnostics.Process
        $proc.StartInfo = $psi
        [void]$proc.Start()

        $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
        $stderrTask = $proc.StandardError.ReadToEndAsync()
        $scanClock  = [System.Diagnostics.Stopwatch]::StartNew()

        while (-not ($proc.HasExited -and $stdoutTask.IsCompleted -and $stderrTask.IsCompleted)) {
            if ($scanClock.Elapsed.TotalSeconds -ge 30) {
                throw (New-KeyedException 'ErrScanTimeout' @())
            }
            Pump-Ui
            if ($script:Closing) { return }
            Start-Sleep -Milliseconds 25
        }

        $stdout = $stdoutTask.GetAwaiter().GetResult()
        $stderr = $stderrTask.GetAwaiter().GetResult()
        $content = ($stdout + "`r`n" + $stderr)

        $vD = @()
        $aD = @()
        $inVideo = $false
        $inAudio = $false

        foreach ($line in $content -split "`r?`n") {
            if ($line -match 'DirectShow video devices') { $inVideo = $true; $inAudio = $false; continue }
            if ($line -match 'DirectShow audio devices') { $inVideo = $false; $inAudio = $true; continue }

            $m = [regex]::Match($line, '"([^"]+)"')
            if ($m.Success) {
                $name = $m.Groups[1].Value.Trim()
                if ($line -match 'Alternative name') { continue }
                if ($inVideo) { $vD += $name; continue }
                if ($inAudio) { $aD += $name; continue }
                if ($line -match '\(video\)') { $vD += $name; continue }
                if ($line -match '\(audio\)') { $aD += $name; continue }
            }
        }

        $vD = @($vD | Select-Object -Unique)
        $aD = @($aD | Select-Object -Unique)

        $cbVideo.Items.Clear()
        $cbAudio.Items.Clear()
        foreach ($d in $vD) { [void]$cbVideo.Items.Add($d) }
        foreach ($d in $aD) { [void]$cbAudio.Items.Add($d) }

        if ($cbVideo.Items.Count -gt 0) { $cbVideo.SelectedIndex = 0 }
        if ($cbAudio.Items.Count -gt 0) { $cbAudio.SelectedIndex = 0 }

        if ($vD.Count -eq 0 -and $aD.Count -eq 0) {
            Set-ScanStatus 'S1NoDevices' $script:ERROR_C
        } else {
            Set-ScanStatus 'S1Found' $script:SUCCESS @($vD.Count, $aD.Count)
        }
    }
    catch {
        Set-ScanStatus 'ErrStatus' $script:ERROR_C @((Get-ExceptionArg $_.Exception))
    }
    finally {
        if ($null -ne $proc) {
            try { if (-not $proc.HasExited) { $proc.Kill() } } catch {}
            try { $proc.Dispose() } catch {}
        }
        if (-not $script:Closing) {
            $btnScan.IsEnabled  = $true
            $btnApply.IsEnabled = $true
        }
    }
})

# ============================================================
#  DEFAULT OPTIONS BUTTON
# ============================================================
$btnDefaultOpts.Add_Click({
    $rbAudioModeWasapi.IsChecked = $true
    $rbScYes.IsChecked = $true
    $rbIccNo.IsChecked = $true
    $rbOsdNo.IsChecked = $true
    $rbBorderNo.IsChecked = $true
    $rbAutoCheckNo.IsChecked = $true
    $rbHoverVolumeNo.IsChecked = $true
    $chkSaveNoDevices.IsChecked = $false
    $cbVideoFormat.SelectedIndex = 0
    $cbWindowPos.SelectedIndex = 0
    $rbShotJpg.IsChecked = $true
    $cbPngCompression.SelectedIndex = 7
    $script:ShotDirValue = ""
    $script:RecDirValue = ""
    Update-FolderTexts

    $rbPeriodMin.IsChecked = $true
    $cbBufferSize.SelectedIndex = 2
    $rbZeroFillPop.IsChecked = $true

    $cbRecTime.SelectedIndex = 0
    $rbEU.IsChecked = $true
    $rbShOff.IsChecked = $true

    Set-Status 'StatusDefaultsLoaded' $script:ACCENT3
})

# ============================================================
#  APPLY BUTTON (Optimized I/O: reads and writes .bat once)
# ============================================================
$btnApply.Add_Click({
    # With "Save Options without Devices" the devices are optional: only the selected ones are written
    # to the .bat, an unselected one keeps its current value.
    $noDevices = [bool]$chkSaveNoDevices.IsChecked
    if (-not $noDevices -and ($cbVideo.SelectedIndex -lt 0 -or $cbAudio.SelectedIndex -lt 0)) {
        Set-Status 'ErrSelect' $script:ERROR_C
        return
    }

    $vDev  = if ($cbVideo.SelectedIndex -ge 0) { $cbVideo.SelectedItem } else { $null }
    $aDev  = if ($cbAudio.SelectedIndex -ge 0) { $cbAudio.SelectedItem } else { $null }
    # The names are written into a .bat line that cmd.exe parses: a double quote or a
    # trailing backslash cannot be stored (they would break the capture source).
    foreach ($devName in @([string]$vDev, [string]$aDev)) {
        if ($devName.Contains('"') -or $devName.EndsWith('\')) {
            Set-Status 'ErrDeviceChars' $script:ERROR_C
            return
        }
    }
    $psFmt = if ($rbISO.IsChecked) { "yyyy-MM-dd" } elseif ($rbUS.IsChecked) { "MM-dd-yyyy" } else { "dd-MM-yyyy" }
    $tpl   = if ($psFmt -eq "yyyy-MM-dd") { "TC_%tY-%tm-%td_%tH%tM%tS" } elseif ($psFmt -eq "MM-dd-yyyy") { "TC_%tm-%td-%tY_%tH%tM%tS" } else { "TC_%td-%tm-%tY_%tH%tM%tS" }
    
    $shMode = "no"
    if ($rbShOnS.IsChecked) { $shMode = "sharpen" }
    elseif ($rbShOnA.IsChecked) { $shMode = "aa" }


    $recSec = if ($cbRecTime.SelectedItem) { [int]$cbRecTime.SelectedItem.Tag } else { 30 }

    $root    = $script:RootDir
    $script:ApplyWritten.Clear()
    $script:ApplySkipped.Clear()
    $script:ApplyUrlFallbacks.Clear()

    try {
        # --- 1. Capture card settings (written to user\capturecard.dat in step 9) ---
        . (Join-Path $root "data\modules\msc_userdata.ps1")
        $cardChanges = @{}
        # $null = "save without devices": the stored names are kept.
        if ($null -ne $vDev) { $cardChanges['video_device'] = [string]$vDev }
        if ($null -ne $aDev) { $cardChanges['audio_device'] = [string]$aDev }

        # --- 2. user\mpv-user.conf (screenshot template, shader, ICC, OSD) ---
        # Only values that differ from mpv.conf are stored.
        $shaderValue = $null
        if ($shMode -eq "sharpen") { $shaderValue = '"~~/shaders/sharpen/sharpen_lite_msc.glsl"' }
        elseif ($shMode -eq "aa") { $shaderValue = '"~~/shaders/aa/aa_lite_msc.glsl"' }
        Set-MpvUser $root @{
            'screenshot-template' = if ($psFmt -eq "dd-MM-yyyy") { $null } else { '"' + $tpl + '"' }
            'glsl-shader'         = $shaderValue
            'deband'              = if ($shaderValue) { 'no' } else { $null }
            'icc-profile-auto'    = $null    # lives in user\menu\icc_profile.txt (below)
            'osd-duration'        = if ($rbOsdYes.IsChecked) { '0' } else { $null }
        }
        [void]$script:ApplyWritten.Add('user\mpv-user.conf')

        # Only when changed here: the menu may have saved a position while Setup was open.
        $posValue = [string]$cbWindowPos.SelectedItem.Tag
        if ($posValue -ne $script:WindowPosInitial) {
            Set-WindowPosSetting $posValue
            $script:WindowPosInitial = $posValue
            Fill-WindowPosCombo $posValue   # drops 'Saved from the menu' once it was overwritten
            [void]$script:ApplyWritten.Add('user\window-position.dat')
        }

        # ICC: the same file the menu saves; msc_overlay.lua applies it at startup
        $iccPath = Join-Path $root "user\menu\icc_profile.txt"
        [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $iccPath))
        $iccValue = if ($rbIccYes.IsChecked) { "yes" } else { "no" }
        [System.IO.File]::WriteAllText($iccPath, "$iccValue`n", $script:Utf8NoBom)
        [void]$script:ApplyWritten.Add('user\menu\icc_profile.txt')

        # --- 3/4. Border, title bar and update check -> launch.dat (step 10) ---
        $launchChanges = @{
            border        = if ($rbBorderNo.IsChecked) { "none" } elseif ($rbBorderOnly.IsChecked) { "frame" } else { "titlebar" }
            check_updates = if ($rbAutoCheckYes.IsChecked) { "1" } else { "0" }
        }

        # --- 5. Date format: written to user\record.dat together with the recording time (step 7) ---
        $luaDateFmt = if ($psFmt -eq "yyyy-MM-dd") { "%Y-%m-%d_%H%M%S" } elseif ($psFmt -eq "MM-dd-yyyy") { "%m-%d-%Y_%H%M%S" } else { "%d-%m-%Y_%H%M%S" }

        # --- 7. Recording settings: user\record.dat ---
        $recordPath = Join-Path $root "user\record.dat"
        [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $recordPath))
        [System.IO.File]::WriteAllText($recordPath, ("max_record_time=$recSec`r`ndate_format=$luaDateFmt`r`n"), $script:Utf8NoBom)
        [void]$script:ApplyWritten.Add('user\record.dat')

        # --- 8. Audio mode / hover volume ---
        $audioModeValue = if ($rbAudioModeFfplay.IsChecked) { "ffplay" } else { "plugin" }
        Set-AudioModeSetting $audioModeValue
        [void]$script:ApplyWritten.Add('user\menu\audio_mode.txt')

        $hoverValue = if ($rbHoverVolumeYes.IsChecked) { "yes" } else { "no" }
        Set-HoverVolumeSetting $hoverValue
        [void]$script:ApplyWritten.Add('user\menu\hover_volume.txt')

        # --- 8b. Screenshot format (read by scripts\screenshot_tools.lua) ---
        $shotFormat = if ($rbShotPng.IsChecked) { "png" } else { "jpg" }
        $pngLevel   = if ($cbPngCompression.SelectedItem) { [string]$cbPngCompression.SelectedItem.Tag } else { "7" }
        Set-ScreenshotSettings $shotFormat $pngLevel
        [void]$script:ApplyWritten.Add('user\menu\screenshot_format.txt')
        [void]$script:ApplyWritten.Add('user\menu\screenshot_png_compression.txt')
        Set-FolderSetting $script:ShotDirPath $script:ShotDirValue
        Set-FolderSetting $script:RecDirPath  $script:RecDirValue
        [void]$script:ApplyWritten.Add('user\menu\screenshots_dir.txt')
        [void]$script:ApplyWritten.Add('user\menu\records_dir.txt')

        # --- 9. Devices + WASAPI period / buffer / zero-fill -> capturecard.dat ---
        $cardChanges['audio_period'] = if     ($rbPeriodMin.IsChecked)  { "minimum" } `
                                   elseif ($rbPeriodFund.IsChecked) { "fundamental" } `
                                   elseif ($rbPeriodDef.IsChecked)  { "default" } `
                                   else                             { "maximum" }
        $cardChanges['audio_buffer_ms'] = [string]$cbBufferSize.SelectedItem.Tag
        $cardChanges['audio_zero_fill'] = if ($rbZeroFillSilence.IsChecked) { "1" } else { "0" }
        Write-CaptureCard $root $cardChanges
        [void]$script:ApplyWritten.Add('user\capturecard.dat')

        # --- 10. Launch settings -> user\launch.dat ---
        $launchChanges['input_format'] = [string]$cbVideoFormat.SelectedItem.Tag
        Write-Launch $root $launchChanges
        [void]$script:ApplyWritten.Add('user\launch.dat')

        # --- 12. Create Shortcuts ---
        if ($rbScYes.IsChecked) {
            $targetExe     = Join-Path $root "mpv.exe"
            $icoPath       = Join-Path $root "data\icon\msc-shortcut.ico"
            $desktopFolder = [Environment]::GetFolderPath("Desktop")
            if ([string]::IsNullOrWhiteSpace($desktopFolder)) { $desktopFolder = [Environment]::GetFolderPath("DesktopDirectory") }

            if (-not [string]::IsNullOrWhiteSpace($desktopFolder)) {
                Ensure-Shortcut (Join-Path $desktopFolder "TachyCapture.lnk") $targetExe $root $icoPath
            }
            Ensure-Shortcut (Join-Path $root "TachyCapture.lnk")          $targetExe $root $icoPath
        }

        $warnLines = New-Object System.Collections.Generic.List[string]
        foreach ($f in $script:ApplySkipped)      { [void]$warnLines.Add((Format-TKey 'WarnFileMissing' @($f))) }
        foreach ($f in $script:ApplyUrlFallbacks) { [void]$warnLines.Add((Format-TKey 'WarnShortcutUrl' @($f.Path, $f.Reason))) }
        if ($script:NativeErrIcon) { [void]$warnLines.Add('- Taskbar icon helper did not compile: ' + (($script:NativeErrIcon -replace '\s+', ' ').Trim())) }

        if ($warnLines.Count -gt 0) {
            Set-Status 'DoneWarnStatus' $script:ACCENT3 @($warnLines.Count)
            Show-Msg (Format-TKey 'DoneWarnMsg' @(($warnLines -join "`r`n"))) (T 'DoneWarnTitle') 'OK' 'Warning' | Out-Null
        } else {
            Set-Status 'DoneStatus' $script:SUCCESS
            Show-Msg (T 'DoneMsg') (T 'DoneTitle') 'OK' 'Information' | Out-Null
        }
    }
    catch {
        $errArg = Get-ExceptionArg $_.Exception
        Set-Status 'ErrStatus' $script:ERROR_C @($errArg)
        # Files are written one by one: tell the user what was already changed before the error
        if ($script:ApplyWritten.Count -gt 0) {
            $doneList = ($script:ApplyWritten | ForEach-Object { '- ' + $_ }) -join "`r`n"
            Show-Msg (Format-TKey 'ErrApplyPartialMsg' @((Format-TKey 'ErrStatus' @($errArg)), $doneList)) (T 'MsgErrorTitle') 'OK' 'Error' | Out-Null
        }
    }
})

# ============================================================
#  INIT
# ============================================================
Fill-BufferCombo
Fill-VideoFormatCombo
Fill-LangCombo

if ((Get-AudioModeSetting) -eq "ffplay") {
    $rbAudioModeFfplay.IsChecked = $true
} else {
    $rbAudioModeWasapi.IsChecked = $true
}

if ((Get-HoverVolumeSetting) -eq "yes") {
    $rbHoverVolumeYes.IsChecked = $true
} else {
    $rbHoverVolumeNo.IsChecked = $true
}

# Save Options without Devices: remembered between sessions. The state is set before the
# handlers are attached, so opening the window does not write the file.
$chkSaveNoDevices.IsChecked = ((Get-SaveNoDevicesSetting) -eq "yes")
$chkSaveNoDevices.Add_Checked({ Save-NoDevicesChoice $true })
$chkSaveNoDevices.Add_Unchecked({ Save-NoDevicesChoice $false })

if ((Get-ScreenshotFormatSetting) -eq "png") {
    $rbShotPng.IsChecked = $true
} else {
    $rbShotJpg.IsChecked = $true
}
$cbPngCompression.SelectedIndex = (Get-PngCompressionSetting)
# The compression level only applies to PNG.
$rbShotPng.Add_Checked({ $script:cbPngCompression.IsEnabled = $true })
$rbShotJpg.Add_Checked({ $script:cbPngCompression.IsEnabled = $false })
$cbPngCompression.IsEnabled = [bool]$rbShotPng.IsChecked

$script:ShotDirValue = Get-FolderSetting $script:ShotDirPath
$script:RecDirValue  = Get-FolderSetting $script:RecDirPath
Update-FolderTexts
$btnShotDirBrowse.Add_Click({
    $picked = Select-FolderDialog (T 'S5DirPickShot') $script:ShotDirValue
    if ($picked) { $script:ShotDirValue = $picked; Update-FolderTexts }
})
$btnShotDirDefault.Add_Click({ $script:ShotDirValue = ""; Update-FolderTexts })
$btnRecDirBrowse.Add_Click({
    $picked = Select-FolderDialog (T 'S5DirPickRec') $script:RecDirValue
    if ($picked) { $script:RecDirValue = $picked; Update-FolderTexts }
})
$btnRecDirDefault.Add_Click({ $script:RecDirValue = ""; Update-FolderTexts })

# Emergency reset: acts at once, without Apply or capture devices.
$btnWindowPosDefault.Add_Click({
    try {
        . (Join-Path $script:RootDir "data\modules\msc_userdata.ps1")
        Set-WindowPosSetting 'none'
        Fill-WindowPosCombo 'none'
        $script:WindowPosInitial = 'none'
        Set-Status 'StatusPosCleared' $script:SUCCESS
    } catch {
        Set-Status 'ErrPosClear' $script:ERROR_C
    }
})

$script:InitReadFailed = New-Object System.Collections.Generic.List[string]
$script:WindowPosInitial = 'none'
$periodMode = "minimum"
try {
    . (Join-Path $script:RootDir "data\modules\msc_userdata.ps1")
    $card = Read-CaptureCard $script:RootDir

    $candidate = $card.audio_period.Trim().ToLower()
    if ($candidate -in @("minimum","fundamental","default","maximum")) { $periodMode = $candidate }

    switch ($card.audio_buffer_ms.Trim()) {
        "12"  { $cbBufferSize.SelectedIndex = 0 }
        "20"  { $cbBufferSize.SelectedIndex = 1 }
        "25"  { $cbBufferSize.SelectedIndex = 2 }
        "30"  { $cbBufferSize.SelectedIndex = 3 }
        "50"  { $cbBufferSize.SelectedIndex = 4 }
        "100" { $cbBufferSize.SelectedIndex = 5 }
        default { $cbBufferSize.SelectedIndex = 2 }
    }

    if ($card.audio_zero_fill.Trim() -eq "1") { $rbZeroFillSilence.IsChecked = $true }
    else { $rbZeroFillPop.IsChecked = $true }
} catch {
    [void]$script:InitReadFailed.Add('user\capturecard.dat')
}

try {
        $launch = Read-Launch $script:RootDir
        switch ($launch['border']) {
            "frame"    { $rbBorderOnly.IsChecked = $true }
            "none"     { $rbBorderNo.IsChecked = $true }
        }
        if ($launch['check_updates'] -eq "1") { $rbAutoCheckYes.IsChecked = $true }
        $formatVal = [string]$launch['input_format']
        $fmtIdx = -1
        for ($i = 0; $i -lt $cbVideoFormat.Items.Count; $i++) {
            if ([string]$cbVideoFormat.Items[$i].Tag -eq $formatVal) { $fmtIdx = $i; break }
        }
        if ($fmtIdx -ge 0) { $cbVideoFormat.SelectedIndex = $fmtIdx } else { $cbVideoFormat.SelectedIndex = 0 }

    } catch {
        [void]$script:InitReadFailed.Add('user\launch.dat')
    }

switch ($periodMode) {
    "minimum"     { $rbPeriodMin.IsChecked  = $true }
    "fundamental" { $rbPeriodFund.IsChecked = $true }
    "default"     { $rbPeriodDef.IsChecked  = $true }
    "maximum"     { $rbPeriodMax.IsChecked  = $true }
    default       { $rbPeriodMin.IsChecked  = $true }
}

# Recording time and date format: user\record.dat
$rec = @{}
try {
    Read-KeyFile (Join-Path $script:RootDir "user\record.dat") $rec
    $i = [array]::IndexOf(@("30","60","90","120"), [string]$rec['max_record_time'])
    if ($i -ge 0) { $cbRecTime.SelectedIndex = $i }
    switch -CaseSensitive ([string]$rec['date_format']) {
        "%Y-%m-%d_%H%M%S" { $rbISO.IsChecked = $true }
        "%m-%d-%Y_%H%M%S" { $rbUS.IsChecked  = $true }
        "%d-%m-%Y_%H%M%S" { $rbEU.IsChecked  = $true }
    }
} catch {
    [void]$script:InitReadFailed.Add('user\record.dat')
}

# Shader, ICC and OSD: user\mpv-user.conf
try {
    $mu = Read-MpvUser $script:RootDir
    if ($mu['glsl-shader'] -match 'sharpen_lite_msc') { $rbShOnS.IsChecked = $true }
    elseif ($mu['glsl-shader'] -match 'aa_lite_msc') { $rbShOnA.IsChecked = $true }
    $iccPath = Join-Path $script:RootDir "user\menu\icc_profile.txt"
    if ((Test-Path -LiteralPath $iccPath) -and ([System.IO.File]::ReadAllText($iccPath).Trim() -eq 'yes')) { $rbIccYes.IsChecked = $true }
    if ($mu['osd-duration'] -eq '0') { $rbOsdYes.IsChecked = $true }
    $script:WindowPosInitial = Get-WindowPosSetting
    Fill-WindowPosCombo $script:WindowPosInitial
} catch {
    [void]$script:InitReadFailed.Add('user\mpv-user.conf')
}

Apply-Lang
if ($script:InitReadFailed.Count -gt 0) {
    Set-Status 'WarnReadSettings' $script:ACCENT3 @(($script:InitReadFailed -join ', '))
} else {
    Set-Status 'StatusReady' $script:MUTED
}

try {
    [void]$window.ShowDialog()
} catch {
    [System.Windows.MessageBox]::Show((T 'MsgStartupError') + "`r`n" + $_.Exception.Message + "`r`n`r`n" + $_.ScriptStackTrace, (T 'MsgErrorTitle'), 'OK', 'Error') | Out-Null
    exit 1
}