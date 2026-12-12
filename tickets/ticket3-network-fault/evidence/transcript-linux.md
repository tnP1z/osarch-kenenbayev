# Transcript — Linux (lab01-ubuntu, bash)

Machine: Ubuntu Server 26.04.1 LTS, interface `ens33`, VMware NAT (VMnet8).
Recorded with `script -q ~/ticket3-linux.txt` on 2026-12-12, 15:18–16:00 UTC (20:18–21:00 Almaty).
Raw recording: [evidence/ticket3-linux.txt](evidence/ticket3-linux.txt) · readable copy without colour codes: [evidence/ticket3-linux-clean.txt](evidence/ticket3-linux-clean.txt).

Symptom at the start: "the internet is broken".

| # | Command | What I expected | What I got | What I concluded |
|---|---|---|---|---|
| 1 | `ip addr` | `ens33` UP with an address in 192.168.174.0/24 | `ens33` UP, `inet 192.168.174.131/24 ... dynamic` | The card is up and DHCP answered. Layers 1–2 are fine and the address is not the problem. |
| 2 | `ip route` | `default via 192.168.174.2` | `default via 192.168.174.2 dev ens33 proto dhcp` | A default route exists and came from DHCP, so routing is not the problem. |
| 3 | `ping -c 3 192.168.174.2` | replies from the gateway | 3/3 received, 0.3–1.5 ms | The gateway is reachable, so the local network works. |
| 4 | `ping -c 3 8.8.8.8` | replies if the internet works | 3/3 received, ~84 ms | **The internet works by IP address.** "Internet broken" is not literally true, and the fault is above routing. |
| 5 | `ping -c 3 google.com` | replies | `Temporary failure in name resolution` | Only **names** fail, so the fault is in DNS (turning names into addresses). |
| 6 | `cat /etc/resolv.conf` | the DNS server the machine uses | `nameserver 127.0.0.53` plus a "managed by systemd-resolved, do not edit" header | **Dead end.** 127.0.0.53 is the local systemd-resolved stub, not the real upstream server. This file cannot show which server is wrong, but its header points to `resolvectl status`. |
| 7 | `resolvectl status` | `DNS Servers: 192.168.174.2` (the VMware NAT DNS) | `Current DNS Server: 10.99.99.99`, `DNS Servers: 10.99.99.99` on ens33 | The machine asks a DNS server that is **not** the one the network provides. |
| 8 | `ping -c 2 10.99.99.99` | probably no reply | 2 sent, 0 received, 100% loss | Nothing answers at that address, so every name lookup goes nowhere. That explains row 5. |
| 9 | `ls -la /etc/netplan/` | only the installer file `00-installer-config.yaml` | `00-installer-config.yaml` (Oct 17) **and** `60-office.yaml` (**Dec 12 15:16**) | A second config file appeared recently. Netplan reads files in name order and `60-` overrides `00-`. This matches "it worked on Friday". |
| 10 | `sudo cat /etc/netplan/60-office.yaml` | DNS settings | First attempt: `Authentication failed` (I mistyped the password). Second attempt: `dhcp4-overrides: use-dns: false`, `dhcp6-overrides: use-dns: false`, `nameservers: addresses: [10.99.99.99]` | **Cause found.** The file tells the machine to ignore the DNS server offered by DHCP and use 10.99.99.99 instead, which does not exist. |
| 11 | `sudo rm /etc/netplan/60-office.yaml` | no output | no output | I removed the override file rather than editing it, so the machine goes back to the single installer config (DHCP for everything). |
| 12 | `sudo netplan apply` | no errors | no output | The config was regenerated and applied. |
| 13 | `resolvectl status` | `DNS Servers: 192.168.174.2` | `DNS Servers: 192.168.174.2` | DNS now comes from DHCP again. |
| 14 | `ping -c 3 google.com` | replies | `google.com (142.251.20.102)`, 3/3 received | **Fixed.** Names resolve and the internet works. |
| — | `exit`, then `sudo reboot` | — | recording stopped; VM rebooted | A fix that only works until reboot is not a fix. |
| 15 | `script -q -a ~/ticket3-linux.txt`, then `resolvectl status \| grep "DNS Servers"` | `192.168.174.2` | `DNS Servers: 192.168.174.2` | After a reboot the setting held, because the cause (the file) is gone, not just patched in memory. |
| 16 | `ping -c 3 google.com` | replies | 3/3 received, ~77 ms | **The fix survives a reboot.** |

## Path taken

Address → route → gateway → internet by IP → names → DNS server → where that DNS server comes from.
Each step tested one layer. The first failure was at name resolution, so everything below DNS was ruled out with evidence before I looked at configs. The wrong turn was row 6: `/etc/resolv.conf` is where DNS lived on older systems, but on Ubuntu it only points at the local stub.
