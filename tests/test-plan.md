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
| T-013 | SSH bootstrap and rollback | Key-only; idempotent; rollback verified |

Environments and conditions:

- Workstation/CI: T-001, T-011 (example inventory only; no live host or VM).
- Debian VM: T-002, T-004; VM/isolated lab: T-003.
- Lab/physical: T-005; VM then physical: T-006.
- Lab: T-007; test account: T-008; isolated target: T-009; VM/physical: T-010.
- Disposable Debian VM (T-012): requires a fresh snapshot and explicit
  approval; the second apply must report no unintended changes, and no
  firewall, storage or network exposure changes may occur. Paused: the VM has
  no provisioned SSH key or private inventory. The approved first-time SSH
  bootstrap design is ADR-012; T-012 can resume only after a fresh
  key-provisioned install or separately approved console/OOB step, a private
  inventory, and explicit human approval.
- Disposable Debian VM (T-013, executed 2026-12-26 under approval
  `T-013-LAB`; see `docs/change-plans/ssh-lab-integration-test.md` section 9
  for the execution record): prerequisites were met with a fresh
  powered-off qcow2 snapshot, a verified QEMU GUI/VNC console, generated
  per-admin Ed25519 key pairs outside Git (the automation key was generated
  by the role during its first run), a private inventory and
  `group_vars/ssh_access.yml`, and explicit high-risk human approval.
  Validated with `sshd -t`, the handler `sshd -T` policy assert, a
  successful key-only login, a rejected password login (running `sshd`
  offers `publickey` only), scoped `sudo` behavior (exactly one
  `NOPASSWD usermod -L <admin>` rule), a clean second apply for both phases
  and a verified snapshot rollback (exported to a copy and probed without
  touching the live VM). Static checks did not satisfy T-013 by themselves;
  no production acceptance is claimed. Remaining with the approver: a
  console check that the locked admin password is refused.

## Results

- T-002 (Podman + Quadlet unit lifecycle): passed on the disposable QEMU/KVM
  Debian 13 VM after a lab-only `network-online.target` fix. Evidence and
  limits:
  [`integration/podman-quadlet-results.md`](integration/podman-quadlet-results.md).
  Reboot persistence was verified; physical acceptance was not.
