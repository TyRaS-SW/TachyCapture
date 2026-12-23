# msc_temp.ps1 - Per-process temp folder for the MSC tools.
# Dot-sourced by each tool BEFORE its first Add-Type that compiles C#:
#     try { if ($PSScriptRoot) { . (Join-Path $PSScriptRoot '..\modules\msc_temp.ps1') } } catch { }
#
# What it does:
#   - Creates  portable_config\temp\tools\<PID>  and points TEMP/TMP of this process (and of
#     everything it starts) there, so temp files stay inside the MSC folder.
#   - Removes the folders of processes that no longer exist (crashed or killed tools).
#   - Never touches the folder of a live process, so tools running at the same time
#     cannot delete each other's files.
#   - If anything fails, the system TEMP is simply kept.
#
# Optional: set $MscTempBase before dot-sourcing to use another base folder.
try {
    $mscBase = if ($MscTempBase) { $MscTempBase } else { Join-Path $PSScriptRoot '..\..\portable_config\temp\tools' }
    $mscBase = [System.IO.Path]::GetFullPath($mscBase)
    [void](New-Item -ItemType Directory -Force -Path $mscBase -ErrorAction Stop)

    Get-ChildItem -LiteralPath $mscBase -Directory -ErrorAction SilentlyContinue |
        Where-Object {
            $_.Name -match '^\d+$' -and $_.Name -ne "$PID" -and
            -not (Get-Process -Id ([int]$_.Name) -ErrorAction SilentlyContinue)
        } |
        ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }

    $mscMine = Join-Path $mscBase "$PID"
    # csc.exe (Add-Type) is ANSI based: when the folder name has characters outside the ANSI code page
    # (e.g. a non-breaking hyphen U+2011) the compile fails, so the system TEMP is kept in that case.
    $enc = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage)
    if ($enc.GetString($enc.GetBytes($mscMine)) -ceq $mscMine) {
        [void](New-Item -ItemType Directory -Force -Path $mscMine -ErrorAction Stop)
        $env:TEMP = $mscMine
        $env:TMP  = $mscMine
    }
} catch { }
