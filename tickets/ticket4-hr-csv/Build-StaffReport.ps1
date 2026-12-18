<#
.SYNOPSIS
    Cleans the HR staff export and builds a report by department.

.DESCRIPTION
    Reads the monthly HR staff CSV, cleans it and writes two files to -OutputDir:
        staff-clean.csv    one row per employee, flagged rows included (UTF-8 with BOM for Excel)
        staff-report.html  totals by department, one section per department, flagged rows,
                           duplicates removed, and dates that were read as month/day

    What it repairs:
        - spaces around values, repeated spaces inside names
        - names in CAPS or lower case  -> Title Case (ru-RU rules, Kazakh letters included)
        - e-mail in capitals           -> lower case
        - department spellings         -> IT, Finance, HR, Sales, Operations
        - dates dd.MM.yyyy, M/d/yyyy   -> yyyy-MM-dd
        - input saved as Windows-1251  -> read correctly (UTF-8 is tried first)

    What it removes: a second row with the same EmployeeID. The first is kept. If the
    two rows differ after cleaning, the kept row is also flagged.

    What it flags (kept in the output, Status = FLAGGED, reason in Issue):
        empty EmployeeID, FullName, Email or Department; an impossible or unknown date;
        a salary that is not a whole number; an e-mail that is not an address;
        a row that looks like a test record.

    Every row is accounted for: rows in = OK + flagged + duplicates removed.
    Runs in Windows PowerShell 5.1 and PowerShell 7, on Windows, Linux and macOS.

.PARAMETER InputPath
    Path to the source CSV.

.PARAMETER OutputDir
    Directory for staff-clean.csv and staff-report.html. Created if it does not exist.

.PARAMETER DateFormats
    Date formats accepted in HireDate, tried in order. The default reads slash dates as
    month/day/year, the way this export writes them. Change it here if the HR system changes.

.EXAMPLE
    .\Build-StaffReport.ps1 -InputPath .\input\staff-raw.csv -OutputDir .\output

.EXAMPLE
    .\Build-StaffReport.ps1 -InputPath .\january.csv -OutputDir .\out -DateFormats 'yyyy-MM-dd','dd/MM/yyyy'
    Same tool for a file whose slash dates are day/month.

.NOTES
    Exit codes: 0 = report written, 1 = input file not found, 2 = input could not be read as CSV.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$InputPath,
    [Parameter(Mandatory)][string]$OutputDir,
    [string[]]$DateFormats = @('yyyy-MM-dd', 'dd.MM.yyyy', 'M/d/yyyy')
)

$ErrorActionPreference = 'Stop'
$inv    = [System.Globalization.CultureInfo]::InvariantCulture
try   { $ru = [System.Globalization.CultureInfo]::GetCultureInfo('ru-RU') }
catch { $ru = $inv }   # a machine without culture data still gets title case, just not ru-RU rules
$isPS7  = $PSVersionTable.PSVersion.Major -ge 6

# A clear one-line error. Write-Host, not $Host.UI.WriteErrorLine: the latter goes to the
# console only and does not appear in a Start-Transcript log.
function Write-Fail([string]$Message) { Write-Host "ERROR: $Message" -ForegroundColor Red }

# --- 0. Input exists? A clear message and a non-zero exit, not a stack trace ----------
if (-not (Test-Path -LiteralPath $InputPath -PathType Leaf)) {
    Write-Fail("Input file not found: $InputPath")
    exit 1
}
if (-not (Test-Path -LiteralPath $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}
$InputPath = (Resolve-Path -LiteralPath $InputPath).ProviderPath
$OutputDir = (Resolve-Path -LiteralPath $OutputDir).ProviderPath

# --- 1. Read the bytes and decide the encoding ourselves -------------------------------
# Different tools guess the encoding of a BOM-less file differently. Decide it here instead:
# try strict UTF-8 first, fall back to Windows-1251 (a Cyrillic ANSI export).
$bytes = [System.IO.File]::ReadAllBytes($InputPath)
$encodingName = ''
try {
    $strictUtf8 = New-Object System.Text.UTF8Encoding($false, $true)
    $text = $strictUtf8.GetString($bytes)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        $encodingName = 'UTF-8 with BOM'
    } else {
        $encodingName = 'UTF-8 without BOM'
    }
}
catch {
    try { [System.Text.Encoding]::RegisterProvider([System.Text.CodePagesEncodingProvider]::Instance) } catch { }
    $text = [System.Text.Encoding]::GetEncoding(1251).GetString($bytes)
    $encodingName = 'Windows-1251 (not valid UTF-8)'
}
$text = $text.TrimStart([char]0xFEFF)
$lineEnding = if ($text.Contains("`r`n")) { 'CRLF' } else { 'LF' }

