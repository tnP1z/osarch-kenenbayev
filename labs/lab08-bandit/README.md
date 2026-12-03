# Lab 8 — Bandit 0–12, and your first bash script

Pair: none    Driver: Kenenbayev Kadirzhan
Machine: `lab01-ubuntu` (Ubuntu 26.04.1 LTS) in VMware, connected over SSH from the Windows host
Date: 04.12.2026

No passwords anywhere in this folder. I kept them in `~/bandit-pass.txt` on the Ubuntu guest, outside any
repository, and checked the folder for 32-character strings before pushing (see the last section).

## Levels 0–12

| Level | Command | Reasoning |
|---|---|---|
| 0 | `ssh bandit0@bandit.labs.overthewire.org -p 2220`, then `ls`, `cat readme` | The server listens on port 2220, not the default 22, so the port has to be given with `-p`; once in, the password is a plain file in the home directory. |
| 1 | `cat ./-` | `cat` reads the name `-` as “standard input” and waits for the keyboard; `./-` is a path, which can only mean the file in this directory. |
| 2 | `cat ./*spaces*` | The name contains spaces (and leading dashes), so typed as it is the shell would split it into several arguments; a wildcard expands into the one whole name, and `./` stops the dashes being read as options. |
| 3 | `ls -la inhere`, then `cat inhere/...Hiding-From-You` | A name that starts with a dot is hidden from plain `ls`; `-a` shows every entry, hidden ones included. |
| 4 | `file ./inhere/*`, then `cat` on the one file reported as `ASCII text` | The ten names say nothing about the contents; `file` looks at the bytes themselves, and only one of the files is text — the other nine are binary data. |
| 5 | `find inhere -type f -size 1033c ! -executable`, then `cat` on the single path it printed | `find` filters on properties instead of names: a regular file, exactly 1033 bytes (`c` = bytes), not executable — only one file among dozens of folders matches all three. |
| 6 | `find / -type f -user bandit7 -group bandit6 -size 33c 2>/dev/null`, then `cat` on the path it printed | The file can be anywhere on the server, so the search starts at `/`; `2>/dev/null` throws away the thousands of “Permission denied” errors (stderr) so that the one real result is visible. |
| 7 | `grep millionth data.txt` | The file is huge, but the password sits on the line with the word *millionth*, and `grep` prints only matching lines. |
| 8 | `sort data.txt \| uniq -u` | `uniq -u` keeps lines that occur once, but it only compares *neighbouring* lines; `sort` first puts identical lines next to each other, so the one unique line is the only one left. |
| 9 | `strings data.txt \| grep '==='` | The file is mostly binary; `strings` pulls out only runs of printable characters, and the password is the readable piece preceded by several `=` signs. |
| 10 | `base64 -d data.txt` | Base64 is an encoding, not encryption — it writes bytes as letters and digits — so `-d` turns it straight back into the text. |
| 11 | `tr 'A-Za-z' 'N-ZA-Mn-za-m' < data.txt` | Every letter was rotated by 13 places (ROT13); `tr` rotates it by another 13, and 13 + 13 = 26, a full alphabet, so each letter comes back to itself. |
| 12 | see below | A hex dump of a file compressed again and again; I restored the bytes and peeled one layer per round, letting `file` say which tool each layer needed. |

**Level 12, step by step.** My home directory on the server is read-only and `/tmp` is shared with everyone, so I
worked in a private temporary directory:

```bash
cd "$(mktemp -d)"
cp ~/data.txt .
xxd -r data.txt > data        # the text dump back into real bytes
```

Then I repeated one loop: `file data`, and depending on its answer

| `file` said | I ran |
|---|---|
| `gzip compressed data` | `mv data data.gz && gunzip data.gz` |
| `bzip2 compressed data` | `mv data data.bz2 && bunzip2 data.bz2` |
| `POSIX tar archive` | `tar xf data`, `ls` to see the new file, `mv <new file> data` |
| `ASCII text` | `cat data` — the password |

**8 rounds** of unpacking. `file` identifies the format from the first bytes of the file (its “magic number”),
not from the name, which is why the extension had to be added by hand before `gunzip` or `bunzip2` would accept
it. The last gzip layer already said `original size ... 49` — exactly the length of `The password is` plus 32
characters.

