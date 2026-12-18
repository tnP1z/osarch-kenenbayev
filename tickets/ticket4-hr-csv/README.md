# Ticket 4 — "HR sent a spreadsheet and it is a disaster"

## 1. What was asked

> **From:** Aliya B. (HR)
> **Subject:** staff list
>
> Attached is our staff list. I need it by department with totals, and some people are in there twice I think. Also the names look strange in some places. Could you just clean it up? We will need this every month from now on.

## 2. What was actually needed

**"We will need this every month from now on"** is the real request. A cleaned file is a one-off; Aliya needs a **tool** she (or the next person) can run on next month's export without me. So the script takes its paths as parameters, has `Get-Help`, refuses a missing file with a clear message and an exit code, and was run on two other PowerShell setups besides mine (see §4). It also handles things this month's file does not have but next month's might: a file saved in Windows-1251, a new department spelling (flagged, not guessed), a different date order (`-DateFormats` parameter).

**Where the request is vague or wrong:**

- **"Just clean it up" — it cannot be *just* cleaned.** 4 of the 47 rows cannot be repaired by any rule, because the correct value is only known to HR: a person with no name (1041), no e-mail (1039), no department (1040), and a test record with an impossible date (1042, "Тест Тестов", `31.02.2023`). Deleting them would make the report look clean and be wrong. They stay in the output, marked `FLAGGED` with the reason, and are listed for Aliya to answer.
- **"The names look strange" turned out to be about the names themselves, not the encoding.** 12 names are in CAPS, in lower case or have extra spaces (`ЕРЛАН   ҚАСЫМОВ `, `мария иванова`), and the script repairs them. My first theory was different. The file is UTF-8 **without a BOM** (`Format-Hex` shows no `EF BB BF`), and after Lab 5 I expected Windows PowerShell 5.1 to read it as ANSI and turn the names into garbage. I tested this, and it was **wrong**: 5.1 on my machine read all names correctly (`evidence/encoding-check.txt`). I did not test Excel. To be safe, the output CSV is still written **with** a BOM, which Excel needs to recognise UTF-8.
- **"Some people are in there twice, I think"** — she is right: 5 people (1001, 1005, 1011, 1020, 1033). None of the pairs are exact copies in the raw file (case, spaces, date format differ), but every pair is identical after cleaning. So they are true duplicates, not two different people.
- **"By department with totals"** — totals of what? I assumed **both headcount and salary** (the file has a Salary column, and HR reporting usually needs payroll by department). What it does not say: whether flagged rows count. I included them (see §3, decisions).

**What I would have asked Aliya, and what I assumed instead:**

| Question | Assumed |
|---|---|
| Totals = number of people, or salary? | Both, plus average salary |
| Is 1042 "Тест Тестов" a real employee? | No, but kept and flagged, not deleted; it adds 400 000 to the Finance total until HR says so |
| Your system writes dates like `8/19/2024`. Is that month/day? | Yes. Every slash date in the file with a day over 12 puts it second (`8/19/2024`, `9/30/2016`), and 1020's duplicate row has the same date as `2016-09-30`. Two dates (`4/12/2022`, `12/1/2018`) read either way and are listed in the report for confirmation |
| Is "Ops" the same department as "Operations"? | Yes, and the 5 departments are IT, Finance, HR, Sales, Operations |
| Who will read the report? It contains salaries. | HR only. If it goes wider, the salary columns should come out |

## 3. What I did

**1. Diagnosed before cleaning** (`evidence/input-diagnosis.txt`), using only commands that change nothing:

| Problem | Found with | Rows |
|---|---|---|
| Same EmployeeID twice | `Group-Object EmployeeID \| Where-Object Count -gt 1` | 5 pairs |
| Department in 21 spellings for 5 departments | `Group-Object Department -CaseSensitive`, value shown in `[ ]` to expose spaces | `FIN`, `I.T.`, `Information Technology`, `it `, `hr `, `Ops`, `SALES`, `Sales `… |
| Empty FullName / Email / Department | `Where-Object { -not $_.FullName -or -not $_.Email -or -not $_.Department }` | 1041, 1039, 1040 |
| Dates not in `yyyy-MM-dd` | `Where-Object HireDate -notmatch '^\d{4}-\d{2}-\d{2}$'` | 22: `dd.MM.yyyy`, `M/d/yyyy`, one impossible `31.02.2023` |
| Names in CAPS, lower case or with extra spaces | compare with `.ToUpper()`, `.ToLower()` and a space-squeezed copy | 13 (12 repairable + 1041 with no name) |
| E-mail in capitals or with spaces | `$_.Email -cne $_.Email.Trim().ToLower()` | 4 |
| Encoding | `Format-Hex` (first bytes are `45 6D 70…`, so there is no `EF BB BF` BOM), then reading the file with Windows PowerShell 5.1 (`evidence/encoding-check.txt`) | UTF-8 without BOM, CRLF. 5.1 reads it **correctly**, so this is not a problem on my machine |

