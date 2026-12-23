# msc_userdata.ps1 - Read/write user\capturecard.dat (capture card settings).
# Format: one key=value per line, UTF-8 without BOM, '#' starts a comment line.
# Values are stored exactly as Windows reports them (no percent doubling).
# Dot-source this file; it only defines functions.

function Get-CaptureCardPath([string]$Root) {
    return (Join-Path $Root 'user\capturecard.dat')
}

# A double quote, a line break or a trailing backslash would break TachyCapture.bat.
function Test-CaptureCardValue([string]$Value) {
    return -not ($Value.Contains('"') -or $Value.Contains("`r") -or $Value.Contains("`n") -or $Value.EndsWith('\'))
}

# Always returns every key; missing or empty values keep the default.
function Read-CaptureCard([string]$Root) {
    $r = [ordered]@{ video_device = ''; audio_device = ''; audio_period = 'minimum'; audio_buffer_ms = '25'; audio_zero_fill = '0' }
    $path = Get-CaptureCardPath $Root
    if (Test-Path -LiteralPath $path) {
        foreach ($line in [System.IO.File]::ReadAllLines($path, [System.Text.Encoding]::UTF8)) {
            if ($line -match '^([A-Za-z_]+)=(.+)$') {
                $k = $Matches[1].ToLower(); $v = $Matches[2]
                if ($r.Contains($k)) { $r[$k] = $v }
            }
        }
    }
    return $r
}

# Updates only the keys given in $Changes; everything else is kept.
function Write-CaptureCard([string]$Root, [System.Collections.IDictionary]$Changes) {
    foreach ($k in $Changes.Keys) {
        if (-not (Test-CaptureCardValue ([string]$Changes[$k]))) { throw "Invalid value for $k" }
    }
    $data = Read-CaptureCard $Root
    foreach ($k in $Changes.Keys) { $data[$k] = [string]$Changes[$k] }

    $path = Get-CaptureCardPath $Root
    $dir  = Split-Path -Parent $path
    if (-not (Test-Path -LiteralPath $dir)) { [void][System.IO.Directory]::CreateDirectory($dir) }

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('# TachyCapture - capture card settings')
    $lines.Add('schema=1')
    foreach ($k in $data.Keys) { $lines.Add($k + '=' + $data[$k]) }

    # Write aside first, so a failed write never leaves a half file.
    $tmp = $path + '.tmp'
    [System.IO.File]::WriteAllLines($tmp, $lines.ToArray(), (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $path -Force
}

# ---- Launch settings -------------------------------------------------------
# data\modules\launch_defaults.dat (program) + user\launch.dat (only what differs).
function Read-KeyFile([string]$Path, [System.Collections.IDictionary]$Into) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    foreach ($line in [System.IO.File]::ReadAllLines($Path, [System.Text.Encoding]::UTF8)) {
        if ($line -match '^([A-Za-z_]+)=(.*)$') { $Into[$Matches[1].ToLower()] = $Matches[2] }
    }
}

function Read-LaunchDefaults([string]$Root) {
    $r = [ordered]@{}
    Read-KeyFile (Join-Path $Root 'data\modules\launch_defaults.dat') $r
    return $r
}

function Read-Launch([string]$Root) {
    $r = Read-LaunchDefaults $Root
    Read-KeyFile (Join-Path $Root 'user\launch.dat') $r
    return $r
}

# Changes only the given keys. Values equal to the default are not stored, so a
# newer default reaches the user. With nothing left, launch.dat is removed.
function Write-Launch([string]$Root, [System.Collections.IDictionary]$Changes) {
    $def  = Read-LaunchDefaults $Root
    $path = Join-Path $Root 'user\launch.dat'
    $data = [ordered]@{}
    Read-KeyFile $path $data
    foreach ($k in @($Changes.Keys)) { $data[$k] = [string]$Changes[$k] }
    $data.Remove('schema')
    foreach ($k in @($data.Keys)) {
        if ($def.Contains($k) -and $def[$k] -ceq $data[$k]) { $data.Remove($k) }
    }
    if ($data.Count -eq 0) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
        return
    }
    [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $path))
    $lines = @('# TachyCapture - launch settings (only values that differ from the defaults)', 'schema=1')
    foreach ($k in $data.Keys) { $lines += ($k + '=' + $data[$k]) }
    $tmp = $path + '.tmp'
    [System.IO.File]::WriteAllLines($tmp, [string[]]$lines, (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $path -Force
}

# ---- mpv options chosen by the user ----------------------------------------
# user\mpv-user.conf uses mpv.conf syntax; mpv.conf includes it last.
function Read-MpvUser([string]$Root) {
    $r = @{}
    Read-KeyLines (Join-Path $Root 'user\mpv-user.conf') $r
    return $r
}
function Read-KeyLines([string]$Path, [hashtable]$Into) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    foreach ($line in [System.IO.File]::ReadAllLines($Path, [System.Text.Encoding]::UTF8)) {
        if ($line -match '^\s*([A-Za-z0-9\-]+)\s*=\s*(.*?)\s*$') { $Into[$Matches[1]] = $Matches[2] }
    }
}
# A $null value removes the key. Every other line (also hand-written ones) is kept.
function Set-MpvUser([string]$Root, [System.Collections.IDictionary]$Changes) {
    $path = Join-Path $Root 'user\mpv-user.conf'
    [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $path))
    $lines = New-Object System.Collections.Generic.List[string]
    if (Test-Path -LiteralPath $path) {
        foreach ($line in [System.IO.File]::ReadAllLines($path, [System.Text.Encoding]::UTF8)) {
            if ($line -match '^\s*([A-Za-z0-9\-]+)\s*=' -and $Changes.Contains($Matches[1])) { continue }
            $lines.Add($line)
        }
    }
    foreach ($k in $Changes.Keys) { if ($null -ne $Changes[$k]) { $lines.Add($k + '=' + $Changes[$k]) } }
    [System.IO.File]::WriteAllLines($path, $lines.ToArray(), (New-Object System.Text.UTF8Encoding($false)))
}

# ---- Recordings and screenshots after a clean install -----------------------
# A clean install moves the program folder to OLDMSC, and the next one deletes it.
# Videos left there are moved back: to the folder chosen in Setup when it is inside
# the program folder, and from any other "_record" folder to <root>\_record.
function Move-MscMedia([string]$From, [string]$To, [string[]]$Ext) {
    if (-not (Test-Path -LiteralPath $From)) { return }
    $files = @(Get-ChildItem -LiteralPath $From -File -Force | Where-Object { $Ext -contains $_.Extension.ToLower() })
    if ($files.Count -eq 0) { return }
    [void][System.IO.Directory]::CreateDirectory($To)
    foreach ($f in $files) {
        $dest = Join-Path $To $f.Name
        $n = 1
        while (Test-Path -LiteralPath $dest) {
            $dest = Join-Path $To ('{0}_{1}{2}' -f $f.BaseName, $n, $f.Extension)
            $n++
        }
        Move-Item -LiteralPath $f.FullName -Destination $dest -ErrorAction Stop
    }
}
function Restore-MscMedia([string]$Root) {
    $rootFull = (Get-Item -LiteralPath $Root).FullName.TrimEnd('\', '/')
    $old = Join-Path $rootFull 'OLDMSC'
    if (-not (Test-Path -LiteralPath $old)) { return }
    $video = @('.mp4', '.mkv', '.wav')

    $custom = @{ 'records_dir.txt' = $video; 'screenshots_dir.txt' = @('.png', '.jpg') }
    foreach ($name in $custom.Keys) {
        $setting = Join-Path $rootFull ('user\menu\' + $name)
        if (-not (Test-Path -LiteralPath $setting)) { continue }
        $dir = ([System.IO.File]::ReadAllText($setting)).Trim().Trim('"').TrimEnd('\', '/')
        if ($dir -eq $rootFull) { $rel = '' }
        elseif ($dir.Length -gt $rootFull.Length + 1 -and $dir.StartsWith($rootFull, [System.StringComparison]::OrdinalIgnoreCase) -and '\/'.Contains([string]$dir[$rootFull.Length])) {
            $rel = $dir.Substring($rootFull.Length + 1)
        }
        else { continue }   # outside the program folder: never touched
        $from = if ($rel) { Join-Path $old $rel } else { $old }
        Move-MscMedia $from $dir $custom[$name]
    }

    $others = @(Get-ChildItem -LiteralPath $old -Directory -Recurse -Force | Where-Object { $_.Name -eq '_record' })
    foreach ($d in $others) {
        # Only when there is at least one video: an empty folder is not restored
        if (@(Get-ChildItem -LiteralPath $d.FullName -File -Force | Where-Object { $_.Extension -eq '.mp4' }).Count -eq 0) { continue }
        Move-MscMedia $d.FullName (Join-Path $rootFull '_record') $video
    }
}
