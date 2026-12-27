# Change plan: disposable lab VM debian_base validation test (T-015)

- Status: **NEW EXECUTION NOT APPROVED**
- Related: ADR-013, `roles/debian_base/README.md`, `tests/test-plan.md`,
  GitHub issue #3
- Risk: Moderate. Host baseline changes (packages, timezone, time sync,
  journald, APT update configuration). No SSH, firewall, storage, network,
  VPN or application changes are in scope.

## 1. Objective and scope

Validate `roles/debian_base` on one disposable QEMU/KVM Debian 13 VM: a
first apply through the reviewed human administration path, a zero-change
second apply, scoped verification of every ADR-013 policy item, and a
demonstrated snapshot rollback. Target only
`<PRIVATE_LAB_INVENTORY_HOST>` in the untracked inventory and run only the
tagged `debian_base` role. Never target a physical or production host.

## 2. Preconditions

- The `debian_base` implementation (#2) is merged; the exact main-branch
  commit is recorded at execution time.
- Revised T-013 is completed (see `tests/test-plan.md`).
- A fresh disposable Debian 13 VM is available with `python3`,
  `python3-apt`, `sudo` and `openssh-server`.
- A fresh powered-off qcow2 snapshot and a verified QEMU console recovery
  path exist before the apply.
- A human explicitly approves this exact plan, commands and window.

## 3. Commands, files and privileges

Private inputs: `inventory/lab.yml`, the private
`inventory/group_vars/lab_vms.yml` (including the required
`debian_base_timezone`), and controller SSH keys outside Git. Replace
every placeholder deliberately. Applies run through the human
administrator's key-based SSH session with passworded sudo
(`--ask-become-pass`); no SSH policy, storage or network change is made.

Static and local rehearsal (no VM contact):

```bash
source .venv/bin/activate
make check
ANSIBLE_ROLES_PATH=roles \
ANSIBLE_YAML_FILENAME_EXT='.yml,.yaml,.json,.example' \
ansible-playbook -i inventory/lab.yml.example \
  playbooks/lab-baseline.yml --syntax-check
```

Pre-apply evidence (read-only; capture sanitized output privately,
outside the repository):

```bash
cat /etc/os-release
timedatectl
dpkg-query -W -f='${binary:Package} ${db:Status-Abbrev}\n' | sort
apt-config dump | grep -E 'APT::Periodic|Unattended-Upgrade'
ls -ld /var/log/journal; journalctl --disk-usage
systemd-analyze cat-config systemd/journald.conf | grep -E 'Storage|MaxUse'
systemctl is-enabled apt-daily.timer apt-daily-upgrade.timer
systemctl is-active apt-daily.timer apt-daily-upgrade.timer
# The next two are read-only scope checks, run where the tool exists:
sudo sshd -T | grep -E 'passwordauthentication|permitrootlogin'
sudo nft list ruleset
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS
findmnt /
```

Apply through the human key plus passworded sudo:

```bash
ANSIBLE_ROLES_PATH=roles ansible-playbook \
  -i inventory/lab.yml playbooks/lab-baseline.yml \
  --limit <PRIVATE_LAB_INVENTORY_HOST> \
  --tags debian_base --ask-become-pass
```

Run the identical command again and require `changed=0` and `failed=0`.
Repeat the evidence commands after both applies for a before/after
comparison.

## 4. Expected effect

Only the ADR-013 baseline state changes:

- the configured timezone is set via `timedatectl` when it differs;
- the configured time synchronization service is enabled and started;
- `/var/log/journal` is created (root:systemd-journal, 2755) and a
  journald drop-in with `Storage=persistent` and the reviewed
  `SystemMaxUse` cap is applied; journald is restarted once;
- baseline packages are installed (`unattended-upgrades` and
  `systemd-timesyncd` by default) with `state: present`;
- APT daily timers are enabled and started;
- a managed APT drop-in enables periodic updates and unattended upgrades,
  restricts origins to the Debian security suite, forces automatic reboot
  off and forces all implicit package removal options off.

Explicitly unchanged: SSH policy and keys, storage/mounts, firewall,
routing, VLAN, VPN, tunnels and application services.

## 5. Recovery point and independent access

- Fresh powered-off qcow2 snapshot listed before the apply.
- QEMU console independently verified with the human password and sudo
  before the apply; record the verification in the approval.
- Preferred rollback is snapshot restore or rebuild. Soft file reverts do
  not undo package state and must not be treated as complete rollback.

## 6. Success criteria

- The first apply succeeds and only intended changes are reported.
- The second apply reports `changed=0` and `failed=0`.
- `timedatectl` shows the configured timezone and NTP synchronization.
- Effective APT configuration shows security-only origins, periodic
  updates and unattended upgrades enabled, automatic reboot disabled and
  all implicit removal options disabled.
- `apt-daily.timer`, `apt-daily-upgrade.timer` and the time sync service
  are enabled and active.
- Journald is persistent with the configured size cap.
- The package list shows only intended installs and dependencies; no
  unexpected package removal occurred.
- Before/after evidence shows no SSH, storage, firewall, network, VPN or
  application change.
- Snapshot rollback is demonstrated and pre-change behavior verified.
- Sanitized evidence (exact commit, VM environment, commands, results,
  idempotence, rollback and limits) is recorded in
  `tests/integration/debian-base-results.md`.

## 7. Rollback

Power off the VM, then:

```bash
qemu-img snapshot -a "<SNAPSHOT_NAME>" "<DISK_IMAGE>"
qemu-img snapshot -l "<DISK_IMAGE>"
```

Restart without `--install` and verify the pre-change console, sudo, SSH,
time, package and configuration state. Any console repair or soft revert
requires the same approved window and independent validation.

## 8. Approval for T-015

- [ ] Record the exact main-branch commit: `<COMMIT_SHA>` / `<DATE>`.
- [ ] Verify the fresh snapshot, independent console, human password and
      sudo.
- [ ] Approve this exact test, validation and rollback:
      `<APPROVAL_ID>` / `<DATE>` / `<APPROVER>`.
- [ ] Record results in `tests/integration/debian-base-results.md` and
      reset any approval attestations after the window closes.
