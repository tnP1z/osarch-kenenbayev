# Lab 10 — The fleet report

Pair: none    
Driver: Kenenbayev Kadirzhan
Machine: Windows host (AZG14), PowerShell **7.7.1** (`pwsh`)
Date: 17.12.2026

One script, `scripts/Get-FleetReport.ps1`, takes a messy staff list and last night's machine inventory, measures the machine it runs on live, and produces a clean CSV and an HTML report grouped by department. Next week's run needs a new `staff.csv` and nothing else, with no hand editing.

## How to run it

Requires **PowerShell 7** (`#Requires -Version 7.0` in the script). Tested on Windows 11 Home, pwsh 7.7.1. On Linux or macOS the live-data part uses the non-CIM commands (`[Environment]::MachineName`, `free -b` / `sysctl`, `Get-PSDrive`). That branch is written but was **not** tested.

```powershell
& '<repo>\labs\lab10-pipeline\scripts\Get-FleetReport.ps1'
```

The script can be run from any folder: every path is built from `$PSScriptRoot` (see `evidence/run-from-anywhere.txt`).
Optional parameters: `-StaffPath`, `-InventoryPath`, `-OutputDir`. `Get-Help .\scripts\Get-FleetReport.ps1 -Full` shows the help.
If the script was downloaded, run `Unblock-File` on it first.

Outputs:
- `output/fleet-clean.csv`: one row per person after duplicates are removed, flagged rows included. UTF-8 with BOM, so Excel shows Cyrillic correctly.
- `output/fleet-report.html`: summary, one section per department with its count, "Needs attention", machines with no owner, flagged rows with reasons, and the duplicates that were removed.

The only hand edit to the input: `CHANGE-ME` (row E1001) was replaced with my hostname, `AZG14`.

## What was wrong with the input

Every problem was found **before** writing any cleaning logic, with commands that change nothing. Full output is in `evidence/step2-diagnosis.txt` (`$s = Import-Csv .\input\staff.csv`, `$inv = Import-Csv .\input\inventory.csv`).

| Problem | How I found it | Rows | What the script does |
|---|---|---|---|
| Same EmployeeId twice | `$s \| Group-Object EmployeeId \| Where-Object Count -gt 1` | E1007 ×2 (exact copy), E1015 ×2 (second has `zarina kenzhebekova ` in lower case with a trailing space) | Trims first, then keeps the first row per EmployeeId and counts the rest: **2 removed** |
| Department spelled 13 different ways for 5 departments | `$s \| Group-Object Department -CaseSensitive` with the value in `[ ]` to show spaces | `it`, `I.T.`, `Information Technology` → IT; `FIN`, `finance ` → Finance; `Human Resources` → HR; `sales ` → Sales (8 rows not in the canonical spelling) | Maps through a lookup table to IT / Finance / HR / Sales / Logistics. A spelling not in the table would be flagged, not guessed |
| Department empty | same command: the `[]` group, then the empty-field filter | 1 (E1017) | Flagged: `Department empty` |
| EmployeeId empty | `Where-Object { -not $_.EmployeeId -or ... }` | 1 (Arman Dzhaksybekov) | Flagged: `EmployeeId empty`. It cannot be de-duplicated, so it is kept |
| Hostname empty, so there is no machine to join | same filter | 1 (E1014) | Flagged: `Hostname empty` |
| Date in `dd.MM.yyyy` | `TryParseExact($_.HireDate, 'yyyy-MM-dd', ...)` fails | 3 (E1003, E1009, E1020) | Repaired: unambiguous, output as `yyyy-MM-dd` |
| Date that is ambiguous | same command | 1 (E1011, `03/04/2023`: 3 April or 4 March?) | Flagged: `ambiguous date format` |
| Date that is impossible | same command | 1 (E1018, `2023-02-30`) | Flagged: `impossible date` |
| E-mail in capitals | `Where-Object { $_.Email -cne $_.Email.ToLower() }` | 1 (E1009, `A.Tulegenova@INNOTECH.KZ`) | Repaired: lower case |
| Spaces around values | `Where-Object { $_.FullName -ne $_.FullName.Trim() -or $_.Department -ne $_.Department.Trim() }` | 3 (E1006, E1011, E1015) | Repaired: every field is trimmed before anything else |
| Person's machine did not report | `$s.Hostname \| Where-Object { $_ -and $_ -notin $inv.Hostname }` | 3 (ALM-SAL-04, ALM-FIN-05, ALM-HR-03). `AZG14` also appears, but it is the live machine, so it is not a problem | Flagged: `no machine report` |
| Machine with no owner | `$inv.Hostname \| Where-Object { $_ -notin $s.Hostname }` | 2 (ALM-OLD-07, ALM-MTG-01) | Listed separately in the report |

