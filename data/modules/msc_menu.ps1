# msc_menu.ps1 - Personal bezels and crops live in user\menu-user.dat.
# menu.conf is never modified: the personal lines are merged into it in memory.
# Same rules as msc_menu.lua. Line format: ROOT|GROUP|menu line (without indent).

$script:MscItemPattern = 'toggle-(bezel|crop).+"(BID|CID)\d+"'

function Get-MscRootName([string]$Line) {
    if ($Line -match '^\S.*(BEZELS|MARCOS)') { return 'BEZELS' }
    if ($Line -match '^\S.*(CROPS|RECORTES)') { return 'CROPS' }
    return ''
}

function Get-MscUserEntries([string[]]$Lines) {
    $top = ''; $sub = 'PERSONAL'
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($line in $Lines) {
        if ($line -match '^\S') { $top = Get-MscRootName $line; $sub = 'PERSONAL'; continue }
        if ($line -match $script:MscItemPattern) {
            if (-not $top) { continue }
            $group = if ($line.StartsWith("`t`t`t")) { $sub } else { 'PERSONAL' }
            $out.Add($top + '|' + $group + '|' + $line.TrimStart())
        } elseif ($line -match '^\t\t([A-Z0-9]+)\b' -and $line -notmatch 'script-message') { $sub = $Matches[1] }
    }
    return $out.ToArray()
}

# Index of the first line after $Start that matches, staying inside that top-level menu
function Find-MscLine($List, [int]$Start, [string]$Pattern) {
    for ($i = $Start + 1; $i -lt $List.Count; $i++) {
        if ($List[$i] -match '^\S') { break }
        if ($List[$i] -match $Pattern) { return $i }
    }
    return -1
}

function Merge-MscMenu([string[]]$Base, [string[]]$Entries) {
    $list = New-Object System.Collections.Generic.List[string]
    $top = ''
    foreach ($line in $Base) {
        if ($line -match '^\S') { $top = Get-MscRootName $line }
        if ($line -match $script:MscItemPattern) { continue }
        if ($top -and $line -match '^\s*PERSONAL\s+disabled=true$') { continue }
        $list.Add($line)
    }
    $personal = @{ BEZELS = @(); CROPS = @() }
    foreach ($e in $Entries) {
        $p = $e -split '\|', 3
        if ($p.Count -ne 3 -or -not $personal.ContainsKey($p[0])) { continue }
        $hdr = -1
        for ($i = 0; $i -lt $list.Count; $i++) { if ((Get-MscRootName $list[$i]) -eq $p[0]) { $hdr = $i; break } }
        if ($hdr -lt 0) { continue }
        $sec = -1
        if ($p[1] -ne 'PERSONAL') { $sec = Find-MscLine $list $hdr ('^\t\t' + [regex]::Escape($p[1]) + '\b') }
        if ($sec -lt 0) { $personal[$p[0]] += $p[2]; continue }
        $last = $sec
        for ($i = $sec + 1; $i -lt $list.Count; $i++) {
            if ($list[$i] -match '^(\S|\t\S|\t\t\S)|Clear Bezels|Borrar Marcos') { break }
            if ($list[$i].Trim()) { $last = $i }
        }
        $list.Insert($last + 1, "`t`t`t" + $p[2])
    }
    foreach ($root in 'BEZELS', 'CROPS') {
        if (-not $personal[$root].Count) { continue }
        $clear = if ($root -eq 'BEZELS') { 'clear-bezel silent' } else { 'clear-crop silent' }
        $hdr = -1
        for ($i = 0; $i -lt $list.Count; $i++) { if ((Get-MscRootName $list[$i]) -eq $root) { $hdr = $i; break } }
        $at = Find-MscLine $list $hdr $clear
        if ($at -lt 0) { continue }
        $block = [string[]](@("`tPERSONAL`t`tdisabled=true") + @($personal[$root] | ForEach-Object { "`t`t" + $_ }) + '')
        $list.InsertRange($at, $block)
    }
    return $list.ToArray()
}

# The menu as the user sees it. Without menu-user.dat, menu.conf is used as it is.
function Get-MscMenuLines([string]$Root, [string]$MenuFile) {
    $base = [System.IO.File]::ReadAllLines($MenuFile, [System.Text.Encoding]::UTF8)
    $user = Join-Path $Root 'user\menu-user.dat'
    if (-not (Test-Path -LiteralPath $user)) { return $base }
    return (Merge-MscMenu $base ([System.IO.File]::ReadAllLines($user, [System.Text.Encoding]::UTF8)))
}

# Stores the personal lines found in $Lines. An empty file means "none".
function Save-MscUserMenu([string]$Root, [string[]]$Lines) {
    $path = Join-Path $Root 'user\menu-user.dat'
    [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $path))
    if (Test-Path -LiteralPath $path) { Copy-Item -LiteralPath $path -Destination ($path + '.bak') -Force }
    $all = @('# TachyCapture - personal bezels and crops (written by the Bezel & Crop Manager)') + @(Get-MscUserEntries $Lines)
    [System.IO.File]::WriteAllLines($path, [string[]]$all, (New-Object System.Text.UTF8Encoding($false)))
}
