# Bezel_MSCGUI.ps1 - By TyRaS-SW
# Bezel & Crop Manager for TachyCapture - adds custom bezels and custom crops to menu.conf (WPF GUI)
# PowerShell 5+ / Windows 10-11.  Bezel list: user\tools\user-bezels.json   Crop list: user\tools\user-crops.json
# Translations: EXTAPP_<lang>.dat (keys "05_").  Active language: user\OSDLang.dat

# WPF needs an STA thread
if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    $staError = $null
    if ($PSCommandPath) {
        try {
            $relaunch = '-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $PSCommandPath + '"'
            Start-Process -FilePath 'powershell.exe' -ArgumentList $relaunch -ErrorAction Stop
            exit
        } catch { $staError = $_.Exception.Message }
    } else {
        $staError = 'The script path is unknown (run it from a .ps1 file).'
    }
    Add-Type -AssemblyName PresentationFramework
    [System.Windows.MessageBox]::Show(
        "Could not relaunch the tool in STA mode (required by the WPF window).`r`n`r`n$staError`r`n`r`nStart it manually with: powershell.exe -STA -File <script path>",
        'Bezel & Crop Manager', 'OK', 'Error') | Out-Null
    exit 1
}

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

# Single UTF-8 (no BOM) encoder used for every file this script writes
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

