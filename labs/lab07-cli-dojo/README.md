# Lab 7 — CLI dojo

Pair: none    Driver: Kenenbayev Kadirzhan
Machine: `lab02-win11` (Windows 11) in VMware Workstation Pro, cmd (PowerShell only where noted)
Date: 29.11.2026

**Solved: 20 of 20.** No graphical tool was used to solve any challenge: everything below is a command typed into
cmd. The only window opened was the UAC consent box for the elevated prompt in #18, which the brief allows.

Times are from the host's clock. The guest's clock runs one hour ahead, so timestamps inside the output
(`dir`, robocopy, `%time%` in #4) read one hour later than the table.

## Results

| # | Challenge | Command | Time |
|---|---|---|---|
| 1 | Print the full path of the current directory | `cd` | 15:02 |
| 2 | Show the computer name and the account | `hostname & whoami` | 15:04 |
| 3 | Create `C:\dojo\logs\old` and `C:\dojo\backup` with one command | `mkdir C:\dojo\logs\old C:\dojo\backup` | 15:33 |
| 4 | Create `notes.txt` with “dojo started” and the current time | `(echo dojo started& echo %time%) > C:\dojo\notes.txt` | 15:37 |
| 5 | Full path of the `ping` that runs | `where ping` | 15:42 |
| 6 | IPv4, default gateway and DNS servers only | `ipconfig /all \| findstr /c:"IPv4" /c:"Default Gateway" /c:"DNS Servers"` | 15:48 (completed in a redo, see below) |
| 7 | Save running processes to `procs.txt`, count its lines | `tasklist > C:\dojo\procs.txt & type C:\dojo\procs.txt \| find /c /v ""` | 15:46 |
| 8 | Start Notepad, find its PID, end it by PID | `start notepad` → `tasklist /fi "imagename eq notepad.exe"` → `taskkill /pid 5488` | 17:57 |
| 9 | Only the ERROR lines of `app.log` | `findstr "ERROR" C:\dojo\logs\app.log` | 17:58 |
| 10 | Number of non-INFO lines | `type C:\dojo\logs\app.log \| find /v /c "INFO"` | 18:03 |
| 11 | Copy `app.log` to backup, show both sizes with one `dir` | `copy /y C:\dojo\logs\app.log C:\dojo\backup\` → `dir C:\dojo\logs\app.log C:\dojo\backup\app.log` | 18:04 |
| 12 | `dir C:\nothing-here`: nothing on screen, error into `errors.txt` | `dir C:\nothing-here > nul 2> C:\dojo\errors.txt` | 18:08 |
| 13 | Ping the gateway once, print only “gateway OK” or “gateway DOWN” | `ping -n 1 192.168.174.2 \| find "TTL=" >nul && echo gateway OK \|\| echo gateway DOWN` | 18:09 |
| 14 | Lines mentioning user1, case-insensitive, with line numbers | `findstr /i /n "user1" C:\dojo\logs\app.log` | 18:12 |
| 15 | `scores.txt` from highest to lowest | `sort /r C:\dojo\scores.txt` | 18:13 |
| 16 | Processes using more than 50 MB | `tasklist /fi "memusage gt 51200"` | 18:15 |
| 17 | Process listening on TCP 135, by name | `netstat -ano \| findstr ":135"` → `tasklist /svc /fi "pid eq 1028"` | 18:16 (name found in a redo, see below) |
| 18 | Make `dojo.test` resolve to 127.0.0.1, prove it, undo, prove it | see below | 18:22 |
| 19 | Every file under `C:\dojo` with path and size in bytes | `for /r C:\dojo %f in (*) do @echo %f %~zf` | 18:23 |
| 20 | Mirror logs with robocopy, add / delete / repeat, explain exit codes | see below | 18:27 |

## Answers that need more than a command

**#6.** `IPv4 Address 192.168.174.139`, `Default Gateway 192.168.174.2`, `DNS Servers 192.168.174.2`. VMware's NAT
network puts the gateway and the DNS forwarder on the same address, `.2`.

**#7.** 152 lines. That is not 152 processes: `tasklist` adds a blank line and two header lines.

**#10.** 11 = 7 ERROR + 4 WARN. `find /v /c "INFO"` counts the lines that do *not* contain INFO; reading the file
through `type |` makes `find` print only the number, without the file-name header it adds when given a file.

**#12.** The error goes to stream 2 (stderr) and is sent to `errors.txt`; the normal output (“Volume in drive C…”)
goes to stream 1 and is thrown away with `> nul`. `errors.txt` is 16 bytes (#19): `File Not Found` (14) plus
CR+LF.

**#13.** `ping` can return success even for “Destination host unreachable”, because a router *did* answer. A real
reply from the target always contains `TTL=`, so `find "TTL="` decides OK or DOWN, and `>nul` hides the ping
output.

**#14. Why 13 lines, not 3.** `findstr` matches `user1` as a substring, so `user10` to `user19` match too:
INFO lines 1 and 10–19 (11 lines), plus the ERROR and the WARN line for user1. To match only user1, the end of
the word would have to be anchored: `findstr /i /n /r "user1\>"`.

**#15.** `sort /r` sorts text, not numbers. It works here only because every score has two digits; a score of 100
would land at the bottom.

**#16.** `memusage` is in kilobytes: 50 MB = 51 200 KB. 17 processes, the largest `explorer.exe` (456 MB) and
`TextInputHost.exe` (427 MB).

**#17.** `netstat -ano` shows port 135 is held by PID **1028**. `tasklist /svc` names it: **`svchost.exe`**, running the
services **RpcEptMapper** and **RpcSs** — the RPC endpoint mapper, which is what port 135 is for.

**#18.** In an elevated cmd:
```
copy /y C:\Windows\System32\drivers\etc\hosts C:\lab07\hosts.bak
(echo.& echo 127.0.0.1 dojo.test) >> C:\Windows\System32\drivers\etc\hosts
ping -n 1 dojo.test                         → Reply from 127.0.0.1
copy /y C:\lab07\hosts.bak C:\Windows\System32\drivers\etc\hosts
ipconfig /flushdns
ping -n 1 dojo.test                         → could not find host dojo.test
```
The `echo.` puts the new entry on its own line in case the file did not end with a newline. Undo restores the
backup instead of editing the file again, and `ipconfig /flushdns` drops the cached answer, so the second ping
really asks again.

**#20.** After reading `robocopy /?`. Each run was a separate line, followed by `echo %errorlevel%` on its own line:
```
robocopy C:\dojo\logs C:\dojo\backup\logs /mir /log+:C:\dojo\robocopy.log /tee
echo %errorlevel%
```

| Run | What changed before it | Exit code | Meaning |
|---|---|---|---|
| 1 | nothing — the backup did not exist yet | **1** | files were copied (`app.log`, plus the folders) |
| 2 | `extra.txt` added to the source | **1** | one new file copied |
| 3 | `extra.txt` deleted from the source | **2** | an *extra* file was found in the destination — `/mir` deleted it (`*EXTRA File` in the log) |
| 4 | nothing | **0** | source and destination already identical, nothing to do |

Robocopy's exit code is a set of bit flags, not success/failure: 1 = files copied, 2 = extra files, 4 = mismatches,
8 = failures. Anything below 8 means it worked. `/log+` appends, so all four runs are in `robocopy.log`; `/tee`
also shows them on screen. `%errorlevel%` has to be echoed on its own line: on the same line after `&` it is read
before robocopy runs and shows the old value.

## What did not work the first time

1. **The setup ran twice.** The ERROR line of the setup was cut off when I copied it and failed with *The syntax of
   the command is incorrect*; retyping it added the seven ERROR lines a second time. #9 printed 14 ERROR lines and
   #10 answered 18 instead of 11. The brief's check (41 lines) is what caught it. I deleted `app.log`, ran the
   three `for` lines again, confirmed 41 lines, and redid #9 and #10 — both attempts are in the output file.
2. **#3 says “already exists”.** The first run on screen succeeded; the run that wrote to the output file was the
   second, so `mkdir` found the folders already there.
3. **#6: no network at all.** The filter first returned only an IPv4 line, then nothing. `ipconfig /all` showed
   `Media State: Media disconnected` even though VMware listed the adapter as connected, and `ipconfig /renew`
   refused: *No operation can be performed on Ethernet0 while it has its media disconnected*. The VMware settings
   were correct (NAT, Connected), and disabling and re-enabling the adapter with `netsh` and a reboot changed
   nothing, so the virtual adapter itself was stuck. I shut the guest down, removed the network adapter in the VM
   settings and added a new one (NAT); after that the guest got 192.168.174.139 and #6 and #13 worked. I also learned that this guest's `ipconfig` prints in English, so filtering for Russian words found
   nothing.
4. **#2 and #13: `>>` applied to the last command only.** In `hostname & whoami >> file`, only `whoami` reached the
   file; in `... && echo gateway OK || echo gateway DOWN >> file`, only the DOWN branch was redirected, so “gateway
   OK” went to the screen. Putting the whole line in brackets, `( ... ) >> file`, fixed both.
5. **#11: a hidden question.** `copy` asked *Overwrite C:\dojo\backup\app.log? (Yes/No/All)* — but its output was
   redirected to the file, so the screen stayed blank and cmd seemed to hang. `copy /y` overwrites without asking.
6. **#17: `ERROR: The search filter cannot be recognized`.** I had typed the PID into the filter with the angle
   brackets from my notes; `tasklist /svc /fi "pid eq 1028"` worked.
7. **#8: three Notepad processes.** Windows 11 Notepad runs more than one process; I ended PID 5488, the one my
   `start notepad` had just created.

## Evidence

- [evidence/output-all-challenges.txt](evidence/output-all-challenges.txt) — every command's output and errors under a `===== #NN =====` header; redone challenges are marked “redo” and kept next to the first attempt
- [evidence/screenshots/](evidence/screenshots/) — `ch01.png` … `ch20.png`, one per challenge: the terminal with the command and its output; `ch20-help.png` — `robocopy /?`