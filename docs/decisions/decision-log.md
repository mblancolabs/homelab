# Decision log

Use one ADR per decision under this directory. Do not treat proposals as settled
decisions.

| ID | Topic | Status |
| --- | --- | --- |
| ADR-001 | OS/install profile | Proposed: Debian stable, minimal |
| ADR-002 | Container runtime | Decided: Podman (lab 5.4.2) |
| ADR-003 | Container lifecycle | Decided: systemd + Quadlet |
| ADR-004 | Rootless vs rootful | Lab baseline: rootless-first |
| ADR-005 | VPN enforcement | Open (discovery blocked) |
| ADR-006 | VLAN/subnets/firewall | Open (discovery blocked) |
| ADR-007 | LUKS unlock/recovery | Open (recovery design) |
| ADR-008 | Off-site backup | Open (provider discovery) |
| ADR-009 | Cloudflare Tunnel | Open (service discovery) |
| ADR-010 | Monitoring | Proposed (discovery blocked) |
| ADR-011 | Lab baseline scope | Accepted for lab only |
| ADR-012 | SSH bootstrap and admin | Accepted; revised T-013 completed |
| ADR-013 | Debian baseline and OS support | Implemented; lab validated |
| ADR-014 | Disposable QEMU/KVM harness | Accepted; T-016 passed |

Status notes and next actions:

- ADR-001: Debian 13 lab VM install/preseed path is validated for disposable
  labs only. Confirm target hardware support, boot/firmware/storage layout and
  production install/LUKS profile before physical deployment.
- ADR-002: Validated on Debian 13 QEMU lab with Podman 5.4.2. Evidence:
  `tests/integration/podman-quadlet-results.md`.
- ADR-003: Quadlet generator and reboot persistence validated in QEMU lab;
  rootless unit lifecycle evidence in `tests/integration/`.
- ADR-004: Remaining QEMU tests were deliberately skipped. Exceptions for
  ports, NFS, devices and rootful services remain open; validate on real
  workloads and physical hardware when available. A physical NUC-class test
  host is the fallback if blocking. Production hardening remains open.
- ADR-005: Verify gateway model/features; compare with the Podman shared
  network namespace; prove fail-closed for IPv4/IPv6/DNS.
- ADR-006: Reconcile with actual gateway and network configuration; do not
  invent IDs/subnets.
- ADR-007: Define boot unlock, recovery media, key custody and restore drill.
- ADR-008: Confirm WebDAV/rclone behavior, source paths, retention and
  restore; keep the no-remote-delete default.
- ADR-009: Define services, Zero Trust policies, credentials and failure
  monitoring.
- ADR-010: Verify Monit, Glances, Uptime Kuma and Pushover requirements.
- ADR-011: See `ADR-011-lab-baseline-automation-scope.md`. Implement a
  generic parameterized role/playbook; validate static checks and VM
  idempotence; keep production/hardware concerns out of scope. The revised
  ADR-012 T-013 run completed the human key plus passworded-sudo prerequisite;
  any remaining T-012 approvals still apply.
- ADR-012: See `ADR-012-ssh-bootstrap-and-administration.md`. Human admins use
  SSH keys while retaining local passwords for console and sudo. Day-to-day
  Ansible uses human passworded sudo; the key-only automation account has no
  default sudo grant. The old phase-2 lock is removed, host targeting is
  narrowed to `ssh_access`, and controller keys are per-host outside Git. The
  2026-12-26 run is historical evidence for the superseded lock policy only;
  revised T-013 is completed, while production recovery and each execution
  require separate high-risk approval.
- ADR-013: See `ADR-013-debian-baseline-and-os-support.md`. `debian_base` is
  the first OS-specific baseline, initially for Debian 13 disposable lab VMs.
  Ubuntu and Arch require separate implementations, update policies and VM
  evidence. A generic dispatcher is deferred until a second backend exists;
  support does not automatically extend to the installer or other roles.
- ADR-014: See `ADR-014-disposable-qemu-test-harness.md`. The disposable
  local Molecule + QEMU/KVM harness (issue #13) is implemented with
  `debian_base` as its first consumer; hosted CI wiring (issue #14) runs the
  main `qemu` scenario on disposable GitHub-hosted runners, while drift and
  negative scenarios stay local-only, and the manual T-015 path under #3
  remains in force.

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
