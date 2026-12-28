# T-016: debian_base automated Molecule/QEMU/KVM scenario results

- Status: Passed (first approved local VM run)
- Date: 2026-12-28
- Related: GitHub issues #13, #3, #14; ADR-013, ADR-014;
  `tests/integration/qemu/README.md`
- Code under test: `feat/13-molecule-qemu-test-harness` at a2e9b21
  (`roles/debian_base` unchanged by this work)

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

The `unit` target includes `tests/unit/test-qemu-lifecycle.sh` (45
localhost-only cases with mocked commands: digest-mismatch refusal, KVM
required, path containment, scoped idempotent destroy, foreign/reused-PID
refusal, symlink safety, `make -n check` never mentions Molecule/QEMU).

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

- Create: image digest verified, NoCloud seed built, overlay created, guest
  booted with KVM, SSH waited for on the loopback forward.
- Prepare: SSH connectivity, `python3` present, pre-apply vendor hashes and
  scope evidence (sshd config and effective `sshd -T`, `lsblk`, `findmnt /`,
  `ip -brief address`, `ip route`) recorded.
- Converge (first apply): `ok=31 changed=6 failed=0 skipped=2`. Changed
  tasks: journald drop-in directory, journald drop-in (plus the one
  journald restart handler), managed unattended-upgrades configuration,
  plus the run-marker bookkeeping on the controller. Packages were already
  present (genericcloud image), the timezone was already `Etc/UTC`, and the
  APT timers were already enabled and active, so those tasks reported no
  change.
- Idempotence (second apply): `ok=28 changed=0 failed=0`; Molecule reported
  the idempotence step successful.
- Verify: 44 tasks, `changed=0 failed=0`. All assertions passed:
  - Debian 13 detected;
  - effective timezone equals the configured `Etc/UTC`;
  - `NTPSynchronized=yes` reached within the bounded retry window;
  - `systemd-timesyncd`, `unattended-upgrades.service`, `apt-daily.timer`
    and `apt-daily-upgrade.timer` enabled and active;
  - baseline packages present; must-remain packages present;
  - `/var/log/journal` (root:systemd-journal, 2755), both managed drop-ins
    present with root:root 0644;
  - effective journald config: `Storage=persistent`, `SystemMaxUse=256M`;
  - effective APT config: `Update-Package-Lists "1"`,
    `Unattended-Upgrade "1"`, exactly two origins, both Debian security
    patterns, no base-suite origin, `Automatic-Reboot "false"`,
    `Automatic-Reboot-WithUsers "false"`, `Remove-Unused-Dependencies
    "false"`, `Remove-New-Unused-Dependencies "false"`,
    `Remove-Unused-Kernel-Packages "false"`;
  - vendor-managed files unchanged (`dpkg --verify` clean for
    `unattended-upgrades` and `systemd`; `/etc/systemd/journald.conf`
    hash unchanged);
  - scope evidence byte-identical before/after (no SSH, storage, mount or
    network change); `nftables`, `ufw` and `firewalld` not installed;
  - guest boot ID unchanged across the whole run (no reboot);
  - journald main PID unchanged after the no-op idempotence apply (no
    restart).
- Destroy: successful; no QEMU processes remained afterwards.

## Results (drift-repair scenario, `make integration-debian-base-drift`)

- First apply and idempotence behaved as in the main scenario
  (`changed=0` on the second apply).
- `side_effect` deliberately drifted the declared state
  (`ok=5 changed=5`): timezone set to another valid zone, both managed
  drop-ins removed, `systemd-timesyncd` and both APT timers disabled and
  stopped.
- Verify re-applied the role (`ok=63 changed=6`) and all assertions passed:
  timezone restored to `Etc/UTC`, units re-enabled and active, both
  drop-ins recreated, vendor files still untouched, scope evidence still
  byte-identical.

## Results (negative scenario, `make integration-debian-base-negative`)

- Converge attempted the role with the well-formed but nonexistent timezone
  `Etc/Nowhere`; the role's preflight failed exactly as designed
  ("does not resolve to a regular file under /usr/share/zoneinfo") and the
  failure was rescued by the scenario (`rescued=1`, `changed=0` in that
  play).
- Verify proved the failure happened before any change: timezone not set to
  the invalid value, no managed drop-in or drop-in directory created, and
  vendor hashes plus scope evidence identical to the pre-apply capture.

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

## Limits

- Disposable-VM lab integration only. This is not production readiness,
  physical acceptance, or proof of an actual security-update transaction.
- The genericcloud image already contains the role's baseline packages, so
  the first apply did not exercise the package-install code path; the
  "packages installed" and "nothing unexpectedly removed" assertions were
  still validated. A truly package-less base image (for example a minimal
  netinstall-based image) would be needed to exercise installation.
- `podman_base` was not applied; its harness scenario is a follow-up issue.
- The manual T-015 evidence under #3 remains the human-approved record for
  the private lab inventory; this automated harness does not replace it.
- GitHub Actions integration is deferred to issue #14.