try {
    $rawRows = @($text -split "\r?\n" | Where-Object { $_ -ne '' } | ConvertFrom-Csv)
}
catch {
    Write-Fail("Could not read $InputPath as CSV: $($_.Exception.Message)")
    exit 2
}
$required = 'EmployeeID', 'FullName', 'Email', 'Department', 'Position', 'HireDate', 'Salary'
$columns  = if ($rawRows.Count) { $rawRows[0].PSObject.Properties.Name } else { @() }
$missing  = @($required | Where-Object { $columns -notcontains $_ })
if ($missing.Count) {
    Write-Fail("Input is missing column(s): $($missing -join ', ')")
    exit 2
}

# --- 2. Lookup tables -----------------------------------------------------------------
$deptMap = @{
    'it' = 'IT'; 'i.t.' = 'IT'; 'information technology' = 'IT'
    'finance' = 'Finance'; 'fin' = 'Finance'
    'hr' = 'HR'; 'human resources' = 'HR'
    'sales' = 'Sales'
    'operations' = 'Operations'; 'ops' = 'Operations'
}
$deptOrder = @('IT', 'Finance', 'HR', 'Sales', 'Operations')

function Get-Squeezed([string]$s) { ($s -replace '\s+', ' ').Trim() }

# --- 3. Normalise every row, remembering what was repaired ----------------------------
# Plain counters: '$dict.Key++' on an [ordered] dictionary fails with 'Argument types do not match'.
$fixNames = 0; $fixEmails = 0; $fixDepts = 0; $fixDates = 0
$rowNo = 1
$normalised = foreach ($r in $rawRows) {
    $rowNo++                                              # line number in the file (header = 1)
    $issues = New-Object System.Collections.Generic.List[string]

    $id = Get-Squeezed $r.EmployeeID
    if (-not $id) { $issues.Add('EmployeeID empty') }

    $nameRaw = "$($r.FullName)"
    $name = Get-Squeezed $nameRaw
    if ($name) { $name = $ru.TextInfo.ToTitleCase($name.ToLower($ru)) }
    else       { $issues.Add('FullName empty') }
    if ($name -cne $nameRaw) { $fixNames++ }

    $emailRaw = "$($r.Email)"
    $email = $emailRaw.Trim().ToLowerInvariant()
    if ($email -cne $emailRaw) { $fixEmails++ }
    if (-not $email) { $issues.Add('Email empty') }
    elseif ($email -notmatch '^[^@\s]+@[^@\s]+\.[a-z]{2,}$') { $issues.Add("Email not an address '$email'") }

    $deptRaw = Get-Squeezed $r.Department
    $dept = ''
    if (-not $deptRaw) { $issues.Add('Department empty') }
    elseif ($deptMap.ContainsKey($deptRaw.ToLowerInvariant())) {
        $dept = $deptMap[$deptRaw.ToLowerInvariant()]
        if ($dept -cne "$($r.Department)") { $fixDepts++ }
    }
    else { $dept = $deptRaw; $issues.Add("unknown department '$deptRaw'") }

    $position = Get-Squeezed $r.Position

    $dateRaw = Get-Squeezed $r.HireDate
    $hire = $dateRaw
    $monthDayAssumed = $false
    if (-not $dateRaw) { $issues.Add('HireDate empty') }
    else {
        $parsed = [datetime]::MinValue
        if ([datetime]::TryParseExact($dateRaw, [string[]]$DateFormats, $inv,
                [System.Globalization.DateTimeStyles]::None, [ref]$parsed)) {
            $hire = $parsed.ToString('yyyy-MM-dd', $inv)
            if ($hire -ne $dateRaw) { $fixDates++ }
            if ($dateRaw -match '^(\d{1,2})/(\d{1,2})/\d{4}$' -and
                [int]$Matches[1] -le 12 -and [int]$Matches[2] -le 12 -and $Matches[1] -ne $Matches[2]) {
                $monthDayAssumed = $true   # 4/12/2022 could be 4 Dec; read as 12 April
            }
        }
        elseif ($dateRaw -match '^\d{4}-\d{2}-\d{2}$|^\d{2}\.\d{2}\.\d{4}$|^\d{1,2}/\d{1,2}/\d{4}$') {
            $issues.Add("impossible date '$dateRaw'")
        }
        else { $issues.Add("unknown date format '$dateRaw'") }
    }

    $salaryRaw = Get-Squeezed $r.Salary
    $salary = $null
    $n = 0
    if ([int]::TryParse($salaryRaw, [System.Globalization.NumberStyles]::Integer, $inv, [ref]$n)) { $salary = $n }
    else { $issues.Add("Salary not a whole number '$salaryRaw'") }

    if ($email -like 'test@*' -or $name -match '^(?i)(test|\u0442\u0435\u0441\u0442)\b') { $issues.Add('looks like a test record') }

    [pscustomobject]@{
        Row        = $rowNo
        EmployeeID = $id
        FullName   = $name
        Email      = $email
        Department = $dept
        Position   = $position
        HireDate   = $hire
        Salary     = $salary
        DateRaw    = $dateRaw
        MonthDay   = $monthDayAssumed
        Issues     = $issues
    }
}
$normalised = @($normalised)