# ============================================================
#  APPMODELID (taskbar icon grouping)
# ============================================================
$script:AppUserModelID = "TyRaS.TachyCapture.BezelManager"
# Temp files of this tool (including the C# compiled below) go to portable_config\temp\tools\<PID>; see data\modules\msc_temp.ps1.
try { if ($PSScriptRoot) { . (Join-Path $PSScriptRoot '..\modules\msc_temp.ps1') } } catch { }
# Taskbar icon helper (data\modules\msc_taskbar_icon.ps1): window icon + AppID/relaunch icon, used by Enable-MscTaskbarIcon before ShowDialog.
try { if ($PSScriptRoot) { foreach ($mscTb in @((Join-Path $PSScriptRoot '..\modules\msc_taskbar_icon.ps1'), (Join-Path $PSScriptRoot 'data\modules\msc_taskbar_icon.ps1'), (Join-Path $PSScriptRoot 'modules\msc_taskbar_icon.ps1'), (Join-Path $PSScriptRoot 'msc_taskbar_icon.ps1'))) { if (Test-Path -LiteralPath $mscTb) { . $mscTb; break } } } } catch { }
try {
    Add-Type -ErrorAction Stop -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class TaskbarAppId {
    [DllImport("shell32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern int SetCurrentProcessExplicitAppUserModelID(string AppID);
}
"@
    [TaskbarAppId]::SetCurrentProcessExplicitAppUserModelID($script:AppUserModelID) | Out-Null
} catch {}

# ============================================================
#  ROBUST PATH DETECTION
# ============================================================
function Get-ScriptDir {
    try { if ($PSCommandPath) { return (Split-Path -Parent $PSCommandPath) } } catch {}
    try { if ($MyInvocation -and $MyInvocation.MyCommand -and $MyInvocation.MyCommand.Path) { return (Split-Path -Parent $MyInvocation.MyCommand.Path) } } catch {}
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
# Import settings from an older layout before reading them
if (-not (Test-Path (Join-Path $script:RootDir "user\.migrated3"))) {
    try { & (Join-Path $script:RootDir "data\modules\msc_migrate.ps1") -Root $script:RootDir } catch {}
}
$script:ToolsDir = Join-Path $script:RootDir "tools"
$script:ManagerDir = Join-Path $script:RootDir "user\tools"
$script:BezelsDir = Join-Path $script:RootDir "bezels"
$script:MenuConfPath = Join-Path $script:RootDir "menu.conf"
$script:BezelJsonPath = Join-Path $script:ManagerDir "user-bezels.json"
$script:CropJsonPath = Join-Path $script:ManagerDir "user-crops.json"

# Editing mode: 'bezel' or 'crop'. Each mode has its own JSON file, list, ID prefix and menu.conf section.
# Everything below that reads or writes data goes through these four variables.
$script:Mode = 'bezel'
$script:JsonPath = $script:BezelJsonPath
$script:ItemsKey = 'bezels'
$script:IdPrefix = 'BID'
$script:IdProp = 'bid'

function Set-Mode([string]$m) {
    if ($m -eq 'crop') {
        $script:Mode = 'crop'
        $script:JsonPath = $script:CropJsonPath
        $script:ItemsKey = 'crops'
        $script:IdPrefix = 'CID'
        $script:IdProp = 'cid'
    } else {
        $script:Mode = 'bezel'
        $script:JsonPath = $script:BezelJsonPath
        $script:ItemsKey = 'bezels'
        $script:IdPrefix = 'BID'
        $script:IdProp = 'bid'
    }
}

# Id of a list item (bid for bezels, cid for crops)
function Get-ItemId($b) {
    $pn = $script:IdProp
    if ($b -and $b.PSObject.Properties[$pn]) { return [string]$b.$pn }
    return ''
}

# Sets a property, creating it when a hand-edited JSON does not have it
function Set-ItemProp($o, [string]$n, $v) {
    if ($o.PSObject.Properties[$n]) { $o.$n = $v }
    else { Add-Member -InputObject $o -NotePropertyName $n -NotePropertyValue $v }
}

# ============================================================
#  APP ICON  (data\icon\bezelmsc.ico)
# ============================================================
$script:IconPath = Join-Path $script:RootDir "data\icon\bezelmsc.ico"

# Returns the frame closest to 32x32 (crisp for both the 18px title-bar image
# and the 24/32px taskbar slot), or $null if the file is missing / unreadable.
function Get-AppIcon {
    if (-not (Test-Path -LiteralPath $script:IconPath)) { return $null }
    try {
        $stream = [System.IO.File]::OpenRead($script:IconPath)
        try {
            $decoder = New-Object System.Windows.Media.Imaging.IconBitmapDecoder (
                $stream,
                [System.Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat,
                [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
            )
            $frames = @($decoder.Frames)
            if ($frames.Count -eq 0) { return $null }
            $best = $frames | Sort-Object { [math]::Abs($_.PixelWidth - 32) } | Select-Object -First 1
            if ($best.CanFreeze) { $best.Freeze() }
            return $best
        } finally {
            $stream.Dispose()
        }
    } catch {
        return $null
    }
}

# ============================================================
#  LANGUAGE (EXTAPP_xx.dat system, prefix "05_")
# ============================================================
$script:LangDir      = Join-Path $script:RootDir "data\lang"
$script:OSDLangFile  = Join-Path $script:RootDir "user\OSDLang.dat"
$script:LangListFile = Join-Path $script:LangDir "language_list.dat"
$script:LangPrefix   = "EXTAPP"
$script:LangDict     = @{}
$script:CurrentLang  = "en"

# Built-in English texts for the keys added by the Crop mode (ASCII only). A key in the
# EXTAPP_<lang>.dat files (written "05_<Key>=text") always wins over these.
$script:DefaultText = @{
    'TitleBC'                    = 'TachyCapture - Bezel & Crop Manager'
    'AppTitleBC'                 = 'Bezel & Crop Manager'
    'ModeBezel'                  = 'Bezel mode'
    'ModeCrop'                   = 'Crop mode'
    'CropCentered'               = 'centered'
    'HeaderSubCrop'              = 'Add and manage custom Crops for the TachyCapture menu.'
    'ListCrop'                   = 'Saved Crops'
    'ListHintCrop'               = 'Manage multiple Crops using Mouse/Keyboard and the buttons below. Leave X and Y empty to center the crop.'
    'EditorCrop'                 = 'Crop editor'
    'EnableBezelCrop'            = 'Enable Crop'
    'PresetCrop'                 = 'Preset size'
    'XCrop'                      = 'X (optional)'
    'YCrop'                      = 'Y (optional)'
    'ImportCrop'                 = 'Import other user-crops.json'
    'CheckPngsCrop'              = 'Check values'
    'RestoreBaseCrop'            = 'Restore Defaults to Menu'
    'MsgConfirmRestoreBase'      = 'Remove all personal Bezels from the Menu and restore the defaults? Your saved Bezel list will be kept.'
    'MsgConfirmRestoreBaseCrop'  = 'Remove all personal Crops from the Menu and restore the defaults? Your saved Crop list will be kept.'
    'MsgAddedCrop'               = 'Crop added to the list. Use "Apply all Enabled to Menu" to publish it.'
    'MsgUpdatedCrop'             = 'Crop updated. Use "Apply all Enabled to Menu" to publish it.'
    'MsgDeletedCrop'             = 'Crop deleted from the list.'
    'MsgDeletedMultiCrop'        = 'Selected crops deleted from the list.'
    'MsgEnabledMultiCrop'        = 'Selected crops enabled.'
    'MsgDisabledMultiCrop'       = 'Selected crops disabled.'
    'MsgAppliedCrop'             = 'Crops applied to Menu.'
    'MsgNoBezelsCrop'            = 'No enabled crops: the Personal crops section was removed from the Menu.'
    'MsgRestoreBaseDoneCrop'     = 'All personal crops were removed from the Menu. Your crop list was kept.'
    'MsgConfirmDeleteCrop'       = 'Delete this crop from the list?'
    'MsgConfirmDeleteMultiCrop'  = 'Delete the selected crops from the list?'
    'MsgImportInvalidCrop'       = 'The selected file is not a valid user-crops.json.'
    'MsgImportDisabledCrop'      = 'Crops imported. They are disabled until you enable them.'
    'MsgPngCheckOkCrop'          = 'All crop values are valid.'
    'MsgSectionBezelsMissingCrop'= 'The CROPS section was not found in menu.conf.'
    'MsgClearLineMissingCrop'    = 'The "Clear Crop" line was not found in menu.conf.'
    'MsgCropSize'                = 'Width and Height must be whole numbers inside 1920x1080.'
    'MsgCropXY'                  = 'Fill both X and Y with whole numbers, or leave both empty to center the crop.'
    'MsgCropBounds'              = 'The crop must fit inside 1920x1080 (X + Width and Y + Height).'
    'MsgCropInvalid'             = 'Invalid crop values: '
}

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
        if (-not (Test-Path $script:LangDir)) { New-Item -ItemType Directory -Path $script:LangDir -Force | Out-Null }
        [System.IO.File]::WriteAllText($script:OSDLangFile, $Lang, $script:Utf8NoBom)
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
                # the .dat files may write line breaks as PowerShell escapes
                $v = $v.Replace('`r`n', "`r`n").Replace('`n', "`n")
                if (-not $script:LangDict.ContainsKey($k)) { $script:LangDict[$k] = $v }
            }
        } catch { }
    }
}

# Auto-prefixes keys with "05_" if they don't already have a numeric prefix.
# Fallback chain: "05_<Key>" -> "shared_<Key>" -> "SHARED_<Key>" -> "<Key>" -> raw key.
function T {
    param([string]$Key)
    $LookupKey = if ($Key -match '^\d\d_') { $Key } else { "05_$Key" }
    if ($script:LangDict.ContainsKey($LookupKey)) { return $script:LangDict[$LookupKey] }
    if ($LookupKey -match '^\d\d_(.+)$') {
        $base = $Matches[1]
        foreach ($k in @("shared_$base", "SHARED_$base", $base, $Key)) {
            if ($script:LangDict.ContainsKey($k)) { return $script:LangDict[$k] }
        }
    }
    # Built-in English text, used when the .dat files do not have the key yet
    $bk = $Key -replace '^\d\d_', ''
    if ($script:DefaultText.ContainsKey($bk)) { return $script:DefaultText[$bk] }
    return $Key
}

# Mode-aware lookup: in crop mode "<Key>Crop" is tried first, then the plain key.
function TM {
    param([string]$Key)
    if ($script:Mode -eq 'crop') {
        $ck = $Key + 'Crop'
        $v = T $ck
        if ($v -ne $ck) { return $v }
    }
    return (T $Key)
}

function TF([string]$Key, [object[]]$a) {
    $fmt = TM $Key
    try { return [string]::Format($fmt, $a) } catch { return $fmt }
}

# Group display name: tries "05_Group<KEY>" in the .dat file, falls back to the
# hardcoded English name if no translation is provided.
function Get-GroupDisplayName($g) {
    $lookupKey = "05_Group$($g.Key)"
    $val = TM $lookupKey
    if ($val -eq $lookupKey) { return $g.EN }
    return $val
}

# ============================================================
#  ENSURE DIRECTORIES
# ============================================================
function Ensure-Dirs {
    foreach ($p in @($script:BezelsDir, $script:ToolsDir, $script:ManagerDir)) {
        if (-not (Test-Path -LiteralPath $p)) {
            New-Item -ItemType Directory -Path $p -Force | Out-Null
        }
    }
}
Ensure-Dirs

# ============================================================
#  GROUPS (display names come from translation; EN is the fallback)
# ============================================================
$script:Groups = @(
    @{ Key='PERSONAL'; EN='Custom / Manual (Personal)'; X=''; Y=''; W=''; H='' },
    @{ Key='NES'; EN='NES'; X='302'; Y='28'; W='1316'; H='1026' },
    @{ Key='SNES'; EN='SNES / GEN / SMD'; X='298'; Y='36'; W='1322'; H='1008' },
    @{ Key='GB'; EN='GB / GBC'; X='398'; Y='36'; W='1124'; H='1008' },
    @{ Key='GBA'; EN='GBA'; X='240'; Y='60'; W='1440'; H='960' },
    @{ Key='N64'; EN='N64 / GC'; X='240'; Y='0'; W='1440'; H='1080' }
)

# ============================================================
#  DATA (JSON)
# ============================================================
function New-DefaultData { @{ $script:ItemsKey = @() } }

function Write-DataFile($Data) {
    # Write to a temporary file first so an interrupted write cannot leave a half-written JSON
    $tmp = $script:JsonPath + '.tmp'
    [IO.File]::WriteAllText($tmp, ($Data | ConvertTo-Json -Depth 6), $script:Utf8NoBom)
    Move-Item -LiteralPath $tmp -Destination $script:JsonPath -Force -ErrorAction Stop
}

# The list could not be read: keep the damaged file (never overwrite it) and start a new empty list
function Reset-DamagedData([string]$Reason) {
    $backup = $script:JsonPath + '.corrupt_' + (Get-Date -Format 'yyyyMMdd_HHmmss')
    try {
        Move-Item -LiteralPath $script:JsonPath -Destination $backup -Force -ErrorAction Stop
    } catch {
        throw ('Could not read ' + $script:JsonPath + ' and could not back it up: ' + $_.Exception.Message)
    }
    $d = New-DefaultData
    Write-DataFile $d
    [System.Windows.MessageBox]::Show((TF 'MsgDataCorrupt' @($backup, $Reason)), (TM 'TitleBC'), [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning) | Out-Null
    return $d
}

function Load-Data {
    Ensure-Dirs
    if(-not (Test-Path -LiteralPath $script:JsonPath)) {
        $d = New-DefaultData
        Write-DataFile $d
        return $d
    }
    try {
        $raw = Get-Content -LiteralPath $script:JsonPath -Raw -Encoding UTF8
        if([string]::IsNullOrWhiteSpace($raw)){ return (New-DefaultData) }
        $d = $raw | ConvertFrom-Json
        $key = $script:ItemsKey
        if(-not $d.PSObject.Properties[$key]) { Add-Member -InputObject $d -NotePropertyName $key -NotePropertyValue @() }
        elseif($null -eq $d.$key){ $d.$key = @() }
        foreach($b in @($d.$key)) {
            if($b.PSObject.Properties['sourcePath']) { $b.PSObject.Properties.Remove('sourcePath') }
            if(-not $b.PSObject.Properties['enabled']) { Add-Member -InputObject $b -NotePropertyName enabled -NotePropertyValue $true }
        }
        return $d
    } catch {
        return (Reset-DamagedData $_.Exception.Message)
    }
}

function Save-Data($Data) {
    Ensure-Dirs
    foreach($b in @($Data.($script:ItemsKey))) {
        if($b.PSObject.Properties['sourcePath']) { $b.PSObject.Properties.Remove('sourcePath') }
        if(-not $b.PSObject.Properties['enabled']) { Add-Member -InputObject $b -NotePropertyName enabled -NotePropertyValue $true }
    }
    Write-DataFile $Data
}

function Get-HighestExistingBidNumber {
    $max = 0
    try {
        $d = Load-Data
        $pattern = '^' + $script:IdPrefix + '(\d+)$'
        foreach($b in @($d.($script:ItemsKey))) {
            $idText = Get-ItemId $b
            if($idText -match $pattern) {
                $n = [int]$matches[1]
                if($n -gt $max) { $max = $n }
            }
        }
    } catch {}
    return $max
}

function Get-NextBid {
    $n = (Get-HighestExistingBidNumber) + 1
    if($n -lt 1) { $n = 1 }
    return ($script:IdPrefix + $n)
}

# Copies a PNG into bezels\. A different image with the same name is never overwritten:
# the copy gets a numbered name (name_1.png). The same image is reused instead of copied again.
function Copy-PngToBezels([string]$SourcePath) {
    Ensure-Dirs
    $resolved = (Resolve-Path -LiteralPath $SourcePath).Path
    $srcDir = Split-Path -Parent $resolved
    $fileName = [IO.Path]::GetFileName($resolved)
    if($srcDir.TrimEnd('\') -ieq $script:BezelsDir.TrimEnd('\')) {
        return @{ Copied=$false; FileName=$fileName; FullPath=$resolved }
    }
    $base = [IO.Path]::GetFileNameWithoutExtension($fileName)
    $ext = [IO.Path]::GetExtension($fileName)
    $srcHash = $null
    $destName = $fileName
    $n = 0
    while($true) {
        $destPath = Join-Path $script:BezelsDir $destName
        if(-not (Test-Path -LiteralPath $destPath)) { break }
        if($null -eq $srcHash) { $srcHash = (Get-FileHash -LiteralPath $resolved -Algorithm SHA256).Hash }
        if((Get-FileHash -LiteralPath $destPath -Algorithm SHA256).Hash -eq $srcHash) {
            return @{ Copied=$false; FileName=$destName; FullPath=$destPath }
        }
        $n++
        $destName = $base + '_' + $n + $ext
    }
    Copy-Item -LiteralPath $resolved -Destination $destPath -ErrorAction Stop
    return @{ Copied=$true; FileName=$destName; FullPath=$destPath }
}

# ============================================================
#  MENU.CONF LOGIC
# ============================================================
function Make-BezelLine($B, [int]$IndentLevel = 3) {
    $tabs = "`t" * $IndentLevel
    $cmd = 'script-message toggle-bezel "' + $B.png + '" "' + $B.bid + '" ' + $B.x + ' ' + $B.y + ' ' + $B.w + ' ' + $B.h
    $show = 'show-text "' + $B.name + '"'
    $checked = 'checked=get("user-data/active_bezel")=="' + $B.bid + '"'
    return ($tabs + $B.name + "`t" + $cmd + ' ; ' + $show + "`t" + $checked)
}

# menu.conf is only read. Personal lines are merged in from user\menu-user.dat
# and saved back there, so an update can replace menu.conf.
. (Join-Path $script:RootDir "data\modules\msc_menu.ps1")

function Read-MenuConf {
    $lines = [string[]](Get-MscMenuLines $script:RootDir $script:MenuConfPath)
    return @{ Lines = $lines; NewLine = "`r`n"; EndsWithNewLine = $true }
}

function Write-MenuConf($Lines, [string]$NewLine, [bool]$EndsWithNewLine) {
    Save-MscUserMenu $script:RootDir ([string[]]$Lines)
}

# Removes the "PERSONAL" sub-menu header that sits inside ONE top-level menu section (the one that
# starts at $HeaderIdx). The BEZELS and the CROPS menus both have a PERSONAL header, so the removal
# must never reach the other menu.
function Remove-PersonalHeader([string[]]$Lines, [int]$HeaderIdx) {
    if($HeaderIdx -lt 0) { return $Lines }
    $result = New-Object System.Collections.Generic.List[string]
    $inSection = $false
    for($i = 0; $i -lt $Lines.Count; $i++) {
        $line = $Lines[$i]
        if($i -eq $HeaderIdx) { $inSection = $true; [void]$result.Add($line); continue }
        if($inSection -and $line -match '^\S') { $inSection = $false }
        if($inSection -and $line -match '^\s*PERSONAL\s+disabled=true$') { continue }
        [void]$result.Add($line)
    }
    return $result.ToArray()
}

function Remove-AllBidLines([string[]]$Lines) {
    $result = New-Object System.Collections.Generic.List[string]
    foreach($line in $Lines) {
        if($line -match 'toggle-bezel.+"BID\d+"') { continue }
        if($line -match '^# ---- PERSONAL ----$') { continue }
        if($line -match '^# ---- END PERSONAL ----$') { continue }
        [void]$result.Add($line)
    }
    $out = $result.ToArray()
    return (Remove-PersonalHeader $out (Find-BezelsHeaderIndex $out))
}

function Clear-CustomBezelsFromMenuConf {
    if(-not (Test-Path -LiteralPath $script:MenuConfPath)) { throw (TM 'MsgMenu') }
    $mc = Read-MenuConf
    $lines = @(Remove-AllBidLines $mc.Lines)
    $lines = @(Collapse-BlankLinesBeforeClearBezel $lines)
    Write-MenuConf $lines $mc.NewLine $mc.EndsWithNewLine
}

function Collapse-BlankLinesBeforeClearBezel([string[]]$Lines, [string]$Pattern = 'clear-bezel silent') {
    $result = New-Object System.Collections.Generic.List[string]
    for($i=0; $i -lt $Lines.Count; $i++) {
        $line = $Lines[$i]
        if($line -match $Pattern) {
            while($result.Count -gt 0 -and [string]::IsNullOrWhiteSpace($result[$result.Count-1])) {
                $result.RemoveAt($result.Count-1)
            }
            if($result.Count -gt 0) { [void]$result.Add('') }
            [void]$result.Add($line)
            continue
        }
        [void]$result.Add($line)
    }
    return $result.ToArray()
}

# The BEZELS menu header is a top-level line (no indentation). The old loose match is the fallback.
function Find-BezelsHeaderIndex([string[]]$Lines) {
    for($i = 0; $i -lt $Lines.Count; $i++) {
        if($Lines[$i] -match '^\S.*(BEZELS|MARCOS)') { return $i }
    }
    for($i = 0; $i -lt $Lines.Count; $i++) {
        if($Lines[$i] -match 'BEZELS|MARCOS') { return $i }
    }
    return -1
}

# Returns the line index where a new bezel of the group goes (right after the last item of the group's
# section inside the BEZELS > NSO menu), or -1 when the section is not found.
# The BEZELS menu ends at the next top-level line (e.g. the WINDOW menu).
function Find-SectionInsertIndex([string[]]$Lines, [string]$GroupKey) {
    $bezelHeader = Find-BezelsHeaderIndex $Lines
    if($bezelHeader -lt 0) { return -1 }
    $key = switch($GroupKey) {
        'NES'   { 'NES'  }
        'SNES'  { 'SNES' }
        'GB'    { 'GB'   }
        'GBA'   { 'GBA'  }
        'N64'   { 'N64'  }
        default { return -1 }
    }
    $subHeaderPattern = "^\t\t" + [regex]::Escape($key) + "\b"
    $section = -1
    for($i = $bezelHeader + 1; $i -lt $Lines.Count; $i++) {
        if($Lines[$i] -match '^\S') { break }
        if($Lines[$i] -match $subHeaderPattern) { $section = $i; break }
    }
    if($section -lt 0) { return -1 }
    $lastContent = $section
    for($i = $section + 1; $i -lt $Lines.Count; $i++) {
        $line = $Lines[$i]
        if($line -match '^\S') { break }
        if($line -match 'Clear Bezels|Borrar Marcos') { break }
        if($line -match '^\t\t\S') { break }
        if($line -match '^\t\S')   { break }
        if(-not [string]::IsNullOrWhiteSpace($line)) { $lastContent = $i }
    }
    return ($lastContent + 1)
}

# Removes the blank lines at the end of an array of lines
function Trim-TrailingBlankLines([object[]]$Arr) {
    $a = @($Arr)
    while($a.Count -gt 0 -and [string]::IsNullOrWhiteSpace([string]$a[$a.Count - 1])) {
        if($a.Count -eq 1) { return @() }
        $a = @($a[0..($a.Count - 2)])
    }
    return $a
}

function Apply-MenuConf($Bezels) {
    if(-not (Test-Path -LiteralPath $script:MenuConfPath)){ throw (TM 'MsgMenu') }
    Ensure-Dirs
    $mc = Read-MenuConf
    $lines = $mc.Lines
    if((Find-BezelsHeaderIndex $lines) -lt 0){ throw (TM 'MsgSectionBezelsMissing') }
    # Remove every custom bezel line (BIDn) first, so bezels deleted from the list do not stay in menu.conf
    $lines = @(Remove-AllBidLines $lines)
    $Bezels = @($Bezels | Where-Object { $_.enabled -ne $false })
    $knownGroups = @('N64','GBA','GB','SNES','NES')
    $personal = New-Object System.Collections.ArrayList
    foreach($gk in $knownGroups) {
        $groupBezels = @($Bezels | Where-Object { $_.group -eq $gk })
        if(@($groupBezels).Count -eq 0){ continue }
        $idx = Find-SectionInsertIndex $lines $gk
        if($idx -lt 0) {
            foreach($b in $groupBezels){ [void]$personal.Add($b) }
            continue
        }
        $insert = @()
        foreach($b in $groupBezels){ $insert += (Make-BezelLine $b 3) }
        $before = @(); $after = @()
        if($idx -gt 0){ $before = $lines[0..($idx-1)] }
        if($idx -lt $lines.Count){ $after = $lines[$idx..($lines.Count-1)] }
        while(@($before).Count -gt 0 -and [string]::IsNullOrWhiteSpace($before[-1])) {
            if(@($before).Count -eq 1) { $before = @(); break }
            $before = $before[0..(@($before).Count-2)]
        }
        while(@($after).Count -gt 0 -and [string]::IsNullOrWhiteSpace($after[0])) {
            if(@($after).Count -eq 1) { $after = @(); break }
            $after = $after[1..(@($after).Count-1)]
        }
        $insert += ''
        $lines = @($before + $insert + $after)
    }
    # PERSONAL: bezels of the PERSONAL group, without group, or with a group this tool does not know
    foreach($b in $Bezels) {
        if($knownGroups -notcontains [string]$b.group) { [void]$personal.Add($b) }
    }
    if($personal.Count -gt 0) {
        $clearIdx = -1
        for($i=0; $i -lt $lines.Count; $i++) { if($lines[$i] -match 'clear-bezel silent'){ $clearIdx = $i; break } }
        if($clearIdx -lt 0){ throw (TM 'MsgClearLineMissing') }
        $block = @()
        $block += "`tPERSONAL`t`tdisabled=true"
        foreach($b in $personal){ $block += (Make-BezelLine $b 2) }
        $block += ''
        $before = @(); $after = @()
        if($clearIdx -gt 0){ $before = $lines[0..($clearIdx-1)] }
        if($clearIdx -lt $lines.Count){ $after = $lines[$clearIdx..($lines.Count-1)] }
        # one blank line before the PERSONAL header; blank lines left by the previous apply are dropped,
        # so applying again and again never grows menu.conf
        $lines = @((Trim-TrailingBlankLines $before) + '' + $block + $after)
    }
    $lines = @(Collapse-BlankLinesBeforeClearBezel $lines)
    Write-MenuConf $lines $mc.NewLine $mc.EndsWithNewLine
}

# ------------------------------------------------------------
#  CROPS (menu.conf)
#  Every crop (NSO and personal) is a "script-message toggle-crop" line. Personal crops are
#  written as CIDn inside "PERSONAL" under the CROPS menu, right before the "Clear Crop" line.
# ------------------------------------------------------------
function Make-CropLine($C, [int]$IndentLevel = 2) {
    $tabs = "`t" * $IndentLevel
    $cmd = 'script-message toggle-crop "' + $C.cid + '" ' + $C.w + ' ' + $C.h
    # X and Y are optional (both or none): without them the crop is centered
    if("$($C.x)" -ne '' -and "$($C.y)" -ne '') { $cmd += ' ' + $C.x + ' ' + $C.y }
    $show = 'show-text "' + $C.name + '"'
    $checked = 'checked=get("user-data/crop-active")=="' + $C.cid + '"'
    return ($tabs + $C.name + "`t" + $cmd + ' ; ' + $show + "`t" + $checked)
}

# The CROPS menu header is a top-level line (no indentation)
function Find-CropsHeaderIndex([string[]]$Lines) {
    for($i = 0; $i -lt $Lines.Count; $i++) {
        if($Lines[$i] -match '^\S.*(CROPS|RECORTES)') { return $i }
    }
    return -1
}

# Index of the next top-level line after the menu that starts at $HeaderIdx (or the line count)
function Find-MenuSectionEnd([string[]]$Lines, [int]$HeaderIdx) {
    for($i = $HeaderIdx + 1; $i -lt $Lines.Count; $i++) {
        if($Lines[$i] -match '^\S') { return $i }
    }
    return $Lines.Count
}

function Remove-AllCidLines([string[]]$Lines) {
    $result = New-Object System.Collections.Generic.List[string]
    foreach($line in $Lines) {
        if($line -match 'toggle-crop.+"CID\d+"') { continue }
        [void]$result.Add($line)
    }
    $out = $result.ToArray()
    return (Remove-PersonalHeader $out (Find-CropsHeaderIndex $out))
}

function Clear-CustomCropsFromMenuConf {
    if(-not (Test-Path -LiteralPath $script:MenuConfPath)) { throw (T 'MsgMenu') }
    $mc = Read-MenuConf
    $lines = @(Remove-AllCidLines $mc.Lines)
    $lines = @(Collapse-BlankLinesBeforeClearBezel $lines 'clear-crop silent')
    Write-MenuConf $lines $mc.NewLine $mc.EndsWithNewLine
}

function Apply-CropsMenuConf($Crops) {
    if(-not (Test-Path -LiteralPath $script:MenuConfPath)){ throw (T 'MsgMenu') }
    Ensure-Dirs
    $mc = Read-MenuConf
    if((Find-CropsHeaderIndex $mc.Lines) -lt 0){ throw (T 'MsgSectionBezelsMissingCrop') }
    # Remove every personal crop line (CIDn) first, so crops deleted from the list do not stay in menu.conf
    $lines = @(Remove-AllCidLines $mc.Lines)
    $Crops = @($Crops | Where-Object { $_.enabled -ne $false })
    if($Crops.Count -gt 0) {
        $hdr = Find-CropsHeaderIndex $lines
        $end = Find-MenuSectionEnd $lines $hdr
        $clearIdx = -1
        for($i = $hdr + 1; $i -lt $end; $i++) {
            if($lines[$i] -match 'clear-crop silent'){ $clearIdx = $i; break }
        }
        if($clearIdx -lt 0){ throw (T 'MsgClearLineMissingCrop') }
        $block = @("`tPERSONAL`t`tdisabled=true")
        foreach($c in $Crops){ $block += (Make-CropLine $c 2) }
        $block += ''
        $before = @(); $after = @()
        if($clearIdx -gt 0){ $before = $lines[0..($clearIdx-1)] }
        if($clearIdx -lt $lines.Count){ $after = $lines[$clearIdx..($lines.Count-1)] }
        # one blank line before the PERSONAL header; blank lines left by the previous apply are dropped,
        # so applying again and again never grows menu.conf
        $lines = @((Trim-TrailingBlankLines $before) + '' + $block + $after)
    }
    $lines = @(Collapse-BlankLinesBeforeClearBezel $lines 'clear-crop silent')
    Write-MenuConf $lines $mc.NewLine $mc.EndsWithNewLine
}

# Returns $null when the crop geometry is valid, or the error text (1920x1080 base)
function Test-CropGeometry($w, $h, $x, $y) {
    $wi = 0; $hi = 0
    if(-not [int]::TryParse(([string]$w).Trim(), [ref]$wi) -or -not [int]::TryParse(([string]$h).Trim(), [ref]$hi)) { return (T 'MsgNums') }
    if($wi -lt 1 -or $hi -lt 1 -or $wi -gt 1920 -or $hi -gt 1080) { return (T 'MsgCropSize') }
    $hasX = -not [string]::IsNullOrWhiteSpace([string]$x)
    $hasY = -not [string]::IsNullOrWhiteSpace([string]$y)
    if($hasX -or $hasY) {
        $xi = 0; $yi = 0
        if(-not $hasX -or -not $hasY) { return (T 'MsgCropXY') }
        if(-not [int]::TryParse(([string]$x).Trim(), [ref]$xi) -or -not [int]::TryParse(([string]$y).Trim(), [ref]$yi)) { return (T 'MsgCropXY') }
        if($xi -lt 0 -or $yi -lt 0 -or ($xi + $wi) -gt 1920 -or ($yi + $hi) -gt 1080) { return (T 'MsgCropBounds') }
    }
    return $null
}

# Sizes of the default NSO crops, offered as starting points (they are centered: X and Y stay empty)
$script:CropPresets = @(
    @{ N='NSO N64/GC (4:3)';            W=1440; H=1080 },
    @{ N='NSO NES (4:3/CRT)';           W=1316; H=1026 },
    @{ N='NSO NES (Pixel Perfect)';     W=1024; H=912  },
    @{ N='NSO SNES/GEN/SMD (4:3/CRT)';      W=1316; H=1008 },
    @{ N='NSO SNES (Pixel Perfect)';    W=1152; H=1008 },
    @{ N='NSO GB/GBC';           W=1120; H=1008 },
    @{ N='NSO GB/GBC (Small)';         W=800;  H=720  },
    @{ N='NSO GBA';         W=1440; H=960  },
    @{ N='NSO GBA (Small)'; W=960;  H=640  },
    @{ N='NSO GEN/SMD (Pixel Perfect)'; W=1280; H=896  },
    @{ N='NSO N64 (Mario 64 Size)';     W=1436; H=1008 },
    @{ N='NSO N64 (DK64 Widescreen)';   W=1611; H=983  }
)

# ============================================================
#  BRUSHES
# ============================================================
function New-Brush([string]$hex) {
    $b = (New-Object System.Windows.Media.BrushConverter).ConvertFromString($hex)
    try { if ($b.CanFreeze) { $b.Freeze() } } catch {}
    return $b
}
$script:BrushMuted   = New-Brush "#AA9CC4"
$script:BrushSuccess = New-Brush "#48C774"
$script:BrushError   = New-Brush "#B03030"
$script:BrushItemOn  = New-Brush "#5CDC84"
$script:BrushItemOff = New-Brush "#FF6868"

# ============================================================
#  WPF XAML
# ============================================================
$stylesXaml = @'
    <Style x:Key="BtnPrimary" TargetType="Button">
      <Setter Property="Foreground" Value="#14101C"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="10">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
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
      <Setter Property="Foreground" Value="#AA9CC4"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="8">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="#2D243C"/>
                <Setter Property="Foreground" Value="#E8E2F5"/>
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
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="#B03030"/>
                <Setter Property="Foreground" Value="#FFFFFF"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="TextBox">
      <Setter Property="Background" Value="#2D243C"/>
      <Setter Property="Foreground" Value="#E8E2F5"/>
      <Setter Property="BorderBrush" Value="#3A2D4C"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="6,4"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6">
              <ScrollViewer x:Name="PART_ContentHost" Margin="2"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsFocused" Value="True">
                <Setter Property="BorderBrush" Value="#63B3ED"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ComboBox">
      <Setter Property="Background" Value="#2D243C"/>
      <Setter Property="Foreground" Value="#E8E2F5"/>
      <Setter Property="BorderBrush" Value="#3A2D4C"/>
      <Setter Property="Padding" Value="6,4"/>
      <Setter Property="FontSize" Value="12"/>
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
              <ContentPresenter x:Name="ContentSite" IsHitTestVisible="False" Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}" Margin="8,0,24,0" VerticalAlignment="Center" HorizontalAlignment="Left"/>
              <TextBlock Text="&#xE70D;" FontFamily="Segoe MDL2 Assets" FontSize="10" Foreground="#AA9CC4" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,8,0" IsHitTestVisible="False"/>
              <Popup x:Name="PART_Popup" AllowsTransparency="True" Placement="Bottom" IsOpen="{TemplateBinding IsDropDownOpen}" PopupAnimation="Slide">
                <Border Background="#2D243C" BorderBrush="#3A2D4C" BorderThickness="1" CornerRadius="6" Margin="0,2,0,0" MinWidth="{TemplateBinding ActualWidth}">
                  <ScrollViewer MaxHeight="200">
                    <ItemsPresenter/>
                  </ScrollViewer>
                </Border>
              </Popup>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsFocused" Value="True">
                <Setter TargetName="bd" Property="BorderBrush" Value="#63B3ED"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ComboBoxItem">
      <Setter Property="Foreground" Value="#E8E2F5"/>
      <Setter Property="Padding" Value="8,4"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBoxItem">
            <Border x:Name="bd" Background="Transparent" Padding="{TemplateBinding Padding}">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="#3A2D4C"/>
              </Trigger>
              <Trigger Property="IsSelected" Value="True">
                <Setter TargetName="bd" Property="Background" Value="#63B3ED"/>
                <Setter Property="Foreground" Value="#14101C"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="#E8E2F5"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <StackPanel Orientation="Horizontal">
              <Border x:Name="box" Width="16" Height="16" Background="#2D243C" BorderBrush="#3A2D4C" BorderThickness="1" CornerRadius="3" Margin="0,0,6,0">
                <TextBlock x:Name="check" Text="&#xE73E;" FontFamily="Segoe MDL2 Assets" FontSize="10" Foreground="#14101C" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Collapsed"/>
              </Border>
              <ContentPresenter VerticalAlignment="Center"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="box" Property="Background" Value="#63B3ED"/>
                <Setter TargetName="box" Property="BorderBrush" Value="#63B3ED"/>
                <Setter TargetName="check" Property="Visibility" Value="Visible"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ListBox">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Foreground" Value="#E8E2F5"/>
      <Setter Property="ScrollViewer.HorizontalScrollBarVisibility" Value="Disabled"/>
    </Style>

    <Style TargetType="ListBoxItem">
      <Setter Property="Padding" Value="8,4"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ListBoxItem">
            <Border x:Name="bd" Background="Transparent" CornerRadius="4" Padding="{TemplateBinding Padding}">
              <ContentPresenter x:Name="cp"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="#3A2D4C"/>
              </Trigger>
              <Trigger Property="IsSelected" Value="True">
                <Setter TargetName="bd" Property="Background" Value="#63B3ED"/>
                <Setter TargetName="cp" Property="TextElement.Foreground" Value="#14101C"/>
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
                        <Border Background="#4A3A5C" CornerRadius="4" Margin="2,0,2,0"/>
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
        x:Name="win" Title="Bezel &amp; Crop Manager" Width="1120" Height="830"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        ResizeMode="CanMinimize" WindowStartupLocation="CenterScreen"
        FontFamily="Segoe UI Variable Text, Segoe UI" UseLayoutRounding="True">
  <Window.Resources>
__STYLES__
  </Window.Resources>

  <Grid>
    <Border CornerRadius="16" Background="#14101C" BorderBrush="#2D243C" BorderThickness="1">
      <Grid>
        <Grid.RowDefinitions>
          <RowDefinition Height="46"/>
          <RowDefinition Height="*"/>
        </Grid.RowDefinitions>

        <!-- Title bar -->
        <Grid x:Name="titleBar" Grid.Row="0" Background="Transparent">
          <StackPanel Orientation="Horizontal" Margin="20,0,0,0" VerticalAlignment="Center">
            <Grid Width="18" Height="18" Margin="0,0,10,0">
              <Border x:Name="titleIconPlaceholder" CornerRadius="5">
                <Border.Background>
                  <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                    <GradientStop Color="#63B3ED" Offset="0"/>
                    <GradientStop Color="#48DB9B" Offset="1"/>
                  </LinearGradientBrush>
                </Border.Background>
              </Border>
              <Image x:Name="titleIconImage" Stretch="Uniform" Visibility="Collapsed"/>
            </Grid>
            <TextBlock x:Name="lTitleBar" FontSize="12" FontWeight="SemiBold" Foreground="#AA9CC4" VerticalAlignment="Center"/>
          </StackPanel>
          <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,10,0">
            <Button x:Name="btnLang" Style="{StaticResource BtnGhost}" Width="46" Height="28" FontSize="11.5" FontWeight="SemiBold" Margin="0,0,8,0"/>
            <Button x:Name="btnMin" Style="{StaticResource BtnGhost}" Width="38" Height="28" FontFamily="Segoe MDL2 Assets" FontSize="10" Content="&#xE921;"/>
            <Button x:Name="btnX" Style="{StaticResource BtnGhostClose}" Width="38" Height="28" FontFamily="Segoe MDL2 Assets" FontSize="10" Content="&#xE8BB;"/>
          </StackPanel>
        </Grid>

        <!-- Content -->
        <Grid Grid.Row="1" Margin="20,0,20,20">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="1*"/>
            <ColumnDefinition Width="20"/>
            <ColumnDefinition Width="1.2*"/>
          </Grid.ColumnDefinitions>

          <!-- Header -->
          <StackPanel Grid.Row="0" Grid.Column="0" Grid.ColumnSpan="3" Margin="0,0,0,16">
            <TextBlock x:Name="lAppTitle" FontSize="28" FontWeight="Bold" Foreground="#63B3ED"/>
            <TextBlock x:Name="lAppSub" FontSize="13" Foreground="#AA9CC4" Margin="0,4,0,0" TextWrapping="Wrap"/>
          </StackPanel>

          <!-- Left column (List) -->
          <Border Grid.Row="1" Grid.Column="0" Background="#211A2C" BorderBrush="#2D243C" BorderThickness="1" CornerRadius="12" Padding="16">
            <Grid>
              <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
              </Grid.RowDefinitions>

              <StackPanel Grid.Row="0" Margin="0,0,0,12">
                <TextBlock x:Name="lListTitle" FontSize="14" FontWeight="Bold" Foreground="#63B3ED" Margin="0,0,0,4"/>
                <TextBlock x:Name="lListHint" FontSize="11" Foreground="#F1A630" TextWrapping="Wrap"/>
              </StackPanel>

              <Border Grid.Row="1" Background="#2D243C" CornerRadius="8" Padding="4" Margin="0,0,0,12">
                <ListBox x:Name="listBezels" SelectionMode="Extended" ScrollViewer.VerticalScrollBarVisibility="Auto"/>
              </Border>

              <StackPanel Grid.Row="2">
                <UniformGrid Columns="2">
                  <Button x:Name="btnApply" Style="{StaticResource BtnPrimary}" Background="#14B8A6" Height="40" Margin="0,0,6,0" FontSize="12" FontWeight="Bold"/>
                  <Button x:Name="btnRestoreBase" Style="{StaticResource BtnPrimary}" Background="#C9758F" Height="40" FontSize="12" FontWeight="Bold"/>
                </UniformGrid>
                <Border Height="1" Background="#3A2D4C" Margin="0,14,0,14"/>
                <UniformGrid Columns="2">
                  <Button x:Name="btnReload" Style="{StaticResource BtnPrimary}" Background="#63B3ED" Height="30" Margin="0,0,6,6" FontSize="11" FontWeight="Bold"/>
                  <Button x:Name="btnImport" Style="{StaticResource BtnPrimary}" Background="#48DB9B" Height="30" Margin="0,0,0,6" FontSize="11" FontWeight="Bold"/>
                  <Button x:Name="btnEnableSel" Style="{StaticResource BtnPrimary}" Background="#145A32" Foreground="#FFFFFF" Height="30" Margin="0,0,6,6" FontSize="11" FontWeight="Bold"/>
                  <Button x:Name="btnDisableSel" Style="{StaticResource BtnPrimary}" Background="#8F3D07" Foreground="#FFFFFF" Height="30" Margin="0,0,0,6" FontSize="11" FontWeight="Bold"/>
                  <Button x:Name="btnCheckPng" Style="{StaticResource BtnPrimary}" Background="#F1A630" Height="30" Margin="0,0,6,0" FontSize="11" FontWeight="Bold"/>
                  <Button x:Name="btnDeleteSel" Style="{StaticResource BtnPrimary}" Background="#8B1E1E" Foreground="#FFFFFF" Height="30" FontSize="11" FontWeight="Bold"/>
                </UniformGrid>
              </StackPanel>
            </Grid>
          </Border>

          <!-- Right column (Editor) -->
          <Border Grid.Row="1" Grid.Column="2" Background="#211A2C" BorderBrush="#2D243C" BorderThickness="1" CornerRadius="12" Padding="20">
            <Grid>
              <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
              </Grid.RowDefinitions>

              <StackPanel Grid.Row="0" Margin="0,0,0,16">
                <UniformGrid Columns="2" Margin="0,0,0,14">
                  <Button x:Name="btnModeBezel" Style="{StaticResource BtnPrimary}" Background="#63B3ED" Height="30" Margin="0,0,3,0" FontSize="12" FontWeight="Bold"/>
                  <Button x:Name="btnModeCrop" Style="{StaticResource BtnPrimary}" Background="#2D243C" Foreground="#AA9CC4" Height="30" Margin="3,0,0,0" FontSize="12" FontWeight="Bold"/>
                </UniformGrid>
                <TextBlock x:Name="lEditorTitle" FontSize="14" FontWeight="Bold" Foreground="#63B3ED"/>
              </StackPanel>

              <StackPanel Grid.Row="1">
                <Grid Margin="0,0,0,10">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="110"/>
                    <ColumnDefinition Width="*"/>
                  </Grid.ColumnDefinitions>
                  <TextBlock x:Name="lName" Grid.Column="0" FontSize="12" FontWeight="SemiBold" Foreground="#E8E2F5" VerticalAlignment="Center"/>
                  <TextBox x:Name="tbName" Grid.Column="1"/>
                </Grid>

                <Grid x:Name="rowPng" Margin="0,0,0,10">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="110"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="80"/>
                  </Grid.ColumnDefinitions>
                  <TextBlock x:Name="lPng" Grid.Column="0" FontSize="12" FontWeight="SemiBold" Foreground="#E8E2F5" VerticalAlignment="Center"/>
                  <TextBox x:Name="tbPng" Grid.Column="1" Margin="0,0,6,0"/>
                  <Button x:Name="btnBrowse" Grid.Column="2" Style="{StaticResource BtnPrimary}" Background="#63B3ED" Height="26" FontSize="11" FontWeight="Bold"/>
                </Grid>

                <StackPanel Orientation="Horizontal" Margin="110,0,0,10">
                  <CheckBox x:Name="chkCopy" Margin="0,0,20,0"/>
                  <CheckBox x:Name="chkEnabled" IsChecked="True"/>
                </StackPanel>

                <Grid x:Name="rowGroup" Margin="0,0,0,10">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="110"/>
                    <ColumnDefinition Width="*"/>
                  </Grid.ColumnDefinitions>
                  <TextBlock x:Name="lGroup" Grid.Column="0" FontSize="12" FontWeight="SemiBold" Foreground="#E8E2F5" VerticalAlignment="Center"/>
                  <ComboBox x:Name="cbGroup" Grid.Column="1"/>
                </Grid>

                <Grid Margin="0,0,0,16">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="110"/>
                    <ColumnDefinition Width="*"/>
                  </Grid.ColumnDefinitions>
                  <TextBlock x:Name="lPreset" Grid.Column="0" FontSize="12" FontWeight="SemiBold" Foreground="#E8E2F5" VerticalAlignment="Center"/>
                  <ComboBox x:Name="cbPreset" Grid.Column="1"/>
                </Grid>

                <UniformGrid Columns="4" Margin="110,0,0,16">
                  <StackPanel Margin="0,0,8,0">
                    <TextBlock x:Name="lX" FontSize="11" Foreground="#AA9CC4" Margin="0,0,0,4"/>
                    <TextBox x:Name="tbX" TextAlignment="Center"/>
                  </StackPanel>
                  <StackPanel Margin="0,0,8,0">
                    <TextBlock x:Name="lY" FontSize="11" Foreground="#AA9CC4" Margin="0,0,0,4"/>
                    <TextBox x:Name="tbY" TextAlignment="Center"/>
                  </StackPanel>
                  <StackPanel Margin="0,0,8,0">
                    <TextBlock x:Name="lW" FontSize="11" Foreground="#AA9CC4" Margin="0,0,0,4"/>
                    <TextBox x:Name="tbW" TextAlignment="Center"/>
                  </StackPanel>
                  <StackPanel>
                    <TextBlock x:Name="lH" FontSize="11" Foreground="#AA9CC4" Margin="0,0,0,4"/>
                    <TextBox x:Name="tbH" TextAlignment="Center"/>
                  </StackPanel>
                </UniformGrid>

                <UniformGrid Columns="3" Margin="110,0,0,0">
                  <Button x:Name="btnAdd" Style="{StaticResource BtnPrimary}" Background="#48DB9B" Height="34" Margin="0,0,6,0" FontSize="12" FontWeight="Bold"/>
                  <Button x:Name="btnUpdate" Style="{StaticResource BtnPrimary}" Background="#63B3ED" Height="34" Margin="3,0,3,0" FontSize="12" FontWeight="Bold"/>
                  <Button x:Name="btnClear" Style="{StaticResource BtnPrimary}" Background="#F1A630" Height="34" Margin="6,0,0,0" FontSize="12" FontWeight="Bold"/>
                </UniformGrid>
              </StackPanel>

              <Border Grid.Row="2" Background="#2D243C" CornerRadius="6" Padding="10,6" Margin="0,16,0,0">
                <TextBlock x:Name="lStatus" FontSize="11" Foreground="#AA9CC4" TextWrapping="Wrap" Height="40"/>
              </Border>
            </Grid>
          </Border>
        </Grid>
      </Grid>
    </Border>
  </Grid>
</Window>
'@

$xaml = $xamlMain.Replace('__STYLES__', $stylesXaml)
try {
    $window = [System.Windows.Markup.XamlReader]::Parse($xaml)
} catch {
    [System.Windows.MessageBox]::Show("XAML error:`r`n" + $_.Exception.Message, "Error", 'OK', 'Error') | Out-Null
    exit 1
}

# Never taller than the screen work area
try {
    $wa = [System.Windows.SystemParameters]::WorkArea
    if ($window.Height -gt ($wa.Height - 16)) { $window.Height = [math]::Max(640, $wa.Height - 16) }
} catch { }

# Find all controls
$titleBar       = $window.FindName('titleBar')
$btnLang        = $window.FindName('btnLang')
$btnMin         = $window.FindName('btnMin')
$btnX           = $window.FindName('btnX')
$lTitleBar      = $window.FindName('lTitleBar')
$lAppTitle      = $window.FindName('lAppTitle')
$lAppSub        = $window.FindName('lAppSub')
$lListTitle     = $window.FindName('lListTitle')
$lListHint      = $window.FindName('lListHint')
$listBezels     = $window.FindName('listBezels')
$btnReload      = $window.FindName('btnReload')
$btnImport      = $window.FindName('btnImport')
$btnEnableSel   = $window.FindName('btnEnableSel')
$btnDisableSel  = $window.FindName('btnDisableSel')
$btnCheckPng    = $window.FindName('btnCheckPng')
$btnDeleteSel   = $window.FindName('btnDeleteSel')
$lEditorTitle   = $window.FindName('lEditorTitle')
$lName          = $window.FindName('lName')
$tbName         = $window.FindName('tbName')
$lPng           = $window.FindName('lPng')
$tbPng          = $window.FindName('tbPng')
$btnBrowse      = $window.FindName('btnBrowse')
$chkCopy        = $window.FindName('chkCopy')
$chkEnabled     = $window.FindName('chkEnabled')
$lGroup         = $window.FindName('lGroup')
$cbGroup        = $window.FindName('cbGroup')
$lPreset        = $window.FindName('lPreset')
$cbPreset       = $window.FindName('cbPreset')
$lX             = $window.FindName('lX')
$tbX            = $window.FindName('tbX')
$lY             = $window.FindName('lY')
$tbY            = $window.FindName('tbY')
$lW             = $window.FindName('lW')
$tbW            = $window.FindName('tbW')
$lH             = $window.FindName('lH')
$tbH            = $window.FindName('tbH')
$btnAdd         = $window.FindName('btnAdd')
$btnUpdate      = $window.FindName('btnUpdate')
$btnClear       = $window.FindName('btnClear')
$btnRestoreBase = $window.FindName('btnRestoreBase')
$btnApply       = $window.FindName('btnApply')
$lStatus        = $window.FindName('lStatus')
$btnModeBezel   = $window.FindName('btnModeBezel')
$btnModeCrop    = $window.FindName('btnModeCrop')
$rowPng         = $window.FindName('rowPng')
$rowGroup       = $window.FindName('rowGroup')
$titleIconPlaceholder = $window.FindName('titleIconPlaceholder')
$titleIconImage       = $window.FindName('titleIconImage')

# ============================================================
#  STATUS BAR (with re-translation support)
# ============================================================
$script:LastStatusKey = $null
$script:LastStatusExtra = ''
$script:LastStatusBrush = $script:BrushMuted

function Set-Status([string]$txt, $brush = $script:BrushMuted) {
    $script:LastStatusKey = $null
    $script:LastStatusExtra = ''
    $script:LastStatusBrush = $brush
    $lStatus.Text = $txt
    $lStatus.Foreground = $brush
}

function Set-StatusKey([string]$key, $brush = $script:BrushMuted) {
    $script:LastStatusKey = $key
    $script:LastStatusExtra = ''
    $script:LastStatusBrush = $brush
    $lStatus.Text = (TM $key)
    $lStatus.Foreground = $brush
}

function Set-StatusKeyEx([string]$key, [string]$extra, $brush = $script:BrushMuted) {
    $script:LastStatusKey = $key
    $script:LastStatusExtra = $extra
    $script:LastStatusBrush = $brush
    $lStatus.Text = (TM $key) + $extra
    $lStatus.Foreground = $brush
}

function Refresh-Status {
    if ([string]::IsNullOrWhiteSpace($script:LastStatusKey)) { return }
    $lStatus.Text = (TM $script:LastStatusKey) + $script:LastStatusExtra
    $lStatus.Foreground = $script:LastStatusBrush
}

# ============================================================
#  UI HELPERS
# ============================================================
function Get-PngDisplayName([string]$png) {
    if([string]::IsNullOrWhiteSpace($png)){ return '' }
    try { return [IO.Path]::GetFileName($png.Trim()) } catch { return $png }
}

function Fill-Groups {
    $cbGroup.Items.Clear()
    foreach($g in $script:Groups) { [void]$cbGroup.Items.Add((Get-GroupDisplayName $g)) }
    if($cbGroup.Items.Count -gt 0){ $cbGroup.SelectedIndex = 0 }
}

function Fill-Presets {
    $cbPreset.Items.Clear()
    if($script:Mode -eq 'crop') {
        [void]$cbPreset.Items.Add((T 'PresetCustom'))
        foreach($p in $script:CropPresets) { [void]$cbPreset.Items.Add($p.N + ' - ' + $p.W + 'x' + $p.H) }
        $cbPreset.SelectedIndex = 0
        return
    }
    $idx = $cbGroup.SelectedIndex
    if($idx -lt 0){ $idx = 0 }
    $g = $script:Groups[$idx]
    if($g.Key -ne 'PERSONAL'){
        [void]$cbPreset.Items.Add((TM 'PresetGroup'))
        [void]$cbPreset.Items.Add((TM 'PresetCustom'))
    } else {
        [void]$cbPreset.Items.Add((TM 'PresetCustom'))
    }
    $cbPreset.SelectedIndex = 0
}

function Apply-GroupPreset {
    if($script:Mode -eq 'crop') {
        $pi = $cbPreset.SelectedIndex
        if($pi -gt 0 -and $pi -le $script:CropPresets.Count) {
            $cp = $script:CropPresets[$pi - 1]
            $tbX.Text = ''; $tbY.Text = ''; $tbW.Text = [string]$cp.W; $tbH.Text = [string]$cp.H
        }
        return
    }
    $idx = $cbGroup.SelectedIndex
    if($idx -lt 0){ return }
    $g = $script:Groups[$idx]
    if($g.Key -ne 'PERSONAL' -and $cbPreset.SelectedIndex -eq 0){
        $tbX.Text=$g.X; $tbY.Text=$g.Y; $tbW.Text=$g.W; $tbH.Text=$g.H
    }
}

function Get-GroupKey { if($cbGroup.SelectedIndex -ge 0){ $script:Groups[$cbGroup.SelectedIndex].Key } else { 'PERSONAL' } }
function Group-Index([string]$key){ for($i=0;$i -lt $script:Groups.Count;$i++){ if($script:Groups[$i].Key -eq $key){ return $i } } ; 0 }

function Test-PngExists([string]$png){
    if([string]::IsNullOrWhiteSpace($png)){ return $false }
    $name=[IO.Path]::GetFileName(($png.Trim()))
    if([string]::IsNullOrWhiteSpace($name)){ return $false }
    $dirs=@($script:BezelsDir)
    foreach($dir in @($dirs | Select-Object -Unique)){
        if(-not (Test-Path -LiteralPath $dir)){ continue }
        $p1=Join-Path $dir $name
        if(Test-Path -LiteralPath $p1){ return $true }
        if($name -notmatch '\.(png|PNG)$'){
            $p2=Join-Path $dir ($name + '.png')
            if(Test-Path -LiteralPath $p2){ return $true }
        }
    }
    return $false
}

function Make-CropListText($c){
    $nm = if($c.PSObject.Properties['name']){ [string]$c.name } else { '' }
    if([string]::IsNullOrWhiteSpace($nm)){ $nm = (T 'NoName') }
    $nm = $nm -replace [char]0xFE0F,''
    $nm = $nm.Replace([string][char]0x2317,'#')
    $cid = Get-ItemId $c
    if([string]::IsNullOrWhiteSpace($cid)){ $cid = '?' }
    $state = if($c.enabled -eq $false){ (T 'StateDisabled') } else { (T 'StateEnabled') }
    $geo = [string]$c.w + 'x' + [string]$c.h
    if("$($c.x)" -ne '' -and "$($c.y)" -ne ''){ $geo += ' @ ' + $c.x + ',' + $c.y } else { $geo += ' (' + (T 'CropCentered') + ')' }
    return ($state + ' [' + $cid + '] ' + $nm + ' ' + $geo)
}

function Make-ListText($b){
    if($script:Mode -eq 'crop'){ return (Make-CropListText $b) }
    $nm = if($b.PSObject.Properties['name']){ [string]$b.name } else { '' }
    if([string]::IsNullOrWhiteSpace($nm)){ $nm = (TM 'NoName') }
    $nm = $nm -replace [char]0xFE0F,''
    $nm = $nm.Replace([string][char]0x2317,'#')

    $bid = if($b.PSObject.Properties['bid']){ [string]$b.bid } else { '' }
    if([string]::IsNullOrWhiteSpace($bid)){ $bid = '?' }

    $state = if($b.enabled -eq $false){ (TM 'StateDisabled') } else { (TM 'StateEnabled') }
    $png = if($b.PSObject.Properties['png']){ [string]$b.png } else { '' }
    if([string]::IsNullOrWhiteSpace($png)){ $png = (TM 'NoPng') }
    return ($state + ' [' + $bid + '] ' + $nm + ' ' + $png)
}

function Refresh-List {
    $listBezels.Items.Clear()
    $data = Load-Data
    foreach($b in @($data.($script:ItemsKey))){
        $item = New-Object System.Windows.Controls.ListBoxItem
        $item.Content = (Make-ListText $b)
        if($b.enabled -eq $false){
            $item.Foreground = $script:BrushItemOff
        } else {
            $item.Foreground = $script:BrushItemOn
            $item.FontWeight = "Bold"
        }
        [void]$listBezels.Items.Add($item)
    }
}

function Clear-Form {
    $script:CurrentEditBid = $null
    $tbName.Text=''; $tbPng.Text=''; $tbX.Text=''; $tbY.Text=''; $tbW.Text=''; $tbH.Text=''
    $cbGroup.SelectedIndex=0
    $chkEnabled.IsChecked=$true
    Fill-Presets
    $listBezels.UnselectAll()
}

# Shows or hides the controls that only exist in one mode and highlights the active mode button
function Update-ModeUi {
    $isCrop = ($script:Mode -eq 'crop')
    $vis = if($isCrop){ [System.Windows.Visibility]::Collapsed } else { [System.Windows.Visibility]::Visible }
    $rowPng.Visibility = $vis
    $rowGroup.Visibility = $vis
    $chkCopy.Visibility = $vis
    $on  = New-Brush '#63B3ED'; $onText  = New-Brush '#14101C'
    $off = New-Brush '#2D243C'; $offText = New-Brush '#AA9CC4'
    $btnModeBezel.Background = $(if($isCrop){ $off } else { $on })
    $btnModeBezel.Foreground = $(if($isCrop){ $offText } else { $onText })
    $btnModeCrop.Background  = $(if($isCrop){ $on } else { $off })
    $btnModeCrop.Foreground  = $(if($isCrop){ $onText } else { $offText })
}

# ============================================================
#  APPLY LANGUAGE (re-translates all UI elements)
# ============================================================
function Apply-Lang {
    Update-ModeUi
    $window.Title = T 'TitleBC'
    $lTitleBar.Text = T 'TitleBC'
    $btnLang.Content = $script:CurrentLang.ToUpper()
    $lAppTitle.Text = T 'AppTitleBC'
    $lAppSub.Text = TM 'HeaderSub'
    $btnModeBezel.Content = T 'ModeBezel'
    $btnModeCrop.Content = T 'ModeCrop'

    $lListTitle.Text = TM 'List'
    $lListHint.Text = TM 'ListHint'
    $lEditorTitle.Text = TM 'Editor'
    $lName.Text = T 'Name'
    $lPng.Text = T 'Png'
    $btnBrowse.Content = T 'Browse'
    $chkCopy.Content = T 'Copy'
    $chkEnabled.Content = TM 'EnableBezel'
    $lGroup.Text = T 'Group'
    $lPreset.Text = TM 'Preset'
    $lX.Text = TM 'X'
    $lY.Text = TM 'Y'
    $lW.Text = T 'W'
    $lH.Text = T 'H'

    $btnAdd.Content = T 'Add'
    $btnUpdate.Content = T 'Update'
    $btnClear.Content = T 'Clear'
    $btnRestoreBase.Content = TM 'RestoreBase'
    $btnApply.Content = T 'Apply'

    $btnReload.Content = T 'Reload'
    $btnImport.Content = TM 'Import'
    $btnEnableSel.Content = T 'EnableSelected'
    $btnDisableSel.Content = T 'DisableSelected'
    $btnCheckPng.Content = TM 'CheckPngs'
    $btnDeleteSel.Content = T 'DeleteSelected'

    # Rebuild dynamic content (groups, presets, list items)
    $prevGroupIndex = $cbGroup.SelectedIndex
    Fill-Groups
    if ($prevGroupIndex -ge 0 -and $prevGroupIndex -lt $cbGroup.Items.Count) {
        $cbGroup.SelectedIndex = $prevGroupIndex
    }
    Fill-Presets
    Refresh-List

    # Re-translate status (preserve the user's last message in new language)
    if ($script:LastStatusKey) {
        Refresh-Status
    } elseif ([string]::IsNullOrWhiteSpace($lStatus.Text)) {
        Set-StatusKey 'StatusReady' $script:BrushMuted
    }
}

# ============================================================
#  FORM -> BEZEL
# ============================================================
function Read-FormBezel {
    $name = $tbName.Text.Trim()
    if([string]::IsNullOrWhiteSpace($name)){ throw (TM 'MsgName') }
    if($name -match '["\t\r\n]'){ throw (TM 'MsgNameInvalid') }
    $pngPath = $tbPng.Text.Trim()
    $pngExists = $false
    $pngInBezels = $false
    $pngFromExternalPath = $false
    $x=0;$y=0;$w=0;$h=0
    if(-not [int]::TryParse($tbX.Text.Trim(),[ref]$x)){ throw (TM 'MsgNums') }
    if(-not [int]::TryParse($tbY.Text.Trim(),[ref]$y)){ throw (TM 'MsgNums') }
    if(-not [int]::TryParse($tbW.Text.Trim(),[ref]$w)){ throw (TM 'MsgNums') }
    if(-not [int]::TryParse($tbH.Text.Trim(),[ref]$h)){ throw (TM 'MsgNums') }

    $copyResult = $null; $pngFile=''
    if(-not [string]::IsNullOrWhiteSpace($pngPath) -and (Test-Path -LiteralPath $pngPath)){
        $pngFromExternalPath = $true
        if($chkCopy.IsChecked){
            $copyResult = Copy-PngToBezels $pngPath
            $pngFile = $copyResult.FileName
            $pngExists = $true
            $pngInBezels = $true
        } else {
            $pngFile = [IO.Path]::GetFileName((Resolve-Path -LiteralPath $pngPath).Path)
            $pngExists = $true
        }
    } else {
        $pngFile = Get-PngDisplayName $pngPath
        $pngInBezels = Test-PngExists $pngFile
        $pngExists = $pngInBezels
    }
    @{ name=$name; png=$pngFile; group=(Get-GroupKey); x=$x; y=$y; w=$w; h=$h; copyResult=$copyResult; pngExists=$pngExists; pngInBezels=$pngInBezels; pngFromExternalPath=$pngFromExternalPath }
}

function Read-FormCrop {
    $name = $tbName.Text.Trim()
    if([string]::IsNullOrWhiteSpace($name)){ throw (T 'MsgName') }
    if($name -match '["\t\r\n]'){ throw (T 'MsgNameInvalid') }
    $err = Test-CropGeometry $tbW.Text $tbH.Text $tbX.Text $tbY.Text
    if($err){ throw $err }
    $x = $null; $y = $null
    if(-not [string]::IsNullOrWhiteSpace($tbX.Text)){ $x = [int]$tbX.Text.Trim(); $y = [int]$tbY.Text.Trim() }
    @{ name=$name; x=$x; y=$y; w=[int]$tbW.Text.Trim(); h=[int]$tbH.Text.Trim() }
}

function Read-Form { if($script:Mode -eq 'crop'){ Read-FormCrop } else { Read-FormBezel } }

function Build-StatusExtra($copyResult, $pngExists, $pngFile){
    $msg = ''
    if($copyResult -and $copyResult.Copied){
        $msg += "`r`n" + (TM 'MsgCopied') + ' ' + $copyResult.FullPath
    }
    if(-not $pngExists -and -not [string]::IsNullOrWhiteSpace($pngFile)){
        $msg += "`r`n" + (TM 'MsgPngMissing') + $pngFile
    }
    return $msg
}

# ============================================================
#  EVENTS
# ============================================================
$cbGroup.Add_SelectionChanged({ Fill-Presets; Apply-GroupPreset })
$cbPreset.Add_SelectionChanged({ Apply-GroupPreset })

$btnBrowse.Add_Click({
    $ofd = New-Object Microsoft.Win32.OpenFileDialog
    $ofd.Filter = (TM 'OpenFilter')
    if($ofd.ShowDialog() -eq $true) { $tbPng.Text = $ofd.FileName }
})

$listBezels.Add_SelectionChanged({
    if($listBezels.SelectedIndex -lt 0){ return }
    $data=Load-Data
    $all=@($data.($script:ItemsKey))
    if($listBezels.SelectedIndex -ge $all.Count){ return }
    $b=$all[$listBezels.SelectedIndex]
    $script:CurrentEditBid=(Get-ItemId $b)
    $tbName.Text=[string]$b.name
    $tbX.Text=[string]$b.x
    $tbY.Text=[string]$b.y
    $tbW.Text=[string]$b.w
    $tbH.Text=[string]$b.h
    $chkEnabled.IsChecked=($b.enabled -ne $false)
    if($script:Mode -eq 'crop'){
        Fill-Presets
        return
    }
    $tbPng.Text=[string]$b.png
    $cbGroup.SelectedIndex=(Group-Index $(if([string]::IsNullOrWhiteSpace($b.group)){'PERSONAL'}else{$b.group}))
    Fill-Presets
})

$btnAdd.Add_Click({
    try {
        $f=Read-Form
        $data=Load-Data
        $id=Get-NextBid
        if($script:Mode -eq 'crop'){
            $entry=[pscustomobject]@{ cid=$id; name=$f.name; group='PERSONAL'; x=$f.x; y=$f.y; w=$f.w; h=$f.h; enabled=$true }
            $extra=''
        } else {
            $entry=[pscustomobject]@{ bid=$id; name=$f.name; png=$f.png; group=$f.group; x=$f.x; y=$f.y; w=$f.w; h=$f.h; enabled=$true }
            $extra=(Build-StatusExtra $f.copyResult $f.pngExists $f.png)
        }
        $data.($script:ItemsKey)=@(@($data.($script:ItemsKey))+$entry)
        Save-Data $data
        Refresh-List
        Clear-Form
        Set-StatusKeyEx 'MsgAdded' $extra $script:BrushSuccess
    } catch {
        Set-Status $_.Exception.Message $script:BrushError
    }
})

$btnUpdate.Add_Click({
    try {
        if([string]::IsNullOrWhiteSpace($script:CurrentEditBid)){ throw (T 'MsgSelect') }
        $f=Read-Form
        $data=Load-Data
        $found=$false
        foreach($b in @($data.($script:ItemsKey))){
            if((Get-ItemId $b) -eq $script:CurrentEditBid){
                if($script:Mode -eq 'crop'){
                    Set-ItemProp $b 'name' $f.name
                    Set-ItemProp $b 'group' 'PERSONAL'
                    Set-ItemProp $b 'x' $f.x; Set-ItemProp $b 'y' $f.y; Set-ItemProp $b 'w' $f.w; Set-ItemProp $b 'h' $f.h
                    Set-ItemProp $b 'enabled' $chkEnabled.IsChecked
                } else {
                    $b.name=$f.name; $b.png=$f.png; $b.group=$f.group; $b.x=$f.x; $b.y=$f.y; $b.w=$f.w; $b.h=$f.h; $b.enabled=$chkEnabled.IsChecked
                }
                $found=$true; break
            }
        }
        if(-not $found){ throw (T 'MsgSelect') }
        Save-Data $data
        Refresh-List
        $extra = if($script:Mode -eq 'crop'){ '' } else { (Build-StatusExtra $f.copyResult $f.pngExists $f.png) }
        Set-StatusKeyEx 'MsgUpdated' $extra $script:BrushSuccess
    } catch {
        Set-Status $_.Exception.Message $script:BrushError
    }
})

$btnClear.Add_Click({ Clear-Form; Set-StatusKey 'StatusReady' $script:BrushMuted })

$btnReload.Add_Click({ Refresh-List; Set-StatusKey 'MsgLoad' $script:BrushSuccess })

$btnImport.Add_Click({
    $ofdImport = New-Object Microsoft.Win32.OpenFileDialog
    $ofdImport.Filter = (T 'JsonFilter')
    if($ofdImport.ShowDialog() -ne $true){ return }
    try {
        $raw=Get-Content -LiteralPath $ofdImport.FileName -Raw -Encoding UTF8
        $obj=$raw | ConvertFrom-Json
        $key=$script:ItemsKey
        if($null -eq $obj.$key){ throw (TM 'MsgImportInvalid') }
        $data=Load-Data
        $next=(Get-HighestExistingBidNumber)+1
        foreach($b in @($obj.$key)){
            # quotes, tabs and line breaks would break the menu.conf line
            $nm = ([string]$b.name -replace '["\t\r\n]', ' ').Trim()
            if($script:Mode -eq 'crop'){
                $xv=$null; $yv=$null
                if("$($b.x)" -ne '' -and "$($b.y)" -ne ''){ $xv=[int]$b.x; $yv=[int]$b.y }
                $entry=[pscustomobject]@{
                    cid=($script:IdPrefix+$next); name=$nm; group='PERSONAL'
                    x=$xv; y=$yv; w=[int]$b.w; h=[int]$b.h; enabled=$false
                }
            } else {
                $grp = [string]$b.group
                if([string]::IsNullOrWhiteSpace($grp)){ $grp = 'PERSONAL' }
                $entry=[pscustomobject]@{
                    bid=($script:IdPrefix+$next); name=$nm; png=[string]$b.png; group=$grp
                    x=[int]$b.x; y=[int]$b.y; w=[int]$b.w; h=[int]$b.h; enabled=$false
                }
            }
            $data.($key)=@(@($data.($key))+$entry)
            $next++
        }
        Save-Data $data
        Refresh-List
        Set-StatusKey 'MsgImportDisabled' $script:BrushSuccess
    } catch {
        Set-Status $_.Exception.Message $script:BrushError
    }
})

$btnEnableSel.Add_Click({
    try {
        $sel=@($listBezels.SelectedItems | ForEach-Object { $listBezels.Items.IndexOf($_) })
        if($sel.Count -eq 0){ Set-StatusKey 'MsgSelectEnable' $script:BrushError; return }
        $data=Load-Data
        $items=@($data.($script:ItemsKey))
        foreach($i in $sel){ $items[$i].enabled=$true }
        Save-Data $data
        Refresh-List
        Set-StatusKey 'MsgEnabledMulti' $script:BrushSuccess
    } catch {
        Set-Status $_.Exception.Message $script:BrushError
    }
})

$btnDisableSel.Add_Click({
    try {
        $sel=@($listBezels.SelectedItems | ForEach-Object { $listBezels.Items.IndexOf($_) })
        if($sel.Count -eq 0){ Set-StatusKey 'MsgSelectDisable' $script:BrushError; return }
        $data=Load-Data
        $items=@($data.($script:ItemsKey))
        foreach($i in $sel){ $items[$i].enabled=$false }
        Save-Data $data
        Refresh-List
        Set-StatusKey 'MsgDisabledMulti' $script:BrushSuccess
    } catch {
        Set-Status $_.Exception.Message $script:BrushError
    }
})

$btnDeleteSel.Add_Click({
    try {
        $sel=@($listBezels.SelectedItems | ForEach-Object { $listBezels.Items.IndexOf($_) })
        if($sel.Count -eq 0){ Set-StatusKey 'MsgSelectDelete' $script:BrushError; return }
        $res=[System.Windows.MessageBox]::Show((TM 'MsgConfirmDeleteMulti'),(T 'MsgConfirmDeleteTitle'),[System.Windows.MessageBoxButton]::YesNo,[System.Windows.MessageBoxImage]::Warning)
        if($res -ne [System.Windows.MessageBoxResult]::Yes){ return }
        $data=Load-Data
        $items=@($data.($script:ItemsKey))
        $keep = New-Object System.Collections.ArrayList
        for($j=0; $j -lt $items.Count; $j++){
            if($sel -notcontains [int]$j){ [void]$keep.Add($items[$j]) }
        }
        $data.($script:ItemsKey) = @($keep)
        Save-Data $data
        Refresh-List
        Clear-Form
        Set-StatusKey 'MsgDeletedMulti' $script:BrushSuccess
    } catch {
        Set-Status $_.Exception.Message $script:BrushError
    }
})

# Bezel mode: checks that every PNG exists.  Crop mode: checks every crop against the 1920x1080 base.
$btnCheckPng.Add_Click({
    try {
        $data=Load-Data
        if($script:Mode -eq 'crop'){
            $bad=@()
            foreach($c in @($data.crops)){
                if($null -ne (Test-CropGeometry $c.w $c.h $c.x $c.y)){ $bad += (Get-ItemId $c) }
            }
            if($bad.Count -eq 0){
                Set-StatusKey 'MsgPngCheckOk' $script:BrushSuccess
            } else {
                Set-Status ((T 'MsgCropInvalid') + ($bad -join ', ')) $script:BrushError
            }
            return
        }
        $missing=@()
        foreach($b in @($data.bezels)){
            if(-not (Test-PngExists ([string]$b.png))){ $missing += [string]$b.png }
        }
        Refresh-List
        if($missing.Count -eq 0){
            Set-StatusKey 'MsgPngCheckOk' $script:BrushSuccess
        } else {
            Set-Status ((T 'MsgPngMissing') + (($missing | Select-Object -Unique) -join ', ')) $script:BrushError
        }
    } catch {
        Set-Status $_.Exception.Message $script:BrushError
    }
})

$btnRestoreBase.Add_Click({
    try {
        $res = [System.Windows.MessageBox]::Show((TM 'MsgConfirmRestoreBase'), (T 'RestoreTitle'), [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Warning, [System.Windows.MessageBoxResult]::No)
        if($res -ne [System.Windows.MessageBoxResult]::Yes){ return }
        if($script:Mode -eq 'crop'){ Clear-CustomCropsFromMenuConf } else { Clear-CustomBezelsFromMenuConf }
        [System.Windows.MessageBox]::Show((TM 'MsgRestoreBaseDone'),(T 'RestoreTitle'),[System.Windows.MessageBoxButton]::OK,[System.Windows.MessageBoxImage]::Information) | Out-Null
        Set-StatusKey 'MsgRestoreBaseDone' $script:BrushSuccess
    } catch {
        Set-Status $_.Exception.Message $script:BrushError
        [System.Windows.MessageBox]::Show($_.Exception.Message,(T 'RestoreTitle'),[System.Windows.MessageBoxButton]::OK,[System.Windows.MessageBoxImage]::Error) | Out-Null
    }
})

$btnApply.Add_Click({
    try {
        $data = Load-Data
        $items = @($data.($script:ItemsKey))
        if($script:Mode -eq 'crop'){ Apply-CropsMenuConf $items } else { Apply-MenuConf $items }
        $enabledCount = @($items | Where-Object { $_.enabled -ne $false }).Count
        if ($enabledCount -gt 0) {
            Set-StatusKey 'MsgApplied' $script:BrushSuccess
            [System.Windows.MessageBox]::Show((TM 'MsgApplied'), (T 'TitleBC'), [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information) | Out-Null
        } else {
            Set-StatusKey 'MsgNoBezels' $script:BrushSuccess
            [System.Windows.MessageBox]::Show((TM 'MsgNoBezels'), (T 'TitleBC'), [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information) | Out-Null
        }
    } catch {
        Set-Status $_.Exception.Message $script:BrushError
    }
})

# Mode switch: Bezel <-> Crop. Each mode keeps its own JSON file, list and menu.conf section.
function Switch-Mode([string]$m) {
    if($script:Mode -eq $m){ return }
    Set-Mode $m
    $script:CurrentEditBid = $null
    try {
        Apply-Lang
        Clear-Form
        Set-StatusKey 'StatusReady' $script:BrushMuted
    } catch {
        Set-Status $_.Exception.Message $script:BrushError
    }
}
$btnModeBezel.Add_Click({ Switch-Mode 'bezel' })
$btnModeCrop.Add_Click({ Switch-Mode 'crop' })

# Language cycling button
$btnLang.Add_Click({
    $avail = @(Get-AvailableLanguages)
    if ($avail.Count -eq 0) { return }
    $cur = Get-CurrentLanguage
    $idx = [array]::IndexOf($avail, $cur)
    $next = $avail[($idx + 1) % $avail.Count]
    if (-not (Set-CurrentLanguage -Lang $next)) {
        Set-Status (TM 'LanguageWriteFailed') $script:BrushError
        return
    }
    $script:CurrentLang = $next
    Load-LangDict $next
    Apply-Lang
})

$btnMin.Add_Click({ $window.WindowState = 'Minimized' })
$btnX.Add_Click({ $window.Close() })
$titleBar.Add_MouseLeftButtonDown({ try { $window.DragMove() } catch {} })

# ============================================================
#  STARTUP
# ============================================================
Ensure-Dirs
$script:CurrentLang = Get-CurrentLanguage
Load-LangDict $script:CurrentLang
try {
    Load-Data | Out-Null
} catch {
    [System.Windows.MessageBox]::Show("Startup error:`r`n" + $_.Exception.Message, "Error", 'OK', 'Error') | Out-Null
    exit 1
}

# Initial Apply-Lang call populates everything
Apply-Lang
Set-StatusKey 'StatusReady' $script:BrushMuted

# Load the app icon (title bar image + taskbar icon)
$script:AppIcon = Get-AppIcon
if ($script:AppIcon) {
    $window.Icon = $script:AppIcon
    $titleIconImage.Source = $script:AppIcon
    $titleIconImage.Visibility = [System.Windows.Visibility]::Visible
    $titleIconPlaceholder.Visibility = [System.Windows.Visibility]::Collapsed
}

try {
    try { Enable-MscTaskbarIcon -Window $window -IconCandidates @((Join-Path $script:RootDir 'data\icon\bezelmsc.ico')) -Name 'TachyCapture Bezel and Crop Manager' -ScriptPath $PSCommandPath } catch { }
    [void]$window.ShowDialog()
} catch {
    [System.Windows.MessageBox]::Show("Startup error:`r`n" + $_.Exception.Message + "`r`n`r`n" + $_.ScriptStackTrace, "Error", 'OK', 'Error') | Out-Null
    exit 1
}