# clipboard_image.ps1 - For TachyCapture - By TyRaS-SW
# Puts an image file on the Windows clipboard, then deletes the file.
# Started by scripts\screenshot_tools.lua (powershell -STA: the clipboard needs it).
# Exit code: 0 = copied, 1 = could not copy.
param([Parameter(Mandatory = $true)][string]$Path)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$ok = $false
try {
    # Read the file into memory first: the clipboard keeps a copy, and the file is
    # not left locked by the image object.
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $ms  = New-Object System.IO.MemoryStream(, $bytes)
    $img = [System.Drawing.Image]::FromStream($ms)
    # Another program can hold the clipboard for a moment: retry a few times.
    for ($i = 0; $i -lt 8 -and -not $ok; $i++) {
        try {
            [System.Windows.Forms.Clipboard]::SetImage($img)
            $ok = $true
        } catch {
            Start-Sleep -Milliseconds 120
        }
    }
    $img.Dispose()
    $ms.Dispose()
} catch {
    $ok = $false
} finally {
    Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
}

if ($ok) { exit 0 } else { exit 1 }
