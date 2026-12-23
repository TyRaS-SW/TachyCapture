# move_window.ps1 - For TachyCapture - By TyRaS-SW
# Moves the capture window (mpv.exe of this installation) to the next monitor, centered
# in its work area and keeping its size. Started by scripts\monitor_move.lua.
# Output: "<new monitor>/<monitors>", for example "2/2". With one monitor: "1/1".
# Errors: "ERR:window" (window not found).
param([Parameter(Mandatory = $true)][string]$MpvExe)

Add-Type @"
using System;
using System.Runtime.InteropServices;
[StructLayout(LayoutKind.Sequential)]
public struct MscRect { public int Left, Top, Right, Bottom; }
public static class MscWin {
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out MscRect r);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
}
"@

# Real pixels (no DPI virtualization) so monitor and window coordinates match.
# Must run before any window / screen API is used.
[void][MscWin]::SetProcessDPIAware()
Add-Type -AssemblyName System.Windows.Forms

$exe  = [System.IO.Path]::GetFullPath($MpvExe)
$proc = Get-Process -Name mpv -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -eq $exe -and $_.MainWindowHandle -ne 0 } |
        Select-Object -First 1
if (-not $proc) { Write-Output "ERR:window"; exit 2 }
$hwnd = $proc.MainWindowHandle

# Left to right, then top to bottom: a stable order for "next".
$screens = @([System.Windows.Forms.Screen]::AllScreens |
    Sort-Object -Property @{ Expression = { $_.Bounds.X } }, @{ Expression = { $_.Bounds.Y } })
$count = $screens.Count
if ($count -lt 2) { Write-Output "1/1"; exit 0 }

$current = [System.Windows.Forms.Screen]::FromHandle($hwnd)
$index = 0
for ($i = 0; $i -lt $count; $i++) {
    if ($screens[$i].DeviceName -eq $current.DeviceName) { $index = $i }
}
$nextIndex = ($index + 1) % $count
$wa = $screens[$nextIndex].WorkingArea

$r = New-Object MscRect
[void][MscWin]::GetWindowRect($hwnd, [ref]$r)
$w = $r.Right - $r.Left
$h = $r.Bottom - $r.Top
if ($w -gt $wa.Width)  { $w = $wa.Width }
if ($h -gt $wa.Height) { $h = $wa.Height }
$x = $wa.X + [int](($wa.Width  - $w) / 2)
$y = $wa.Y + [int](($wa.Height - $h) / 2)

# SWP_NOZORDER (0x0004) | SWP_NOACTIVATE (0x0010)
[void][MscWin]::SetWindowPos($hwnd, [IntPtr]::Zero, $x, $y, $w, $h, 0x0014)
Write-Output ("{0}/{1}" -f ($nextIndex + 1), $count)
