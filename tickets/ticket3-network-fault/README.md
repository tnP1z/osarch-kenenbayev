# Ticket 3 — "The intern cannot see the shared folder"

## 1. What was asked

> **From:** Madina S. (Accounts)
> **Subject:** internet not working on the new machines
>
> The intern cannot open the shared folder and says the internet is broken. I checked on my machine and everything is fine. Both new computers have the problem. It was working on Friday. Please fix today, we have reporting.

## 2. What was actually needed

**Where the request is wrong or vague, and what each part really tells me:**

- **"Internet not working"** is the user's word for "something on the network does not work". The actual complaint is the **shared folder**, and the folder is on the office network, not the internet. So "internet" cannot be taken literally. On Linux it turned out to be literally false: the internet worked by IP address (transcript-linux row 4), and only names failed.
- **"Everything is fine on my machine"** is the most useful sentence in the email. The network, the router and the internet connection are working, so the fault is in **what is different about the two new computers**, not in the office network. I did not touch anything shared.
- **"Both new computers"** made me assume one common cause. That assumption was wrong: each machine had a *different* fault (DNS on Linux, default gateway on Windows), and each was diagnosed separately.
- **"It was working on Friday"** means something changed. I looked for a change rather than a broken part, and on Linux the file timestamp (`60-office.yaml`, Dec 12) was that change.
- **"Fix today"** is a pressure to take a shortcut, e.g. typing the right gateway into Windows by hand, or `resolvectl dns ens33 192.168.174.2` on Linux, which is gone after a reboot. Reporting happens every month, so I removed the cause and checked both fixes after a restart.

**What I would have asked Madina, and what I assumed instead:**

| Question | Assumed |
|---|---|
| How does the intern open the folder: by a name (`\\server\share`) or an address? | By name. That matters, because on the Linux machine a name lookup is exactly what failed. |
| What exactly does the intern see: an error message, or nothing? | "Cannot be found". |
| Did anyone change these machines after Friday? | Yes. Both had hand-typed network settings that the rest of the office does not have. |

**An honest note about the setup.** The brief says the instructor hands out two VMs with faults already present. In my group none were supplied ("it is a scenario"), so I put one fault on each of my own VMs (`lab01-ubuntu`, `lab02-win11`), took a snapshot of Windows first, and then diagnosed them from the command line only. I knew what I had broken, so the path is not a blind search. The commands, outputs and wrong turns in the transcripts are all real and recorded as they happened. Rows 2 and 6 on Windows surprised me, and I have left them as they came out.

## 3. What I did

**Linux (bash)** — full table in [transcript-linux.md](transcript-linux.md).
1. Tested layer by layer: address → route → gateway → `8.8.8.8` → `google.com`. Only the last one failed, so it is a DNS problem.
2. Dead end: `/etc/resolv.conf` only shows the local stub `127.0.0.53`.
3. `resolvectl status` showed DNS server `10.99.99.99`, which does not answer pings.
4. `ls -la /etc/netplan/` found a recent extra file `60-office.yaml` that disables DNS from DHCP and forces `10.99.99.99`.
5. Fix:
   ```bash
   sudo rm /etc/netplan/60-office.yaml
   sudo netplan apply
   ```
   **Decision:** I **deleted** the file rather than editing its address to `192.168.174.2`. A hard-coded DNS server breaks again the next time the network changes, while DHCP is what the installer set up and what every other machine uses. The alternative, `resolvectl dns`, works immediately but is lost on reboot.
6. Rebooted and checked again: DNS is `192.168.174.2` and `google.com` replies.

**Windows (CMD)** — full table in [transcript-windows.md](transcript-windows.md).
1. `ipconfig /all`: DHCP off, gateway `192.168.174.1`.
2. `ping 8.8.8.8` fails, but `nslookup` works (dead end), so names are fine and getting out is not.
3. `route print -4`: the default route goes to `.1` and is marked *persistent* (typed in by hand).
4. `.1` *does* answer pings (wrong assumption on my part), `.2` answers too, and `tracert` dies at hop 1. So `.1` is a machine that does not route, and `.2` is the real gateway.
5. Fix, in admin CMD:
   ```cmd
   netsh interface ipv4 set address name="Ethernet0" source=dhcp
   netsh interface ipv4 set dnsservers name="Ethernet0" source=dhcp
   ipconfig /renew
   ```
   **Decision:** I switched back to DHCP for **both** address and DNS instead of correcting the gateway to `.2` by hand. The manual setting *was* the fault. The faster alternative (`netsh ... static 192.168.174.139 255.255.255.0 192.168.174.2`) would work today but leaves a hand-typed address that can clash with DHCP later.
