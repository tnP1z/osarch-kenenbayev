# Transcript — Windows (lab02-win11, CMD)

Machine: Windows 11 (build 10.0.26300.9974 at diagnosis), adapter `Ethernet0` (Intel 82574L), VMware NAT (VMnet8).
Diagnosis was done in a normal (non-admin) CMD tab and saved with Windows Terminal → Export Text.
Diagnosis: [evidence/ticket3-windows.txt](evidence/ticket3-windows.txt) · after reboot: [evidence/ticket3-windows-reboot.txt](evidence/ticket3-windows-reboot.txt) · fix commands with output: [evidence/ticket3-windows-fix.txt](evidence/ticket3-windows-fix.txt).

Symptom at the start: "the internet is broken".

| # | Command | What I expected | What I got | What I concluded |
|---|---|---|---|---|
| 1 | `ipconfig /all` | DHCP on, address in 192.168.174.0/24, gateway 192.168.174.2 | IP `192.168.174.139`, **`DHCP Enabled: No`**, **`Default Gateway: 192.168.174.1`**, DNS `192.168.174.2` | Two things stand out. Someone set the address by hand, and the gateway is `.1`, while the other machine on this network (Linux, row 2 of its transcript) uses `.2`. This is suspect, but not yet proof. |
| 2 | `ping 192.168.174.131` | replies from the Linux VM on the same network | `Reply from 192.168.174.139: Destination host unreachable` ×4. CMD still reports `Received = 4, Lost = 0 (0% loss)` | **Dead end and a trap.** The "reply" comes from this machine itself: it could not find .131 on the local network at all. CMD counts those error messages as "received", so the 0% loss line is a lie. The Linux VM was running at the time, so "it was switched off" is not the explanation. I did not chase it: the Linux VM was not part of the complaint, and I tested the local network a different way in row 7. The cause is still open (README §5). |
| 3 | `ping 8.8.8.8` | no reply, if it really is the internet | `Request timed out` ×4, 100% loss | Nothing gets out to the internet. This confirms the complaint for this machine. |
| 4 | `nslookup google.com` | maybe fails, if DNS is the problem | `Server: 192.168.174.2`, full list of google.com addresses | **Dead end.** DNS works: the DNS server is on the local network, so it is reachable without the gateway. Names are fine and the problem is getting *out*. |
| 5 | `route print -4` | default route `0.0.0.0 → 192.168.174.2` | `0.0.0.0 0.0.0.0 192.168.174.1`, and under **Persistent Routes** `0.0.0.0 → 192.168.174.1` | All traffic for the outside world is sent to `.1`. "Persistent" means it was written in as a setting, not learned from DHCP. |
| 6 | `ping 192.168.174.1` | no reply: I assumed nothing lives at .1 | **4 replies, <1 ms** | **My assumption was wrong.** Something does answer at `.1`, so the address is not empty. In VMware NAT, `.1` is normally the host PC's own VMnet8 adapter. It is a computer, not a router, so it answers pings but does not forward traffic to the internet. (I did not check this on the host during the session; see README §5.) |
| 7 | `ping 192.168.174.2` | replies | 4 replies, <1 ms | The real NAT gateway is alive and reachable. The local network is fine, which also answers row 2. |
| 8 | `tracert -d -h 3 8.8.8.8` | first hop shows the gateway | hops 1–3: `* * *` | Packets die at the very first hop: the machine at `.1` takes them and sends nothing back. **Cause found: wrong default gateway set by hand (`.1` instead of `.2`).** |

## Fix (admin CMD)

```cmd
netsh interface ipv4 set address name="Ethernet0" source=dhcp
netsh interface ipv4 set dnsservers name="Ethernet0" source=dhcp
ipconfig /renew
ipconfig /all
ping 8.8.8.8
```

I first ran these commands while the fault was live. The fix worked on screen, but my first Export Text of that tab came out as an **empty file**. I then rebooted (rows 14–15 below) and **ran the same five commands again in admin CMD to capture their output**. That second run is the one in `ticket3-windows-fix.txt`. The file itself shows it was taken after the reboot: build `26300.10251` (post-update, the same as the reboot file) and a lease renewed later than the one in the reboot file (expires 23:49:27 vs 23:38:29). The rows below are that second run, and I describe them as what they are.

| # | Command | What I expected | What I got | What I concluded |
|---|---|---|---|---|
| 9 | `netsh interface ipv4 set address name="Ethernet0" source=dhcp` | no output | `DHCP is already enabled on this interface.` | Expected on a second run: the first fix had already switched the address to DHCP **and it survived the reboot**. Windows refuses to "re-enable" it. |
| 10 | `netsh interface ipv4 set dnsservers name="Ethernet0" source=dhcp` | no output | no output | DNS is set to come from DHCP as well. Note that `ipconfig` alone cannot show whether DNS is static or from DHCP (see README §5). |
| 11 | `ipconfig /renew` | a new lease with gateway `.2` | `IPv4 192.168.174.139`, `Default Gateway 192.168.174.2` | DHCP answers and hands out the correct gateway. |
| 12 | `ipconfig /all` | `DHCP Enabled: Yes`, gateway `.2`, DNS `.2` | `DHCP Enabled: Yes`, `Default Gateway: 192.168.174.2`, `DHCP Server: 192.168.174.254`, `DNS Servers: 192.168.174.2` | The configuration now matches what the network provides. Nothing is typed in by hand. |
| 13 | `ping 8.8.8.8` | replies | 4/4 replies, 81–82 ms | Internet works. |

## After reboot (`shutdown /r /t 0`)

These rows were taken **before** the second run of rows 9–13. They are the first check after the original fix plus a restart.

| # | Command | What I expected | What I got | What I concluded |
|---|---|---|---|---|
| — | `шзсщташп .фдд` | — | `'шзсщташп' is not recognized...` | Typo: I typed `ipconfig /all` with the Russian keyboard layout. Left in because it really happened. |
| 14 | `ipconfig /all` | `DHCP Enabled: Yes`, gateway `.2` | `DHCP Enabled: Yes`, `Default Gateway: 192.168.174.2`, `DHCP Server: 192.168.174.254`, lease obtained 23:08:29, DNS `192.168.174.2` | The settings now come from the network's DHCP server and survived the restart. |
| 15 | `ping 8.8.8.8` | replies | 4/4 replies, 80–87 ms | **Fixed, and the fix survives a reboot.** |

Side note: the build number changed from `26300.9974` (diagnosis file) to `26300.10251` (reboot and fix files). Windows installed an update during the restart. It did not affect the network, but it is exactly the kind of quiet change that makes "it worked on Friday" true.

## Path taken

Configuration first (`ipconfig /all`), then a test of each layer outward: local network → internet → DNS → routing table → each candidate gateway → trace.
The wrong turns were row 2 (a misleading ping result), row 4 (DNS, which was fine) and row 6 (I assumed `.1` was an empty address; it was not, and that changed my explanation from "the gateway does not exist" to "the gateway is a machine that does not route").
