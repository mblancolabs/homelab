# T-016: debian_base automated Molecule/QEMU/KVM scenario results

- Status: Passed (first approved local VM run; re-run after both review
  rounds on PR #18)
- Date: 2026-12-28
- Related: GitHub issues #13, #3, #14; ADR-013, ADR-014;
  `tests/integration/qemu/README.md`
- Code under test: `feat/13-molecule-qemu-test-harness` at 440b495 (includes
  all PR #18 review fixes; `roles/debian_base` unchanged by this work)

## Approval

The first host-changing local VM run of the new harness was explicitly
approved by the repository owner before any `make integration-*` or Molecule
create/converge/test command was executed. The run used only this machine's
disposable guests; no production host, private lab inventory, physical disk,
SSH policy, firewall, storage or network configuration was touched.

## Environment

- Controller: Debian WSL2 workstation (kernel
  `6.18.58.1-microsoft-standard-WSL2`), user in the `kvm` group.
- QEMU 10.0.13, qemu-img 10.0.13; KVM acceleration required by the harness
  (no TCG fallback implemented or used).
- ansible-core 2.22.1, Molecule 26.11.1 (pinned in
  `requirements-dev.txt`).
- Guest image: official Debian 13 genericcloud amd64, versioned release
  20261217-2695, downloaded once from
  `https://cloud.debian.org/images/cloud/trixie/20261217-2695/` and
  verified against the pinned SHA-512 digest before any guest was created.
  The verified image is cached read-only; every guest boots a fresh qcow2
  overlay on it.
- Guest facts observed: Debian GNU/Linux 13 (trixie), genericcloud image
  with `unattended-upgrades`, `systemd-timesyncd`, `cloud-init`,
  `openssh-server`, `sudo` and `python3` already present, timezone already
  `Etc/UTC`, no firewall tooling installed.
- Each scenario booted exactly one guest: one qcow2 overlay disk plus a
  read-only NoCloud seed ISO, user-mode networking with SSH forwarded to a
  dynamically allocated `127.0.0.1` port only, ephemeral Ed25519 key and
  seed generated at runtime outside Git, per-scenario runtime directory with
  PID file, monitor socket and console log, destroyed afterwards.

## Commands

Static and unit validation (no VM contact):

```bash
make check                       # pass: yaml, ansible-syntax, ansible-lint,
                                 # bash-syntax, shellcheck, markdown, unit,
                                 # actionlint, secret-scan
```

The `unit` target includes `tests/unit/test-qemu-lifecycle.sh` (72 passing
localhost-only checks with mocked commands and a fake `/proc`: digest
mismatch refusal, KVM required, path containment, runtime-base and
ownership-marker refusals, scoped idempotent destroy, foreign/reused-PID
refusal, SIGTERM-failure and SIGTERM-race teardown handling, PID-reuse
refusal before the SIGKILL fallback, symlink safety, `make -n check`
never mentions Molecule/QEMU).

Approved local VM runs (each command boots one guest and destroys it,
including on failure via `molecule --destroy=always`):

```bash
make integration-debian-base             # exit 0
make integration-debian-base-drift       # exit 0
make integration-debian-base-negative    # exit 0
```

## Results (main scenario, `make integration-debian-base`)

Sequence: destroy (no-op) -> create -> prepare -> converge -> idempotence ->
verify -> destroy. All actions successful; guest destroyed at the end.

- Create: image digest verified, runtime directory marked harness-owned,
  NoCloud seed built, overlay created, guest booted with KVM, SSH waited
  for on the loopback forward.
- Prepare: SSH connectivity, `python3` present, pre-apply evidence
  recorded: vendor hashes, `dpkg --verify` output for
  `unattended-upgrades` and `systemd`, the full installed package set,
  and scope evidence (sshd config and effective `sshd -T`, `lsblk`,
  `findmnt /`, `ip -brief address`, `ip route`).
- Converge (first apply): `ok=31 changed=6 failed=0 skipped=2`. Changed
  tasks: journald drop-in directory, journald drop-in (plus the one
  journald restart handler), managed unattended-upgrades configuration,
  plus the run-marker bookkeeping on the controller. Packages were already
  present (genericcloud image), the timezone was already `Etc/UTC`, and the
  APT timers were already enabled and active, so those tasks reported no
  change.
- Idempotence (second apply): `ok=28 changed=0 failed=0`; Molecule reported
  the idempotence step successful.
- Verify: 51 tasks, `changed=0 failed=0`. All assertions passed:
  - Debian 13 detected;
  - effective timezone equals the configured `Etc/UTC`;
  - `NTPSynchronized=yes` reached within the bounded retry window;
  - `systemd-timesyncd`, `unattended-upgrades.service`, `apt-daily.timer`
    and `apt-daily-upgrade.timer` enabled and active;
  - baseline packages present; must-remain packages present;
  - the installed package set after the apply differs from the pre-apply
    capture by zero packages (no removals at all, against an empty
    explicit-removal allowlist);
  - `/var/log/journal` (root:systemd-journal, 2755), both managed drop-ins
    present with root:root 0644;
  - effective journald config: `Storage=persistent`, `SystemMaxUse=256M`;
  - effective APT config: `Update-Package-Lists "1"`,
    `Unattended-Upgrade "1"`, the full flattened
    `Unattended-Upgrade::Origins-Pattern` values exactly equal to the two
    reviewed Debian security patterns (missing, extra, duplicated or
    differently written origins would fail), `Automatic-Reboot "false"`,
    `Automatic-Reboot-WithUsers "false"`, `Remove-Unused-Dependencies
    "false"`, `Remove-New-Unused-Dependencies "false"`,
    `Remove-Unused-Kernel-Packages "false"`;
  - vendor-managed files unchanged: `dpkg --verify` output (rc and stdout)
    for `unattended-upgrades` and `systemd` byte-identical pre/post apply
    and `/etc/systemd/journald.conf` hash unchanged;
  - scope evidence byte-identical before/after (no SSH, storage, mount or
    network change); `nftables`, `ufw` and `firewalld` not installed;
  - guest boot ID unchanged across the whole run (no reboot);
  - journald main PID unchanged after the no-op idempotence apply (no
    restart).
- Destroy: successful (ownership marker and runtime-base containment
  proven); no QEMU processes remained afterwards.

## Results (drift-repair scenario, `make integration-debian-base-drift`)

- First apply and idempotence behaved as in the main scenario
  (`changed=0` on the second apply).
- `side_effect` deliberately drifted the declared state
  (`ok=5 changed=5`): timezone set to another valid zone, both managed
  drop-ins removed, `systemd-timesyncd` and both APT timers disabled and
  stopped.
- Verify re-applied the role (`ok=70 changed=6`, the repair changes) and
  all assertions passed: timezone restored to `Etc/UTC`, units re-enabled
  and active, both drop-ins recreated, installed package set unchanged,
  vendor files and `dpkg --verify` results still identical, scope evidence
  still byte-identical.

## Results (negative scenario, `make integration-debian-base-negative`)

- Converge attempted the role with the well-formed but nonexistent timezone
  `Etc/Nowhere`; the role's preflight failed exactly as designed and the
  rescue asserted the failure in the exact expected task
  ("Assert the configured timezone exists on this host") with the exact
  reviewed message ("does not resolve to a regular file under
  /usr/share/zoneinfo"), so no other failure could satisfy the scenario
  (`rescued=1`, `changed=0` in that play).
- Verify proved the failure happened before any change: timezone not set to
  the invalid value, no managed drop-in or drop-in directory created, and
  vendor hashes plus scope evidence identical to the pre-apply capture.
  The two skipped tasks are the vendor `dpkg --verify` comparison, which
  the scenario declares with an empty vendor-package list (the package
  proof for the negative case is that nothing changed at all).

## Iterations during the approved window

The first runs of each scenario exposed harness defects (not role defects),
each fixed and re-run to the passing state recorded above:

- `instance_config.yml` must be a top-level YAML list for the delegated
  driver, and the scenario name comes from the `MOLECULE_SCENARIO_NAME`
  environment variable rather than the inventory.
- Looped tasks evaluate `failed_when` against the aggregate register, so
  the fragments use query-then-assert task pairs.
- Ansible does not process backslash escapes in Jinja string literals, so
  `split("\n")` never splits; APT assertions now use multiline `(?m)`
  regexes and the evidence files are JSON lists.
- `dpkg-query` exits 0 with status `un` for packages unknown to dpkg, so
  not-installed assertions check the status string rather than the exit
  code.
- The drift `side_effect` play loads the role defaults explicitly, and the
  negative scenario catches the expected role failure with block/rescue
  (`ignore_errors` does not cascade into included tasks).
- One interrupted Molecule run (a Python-level crash before the destroy
  step) left a single running guest; it was terminated individually after
  confirming from its command line that it was that scenario's own
  `homelab-test-qemu` process. Subsequent runs always ended with a clean
  destroy.

## Review fixes and re-runs (PR #18)

The repository-owner reviews of PR #18 raised six findings (two P1, four P2)
and, on re-review of the amended head, two more (one P2, one P3). All are
fixed and validated by fresh full re-runs of all three scenarios after each
round (same commands as above, all exit 0, guests destroyed, no leftover
QEMU processes; the final re-run is pinned to 440b495):

- [P1] `vm.sh destroy` could recursively delete an arbitrary directory
  when given one without a `qemu.pid`. Destroy now requires
  `QVM_RUNTIME_BASE` (set by destroy.yml to Molecule's ephemeral
  directory), canonical `realpath` containment within it, a proper
  subdirectory, and the harness ownership marker written at runtime
  directory creation (and idempotently by `qvm boot`). Unmarked, foreign,
  symlinked or outside-base directories are refused, never removed, and a
  missing base fails closed.
- [P1] A failed `SIGTERM` was treated as successful teardown. Teardown now
  succeeds only once the process is confirmed gone; a failed signal
  preserves the runtime state and fails the destroy (benign races are
  detected by re-checking liveness). Unit-tested with a kill seam
  (`QVM_KILL_BIN`), including the failure and exit-race paths.
- [P2] The negative scenario accepted any role failure. The rescue now
  asserts the exact failed task name and the exact reviewed message, and
  the scenario captures and compares scope evidence like the positive
  ones.
- [P2] `qemu_verify_vendor_packages` was declared but never executed. The
  harness now records pre-apply `dpkg --verify` output per vendor package
  in prepare and proves it unchanged post-apply (comparison-based, so
  pre-existing installer-written conffile states are not false positives).
- [P2] Unexpected package removals were only statically allowlisted. The
  harness now captures the full installed package set in prepare and
  proves post-apply that nothing was removed except packages the scenario
  explicitly allowed.
- [P2] APT origin assertions only counted `Debian-Security` substrings.
  They now compare the complete flattened `Origins-Pattern` values against
  the two exact reviewed patterns.

An accidental duplicated assertion block in the negative verifier was also
removed (first review round). Fixes from the re-review of the amended head
(commit 440b495):

- [P2] Ownership was not revalidated before the SIGKILL fallback: a QEMU
  process exiting (and its PID being reused) during the 10-second SIGTERM
  wait could have caused the fallback to signal an unrelated process.
  `qvm_stop_pid` now re-runs the scenario ownership proof immediately
  before the SIGKILL and refuses (never signals, runtime state preserved,
  destroy fails) when the identity changed. Wait-loop tuning was added as
  unit-test seams (`QVM_STOP_TERM_WAIT_STEPS`, `QVM_STOP_KILL_WAIT_STEPS`,
  `QVM_STOP_SLEEP`; production defaults unchanged) so the reuse window is
  testable without real delays, and the unit suite includes a regression
  case that swaps the fake process identity during the wait and asserts
  SIGKILL is never sent.
- [P3] This file previously recorded the drift scenario's final verify
  recap as `changed=0`; the actual recap is `changed=6` (the repair of the
  five deliberately drifted items). Corrected to the recorded value above.

`roles/debian_base` tasks, handlers, defaults and templates were
not changed by any of these fixes.

## Hosted CI evidence (PR #27, issue #14)

- Status: Passed (hosted disposable-VM integration run on a pull request)
- Date: 2026-12-28
- Commit: `bca713a` (branch `feat/14-github-actions-qemu-integration`,
  PR #27); `roles/debian_base` and the shared harness unchanged by this
  work — the change adds `.github/workflows/integration.yml` and
  documentation only.
- Scenario: role `debian_base`, Molecule scenario `qemu`, run via the
  existing `make integration-debian-base` target (no harness or role
  changes), job `molecule-qemu` on a GitHub-hosted `ubuntu-24.04` runner,
  Python 3.13, pinned `requirements-dev.txt` (ansible-core 2.22.1,
  Molecule 26.11.1).
- Workflow run: <https://github.com/mblancolabs/homelab/actions/runs/52378406522>
- Result: success. Sequence: destroy (no-op) -> syntax -> create ->
  prepare -> converge -> idempotence -> verify -> destroy, then the
  workflow's unconditional `molecule destroy` cleanup (no-op) and its
  read-only audit, which found no leftover QEMU processes.
- Play recaps matched the approved local run exactly: create `ok=14
  changed=8` (includes the digest-verified base image download, seed
  build, overlay, boot and KVM check), prepare `ok=11 changed=4`,
  converge `ok=31 changed=6 failed=0 skipped=2`, idempotence `ok=28
  changed=0`, verify `ok=51 changed=0 failed=0`, destroy successful.
- KVM on hosted runners: the first run
  (<https://github.com/mblancolabs/homelab/actions/runs/52377729959>)
  failed the workflow's strict `/dev/kvm` preflight
  ("not readable by this user"): on hosted `ubuntu-24.04` runners the
  device exists and nested virtualization works, but it is `root:kvm
  0660` and the runner user is not in the `kvm` group
  (actions/runner-images #8542/#7670). The fix, applied with owner
  approval, is the udev rule GitHub documents for hosted runners
  (MODE=0666 on the disposable single-job runner only); the strict
  readable/writable preflight remains in place and passed afterwards.
- Timing measured on this run (no image caching implemented): job wall
  time about 2 minutes; the scenario step (download through destroy)
  about 81 seconds; the base image download plus digest verification
  about 5 seconds. Caching was therefore not justified for now and
  remains a possible separate change keyed by the verified digest.
- No artifacts were uploaded: no ephemeral directories, SSH keys,
  NoCloud seeds, console logs, overlays or base images.

### Limits of the hosted-CI evidence

- This was a `pull_request` run only. `push` to `main` and
  `workflow_dispatch` triggers are configured but had not been exercised
  at the time of this record; they will provide their own evidence when
  they first run.
- Only the main `qemu` scenario runs in hosted CI; the drift-repair and
  negative scenarios remain local-only for now.
- Hosted disposable-VM integration is not production readiness,
  physical acceptance, or proof of an actual security-update
  transaction. The manual T-015 path remains the human-approved record
  for the private lab inventory.

## Limits

- Disposable-VM lab integration only. This is not production readiness,
  physical acceptance, or proof of an actual security-update transaction.
- The genericcloud image already contains the role's baseline packages, so
  the first apply did not exercise the package-install code path; the
  "packages installed", "nothing unexpectedly removed" and vendor
  `dpkg --verify` comparisons were still validated. A truly package-less
  base image (for example a minimal netinstall-based image) would be needed
  to exercise installation.
- `podman_base` was not applied; its harness scenario is a follow-up issue.
- The manual T-015 evidence under #3 remains the human-approved record for
  the private lab inventory; this automated harness does not replace it.
- Hosted CI (issue #14) is documented above with its own evidence and
  limits; it covers only the main `qemu` scenario and is disposable-VM
  integration evidence only.