6. `shutdown /r /t 0`, then `ipconfig /all` (DHCP yes, gateway `.2`) and `ping 8.8.8.8` (4/4).
7. My first export of the fix tab was empty, so after the reboot I ran the fix commands again to capture their output. `netsh` answered `DHCP is already enabled on this interface`, which is one more proof that the first fix had held through the restart.

### Which shell made the search easier

**Bash, for one concrete reason: on Linux the cause was a file I could list and read.** `ls -la /etc/netplan/` showed an extra config with a date of **Dec 12**, which answered "what changed since Friday?" directly, and `cat` showed the bad line itself. On Windows the same kind of setting lives in the registry, with no file and no date. I could only *infer* that someone had typed it in, from `DHCP Enabled: No` and the "Persistent Routes" section of `route print`. CMD also misled me once: `ping` to an unreachable host printed `Received = 4, Lost = 0 (0% loss)` because it counts "Destination host unreachable" messages as replies. In fairness to CMD, `ipconfig /all` puts address, gateway, DHCP state and DNS on one screen. Linux needed three commands (`ip addr`, `ip route`, `resolvectl status`) for the same picture, so the *first* look was faster on Windows, while *finding the cause* was faster on Linux.

## 4. Evidence

| File | What it proves |
|---|---|
| [evidence/ticket3-linux.txt](evidence/ticket3-linux.txt) | Raw `script` recording of the whole Linux session (diagnosis, fix, and the second session after reboot), with timestamps 15:18–16:00 UTC. Nothing was retyped afterwards. |
| [evidence/ticket3-linux-clean.txt](evidence/ticket3-linux-clean.txt) | The same recording with terminal colour codes stripped (`sed`/Python), so it is readable on GitHub. No other changes. |
| [evidence/ticket3-windows.txt](evidence/ticket3-windows.txt) | Windows diagnosis as exported from the terminal: the wrong gateway `.1`, DHCP off, the persistent route, and the dead ends (`nslookup`, the misleading ping). |
| [evidence/ticket3-windows-reboot.txt](evidence/ticket3-windows-reboot.txt) | After a full reboot: `DHCP Enabled: Yes`, gateway `.2`, `ping 8.8.8.8` 4/4. Proves the Windows fix survives a restart. |
| [evidence/ticket3-windows-fix.txt](evidence/ticket3-windows-fix.txt) | The fix commands with their output, as a **second run after the reboot** (the first export was empty). Proves the commands are correct, and `DHCP is already enabled` proves the original fix persisted. |

## 5. What I would do differently

1. **Check the export before closing the tab.** The first export of the Windows fix came out empty and I only noticed after the reboot, so I had to re-run the commands on an already-fixed machine to get their output. Next time I would run `type file.txt` straight after exporting, or redirect each command with `>> file.txt 2>&1`.
2. **Identify who answers at `.1` before explaining it.** I assumed `.1` was empty and it was not. I explained it from knowledge of VMware NAT (host's VMnet8 adapter), but I should have confirmed it on the host with `Get-NetIPAddress -IPAddress 192.168.174.1` while the fault was still live.
3. **Follow up the failed ping to the Linux VM** (Windows transcript row 2). The Linux VM was running, yet Windows could not find it on the local network. I moved on because it was not the complaint, so the cause is still unexplained. Next time I would check right away with `arp -a` on Windows and `ip -br addr` on Linux, to see whether Linux still had .131 after its reboot.
4. On Windows, `ipconfig` does not show whether DNS came from DHCP or was typed in. `netsh interface ipv4 show config name="Ethernet0"` does ("DNS servers configured through DHCP"), and I would add it to the after-reboot check.

---