Two traps from the brief, both visible in this file. Without `-CaseSensitive`, `Group-Object` merges `IT` and `it`, and the problem disappears. And `finance ` with a trailing space is a different value from `finance`.

## Rows

| | Count |
|---|---|
| Rows in | **25** |
| Duplicates removed | **2** (E1007, E1015, second occurrence of each) |
| Rows flagged | **6** |
| Rows OK | **17** |
| Check: OK + flagged + duplicates | 17 + 6 + 2 = **25** ✓ |

The script makes this check itself and stops with an error if the numbers do not add up.

The 6 flagged rows, which stay in `fleet-clean.csv` with `Status = FLAGGED`:

| EmployeeId | Name | Issue |
|---|---|---|
| *(empty)* | Arman Dzhaksybekov | EmployeeId empty; no machine report |
| E1011 | Kamila Ismailova | ambiguous date format '03/04/2023' |
| E1014 | Bauyrzhan Tokayev | Hostname empty |
| E1017 | Leila Suleimenova | Department empty |
| E1018 | Olzhas Baimukhanov | impossible date '2023-02-30'; no machine report |
| E1019 | Assel Nurpeisova | no machine report |

## What I did

1. **Live data (Step 1).** On Windows the script reads `Win32_OperatingSystem`, `Win32_ComputerSystem` and `Win32_LogicalDisk` (system drive only) plus `Get-Uptime`. It builds one `[PSCustomObject]` with the same columns as `inventory.csv` (`Hostname, OS, MemoryGB, FreeDiskGB, UptimeDays, LastUser, ReportedAt`), rounded with `[math]::Round(x / 1GB, 1)`. On my machine: `AZG14 | Windows 11 Home 10.0.26300 | 31.1 GB RAM | 515.6 GB free | up 3.6 d`. The numbers are stored as invariant-culture strings, so they look exactly like the inventory values (see "What did not work the first time", item 3).
2. **Diagnosis (Step 2).** I ran the commands in the table above and recorded them with `Start-Transcript`.
3. **Clean (Step 3).** The order matters: normalise (trim, lower-case e-mail) → de-duplicate → repair or flag.
   - De-duplication uses a hashtable keyed on EmployeeId. PowerShell hashtables compare keys case-insensitively, so `e1015` and `E1015` are the same person.
   - Dates use `[datetime]::TryParseExact` with exactly two formats (`yyyy-MM-dd`, `dd.MM.yyyy`) and `InvariantCulture`, so the result does not depend on regional settings. My laptop is set to Russian, and `[datetime]` would have guessed differently. A string that has the right shape but fails to parse is reported as *impossible*; any other shape is reported as *ambiguous*.
   - A row can have several reasons, joined with `; `.
4. **Join, filter, sort, group (Step 4).**
   - **Join:** a hashtable of all machines (inventory plus the live object). Before the lookup the script checks that the hostname is not empty, which avoids "Index operation failed".
   - **Needs attention:** free disk `< 10 GB` or uptime `> 30 days`, comparing `[double]$_.FreeDiskGB` and not the string. Without the cast, `ALM-IT-05` with `7.8` GB free would be missed, because `"7.8" -lt 10` is False. Result: **7 machines** (ALM-FIN-02, ALM-HR-02, ALM-IT-04, ALM-IT-05, ALM-IT-06, ALM-LOG-01, ALM-OLD-07).
   - **No owner:** **2 machines** (ALM-MTG-01, ALM-OLD-07). The OLD-07 machine runs Windows 7, has 2.2 GB free and has been up for 402 days, so a manager should see it twice.
   - **Sort and group:** people are sorted by department (IT, Finance, HR, Sales, Logistics) and then by name, then grouped by department: IT 6, Finance 5, HR 3, Sales 5, Logistics 3, plus *(no department)* 1.
