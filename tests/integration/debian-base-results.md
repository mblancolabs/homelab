# T-015: debian_base disposable VM validation results

- Status: Completed
- Date: 2026-12-27
- Change plan:
  `docs/change-plans/debian-base-lab-integration-test.md`
- Code under test: `roles/debian_base` merged in 1453535; main at the
  start of execution: d1f1295
- Related: ADR-013, issues #3, #13, #14

## Environment

- Disposable QEMU/KVM Debian 13 (trixie) VM: UEFI/OVMF, single virtio
  disk (32 GiB: EFI, ext4 root, swap), user-mode NAT with a
  loopback-bound SSH forward.
- Fresh post-install state restored for this run. Administration used
  the T-013 human key plus passworded sudo path throughout.
- The approved timezone value was supplied in the private, untracked
  group vars and was already configured on the VM; it is not reproduced
  here.
- Applies were executed by the human operator with
  `--ask-become-pass` (option A in the change plan). Read-only evidence
  was collected with `ansible` ad-hoc `script` tasks.

## Commands

- `bash /tmp/opencode/run-t015.sh evidence` (pre-apply, read-only)
- `bash /tmp/opencode/run-t015.sh apply` (apply 1, apply 2, post-apply
  evidence)
- `bash /tmp/opencode/run-t015.sh evidence` (post-rollback, read-only)
- Evidence content: `/etc/os-release`, `timedatectl`, full
  `dpkg-query` package inventory, filtered `apt-config dump`, journald
  state, unit states, `lsblk`/`findmnt`, filtered `sshd -T`,
  `nft list ruleset` (root scope checks via become).

## Results

Pre-apply baseline:

- Debian 13 (trixie); approved timezone already configured; clock
  `synchronized: no`, NTP `n/a`; `systemd-timesyncd` and
  `unattended-upgrades` not installed; `/var/log/journal` present with
  effective `#Storage=auto` and no size cap; APT daily timers enabled
  and active; default sshd policy; empty nft ruleset.

Apply #1 (`ok=24 changed=5 failed=0 skipped=2`), changed tasks only:

- Install the baseline packages; create the journald drop-in
  directory; apply the journald drop-in (plus the journald restart
  handler); apply the managed unattended-upgrades configuration.
- Packages added (role list plus dependencies): `unattended-upgrades`,
  `systemd-timesyncd`, `gir1.2-girepository-2.0`, `gir1.2-glib-2.0`,
  `libgirepository-1.0-1`, `python3-dbus`, `python3-distro-info`,
  `python3-gi`, `xz-utils`. No packages removed.
- Effective APT configuration: `Update-Package-Lists "1"`,
  `Unattended-Upgrade "1"`, origins restricted to the two Debian
  security patterns (no base-suite origin), `Automatic-Reboot "false"`,
  `Automatic-Reboot-WithUsers "false"`, `Remove-Unused-Dependencies
  "false"`, `Remove-New-Unused-Dependencies "false"`,
  `Remove-Unused-Kernel-Packages "false"`.
- Journald effective configuration: `Storage=persistent`,
  `SystemMaxUse=256M`.
- Time: approved timezone retained; `System clock synchronized: yes`;
  NTP service active.
- Units: `systemd-timesyncd`, `unattended-upgrades.service` and both
  APT timers enabled and active.

Scope checks:

- `sshd -T` and `nft list ruleset` byte-identical before and after;
  disks and mounts unchanged. No SSH, storage, firewall, network, VPN
  or application change.

Idempotence:

- Apply #2 of the identical command: `ok=23 changed=0 failed=0`.

Rollback:

- VM powered off; the validated state was preserved as the
  `post-t015-debian-base` qcow2 snapshot; the `pre-t015-debian-base`
  snapshot was restored; the VM was restarted and post-rollback
  evidence is byte-identical to the pre-apply baseline except for
  advancing clock timestamps. The human console password login and
  sudo were verified at the console before and after the window.

## Limits

- Disposable-VM lab integration only; this is not production or
  physical-hardware acceptance.
- Idempotence and state verification cover the tagged `debian_base`
  role only; `podman_base` was not applied in this window.
- The VM was left rolled back (pre-baseline state); the validated
  baseline is available as the `post-t015-debian-base` snapshot.
- The manual evidence above supplements, and will be superseded by,
  the automated Molecule scenario for `debian_base` (issues #13, #14).
- No approval attestations were set in this window; nothing to reset.