# --- 4. Duplicates: same EmployeeID after normalising. Keep the first, count the rest ---
# EmployeeID is the HR key; e-mail is not (one row has none). If two rows with the same ID
# still differ after cleaning, the kept row is flagged so a person decides which is right.
$compare = 'FullName', 'Email', 'Department', 'Position', 'HireDate', 'Salary'
$firstById  = @{}
$kept       = New-Object System.Collections.Generic.List[object]
$duplicates = New-Object System.Collections.Generic.List[object]
foreach ($r in $normalised) {
    if ($r.EmployeeID -and $firstById.ContainsKey($r.EmployeeID)) {
        $first = $firstById[$r.EmployeeID]
        $diff = @($compare | Where-Object { "$($first.$_)" -cne "$($r.$_)" })
        if ($diff.Count) { $first.Issues.Add("duplicate ID on row $($r.Row) with different $($diff -join ', ')") }
        $same = 'yes'
        if ($diff.Count) { $same = 'no: ' + ($diff -join ', ') }
        $dupRow = New-Object psobject
        $dupRow | Add-Member NoteProperty EmployeeID        ([string]$r.EmployeeID)
        $dupRow | Add-Member NoteProperty Row               ([string]$r.Row)
        $dupRow | Add-Member NoteProperty KeptRow           ([string]$first.Row)
        $dupRow | Add-Member NoteProperty FullName          ([string]$r.FullName)
        $dupRow | Add-Member NoteProperty Email             ([string]$r.Email)
        $dupRow | Add-Member NoteProperty Department        ([string]$r.Department)
        $dupRow | Add-Member NoteProperty HireDate          ([string]$r.HireDate)
        $dupRow | Add-Member NoteProperty SameAfterCleaning $same
        $duplicates.Add($dupRow)
        continue
    }
    if ($r.EmployeeID) { $firstById[$r.EmployeeID] = $r }
    $kept.Add($r)
}

# Same e-mail under two different IDs is not removed (could be two people), only flagged.
$byEmail = @{}
foreach ($r in $kept) {
    if (-not $r.Email) { continue }
    if ($byEmail.ContainsKey($r.Email)) {
        $r.Issues.Add("same e-mail as EmployeeID $($byEmail[$r.Email].EmployeeID)")
        $byEmail[$r.Email].Issues.Add("same e-mail as EmployeeID $($r.EmployeeID)")
    } else { $byEmail[$r.Email] = $r }
}

