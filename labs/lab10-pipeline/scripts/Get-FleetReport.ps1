#Requires -Version 7.0
<#
.SYNOPSIS
    Builds the fleet report: staff list + machine inventory + this machine, measured live.

.DESCRIPTION
    Reads input/staff.csv and input/inventory.csv, measures the machine the script runs on,
    cleans the staff list, joins every person to their machine on Hostname, and writes:
        output/fleet-clean.csv   one row per person (duplicates removed, flagged rows kept)
        output/fleet-report.html summary, one section per department, needs attention,
                                 machines with no owner, flagged rows, duplicates removed
    No row disappears without a trace: rows in = OK + flagged + duplicates removed.
    The script checks this and stops if the numbers do not add up.

.PARAMETER StaffPath
    Staff list. Default: ..\input\staff.csv relative to this script.

.PARAMETER InventoryPath
    Last night's machine reports. Default: ..\input\inventory.csv relative to this script.

.PARAMETER OutputDir
    Where both outputs go. Default: ..\output relative to this script.

.EXAMPLE
    & 'C:\repo\labs\lab10-pipeline\scripts\Get-FleetReport.ps1'
    Runs from any folder; all paths are built from $PSScriptRoot.
#>
[CmdletBinding()]
param(
    [string]$StaffPath     = (Join-Path $PSScriptRoot '..' 'input' 'staff.csv'),
    [string]$InventoryPath = (Join-Path $PSScriptRoot '..' 'input' 'inventory.csv'),
    [string]$OutputDir     = (Join-Path $PSScriptRoot '..' 'output')
)

$ErrorActionPreference = 'Stop'

# --- 0. Inputs exist? A clear message, not a stack trace -------------------------------
foreach ($p in $StaffPath, $InventoryPath) {
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) {
        Write-Host "Input file not found: $p" -ForegroundColor Red
        exit 1
    }
}
New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null

# --- 1. Live data from this machine, same columns as inventory.csv ---------------------
function Get-LiveMachine {
    if ($IsWindows) {
        $os        = Get-CimInstance -ClassName Win32_OperatingSystem
        $cs        = Get-CimInstance -ClassName Win32_ComputerSystem
        $disk      = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$($env:SystemDrive)'"
        $hostName  = $env:COMPUTERNAME
        $osText    = "$($os.Caption) $($os.Version)"
        $memBytes  = [double]$cs.TotalPhysicalMemory
        $freeBytes = [double]$disk.FreeSpace
        $user      = if ($cs.UserName) { $cs.UserName } else { [Environment]::UserName }
    }
    else {
        $hostName  = [Environment]::MachineName
        $osText    = [Environment]::OSVersion.VersionString
        if ($IsMacOS) { $memBytes = [double](sysctl -n hw.memsize) }
        else          { $memBytes = [double](((free -b | Select-String '^Mem:').Line -split '\s+')[1]) }
        $freeBytes = [double](Get-PSDrive -Name '/' -PSProvider FileSystem).Free
        $user      = [Environment]::UserName
    }
    # Numbers are stored as invariant-culture strings ("31.1"), exactly like the values
    # that come from inventory.csv. Left as [double], Export-Csv and ConvertTo-Html would
    # write them with the machine's regional decimal separator ("31,1" on a Russian locale).
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    [PSCustomObject]@{
        Hostname   = $hostName
        OS         = $osText.Trim()
        MemoryGB   = [math]::Round($memBytes / 1GB, 1).ToString('0.0', $inv)
        FreeDiskGB = [math]::Round($freeBytes / 1GB, 1).ToString('0.0', $inv)
        UptimeDays = [math]::Round((Get-Uptime).TotalDays, 1).ToString('0.0', $inv)
        LastUser   = $user
        ReportedAt = Get-Date -Format 'yyyy-MM-dd HH:mm'
    }
}

$live      = Get-LiveMachine
$rawRows   = @(Import-Csv -LiteralPath $StaffPath)
$inventory = @(Import-Csv -LiteralPath $InventoryPath)

if ($rawRows.Hostname -contains 'CHANGE-ME') {
    Write-Host "Warning: staff.csv still contains CHANGE-ME. Replace it with '$($live.Hostname)'." -ForegroundColor Yellow
}

# --- 3a. Normalise first: trim everything, e-mail in lower case -------------------------
$normalised = foreach ($r in $rawRows) {
    [PSCustomObject]@{
        EmployeeId = "$($r.EmployeeId)".Trim()
        FullName   = "$($r.FullName)".Trim()
        Department = "$($r.Department)".Trim()
        Email      = "$($r.Email)".Trim().ToLowerInvariant()
        Hostname   = "$($r.Hostname)".Trim()
        HireDate   = "$($r.HireDate)".Trim()
    }
}

# --- 3b. Duplicates: same EmployeeId after normalising. Keep the first, count the rest --
# PowerShell hashtables compare keys case-insensitively, so e1015 and E1015 are one key.
$seen       = @{}
$kept       = [System.Collections.Generic.List[object]]::new()
$duplicates = [System.Collections.Generic.List[object]]::new()
foreach ($r in $normalised) {
    if ($r.EmployeeId -and $seen.ContainsKey($r.EmployeeId)) { $duplicates.Add($r); continue }
    if ($r.EmployeeId) { $seen[$r.EmployeeId] = $true }
    $kept.Add($r)
}

