# msc_taskbar_icon.ps1 - Taskbar icon for the MSC tools (shared helper).
# Dot-sourced by each tool (see the "msc_taskbar_icon" line near its top) and used right before ShowDialog:
#     Enable-MscTaskbarIcon -Window $window -IconCandidates @(<paths to .ico>) -Name '<window name>' -ScriptPath $PSCommandPath
#
# Why: a WPF window hosted by powershell.exe keeps PowerShell's icon in the taskbar unless the window itself
# carries its own taskbar properties. This sets, on the window handle:
#   - WM_SETICON (big + small icon, sized for the window DPI)
#   - System.AppUserModel.ID (same as the process AppID when the tool already set one)
#   - System.AppUserModel.RelaunchCommand / RelaunchIconResource / RelaunchDisplayNameResource
# The C# is compiled into TEMP; if TEMP has characters outside the ANSI code page (csc.exe cannot write there,
# e.g. a folder name with a non-breaking hyphen U+2011) a safe folder is used instead.
# If anything fails the tool simply keeps working without the custom taskbar icon.

function script:Test-MscAnsiSafe([string]$text) {
    if ([string]::IsNullOrEmpty($text)) { return $true }
    try {
        $enc = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage)
        return ($enc.GetString($enc.GetBytes($text)) -ceq $text)
    } catch { return $false }
}

$script:MscTbErr = $null
try {
    if (-not (Test-MscAnsiSafe $env:TEMP)) {
        foreach ($alt in @((Join-Path $env:SystemRoot 'Temp'), (Join-Path $env:ProgramData 'MSC-temp'))) {
            try {
                if (-not (Test-Path -LiteralPath $alt)) { [void](New-Item -ItemType Directory -Force -Path $alt -ErrorAction Stop) }
                if (Test-MscAnsiSafe $alt) { $env:TEMP = $alt; $env:TMP = $alt; break }
            } catch { }
        }
    }
    if (-not ('MscTaskbar' -as [type])) {
        Add-Type -ErrorAction Stop -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class MscTaskbar {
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

    // WM_SETICON with frames of the .ico sized for the DPI of the window
    public static bool SetIcons(IntPtr hwnd, string icoPath) {
        uint dpi = 0;
        try { dpi = GetDpiForWindow(hwnd); } catch (EntryPointNotFoundException) { }
        int big = Metric(11, dpi);     // SM_CXICON
        int small = Metric(49, dpi);   // SM_CXSMICON
        if (big <= 0) big = 32;
        if (small <= 0) small = 16;
        IntPtr hBig = LoadImage(IntPtr.Zero, icoPath, 1, big, big, 0x10);        // IMAGE_ICON, LR_LOADFROMFILE
        IntPtr hSmall = LoadImage(IntPtr.Zero, icoPath, 1, small, small, 0x10);
        if (hSmall != IntPtr.Zero) SendMessage(hwnd, 0x80, IntPtr.Zero, hSmall);  // ICON_SMALL
        if (hBig != IntPtr.Zero) SendMessage(hwnd, 0x80, new IntPtr(1), hBig);    // ICON_BIG
        return hBig != IntPtr.Zero || hSmall != IntPtr.Zero;
    }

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
    [DllImport("shell32.dll")]
    private static extern int GetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] out string appId);
    [DllImport("propsys.dll", CharSet=CharSet.Unicode)]
    private static extern int InitPropVariantFromString([MarshalAs(UnmanagedType.LPWStr)] string psz, out PROPVARIANT ppropvar);
    [DllImport("ole32.dll")]
    private static extern int PropVariantClear(ref PROPVARIANT pvar);

    private static readonly Guid AppModelFmt = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3");

    // AppID the tool already set for the process (null when it has none)
    public static string ProcessAppId() {
        try {
            string id;
            if (GetCurrentProcessExplicitAppUserModelID(out id) == 0 && !string.IsNullOrEmpty(id)) return id;
        } catch { }
        return null;
    }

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
    public static int SetWindowProps(IntPtr hwnd, string appId, string relaunchCmd, string relaunchIcon, string relaunchName) {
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
"@
    }
} catch { $script:MscTbErr = $_.Exception.Message }

function script:Invoke-MscTaskbarIcon {
    if (-not $script:MscTbWindow -or -not $script:MscTbIcon) { return }
    try {
        $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($script:MscTbWindow)).Handle
        if ($hwnd -eq [IntPtr]::Zero) { return }
        [void][MscTaskbar]::SetIcons($hwnd, $script:MscTbIcon)
        if (-not $script:MscTbPropsDone) {
            $appId = [MscTaskbar]::ProcessAppId()
            if (-not $appId) { $appId = 'TyRaS.TachyCapture.' + (($script:MscTbName -replace '[^A-Za-z0-9]', '')) }
            $cmd = ''
            if ($script:MscTbScript) {
                $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
                $cmd = '"' + $ps + '" -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $script:MscTbScript + '"'
            }
            $icon = if ($cmd) { $script:MscTbIcon + ',0' } else { '' }
            $hr = [MscTaskbar]::SetWindowProps($hwnd, $appId, $cmd, $icon, $script:MscTbName)
            if ($hr -eq 0) { $script:MscTbPropsDone = $true }
        }
    } catch { }
}

function script:Enable-MscTaskbarIcon {
    param($Window, [string[]]$IconCandidates, [string]$Name, [string]$ScriptPath)
    try {
        if (-not ('MscTaskbar' -as [type])) { return }
        $ico = $null
        foreach ($c in $IconCandidates) {
            if ($c -and (Test-Path -LiteralPath $c)) { $ico = (Resolve-Path -LiteralPath $c).Path; break }
        }
        if (-not $ico) { return }
        $script:MscTbWindow = $Window
        $script:MscTbIcon = $ico
        $script:MscTbName = $Name
        $script:MscTbScript = $ScriptPath
        $script:MscTbPropsDone = $false
        $Window.Add_SourceInitialized({ Invoke-MscTaskbarIcon })
        $Window.Add_ContentRendered({
            Invoke-MscTaskbarIcon
            # once more shortly after: the shell sometimes reads the icon before the window is fully shown
            try {
                $script:MscTbTimer = New-Object System.Windows.Threading.DispatcherTimer
                $script:MscTbTimer.Interval = [TimeSpan]::FromMilliseconds(500)
                $script:MscTbTimer.Add_Tick({ param($sender, $e) try { $sender.Stop() } catch { }; Invoke-MscTaskbarIcon })
                $script:MscTbTimer.Start()
            } catch { }
        })
        try { $Window.Add_DpiChanged({ Invoke-MscTaskbarIcon }) } catch { }
    } catch { }
}
