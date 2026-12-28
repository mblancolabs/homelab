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
| T-011 | Lab baseline static checks | Strict `make check` on examples |
| T-012 | Lab baseline idempotence | Clean second apply; no exposure |
| T-013 | SSH bootstrap and rollback | Key-only SSH; console/sudo retained |
| T-014 | Bootstrap helper unit tests | Helper safety and private outputs |
| T-015 | debian_base VM apply, idempotence | First apply; clean second apply |
| T-016 | debian_base Molecule/QEMU run | Apply, idempotence, state, drift |

Environments and conditions:

- Workstation/CI: T-001, T-011 and T-014 (examples and temporary local files
  only; no live host or VM).
- Debian VM: T-002, T-004; VM/isolated lab: T-003.
- Lab/physical: T-005; VM then physical: T-006.
- Lab: T-007; test account: T-008; isolated target: T-009; VM/physical: T-010.
- Disposable Debian VM (T-012): requires a fresh snapshot and explicit
  approval. The revised T-013 administration path is completed;
  day-to-day applies use a human key and passworded sudo, not the restricted
  automation account.
- Disposable Debian VM (T-013): revised policy completed. Follow
  `docs/change-plans/ssh-lab-integration-test.md`. Required evidence includes
  fresh human and automation key logins, rejected password-only SSH attempts,
  successful post-apply human console login and sudo, legacy sudoers removal,
  a zero-change second apply and verified rollback. The 2026-12-26 run tested
  the superseded password-lock policy and is retained only as historical
  evidence.
- Local shell tests (T-014): generate real temporary Ed25519 keys; prove helper
  generation returns a usable key file, forced replacement removes stale keys,
  malformed keys fail, preseed output is `0600`, and default packages include
  `python3`/`python3-apt`. These tests do not build or boot an ISO.
- Disposable Debian VM (T-015): requires the completed revised T-013
  administration path, a fresh snapshot and explicit approval. Follow
  `docs/change-plans/debian-base-lab-integration-test.md`. Run only the
  tagged `debian_base` role through the human key plus passworded sudo
  path and record sanitized evidence under `tests/integration/`.
- Automated disposable QEMU/KVM scenarios (T-016): the main `qemu` scenario
  (`make integration-debian-base`) runs both locally (after explicit human
  approval for the first local VM run) and in hosted disposable CI
  (`.github/workflows/integration.yml`); the drift-repair and negative
  timezone scenarios (`integration-debian-base-drift` /
  `integration-debian-base-negative`) remain local-only for now. The shared
  harness is described in ADR-014 and
  `tests/integration/qemu/README.md`; static checks never start a VM.

## Results

- T-002 (Podman + Quadlet unit lifecycle): passed on the disposable QEMU/KVM
  Debian 13 VM after a lab-only `network-online.target` workaround. Evidence:
  [`integration/podman-quadlet-results.md`](integration/podman-quadlet-results.md).
  Reboot persistence was observed in that environment; the workaround activates
  the target but is not a general network-readiness guarantee. Physical
  acceptance was not performed.
- T-013 (revised policy): completed. The 2026-12-26 historical lock-policy run
  remains superseded evidence in the change plan.
- T-014 and current static checks: record exact commands/results in the change
  completion report; static and unit success is not VM integration evidence.
- T-015 (debian_base VM apply, idempotence and rollback): completed on
  2026-12-27 with explicit approval per the change plan. Evidence:
  [`integration/debian-base-results.md`](integration/debian-base-results.md).
  T-015 remains the human-approved evidence trail for the private lab
  inventory and is not replaced by T-016.
- T-016 (automated disposable QEMU/KVM scenario): passed on 2026-12-28 with
  explicit approval for the first local VM run. Evidence:
  [`integration/debian-base-molecule-results.md`](integration/debian-base-molecule-results.md).
  Covers the main `debian_base` scenario (first apply, idempotence with
  `changed=0`, full state verification, scoped destroy), the drift-repair
  scenario and the negative timezone scenario. The main `qemu` scenario
  additionally runs in hosted disposable CI; hosted-run evidence is recorded
  in the same results file. T-015 remains the human-approved record for the
  private lab inventory.
