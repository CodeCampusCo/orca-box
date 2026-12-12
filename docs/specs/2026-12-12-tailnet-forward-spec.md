# Tailnet forward for VM ports

Date: 2026-12-12. Owner-approved direction.

## Problem

A service running in the VM must be reachable directly from the owner's tailnet devices. Today only Orca and the VM's SSH are forwarded, by fixed proxy units on the host. The owner wants a way to forward any chosen VM TCP port that:

- puts no port number or project name in this public repo;
- does nothing when unused;
- never exposes the port to the LAN;
- survives reboots and `setup-host.sh` reruns;
- can be restored on a rebuilt host from the owner's own notes.

## Design

- `setup-host.sh` writes a systemd template pair on the host, next to the `orca-proxy-*` units, and never enables an instance:
  - `orca-fwd@.socket`: the same `[Unit]` ordering as the `orca-proxy-*` sockets (`DefaultDependencies=no`, after and requiring `orca-fw.service`, conflicting with `shutdown.target`), plus `ConditionPathExists=/etc/orca-fw/lock-lan`. `ListenStream=0.0.0.0:%i`, `FreeBind=true`, `WantedBy=multi-user.target`.
  - `orca-fwd@.service`: requires and follows `orca-fwd@%i.socket` and `orca-fw.service`; runs `systemd-socket-proxyd --exit-idle-time=0 <pin>:%i` with `DynamicUser=yes`, `PrivateTmp=yes`.
  - The pinned VM address is written into the template. When the template changes (for example a new pin after a VM rebuild), the script restarts the instances that are running, so none keeps proxying to an old address.
- The host port equals the VM port. The owner enables one instance per port: `systemctl enable --now orca-fwd@<port>.socket`.
- The socket binds all addresses, like the existing proxies, and relies on `orca_input` to admit only `tailscale0` and loopback. `orca_input` loads only once `/etc/orca-fw/lock-lan` exists, so the condition keeps the socket from listening while the LAN is open.
- `setup-box.sh` adds a VM ufw rule accepting TCP from exactly the host's bridge address (the VM's gateway, the source of every proxied connection) to any port, so the VM side needs no port list. The existing `/24` rule for SSH and Orca stays as it is.
- The list of enabled ports lives only on the host and in the owner's private notes, next to the saved `lan-allow` file.

## Why not DNAT

The design doc ("Reach by proxy, not DNAT") already chose proxies over DNAT for Orca and SSH: DNAT would depend on Tailscale's `ts-forward` accept and on where Multipass's REJECT rules sit, while a proxy needs only the host input table. The same holds here.

## Why not `tailscale serve`

`tailscale serve` forwards to a backend on the host's localhost, so the VM port would still need a host proxy underneath it; it would add a layer, not replace one. Its TLS adds nothing on the tailnet, which WireGuard already encrypts.

## Reachability of a forwarded port

| From | Reaches the service | Why |
| --- | --- | --- |
| Processes in the VM | yes | same machine; the service binds `0.0.0.0` |
| The host | yes | the forward socket, and the VM's ufw admits the bridge address |
| Other VMs on the bridge | no | the host's isolation input chain drops their traffic to the host; the VM's ufw admits only the bridge address for this (a VM that spoofs that address is not stopped; none exists today) |
| Tailnet devices | per the Tailscale ACL | `orca_input` admits all of `tailscale0`; the ACL decides who reaches it |
| LAN | no, while the LAN is locked | `orca_input` drops it, and the socket does not start without `lock-lan`; removing the lock does not stop a running socket, so the recovery steps stop the forwards first |

The service sees every connection as coming from the host's bridge address, so it cannot tell clients apart by address. Every process in the VM can reach it too, so it needs its own authentication.

## Operating it

- The service in the VM binds `0.0.0.0`: not loopback (the proxy connects from the bridge), and not the pinned address (a linger user unit can start before netplan adds it).
- Enable on the host with `sudo systemctl enable --now orca-fwd@<port>.socket`; the owner adds the port to the Tailscale ACL.
- Disable with `sudo systemctl disable --now orca-fwd@<port>.socket`. The service requires the socket, so stopping the socket stops the proxy and ends its open connections.
- Do not pick a port the host itself listens on (22, 2222, 6768, or any other `ss -ltn` shows on the host): the socket would fail to bind.
- Without `lock-lan` the socket's condition fails and it stays inactive; `systemctl status` shows this.
- Rebuild: after `--lock-lan`, re-enable each port from the owner's notes.

## Docs to change

- `RUNBOOK.md`: forwarding a VM port, and the forwards in the LAN recovery step.
- `docs/specs/2026-11-03-design.md`: proxy and VM ufw bullets.

## Tested

On the live box (2026-12-12), one rerun of `setup-host.sh` with the templates new, then a temporary listener on `0.0.0.0` in the VM and one forwarded port: the rerun passed `try-restart` with no instances; the port answered from a tailnet device; it timed out from the LAN address and, from inside the VM, on both the host's bridge and tailnet addresses; `disable --now` stopped socket and service, closed the port and ended an open connection.

## Untested

A second rerun with an instance running (ufw duplicate rule, `try-restart` of a live instance), a reboot with an instance enabled, the condition at boot without `lock-lan`, a fresh VM.