5. **Export (Step 5).** `Export-Csv -Encoding utf8BOM` straight from the objects. Each HTML section is produced with `ConvertTo-Html -Fragment`, and the sections are assembled into one hand-written page shell (UTF-8 meta tag, small CSS block). There is no `Format-Table` anywhere.
6. **Run from anywhere (Step 6).** `cd $HOME`, then run the script by its full path. Both files got new timestamps (see `evidence/run-from-anywhere.txt`).

**Decisions:**
- **Keep the first duplicate, don't merge.** The two E1015 rows differ only in how the name is written, so the first one is the clean version. Merging field by field would mean guessing which value is right.
- **Flag `03/04/2023`, don't parse it.** Both readings, 3 April and 4 March, are valid dates. Choosing one would silently invent a hire date.
- **Missing department → flagged and grouped under *(no department)*, not guessed from the hostname.** `ALM-FIN-04` suggests Finance, but a hostname is not an HR record.

## Evidence

| File | What it proves |
|---|---|
| `evidence/step2-diagnosis.txt` | Every input problem was found with read-only commands, with the real counts, before any cleaning logic existed |
| `evidence/run-from-anywhere.txt` | The script runs from `C:\Users\kadik`, not from its own folder; both outputs get new timestamps; the console summary adds up to 25 |
| `evidence/first-run-change-me.png` | The first run, before `CHANGE-ME` was replaced (see below) |
| `output/fleet-clean.csv`, `output/fleet-report.html` | The two deliverables |

## What did not work the first time

1. **`CHANGE-ME` was still in `staff.csv` on the first run.** My replacement command had not taken effect. The script printed its own warning (`staff.csv still contains CHANGE-ME. Replace it with 'AZG14'`). The numbers were *Flagged 7, OK 16, No owner 3*: my E1001 had "no machine report", and my own machine `AZG14` showed up as a machine with no owner. The total still added up to 25, so nothing was lost, but it was wrong. After replacing the value, the run gave 6 / 17 / 2. A count check alone would not have caught this; the warning did.
2. **`-NoTypeInformation` produced a warning in PowerShell 7.** The parameter is obsolete there, because type information is no longer written by default. I removed it.
3. **My own machine's numbers came out as `31,1`, `515,6`, `3,6` in both outputs, while every inventory machine had `48.9`.** My Windows is set to Russian, where the decimal separator is a comma. The live values were `[double]`, and `Export-Csv` and `ConvertTo-Html` format doubles with the current culture. The console summary still showed `31.1`, because PowerShell string interpolation is culture-invariant, so I only saw the problem when I opened the CSV. It matters because on another machine `[double]"515,6"` is not 515.6, so the "Needs attention" filter would be wrong next month. Fix: the live object now stores its numbers as invariant strings (`.ToString('0.0', InvariantCulture)`), the same type and format as the values read from `inventory.csv`.
4. **An empty `<table></table>` at the end of the HTML.** `ConvertTo-Html -Body ...` with no input objects still emits an empty table. The page shell is now a here-string with `<meta charset="utf-8">`, so the browser also reads Cyrillic correctly.
5. **`Start-Transcript` failed: "file is being used by another process".** An earlier transcript to the same file was still open in another terminal tab, because I had not run `Stop-Transcript` there. `Stop-Transcript` in the current tab said nothing was being recorded, which was confusing until I understood that each tab is a separate process. I recorded to a new file, `run-from-anywhere.txt`.

## What I would do differently

Add a `-WhatIf`-style dry run that prints only the problem table. Step 2 would then be part of the tool, not a set of commands I typed once, and next month's staff list would get the same diagnosis automatically.
