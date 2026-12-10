# Lab 9 — The help-system scavenger hunt

Pair: none    
Driver: Kenenbayev Kadirzhan
Machine: Windows host (AZG14), PowerShell **7.7.1** (`pwsh`), help installed with `Update-Help -UICulture en-US`; CMD on the same machine
Date: 10.12.2026

No web: no search engine and no `Get-Help -Online`. Every answer below comes from the built-in help.

## Q1
**Answer:** `Stop-Service`; the parameter `-Force` stops a service even when other services depend on it.
**Path:** `Get-Command *service*` (11 cmdlets; `Stop-Service` is the one with the verb “stop”) → `Get-Help Stop-Service -Examples` (Example 3, *Stop a service that has dependent services*, uses `-Force -Confirm`) → `Get-Help Stop-Service -Parameter Force` → *“Forces the cmdlet to stop a service even if that service has dependent services.”*

## Q2
**Answer:** `Get-Command -Noun Process` → Debug-, Get-, Start-, Stop-, Wait-Process.
**Path:** `Get-Help Get-Command` → `Get-Help Get-Command -Parameter Noun` (*“gets commands … that have names that include the specified noun”*) → `Get-Command -Noun Process`

## Q3
**Answer:** `-Recurse` goes into subfolders; `-Depth <n>` limits how many levels deep.
**Path:** `Get-Help Get-ChildItem` (the DESCRIPTION already names both: *“use the Recurse parameter … and use the Depth parameter to limit the number of levels to recurse”*) → `Get-Help Get-ChildItem -Parameter Recurse` → `Get-Help Get-ChildItem -Parameter Depth` (*“-Depth 2 includes the Path parameter's directory, first level of subdirectories, and second level”*)

## Q4
**Answer:** `Get-ChildItem -Hidden` (or `-Attributes Hidden`). `-Force` is not the answer: it shows hidden items *together with* normal ones.
**Path:** `Get-Help Get-ChildItem` (`[-Hidden]` in SYNTAX) → `Get-Help Get-ChildItem -Parameter Hidden` (*“To get only hidden items, use the Hidden parameter or the Attributes parameter … Use the Force parameter to get hidden items”*) → `Get-ChildItem C:\Users\$env:USERNAME -Hidden` (only `h` items in the Mode column: AppData, NTUSER.DAT, `.git` …)

## Q5
**Answer:** `?` → `Where-Object`, `%` → `ForEach-Object`, `sort` → `Sort-Object`.
**Path:** `Get-Alias ?` — **dead end:** it returned four aliases (`?`, `%`, `h`, `r`), not one → `Get-Help Get-Alias -Parameter Name` (*“Wildcards are permitted”* — `?` is itself the wildcard for “any one character”, so it matched every one-letter alias) → `Get-Alias | Where-Object Name -eq '?'` (an exact comparison instead of a wildcard) → `Get-Alias %` → `Get-Alias sort`

## Q6
**Answer:** `Get-Content <file> -Tail 10` (`-Last` is an alias of `-Tail`).
**Path:** `Get-Command *content*` (`Get-Content`) → `Get-Help Get-Content -Parameter Tail` (*“Specifies the number of lines from the end of a file … its alias, Last”*) → `Get-Content C:\dojo\logs\app.log -Tail 10` — **dead end:** *cannot find path*, because `C:\dojo` is on the Windows guest from Lab 7 and I ran this session on the host. The parameter is confirmed by the help; the test file was simply missing.

## Q7
**Answer:** `about_Comparison_Operators`; `-ceq` tests equality case-sensitively.
**Path:** `Get-Help about_*operator*` (eight topics; `about_Comparison_Operators` is the one) → `Get-Help about_Comparison_Operators | Select-String 'ceq' -Context 0,2` — **half a dead end:** instead of three lines it printed the whole topic. `Get-Help` returns one help *object*, not lines of text, so `Select-String` matched the object once and printed it all. The answer was still there: *“-eq, -ieq, -ceq – equals”* and *“add a c after the -. For example, -ceq is the case-sensitive version of -eq.”*

## Q8
**Answer:** `WorkingSet64` (shown as `WS` — an alias property: `WS = WorkingSet64`), in bytes.
**Path:** `Get-Process | Get-Member -Name *memory*` — **dead end:** fourteen properties (`PagedMemorySize64`, `PrivateMemorySize64`, `VirtualMemorySize64` …), but not the one the `WS` column shows — the working set is not named “memory” → `Get-Process | Get-Member -Name WS, WorkingSet64` (`WS AliasProperty WS = WorkingSet64`) → `Get-Process -Id $PID | Select-Object Name, WorkingSet64` (pwsh: 220 971 008 bytes)

## Q9
**Answer:** `Get-Process | Sort-Object CPU -Descending | Select-Object -First 5 Name, CPU`
**Path:** `Get-Help Sort-Object -Parameter Descending` (*“default is ascending order”*) → `Get-Help Select-Object -Parameter First` (*“the number of objects to select from the beginning”*) → the pipeline above: chrome ×3, claude, explorer

## Q10
**Answer:** `Test-NetConnection <host> -Port <n>`; in PowerShell 7 also `Test-Connection <host> -TcpPort <n>`.
**Path:** `Get-Command *connection*` (`Test-NetConnection` and `Test-Connection`) → `Get-Help Test-NetConnection -Parameter Port` — **dead end:** the parameter exists (alias `RemotePort`) but has no description, because that module's help files were not installed → `Get-Help Test-Connection -Parameter TcpPort` (*“returns $true if a connection is made”*) → `Test-NetConnection google.com -Port 443` → `TcpTestSucceeded : True`

## Q11
**Answer:** `Import-Csv <file> -Delimiter ';'`
**Path:** `Get-Command *csv*` (`Import-Csv`, alias `ipcsv`) → `Get-Help Import-Csv -Parameter Delimiter` (*“The default is a comma … To specify a semicolon, enclose it in single quotation marks.”*)

## Q12
**Answer:** on this machine

| Scope | ExecutionPolicy |
|---|---|
| MachinePolicy | Undefined |
| UserPolicy | Undefined |
| Process | Undefined |
| CurrentUser | Undefined |
| LocalMachine | **RemoteSigned** |

so the effective policy is RemoteSigned. The scopes are explained in **`about_Execution_Policies`**, section *Execution policy scope and precedence*.
**Path:** `Get-Command *executionpolicy*` → `Get-Help Get-ExecutionPolicy -Parameter List` (*“Gets all execution policy values for the session”*) → `Get-ExecutionPolicy -List` → `Get-Help about_*execution*` (only one topic matched, so it opened it in full) → `Get-Help about_Execution_Policies | Select-String 'Scope' …` — the same object problem as Q7, it printed the whole topic again

## Q13
**Answer:** `Get-WinEvent -LogName System -MaxEvents 20`
**Path:** `Get-Help Get-EventLog` — **dead end:** the cmdlet exists (`Get-Command` shows it as version 3.1.0.0, loaded for Windows PowerShell compatibility), but *“Get-Help could not find the help files for this cmdlet”* → `Get-Command *event*` (`Get-WinEvent` in `Microsoft.PowerShell.Diagnostics`, the PowerShell 7 module) → `Get-Help Get-WinEvent -Parameter MaxEvents` (*“the maximum number of events that are returned … The default is to return all”*) → `Get-WinEvent -LogName System -MaxEvents 20` (20 entries, newest first)

## Q14
**Answer:** `System.DateTime`; `.AddDays(30)` gives the date 30 days from now.
**Path:** `Get-Date | Get-Member -Name Add*` (`TypeName: System.DateTime`, and `AddDays(double value)` among ten `Add…` methods) → `(Get-Date).GetType().FullName` → `System.DateTime` → `(Get-Date).AddDays(30)` → 9 January 2027

## Q15
**Answer:** `-WhatIf`. It is documented in **`about_CommonParameters`**, under *Risk management parameters* (together with `-Confirm`).
**Path:** `Get-Help about_CommonParameters | Select-String 'WhatIf' …` (whole topic again, as in Q7; the section is there: *“-WhatIf — Displays a message that describes the effect of the command, instead of executing the command”*) → `Get-Help Stop-Service -Parameter WhatIf` (*“Shows what would happen if the cmdlet runs. The cmdlet is not run.”*) → `Stop-Service -Name Spooler -WhatIf` → *Что если: Выполнение операции "Stop-Service" для целевого объекта "Диспетчер печати (Spooler)"* — and the spooler kept running

## Three of them in CMD

The help output is in [evidence/cmd-equivalents.txt](evidence/cmd-equivalents.txt). CMD's help on this machine is in Russian.

**Q3 — subfolders and depth.** CMD: `dir /s`.
Path: `dir /?` → one line, */S — отображение файлов из указанного каталога и всех его подкаталогов* (all subdirectories). Nothing in the switch list mentions a depth, so `dir` can only go all the way down or not at all. I could establish that only by reading every switch and finding none — the help cannot say what is missing.

**Q6 — the last 10 lines.** CMD: no direct equivalent.
Path: `help` (the full command list: no `tail`; the nearest candidates are `MORE`, `TYPE`, `FIND`) → `more /?` → `+n` starts output *at line number n*. That counts from the **start**, so to get the last ten lines I would first have to know the file length (e.g. 41 lines → `more +32 app.log`). CMD can do it only in two steps; PowerShell has `-Tail`.

**Q1 — stop a service that others depend on.** CMD: not established from the help I captured.
Path: `net stop /?` → **nothing reached the file**; `net` writes its usage text to the error stream, and I redirected only standard output (`>>` without `2>&1`) → `sc stop /?` → *[SC] OpenService: ошибка 123 — синтаксическая ошибка в имени файла*: `sc` does not treat `/?` after `stop` as a request for help, it took `/?` as the *name of a service*. Two dead ends, no answer — the opposite of PowerShell, where Example 3 of `Stop-Service` was about exactly this case.

## Which shell was harder, and why

CMD, and the difference showed up at the same point each time: *finding out what a command can't do*. For Q3, `Get-Help Get-ChildItem` named `-Recurse` and `-Depth` in its first paragraph and `-Parameter Depth` explained the levels with an example; `dir /?` gave one line for `/S` and no word about depth, so the only way to say “CMD has no depth limit” was to read every switch and find nothing. For Q6 there was not even a command to read about — `help` lists names only, and I had to guess that `more` was the nearest one before `+n` turned out to count from the wrong end. For Q1, CMD's help did not reach my file at all, and `sc stop /?` treated `/?` as a service name — the help system itself became the obstacle. PowerShell was not frictionless either: in Q7, Q12 and Q15 my `Select-String` filter printed whole topics because `Get-Help` returns an object, not lines, and in Q10 and Q13 some help was missing because those modules' help files were not installed. But PowerShell's help is *searchable by meaning* — `Get-Command *service*`, `Get-Help about_*operator*`, `Get-Member *memory*` let me ask a question before I knew the name of the answer — while CMD's help only answers once you already know which command to ask about.

## Evidence

- [evidence/cmd-equivalents.txt](evidence/cmd-equivalents.txt) — the CMD help output used for Q3, Q6 and Q1 (`dir /?`, `help`, `more /?`, `sc stop /?`)
- [evidence/lab09-transcript.txt](evidence/lab09-transcript.txt) — the full PowerShell session (`Start-Transcript`): every help command behind Q1–Q15, in the order I ran it, dead ends included