# --- 5. Final rows, sorted by department then name -------------------------------------
$rank = { $i = [array]::IndexOf($deptOrder, $_.Department); if ($i -lt 0) { 99 } else { $i } }
$clean = @(
    $kept | Sort-Object -Property @{ Expression = $rank }, FullName | ForEach-Object {
        [pscustomobject]@{
            EmployeeID = $_.EmployeeID
            FullName   = $_.FullName
            Email      = $_.Email
            Department = $_.Department
            Position   = $_.Position
            HireDate   = $_.HireDate
            Salary     = $_.Salary
            Status     = $(if ($_.Issues.Count) { 'FLAGGED' } else { 'OK' })
            Issue      = ($_.Issues -join '; ')
        }
    }
)

$rowsIn   = $rawRows.Count
$dupCount = $duplicates.Count
$flagged  = @($clean | Where-Object { $_.Status -eq 'FLAGGED' }).Count
$ok       = @($clean | Where-Object { $_.Status -eq 'OK' }).Count
if ($rowsIn -ne ($ok + $flagged + $dupCount)) {
    Write-Fail("Row count does not add up: in=$rowsIn OK=$ok flagged=$flagged duplicates=$dupCount")
    exit 3
}

# --- 6. Totals by department ------------------------------------------------------------
function Format-Money($v) { if ($null -eq $v) { '' } else { ([long]$v).ToString('#,0', $inv).Replace(',', ' ') } }

$groups = @($clean | Group-Object { if ($_.Department) { $_.Department } else { '(no department)' } } |
            Sort-Object { $i = [array]::IndexOf($deptOrder, $_.Name); if ($i -lt 0) { 99 } else { $i } })

$totals = @(foreach ($g in $groups) {
    $sal = @($g.Group | Where-Object { $null -ne $_.Salary } | ForEach-Object { [long]$_.Salary })
    $sum = 0; foreach ($s in $sal) { $sum += $s }
    [pscustomobject]@{
        Department     = $g.Name
        Headcount      = $g.Count
        OK             = @($g.Group | Where-Object { $_.Status -eq 'OK' }).Count
        Flagged        = @($g.Group | Where-Object { $_.Status -eq 'FLAGGED' }).Count
        SalaryTotal    = $sum
        SalaryAverage  = $(if ($sal.Count) { [math]::Round($sum / $sal.Count) } else { $null })
    }
})
$grandHead = 0; $grandSal = 0
foreach ($t in $totals) { $grandHead += $t.Headcount; $grandSal += $t.SalaryTotal }

# --- 7. Export twice --------------------------------------------------------------------
$cleanPath  = Join-Path $OutputDir 'staff-clean.csv'
$reportPath = Join-Path $OutputDir 'staff-report.html'

# BOM so that Excel shows Cyrillic and Kazakh letters. 'UTF8' means "with BOM" in 5.1 only.
$csvArgs = @{ LiteralPath = $cleanPath; Encoding = 'UTF8' }
if ($isPS7) { $csvArgs.Encoding = 'utf8BOM' } else { $csvArgs.NoTypeInformation = $true }
$clean | Export-Csv @csvArgs

function ConvertTo-Section([string]$Title, [object[]]$Rows, [string]$Note = '') {
    $t = [System.Net.WebUtility]::HtmlEncode($Title)
    $html = "<h2>$t</h2>"
    if ($Note) { $html += "<p class='note'>$([System.Net.WebUtility]::HtmlEncode($Note))</p>" }
    if (@($Rows).Count -eq 0) { return $html + '<p>None.</p>' }
    $html + (($Rows | ConvertTo-Html -Fragment) -join "`n")
}

$parts = New-Object System.Collections.Generic.List[string]
$parts.Add('<h1>Staff report</h1>')
$parts.Add("<p class='meta'>Source: $([System.Net.WebUtility]::HtmlEncode((Split-Path $InputPath -Leaf))) ($encodingName, $lineEnding) &middot; generated $(Get-Date -Format 'yyyy-MM-dd HH:mm')</p>")

$summary = [pscustomobject][ordered]@{
    'Rows in'                          = $rowsIn
    'Duplicates removed'               = $dupCount
    'Rows flagged (kept, need a look)' = $flagged
    'Rows OK'                          = $ok
    'Check: OK + flagged + duplicates' = $ok + $flagged + $dupCount
    'Names repaired'                   = $fixNames
    'E-mails repaired'                 = $fixEmails
    'Departments renamed'              = $fixDepts
    'Dates converted'                  = $fixDates
}
$parts.Add('<h2>Summary</h2>' + (($summary | ConvertTo-Html -Fragment -As List) -join "`n"))