# --- 3c. Lookup tables -----------------------------------------------------------------
$deptMap = @{
    'it' = 'IT'; 'i.t.' = 'IT'; 'information technology' = 'IT'
    'finance' = 'Finance'; 'fin' = 'Finance'
    'hr' = 'HR'; 'human resources' = 'HR'
    'sales' = 'Sales'
    'logistics' = 'Logistics'
}
$deptOrder   = @('IT', 'Finance', 'HR', 'Sales', 'Logistics')
$dateFormats = [string[]]@('yyyy-MM-dd', 'dd.MM.yyyy')
$culture     = [System.Globalization.CultureInfo]::InvariantCulture

# Every machine we know about: last night's reports plus this machine, live.
$machines = @{}
foreach ($m in $inventory) { $machines["$($m.Hostname)".Trim()] = $m }
$machines[$live.Hostname] = $live

# --- 3d + 4. Repair what we can, flag what we can't, join to the machine ----------------
$clean = foreach ($r in $kept) {
    $issues = [System.Collections.Generic.List[string]]::new()

    if (-not $r.EmployeeId) { $issues.Add('EmployeeId empty') }
    if (-not $r.FullName)   { $issues.Add('FullName empty') }

    $dept = ''
    if (-not $r.Department)                       { $issues.Add('Department empty') }
    elseif ($deptMap.ContainsKey($r.Department))  { $dept = $deptMap[$r.Department] }
    else { $dept = $r.Department; $issues.Add("unknown department '$($r.Department)'") }

    $hire = ''
    if (-not $r.HireDate) { $issues.Add('HireDate empty') }
    else {
        $parsed = [datetime]::MinValue
        if ([datetime]::TryParseExact($r.HireDate, $dateFormats, $culture,
                [System.Globalization.DateTimeStyles]::None, [ref]$parsed)) {
            $hire = $parsed.ToString('yyyy-MM-dd', $culture)
        }
        else {
            $hire = $r.HireDate
            if ($r.HireDate -match '^\d{4}-\d{2}-\d{2}$|^\d{2}\.\d{2}\.\d{4}$') {
                $issues.Add("impossible date '$($r.HireDate)'")
            }
            else {
                $issues.Add("ambiguous date format '$($r.HireDate)'")
            }
        }
    }

    # Check the hostname before the lookup: an empty key would break the hashtable index.
    $m = $null
    if (-not $r.Hostname)                       { $issues.Add('Hostname empty') }
    elseif ($machines.ContainsKey($r.Hostname)) { $m = $machines[$r.Hostname] }
    else                                        { $issues.Add('no machine report') }

    $os = ''; $mem = ''; $free = ''; $up = ''
    if ($m) { $os = $m.OS; $mem = $m.MemoryGB; $free = $m.FreeDiskGB; $up = $m.UptimeDays }

    [PSCustomObject]@{
        EmployeeId = $r.EmployeeId
        FullName   = $r.FullName
        Department = $dept
        Email      = $r.Email
        Hostname   = $r.Hostname
        HireDate   = $hire
        OS         = $os
        MemoryGB   = $mem
        FreeDiskGB = $free
        UptimeDays = $up
        Status     = if ($issues.Count) { 'FLAGGED' } else { 'OK' }
        Issue      = $issues -join '; '
    }
}
$clean = @($clean)

# --- 4. Sort, group, filter -------------------------------------------------------------
$deptRank = { $i = [array]::IndexOf($deptOrder, $_.Department); if ($i -lt 0) { 99 } else { $i } }
$sorted   = @($clean | Sort-Object -Property @{ Expression = $deptRank }, FullName)
$groups   = @($sorted | Group-Object { if ($_.Department) { $_.Department } else { '(no department)' } } |
              Sort-Object { $i = [array]::IndexOf($deptOrder, $_.Name); if ($i -lt 0) { 99 } else { $i } })

# Needs attention: CSV values are strings, so cast before comparing.
$attention = @(
    $machines.Values | Where-Object { [double]$_.FreeDiskGB -lt 10 -or [double]$_.UptimeDays -gt 30 } |
        ForEach-Object {
            $why = @()
            if ([double]$_.FreeDiskGB -lt 10) { $why += "free disk $($_.FreeDiskGB) GB < 10" }
            if ([double]$_.UptimeDays -gt 30) { $why += "uptime $($_.UptimeDays) days > 30" }
            [PSCustomObject]@{
                Hostname   = $_.Hostname
                OS         = $_.OS
                LastUser   = $_.LastUser
                FreeDiskGB = $_.FreeDiskGB
                UptimeDays = $_.UptimeDays
                Reason     = $why -join '; '
            }
        } | Sort-Object Hostname
)

# Machines with no owner: reported, but nobody in the staff list sits at them.
$owned = @{}
foreach ($r in $kept) { if ($r.Hostname) { $owned[$r.Hostname] = $true } }
$orphans = @(
    $machines.Values | Where-Object { -not $owned.ContainsKey($_.Hostname) } |
        Sort-Object Hostname | Select-Object Hostname, OS, LastUser, FreeDiskGB, UptimeDays, ReportedAt
)