## The script

**What I kept retyping:** `ssh banditN@bandit.labs.overthewire.org -p 2220` — thirteen times, changing only the
number. [scripts/bandit.sh](scripts/bandit.sh) takes that number as its argument:

```bash
#!/usr/bin/env bash
# Connect to one Bandit level: ./scripts/bandit.sh <level>

if [ "$#" -ne 1 ]; then
    echo "usage: $0 <level>" >&2
    exit 1
fi

level="$1"

if ! [[ "$level" =~ ^[0-9]+$ ]]; then
    echo "error: level must be a number, got '$level'" >&2
    exit 1
fi

ssh "bandit${level}@bandit.labs.overthewire.org" -p 2220
```

| Requirement | How it is met |
|---|---|
| Shebang | `#!/usr/bin/env bash` finds bash wherever it is installed, instead of assuming `/bin/bash` |
| One argument | the level comes from `$1`; `$#` (the number of arguments) must be exactly 1 |
| No argument | usage message on **stderr** (`>&2`) and exit code 1 |
| Not a number | `^[0-9]+$` — only digits *from start to end*. Without `^` and `$`, `5x` would pass because it contains a digit |
| Quoting | every variable in double quotes, so a value with spaces cannot be split into several arguments |
| No passwords | the script only connects; `ssh` asks for the password, which is typed and never echoed |

Tested: `./scripts/bandit.sh` → usage, exit code 1; `./scripts/bandit.sh abc` and `./scripts/bandit.sh 5x` →
`error: level must be a number, got '…'`; `./scripts/bandit.sh 5` → `bandit5@bandit.labs.overthewire.org's password:`.
ShellCheck reports nothing and exits 0.

## What did not work the first time

1. **`[200~` in front of every pasted command.** Bash marks pasted text with invisible “bracketed paste” codes, and
   the old PowerShell console printed them as text, which broke the commands. I turned the feature off in Ubuntu
   with `set enable-bracketed-paste off` in `~/.inputrc`, and on Bandit — where the home directory is read-only — with
   `bind 'set enable-bracketed-paste off'` after each login. The leftover `[?2004h` / `[?2004l` codes in
   `script-run-level-5.txt` are the same feature being switched on and off by the server.
2. **`-bash: /bandit-pass.txt: Permission denied`.** I had dropped the `~`, so the shell tried to create the file in
   the root directory `/`, where an ordinary user cannot write. With `~/bandit-pass.txt` it went to my home.
3. **Level 12: garbage on the screen.** I ran `cat data` while it was still compressed. The rule I learned: run
   `file data` first, and `cat` only when it says `ASCII text`.
4. **`local mkdir ... lab08-bandit"": Invalid argument`** when copying the folder to Windows with `scp`. The path
   ended in `\"`, and Windows reads `\"` as a quote character inside the name. Removing the last backslash fixed it.
5. **The password check found a 32-character string.** `grep -rE '[A-Za-z0-9]{32}'` matched
   `ec2be6b8…;user=bandit5;hostname=gibson-1;bootid=…;cwd=/home/bandit5` inside `script-run-level-5.txt`. It is
   not a password: it is an invisible terminal escape sequence (OSC 3008) that the server's systemd sends with
   every prompt to describe the session, and its first field is a random session id that happens to be 32 hex
   characters. `script` records everything, including what the screen does not show. I removed those sequences
   with `sed -i -E 's/\x1b\]3008;[^\x1b\x07]*(\x1b\\|\x07)//g' evidence/script-run-level-5.txt`, and the check then
   came back empty.

## Evidence

- [evidence/script-run-no-argument.txt](evidence/script-run-no-argument.txt) — the script with no argument: the usage message and `exit code: 1`
- [evidence/shellcheck-clean.txt](evidence/shellcheck-clean.txt) — ShellCheck found nothing: only `exit code: 0`
- [evidence/script-run-level-5.txt](evidence/script-run-level-5.txt) — a real session recorded with `script`: the script connects to level 5, and `whoami`, `pwd`, `ls -la` run as `bandit5`; the password was typed at the prompt and is not in the recording