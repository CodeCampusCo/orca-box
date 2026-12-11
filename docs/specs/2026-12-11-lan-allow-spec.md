# LAN allow list for the VM

Date: 2026-12-11. Owner-approved direction.

## Problem

`orca_isolation` drops every connection the VM opens toward private ranges and the host's LAN prefixes. Some projects need the VM to reach one device on the LAN (first case: a desk robot serving a WebSocket on one TCP port). The owner wants a general way to open such holes that:

- puts no address, port or device name in this public repo;
- does nothing when unused;
- survives reboots, firewall reloads and `setup-host.sh` reruns;
- can be changed without rebooting the host or restarting the VM;
- can be restored on a rebuilt host by copying one file back.

## Design

- A host-local file `/etc/orca-fw/lan-allow`, root-owned, never written by the scripts. One entry per line: `<IPv4 address> <TCP port>`. `#` starts a comment; blank lines are ignored.
- `orca-isolation.nft` gains a set `lan_allow { type ipv4_addr . inet_service; }` and, in the forward chain right after `ct state established,related accept` and before the drops, `ip daddr . tcp dport @lan_allow ct state new counter accept`. The set is recreated empty with the table on every load.
- `orca-fw-load.sh` reads the file if it exists and adds its entries to the set inside the same `nft -f -` transaction as the table, so there is no window without the entries.
- The whole file is read and checked before any nft text is produced. After stripping comments and surrounding space, a line must be exactly two fields matching `^[0-9]{1,3}(\.[0-9]{1,3}){3}$` and `^[0-9]{1,5}$`, then range-checked in base 10 (`10#`): octets 0-255, port 1-65535. A last line without a newline is still read. A bad line makes the loader print it and exit non-zero before calling `nft`, so the current rules stay as they are. No unchecked text ever reaches nft.
- Only VM-opened TCP to the listed address and port passes. Nothing opens toward the VM or the host; `orca_input` is unchanged. IPv6 and UDP are out of scope until a case needs them.

## Operating it

- Change: edit the file, then `sudo systemctl reload orca-fw`. Never `restart` (it restarts multipassd and the VM through `Requires=`).
- A bad file fails the reload and keeps the old rules; `systemctl reload` does not print the loader's message, the bad line shows in `journalctl -u orca-fw`. A bad file at boot fails `orca-fw`, so multipassd and the VM do not start: always reload after editing, before any reboot. To recover from such a boot, fix the file, then `sudo systemctl start orca-fw snap.multipass.multipassd` (reload fails on an inactive unit).
- List only LAN device addresses. The host's own addresses cannot be opened this way: the isolation input chain still drops them. Never list a tailnet address (100.64.0.0/10): it would let the VM reach tailnet devices.
- A pair listed twice is added once.
- Removing an entry blocks new connections at once; connections already open continue until they close.
- Rebuild: copy the owner's saved file to `/etc/orca-fw/lan-allow`, then run or reload as usual. The owner keeps the copy outside this repo.

## Docs to change

- `docs/specs/2026-11-03-design.md`: Isolation bullet mentions the allow list.
- `RUNBOOK.md`: how to add or change an entry and reload; restoring the file in set-up/migrate.
- `plugins/orca-box/skills/orca-box/SKILL.md` section 7: the VM reaches no LAN device unless the owner has listed it on the host; agents ask the owner instead of working around it.

## Test (on the box, owner types sudo)

1. `bash -n setup-host.sh`; rerun `setup-host.sh`; with no file the load prints as before and the VM still cannot reach the LAN gateway.
2. Add `<gateway> 80` (or another LAN device with an open TCP port), reload: `nc -zvw3 <gateway> 80` from the VM connects; port 53/TCP to the same address and another LAN address still time out; the rule's counter rises.
3. Add a malformed line, reload: reload fails with the line shown, previous rules still listed by `nft list table inet orca_isolation`.
4. Empty the file, reload: the gateway is blocked again.
5. Not tested unless the owner asks: reboot with an entry present (same loader path as start).