$totalsView = @($totals | ForEach-Object {
    [pscustomobject][ordered]@{
        Department = $_.Department; Headcount = $_.Headcount; OK = $_.OK; Flagged = $_.Flagged
        'Salary total' = (Format-Money $_.SalaryTotal); 'Salary average' = (Format-Money $_.SalaryAverage)
    }
}) + [pscustomobject][ordered]@{
        Department = 'All'; Headcount = $grandHead; OK = $ok; Flagged = $flagged
        'Salary total' = (Format-Money $grandSal); 'Salary average' = ''
    }
$parts.Add([string](ConvertTo-Section 'Totals by department' $totalsView 'Headcount counts everyone after duplicates are removed, flagged rows included: a flag is about the data, not about whether the person works here.'))

foreach ($g in $groups) {
    $t = $totals | Where-Object { $_.Department -eq $g.Name }
    $rows = $g.Group | Select-Object EmployeeID, FullName, Position, Email, HireDate,
                                     @{ n = 'Salary'; e = { Format-Money $_.Salary } }, Status, Issue
    $word = 'people'
    if ($g.Count -eq 1) { $word = 'person' }
    $parts.Add([string](ConvertTo-Section "$($g.Name) - $($g.Count) $word, salary total $(Format-Money $t.SalaryTotal)" $rows))
}

$parts.Add([string](ConvertTo-Section "Flagged rows ($flagged)" @($clean | Where-Object { $_.Status -eq 'FLAGGED' } |
    Select-Object EmployeeID, FullName, Department, Email, HireDate, Issue) 'Kept in the CSV and in the totals. Each needs an answer from HR.'))
$dupView = $duplicates.ToArray()
$parts.Add([string](ConvertTo-Section "Duplicates removed ($dupCount)" $dupView 'Second row with the same EmployeeID; the first row was kept.'))
$parts.Add([string](ConvertTo-Section 'Dates read as month/day' @($kept | Where-Object { $_.MonthDay } |
    Select-Object EmployeeID, FullName, @{ n = 'In file'; e = { $_.DateRaw } }, @{ n = 'Read as'; e = { $_.HireDate } }) `
    'Slash dates in this export are month/day/year (e.g. 8/19/2024, 9/30/2016). These could also be read day-first; confirm with HR.'))

$css = @'
<style>
body { font-family: "Segoe UI", Arial, sans-serif; margin: 2em; color: #222; max-width: 1200px; }
h1 { margin-bottom: 0; }
h2 { margin-top: 1.8em; border-bottom: 2px solid #333; padding-bottom: 4px; }
table { border-collapse: collapse; margin-bottom: 1em; }
th, td { border: 1px solid #ccc; padding: 4px 8px; font-size: 13px; text-align: left; }
th { background: #f0f0f0; }
tr:nth-child(even) td { background: #fafafa; }
.meta, .note { color: #666; }
</style>
'@
$page = @"
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<title>Staff report</title>
$css
</head>
<body>
$($parts -join "`n")
</body>
</html>
"@
[System.IO.File]::WriteAllText($reportPath, $page, (New-Object System.Text.UTF8Encoding($true)))

# --- 8. Console summary -----------------------------------------------------------------
Write-Host ''
Write-Host "Input            : $InputPath"
Write-Host "Encoding         : $encodingName, $lineEnding"
Write-Host "Rows in          : $rowsIn"
Write-Host "Duplicates       : $dupCount removed"
Write-Host "Flagged          : $flagged (kept, cannot be repaired automatically)"
Write-Host "OK               : $ok"
Write-Host "Check            : $ok + $flagged + $dupCount = $($ok + $flagged + $dupCount)"
Write-Host "Repaired         : $($fixNames) names, $($fixEmails) e-mails, $($fixDepts) departments, $($fixDates) dates"
Write-Host ''
$totals | Format-Table Department, Headcount, OK, Flagged, @{ n = 'SalaryTotal'; e = { Format-Money $_.SalaryTotal } } -AutoSize | Out-Host
Write-Host "Written          : $cleanPath"
Write-Host "                   $reportPath"
exit 0
