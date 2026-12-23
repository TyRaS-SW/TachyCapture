# msc_migrate.ps1 - Imports user settings from an older layout into data\user\.
# Sources: files left in the program folder, then OLDMSC (clean install).
# It only copies, and never overwrites a file that already exists in data\user.
param([Parameter(Mandatory = $true)][string]$Root)

$ErrorActionPreference = 'Stop'
$Root = [System.IO.Path]::GetFullPath($Root.TrimEnd('\', '/'))
$user = Join-Path $Root 'user'
$marker = Join-Path $user '.migrated3'
if (Test-Path -LiteralPath $marker) { return }

. (Join-Path $Root 'data\modules\msc_userdata.ps1')
. (Join-Path $Root 'data\modules\msc_menu.ps1')
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Copy-New([string]$From, [string]$To) {
    if (-not (Test-Path -LiteralPath $From -PathType Leaf) -or (Test-Path -LiteralPath $To)) { return }
    [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $To))
    Copy-Item -LiteralPath $From -Destination $To
}
function Copy-Tree([string]$From, [string]$To) {
    if (-not (Test-Path -LiteralPath $From -PathType Container)) { return }
    $base = (Get-Item -LiteralPath $From).FullName
    foreach ($f in Get-ChildItem -LiteralPath $From -Recurse -File -Force) {
        Copy-New $f.FullName (Join-Path $To $f.FullName.Substring($base.Length).TrimStart('\', '/'))
    }
}
function Read-Text([string]$Path) { return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8) }
function Get-Match([string]$Text, [string]$Pattern) {
    $m = [regex]::Match($Text, $Pattern, 'IgnoreCase,Multiline')
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}

# Values from an old launcher (TachyCapture.bat or MPV-SW-Capture.bat)
function Import-OldBat([string]$Path) {
    $t = Read-Text $Path
    $card = @{}
    $pairs = @{ video_device = 'video_device'; audio_device = 'audio_device'; MSC_AUDIO_PERIOD = 'audio_period'
                MSC_AUDIO_BUFFER_MS = 'audio_buffer_ms'; MSC_AUDIO_ZERO_FILL = 'audio_zero_fill' }
    foreach ($name in $pairs.Keys) {
        $v = Get-Match $t ('^\s*set\s+"' + $name + '=([^"\r\n]*)"')
        if ($v) { $v = $v.Replace('%%', '%'); if (Test-CaptureCardValue $v) { $card[$pairs[$name]] = $v } }
    }
    if ($card.Count -and -not (Test-Path -LiteralPath (Get-CaptureCardPath $Root))) { Write-CaptureCard $Root $card }

    if (Test-Path -LiteralPath (Join-Path $user 'launch.dat')) { return }
    $line = Get-Match $t '^(start "" /b "%prog1_path%"[^\r\n]*)'
    if (-not $line) { return }
    $l = @{}
    $fps = Get-Match $t '^\s*set\s+"capture_fps=([0-9.]+)"'
    if ($fps) { $l['capture_fps'] = $fps }
    $map = @{ video_size = 'video_size=(\d+x\d+)'; rtbufsize = 'rtbufsize=(\d+M)'; vd_lavc_threads = '--vd-lavc-threads=(\d+)'
              window_scale = '--window-scale=([\d.]+)'; demuxer_thread = '--demuxer-thread=(\w+)'; vo = '--vo=([\w\-]+)'
              gpu_api = '--gpu-api=([\w\-]+)'; swapchain_depth = '--swapchain-depth=(\d+)'; hwdec = '--hwdec=([\w\-]+)'
              check_updates = 'msc_check_version_auto=(\d)' }
    foreach ($k in $map.Keys) { $v = Get-Match $line $map[$k]; if ($v) { $l[$k] = $v } }
    $fmt = Get-Match $line '(?:vcodec|pixel_format)=([A-Za-z0-9_]+)'
    if ($fmt) { $l['input_format'] = $fmt }
    if ($line -match '--title-bar=no') { $l['border'] = 'frame' }
    elseif ($line -match '\s--border(\s|$)') { $l['border'] = 'titlebar' }
    if ($l.Count) { Write-Launch $Root $l }
}

# Recording time and date format (record.lua was in scripts\ up to 7.1.0)
function Import-Record([string]$Base) {
    $dest = Join-Path $user 'record.dat'
    if (Test-Path -LiteralPath $dest) { return }
    foreach ($rel in 'data\modules\record.lua', 'scripts\record.lua') {
        $p = Join-Path $Base $rel
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $t = Read-Text $p
        $sec = Get-Match $t 'max_record_time\s*=\s*(\d+)'
        if (-not $sec) { continue }
        $fmt = Get-Match $t 'date_format\s*=\s*"([^"]+)"'
        if (-not $fmt) {
            $conf = Join-Path $Base 'mpv.conf'
            if (Test-Path -LiteralPath $conf) {
                $tpl = Get-Match (Read-Text $conf) '^\s*screenshot-template=(.*)$'
                if ($tpl -match '%tY-%tm') { $fmt = '%Y-%m-%d_%H%M%S' } elseif ($tpl -match '%tm-%td') { $fmt = '%m-%d-%Y_%H%M%S' }
            }
        }
        if (-not $fmt) { $fmt = '%d-%m-%Y_%H%M%S' }
        [void][System.IO.Directory]::CreateDirectory($user)
        [System.IO.File]::WriteAllText($dest, "max_record_time=$sec`r`ndate_format=$fmt`r`n", $utf8)
        return
    }
}

# Settings that used to be written into mpv.conf and menu.conf
function Import-Conf([string]$Base) {
    $conf = Join-Path $Base 'mpv.conf'
    if (Test-Path -LiteralPath $conf) {
        $old = @{}
        Read-KeyLines $conf $old
        $have = Read-MpvUser $Root
        $default = @{ 'screenshot-template' = '"TC_%td-%tm-%tY_%tH%tM%tS"'; 'osd-duration' = '1000' }
        $new = @{}
        foreach ($k in $default.Keys) {
            if (-not $old[$k] -or $have[$k]) { continue }
            $v = $old[$k].Replace('"MSC_', '"TC_')
            if ($v -cne $default[$k]) { $new[$k] = $v }
        }
        if ($old['glsl-shader'] -and -not $have['glsl-shader']) { $new['glsl-shader'] = $old['glsl-shader']; $new['deband'] = 'no' }
        if ($new.Count) { Set-MpvUser $Root $new }
    }
    if ($old -and $old['icc-profile-auto'] -eq 'yes') { $script:oldIcc = $true }
    $menu = Join-Path $Base 'menu.conf'
    if ((Test-Path -LiteralPath $menu) -and -not (Test-Path -LiteralPath (Join-Path $user 'menu-user.dat'))) {
        $lines = [System.IO.File]::ReadAllLines($menu, [System.Text.Encoding]::UTF8)
        if (@(Get-MscUserEntries $lines).Count) { Save-MscUserMenu $Root $lines }
    }
}

$failed = $false
foreach ($base in @($Root, (Join-Path $Root 'OLDMSC'))) {
    if (-not (Test-Path -LiteralPath $base)) { continue }
    try { Import-Conf $base } catch { $failed = $true; Add-Content -LiteralPath (Join-Path $Root 'msc_migrate.log') -Value $_.Exception.Message }
    $bats = @('data\TachyCapture.bat', 'data\MPV-SW-Capture.bat') | ForEach-Object { Join-Path $base $_ } | Where-Object { Test-Path -LiteralPath $_ }
    $isOld = $bats -or (Test-Path -LiteralPath (Join-Path $base 'data\menu')) -or (Test-Path -LiteralPath (Join-Path $base 'tools\user'))
    $dataUser = Test-Path -LiteralPath (Join-Path $base 'data\user')   # layout of the rev52-54 test builds
    $hasUser = $dataUser -or (($base -ne $Root) -and (Test-Path -LiteralPath (Join-Path $base 'user')))
    if (-not ($isOld -or $hasUser)) { continue }
    try {
        if ($base -ne $Root) { Copy-Tree (Join-Path $base 'user') $user }
        Copy-Tree (Join-Path $base 'data\user') $user
        Copy-Tree (Join-Path $base 'data\menu') (Join-Path $user 'menu')
        Copy-Tree (Join-Path $base 'tools\user') (Join-Path $user 'tools')
        Copy-New (Join-Path $base 'data\lang\OSDLang.dat') (Join-Path $user 'OSDLang.dat')
        foreach ($bat in $bats) { Import-OldBat $bat }
        Import-Record $base
        # The whole bezels folder; the user's files win, as in the installer
        $oldBz = Join-Path $base 'bezels'
        if (($base -ne $Root) -and (Test-Path -LiteralPath $oldBz)) {
            [void][System.IO.Directory]::CreateDirectory((Join-Path $Root 'bezels'))
            Get-ChildItem -LiteralPath $oldBz -Force | Copy-Item -Destination (Join-Path $Root 'bezels') -Recurse -Force
        }
    } catch {
        $failed = $true
        Add-Content -LiteralPath (Join-Path $Root 'msc_migrate.log') -Value $_.Exception.Message
    }
}

# ICC set in mpv.conf by an old Setup: only if the menu had saved no choice (copied above)
$iccPath = Join-Path $user 'menu\icc_profile.txt'
if ($script:oldIcc -and -not (Test-Path -LiteralPath $iccPath)) {
    [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $iccPath))
    [System.IO.File]::WriteAllText($iccPath, "yes`n", $utf8)
}

# Videos that a clean install left in OLDMSC
try { Restore-MscMedia $Root } catch {
    $failed = $true
    Add-Content -LiteralPath (Join-Path $Root 'msc_migrate.log') -Value $_.Exception.Message
}

# Marked only after a successful run; a failed one is retried on the next start.
if (-not $failed) {
    [void][System.IO.Directory]::CreateDirectory($user)
    [System.IO.File]::WriteAllText($marker, "1`r`n", $utf8)
}
