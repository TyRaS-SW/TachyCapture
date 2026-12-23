# support_info.ps1 - For TachyCapture - By TyRaS-SW
# System part of the support report (scripts\support_report.lua). Prints plain text.
# It only READS information: nothing is changed and nothing is sent anywhere.
# First line "##IDENT|user|computer" is used by the caller to remove those names from the
# final report and is not part of it.
$ErrorActionPreference = "SilentlyContinue"

Write-Output ("##IDENT|{0}|{1}" -f $env:USERNAME, $env:COMPUTERNAME)

Write-Output "== SYSTEM =="
$os = Get-CimInstance Win32_OperatingSystem
if ($os) {
    Write-Output ("Windows       : {0} {1} ({2})" -f $os.Caption, $os.Version, $os.OSArchitecture)
}
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
if ($cpu) {
    Write-Output ("CPU           : {0} ({1} cores / {2} threads)" -f $cpu.Name.Trim(), $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors)
}
if ($os) {
    Write-Output ("RAM           : {0:N1} GB" -f ($os.TotalVisibleMemorySize / 1MB))
}
$plan = (& powercfg /getactivescheme) -join " "
if ($plan -match '\(([^)]+)\)') { Write-Output ("Power plan    : {0}" -f $Matches[1]) }
Write-Output ("PowerShell    : {0}" -f $PSVersionTable.PSVersion)

Write-Output ""
Write-Output "== GPU =="
Get-CimInstance Win32_VideoController | ForEach-Object {
    $date = ""
    if ($_.DriverDate) { $date = $_.DriverDate.ToString("yyyy-MM-dd") }
    Write-Output ("{0} | driver {1} ({2}) | {3}x{4} @ {5} Hz" -f $_.Name, $_.DriverVersion, $date,
        $_.CurrentHorizontalResolution, $_.CurrentVerticalResolution, $_.CurrentRefreshRate)
}

Write-Output ""
Write-Output "== DISPLAYS =="
Add-Type -AssemblyName System.Windows.Forms
$n = 0
foreach ($s in [System.Windows.Forms.Screen]::AllScreens) {
    $n++
    $primary = ""
    if ($s.Primary) { $primary = " (primary)" }
    Write-Output ("Display {0}      : {1}x{2}{3}" -f $n, $s.Bounds.Width, $s.Bounds.Height, $primary)
}
