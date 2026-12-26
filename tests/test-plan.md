# Initial test plan

| ID | Scenario | Expected result |
| --- | --- | --- |
| T-001 | Ansible syntax/static checks | Parse and lint; no deployment |
| T-002 | Podman + Quadlet lifecycle | Start/stop and reboot survival |
| T-003 | VPN disconnect | No WAN/external DNS |
| T-004 | NFS unavailable | No start/write into empty mount |
| T-005 | Storage server offline | Dependency failure; clean recovery |
| T-006 | Encrypted volume missing | Fail closed; no plaintext |
| T-007 | Tunnel disconnect | Alert; no inbound exposure |
| T-008 | Backup auth/quota failure | Non-zero, alert; remote intact |
| T-009 | Restore backup | Restored files match |
| T-010 | Disk capacity threshold | Alert before failure |
| T-011 | Lab baseline static checks | `make check` on examples |
| T-012 | Lab baseline idempotence | Clean second apply; no exposure |

Environments and conditions:

- Workstation/CI: T-001, T-011 (example inventory only; no live host or VM).
- Debian VM: T-002, T-004; VM/isolated lab: T-003.
- Lab/physical: T-005; VM then physical: T-006.
- Lab: T-007; test account: T-008; isolated target: T-009; VM/physical: T-010.
- Disposable Debian VM (T-012): requires a fresh snapshot and explicit
  approval; the second apply must report no unintended changes, and no
  firewall, storage or network exposure changes may occur.

## Results

- T-002 (Podman + Quadlet unit lifecycle): passed on the disposable QEMU/KVM
  Debian 13 VM after a lab-only `network-online.target` fix. Evidence and
  limits:
  [`integration/podman-quadlet-results.md`](integration/podman-quadlet-results.md).
  Reboot persistence was verified; physical acceptance was not.