**2. Wrote `Build-StaffReport.ps1`.** The order of operations matters:

1. Read the **bytes** and decode them myself: strict UTF-8 first, Windows-1251 if that fails. `Import-Csv` would guess differently in PowerShell 5.1 and 7.
2. Normalise every field: trim, squeeze spaces, title-case names with `ru-RU` rules (so `ӘСЕЛ ТӨЛЕУОВА` → `Әсел Төлеуова`), lower-case e-mail, map departments through a lookup table, parse dates with `TryParseExact` and fixed formats.
3. **Only then** remove duplicates. Comparing before normalising would miss all 5 pairs, because none are byte-identical.
4. Flag what cannot be repaired; a row can have several reasons, joined with `; `.
5. Check `rows in = OK + flagged + duplicates`, and stop with exit code 3 if not.
6. Export: `staff-clean.csv` (UTF-8 **with** BOM) and `staff-report.html`. The HTML has a summary, totals by department, one section per department, flagged rows, duplicates removed (with the line numbers of the kept and removed rows), and the two dates to confirm.

**Result** (identical on all three runs):

```
Rows in          : 47
Duplicates       : 5 removed
Flagged          : 4 (kept, cannot be repaired automatically)
OK               : 38
Check            : 38 + 4 + 5 = 47
Repaired         : 12 names, 4 e-mails, 23 departments, 21 dates
```

| Department | Headcount | OK | Flagged | Salary total |
|---|---|---|---|---|
| IT | 11 | 10 | 1 | 6 180 000 |
| Finance | 8 | 7 | 1 | 4 110 000 |
| HR | 7 | 7 | 0 | 2 850 000 |
| Sales | 8 | 7 | 1 | 3 590 000 |
| Operations | 7 | 7 | 0 | 3 220 000 |
| (no department) | 1 | 0 | 1 | 450 000 |
| **All** | **42** | **38** | **4** | **20 400 000** |

**How to run it:**

```powershell
.\Build-StaffReport.ps1 -InputPath .\input\staff-raw.csv -OutputDir .\output
Get-Help .\Build-StaffReport.ps1 -Full
```

It works in Windows PowerShell 5.1 and PowerShell 7. If Windows blocks a downloaded script, run `Unblock-File .\Build-StaffReport.ps1` first, or use `powershell -ExecutionPolicy Bypass -File ...`. Exit codes: 0 means OK, 1 means the input file was not found, 2 means the file is not a readable CSV or a column is missing, 3 means the row count does not add up.

### Decisions

- **De-duplicate by EmployeeID, not by e-mail.** The brief's example header says "by email". But one row (1039) has no e-mail, so it could never be matched, and an e-mail can be mistyped. EmployeeID is the HR key and is present in every row. The trade-off: if HR ever gives two different people the same ID, I would remove a real person. To guard against that, the script compares the pair after cleaning; if they differ, the kept row is flagged so a person decides. In this file all 5 pairs were identical. The same e-mail under two different IDs is flagged, not removed.
- **Slash dates read as month/day, not flagged.** In Lab 10 I flagged `03/04/2023` as ambiguous, because that file had a single such date and nothing to decide it with. Here the file itself answers the question: 4 slash dates have a day above 12 and all put it second, and the duplicate of 1020 gives the same date in ISO form. Flagging all 9 would send Aliya 9 questions the data already answers. The cost is that if I am wrong about the 2 truly ambiguous dates, they are wrong. So those 2 are listed separately in the report. If next month's system writes day/month, `-DateFormats` changes that without editing the script.
- **Flagged rows are included in the totals.** The alternative, counting only OK rows, would make IT look 500 000 cheaper because Бекзат has no e-mail. A missing e-mail does not mean he is not paid. A flag is about data quality, not employment. The cost: the test record adds 400 000 to Finance. This is stated in the report and is the first question for Aliya.
- **Compatible with Windows PowerShell 5.1, not "PowerShell 7 only".** Lab 10 used `#Requires -Version 7`, which is fine for my machine. This script has to run on HR's machine, and a standard Windows 11 install has only 5.1. The price: no `utf8BOM` encoding name (handled with a version check), no `Join-Path` with three parts, and the script file kept pure ASCII. Windows PowerShell 5.1 reads a `.ps1` file without BOM as ANSI, so a Cyrillic letter in the code would silently break the test-record check (`\u0442\u0435\u0441\u0442` instead of `тест`).
- **Title case for names, not "leave as typed".** `ЕРЛАН ҚАСЫМОВ` and `ерлан қасымов` sort and match as different people in Excel. The risk is names with a deliberate inner capital (e.g. `МакДональд`); none are in this file, and the raw file is kept unmodified in `input/`.

