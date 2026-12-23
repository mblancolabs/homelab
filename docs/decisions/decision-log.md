# Decision log

Use one ADR per decision under this directory. Do not treat proposals as settled decisions.

| ID | Topic | Current status | Required evidence / next action |
|---|---|---|---|
| ADR-001 | OS release and install profile | Proposed: Debian stable, minimal server. Debian 13 lab VM install/preseed path is validated for disposable labs only. | Confirm target hardware support, boot/firmware/storage layout, and production install/LUKS profile before any physical deployment |
| ADR-002 | Container runtime | Decided: Podman; validated on Debian 13 QEMU lab (Podman 5.4.2) | Evidence: `tests/integration/podman-quadlet-results.md` |
| ADR-003 | Container lifecycle | Decided: systemd + Quadlet; generator and reboot persistence validated in QEMU lab | Rootless unit lifecycle evidence: `tests/integration/podman-quadlet-results.md` |
| ADR-004 | Rootless vs rootful services | Accepted for lab baseline: rootless-first; remaining QEMU tests deliberately skipped | Ports/NFS/devices/rootful exceptions remain open; validate on real workloads and physical hardware when available. Physical NUC-class test host is fallback if blocking. Production hardening still open. |
| ADR-005 | VPN enforcement | Open (blocked on hardware/network/provider discovery) | Verify gateway model/features; compare with Podman shared network namespace; prove fail-closed for IPv4/IPv6/DNS |
| ADR-006 | VLAN IDs/subnets/firewall | Open (blocked on hardware/network discovery) | Reconcile with actual gateway and network configuration; do not invent IDs/subnets |
| ADR-007 | LUKS unlock and recovery | Open (blocked on hardware/recovery design) | Define boot unlock, recovery media, key custody and restore drill |
| ADR-008 | Off-site backup provider retention | Open (blocked on data-class/provider discovery) | Confirm WebDAV/rclone behavior, source paths, retention and restore; keep no-remote-delete default |
| ADR-009 | Cloudflare Tunnel placement/access | Open (blocked on service/access discovery) | Define services, Zero Trust policies, credentials and failure monitoring |
| ADR-010 | Monitoring/notifications | Proposed (blocked on service/hardware discovery) | Verify Monit, Glances, Uptime Kuma and Pushover requirements |
| ADR-011 | Lab baseline automation scope | Accepted for disposable lab VM only; see `ADR-011-lab-baseline-automation-scope.md` | Implement generic parameterized role/playbook; validate static checks + VM idempotence; keep production/hardware concerns out of scope |

## ADR template

Copy this into a new `ADR-NNN-short-title.md` file:

```markdown
# ADR-NNN: Title

- Status: Proposed | Accepted | Rejected | Superseded
- Date:
- Owners:

## Context
## Decision
## Alternatives considered
## Consequences
## Security and recovery implications
## Validation required
```