# --- Counts, and the check that nothing went missing ------------------------------------
$rowsIn   = $rawRows.Count
$dupCount = $duplicates.Count
$flagged  = @($clean | Where-Object Status -eq 'FLAGGED').Count
$ok       = @($clean | Where-Object Status -eq 'OK').Count
if ($rowsIn -ne ($ok + $flagged + $dupCount)) {
    throw "Row count does not add up: in=$rowsIn, OK=$ok, flagged=$flagged, duplicates=$dupCount"
}

# --- 5. Export twice --------------------------------------------------------------------
$cleanPath  = Join-Path $OutputDir 'fleet-clean.csv'
$reportPath = Join-Path $OutputDir 'fleet-report.html'

$sorted | Export-Csv -LiteralPath $cleanPath -Encoding utf8BOM

function ConvertTo-Section {
    param([string]$Title, [object[]]$Rows)
    $t = [System.Net.WebUtility]::HtmlEncode($Title)
    $n = @($Rows).Count
    if ($n -eq 0) { return "<h2>$t (0)</h2><p>None.</p>" }
    ($Rows | ConvertTo-Html -Fragment -PreContent "<h2>$t ($n)</h2>") -join "`n"
}

$css = @'
<style>
body { font-family: "Segoe UI", Arial, sans-serif; margin: 2em; color: #222; }
h1 { margin-bottom: 0; }
h2 { margin-top: 1.8em; border-bottom: 2px solid #333; padding-bottom: 4px; }
table { border-collapse: collapse; margin-bottom: 1em; }
th, td { border: 1px solid #ccc; padding: 4px 8px; font-size: 13px; text-align: left; }
th { background: #f0f0f0; }
tr:nth-child(even) td { background: #fafafa; }
.meta { color: #666; }
</style>
'@

$summary = [PSCustomObject]@{
    'Rows in'                           = $rowsIn
    'Duplicates removed'                = $dupCount
    'Rows flagged'                      = $flagged
    'Rows OK'                           = $ok
    'Check: OK + flagged + duplicates'  = $ok + $flagged + $dupCount
}

$parts = [System.Collections.Generic.List[string]]::new()
$parts.Add('<h1>Fleet report</h1>')
$parts.Add("<p class='meta'>Generated $(Get-Date -Format 'yyyy-MM-dd HH:mm') on $([System.Net.WebUtility]::HtmlEncode($live.Hostname)). Live machine: $([System.Net.WebUtility]::HtmlEncode($live.Hostname)); all others from inventory.csv.</p>")
$parts.Add((($summary | ConvertTo-Html -Fragment -As List -PreContent '<h2>Summary</h2>') -join "`n"))

foreach ($g in $groups) {
    $rows = $g.Group | Select-Object EmployeeId, FullName, Email, Hostname, HireDate, OS,
                                     MemoryGB, FreeDiskGB, UptimeDays, Status, Issue
    $parts.Add((ConvertTo-Section -Title $g.Name -Rows $rows))
}

$parts.Add((ConvertTo-Section -Title 'Needs attention (free disk < 10 GB or uptime > 30 days)' -Rows $attention))
$parts.Add((ConvertTo-Section -Title 'Machines with no owner' -Rows $orphans))
$parts.Add((ConvertTo-Section -Title 'Flagged rows' -Rows @($sorted | Where-Object Status -eq 'FLAGGED' |
            Select-Object EmployeeId, FullName, Department, Hostname, HireDate, Issue)))
$parts.Add((ConvertTo-Section -Title 'Duplicates removed (first occurrence kept)' -Rows @($duplicates |
            Select-Object EmployeeId, FullName, Department, Email, Hostname, HireDate)))

# The page shell is written by hand: ConvertTo-Html called with no input objects adds an
# empty <table></table> at the end of the body. The meta charset makes the browser read
# the file as UTF-8, so Cyrillic in the live OS name displays correctly.
$page = @"
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<title>Fleet report</title>
$css
</head>
<body>
$($parts -join "`n")
</body>
</html>
"@
Set-Content -LiteralPath $reportPath -Value $page -Encoding utf8

# --- Console summary --------------------------------------------------------------------
Write-Host ''
Write-Host "Live machine     : $($live.Hostname) | $($live.OS) | $($live.MemoryGB) GB RAM | $($live.FreeDiskGB) GB free | up $($live.UptimeDays) d"
Write-Host "Rows in          : $rowsIn"
Write-Host "Duplicates       : $dupCount"
Write-Host "Flagged          : $flagged"
Write-Host "OK               : $ok"
Write-Host "Check            : $ok + $flagged + $dupCount = $($ok + $flagged + $dupCount)"
Write-Host "Needs attention  : $($attention.Count) machine(s)"
Write-Host "No owner         : $($orphans.Count) machine(s)"
Write-Host "Written          : $([System.IO.Path]::GetFullPath($cleanPath))"
Write-Host "                   $([System.IO.Path]::GetFullPath($reportPath))"