## 4. Evidence

| File | What it proves |
|---|---|
| `evidence/input-diagnosis.txt` | Every problem in §3 was found with read-only commands, with real counts, **before** the script existed |
| `evidence/encoding-check.txt` | The file is UTF-8 without BOM, and Windows PowerShell 5.1 still reads the Cyrillic names correctly. It disproves my first theory about "names look strange" |
| `evidence/ps51-default-read.csv` | The first 3 rows as Windows PowerShell 5.1 read them, written to a file because `.exe` output is not captured by the transcript |
| `evidence/get-help-output.txt` | `Get-Help -Full` works on the script: synopsis, description, all three parameters, two examples, exit codes |
| `evidence/missing-file-error.txt` | A wrong path gives one readable line, `ERROR: Input file not found: ...`, and `Exit code: 1`, not a stack trace |
| `evidence/run-on-my-machine.txt` | PowerShell 7.7.1 on my laptop (AZG14): 47 = 38 + 4 + 5 |
| `evidence/run-windows-powershell-51.txt` | Same script, same numbers in Windows PowerShell 5.1 on the same laptop. This proves it does not depend on PowerShell 7 |
| `evidence/run-on-vm.txt` | Run on a **different machine**, `DESKTOP-S6BO41N` (my Windows 11 VM, user `Kadik`, folder copied to the Desktop, Windows PowerShell 5.1 only, nothing else installed). Same numbers. See the note below |
| `output/staff-clean.csv`, `output/staff-report.html` | The two deliverables |

**About "run on another machine".** The brief asks for a run by a partner on their machine. I did not get one in time. The VM run is the closest honest substitute: a separate Windows install, a different user profile and path, no PowerShell 7, and the folder copied over exactly as a partner would receive it. It is still my own VM, so it does not prove the instructions are clear to another *person*. The VM run used the version of the script before the error-message change in "what went wrong" item 5, which touched only the error path.

### What went wrong on the way

1. **My encoding theory was wrong.** I expected the BOM-less file to break in Windows PowerShell 5.1, and wrote that into the first draft of this README before testing it. The test showed correct names, so the claim was removed. The script still decodes the bytes itself, with strict UTF-8 first and then Windows-1251. That costs nothing on this file and protects next month's run if the export comes from a machine set to Cyrillic ANSI.
2. **`Argument types do not match` on the first runs.** The message gave no line. My first guess was the repair counters (`$repairs.Names++` on an `[ordered]` dictionary), so I replaced them with plain variables. The error stayed. `$Error[0].InvocationInfo.PositionMessage` pointed to line 337, where the "Duplicates removed" section is built. I rewrote how the duplicate rows are created (`Add-Member` instead of a hashtable with an `if` expression inside) and cast each HTML section to `[string]`. After that it ran. I changed several things at once, so I cannot say for certain which one was the cause.
3. **Native programs are not captured by `Start-Transcript`.** In the diagnosis, the line that ran `powershell.exe` to show the 5.1 reading came out empty in the log, and so did `hostname` in the VM log. Output of `.exe` programs goes straight to the console. I redid the encoding check by writing the 5.1 result to a file (`evidence/ps51-default-read.csv`) and reading it back inside the transcript. The VM's name is in the transcript header anyway.
4. **I opened a separate Windows PowerShell window** for the 5.1 test. It starts in `C:\Windows\System32`, so the relative path `.\Build-StaffReport.ps1` did not exist there. I had to `cd` to the ticket folder first.
5. **The missing-file message was not in the log.** `$Host.UI.WriteErrorLine` writes to the console but not to the transcript, so `missing-file-error.txt` showed only `Exit code: 1`, which proves the exit code but not the message. I changed it to `Write-Host "ERROR: ..."` and recorded it again.
6. **Pasting into the VM broke the command.** VMware's clipboard mixed up the characters (`.\Build-SV _OutputDir .\outputtPath`), and PowerShell started an interactive session instead of running the script. In the VM I typed the commands by hand, using Tab to complete names.

## 5. What I would do differently

- **Get the partner run first, not last.** "It works on another machine" was the requirement the brief warned about, and I left it to the end, when there was nobody to ask. Next time I would send the folder to a classmate as soon as the script first runs, so their errors can still shape the script.
- **Change one thing at a time when debugging.** For the `Argument types do not match` error I changed three things at once and fixed it without learning which one was the cause. Next time: one change, one run.
- **Put the diagnosis in the script.** A `-CheckOnly` switch that prints the problem table from §3 without writing anything would let Aliya see next month's problems before trusting the totals.
