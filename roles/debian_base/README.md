# debian_base

Debian 13 disposable-lab baseline role (ADR-013): required timezone, time
synchronization, persistent size-bounded journald, an explicit package policy
and unattended security upgrades with no automatic reboot.

**Scope:** this role configures only the host baseline above. It does not
configure SSH administration (`ssh_access`), storage/LUKS/mounts,
firewall/routing/VLAN/VPN, container workload deployment (`podman_base` owns
prerequisites) or application services. Adding any of those requires a
separate reviewed decision.

## Inputs and defaults

All values are overridable in an untracked inventory, `group_vars/` or
`host_vars/`. `defaults/main.yml` contains only generic values.

- `debian_base_timezone`: *(unset)* — required. A zoneinfo timezone name
  such as `Region/City`. The role fails when the value is missing, a
  `REPLACE_WITH_*` placeholder, outside the allowed character set, or does
  not resolve under `/usr/share/zoneinfo` on the target host.
- `debian_base_packages`: `unattended-upgrades`, `systemd-timesyncd` — the
  generic baseline install set. Override only in private vars after review.
- `debian_base_remove_packages`: `[]` — opt-in removals. Entries must be
  explicit package names; wildcards, `autoremove` and purge are never used.
- `debian_base_journald_system_max_use`: `256M` — reviewed generic cap for
  `SystemMaxUse` on disposable lab VMs (integer with optional `K`, `M`, `G`
  or `T` suffix). Override only after reviewing the target's storage and
  logging needs.
- `debian_base_apt_update_cache`: `false` — optionally refresh the apt cache
  before installing.
- `debian_base_time_sync_service`: `systemd-timesyncd` — Debian-native NTP
  client service to enable and start. No NTP servers are invented here;
  Debian's default configuration applies unless private vars select another
  service.
- Managed Debian paths and unit names (zoneinfo directory, journal
  directory, journald drop-in directory/file, APT config directory/file, APT
  timers) are generic overridable defaults; see `defaults/main.yml`.

Missing or invalid values fail during validation, before any host-changing
task runs.

## Managed state

- Timezone set via `timedatectl`, changed only when it differs from the
  detected current value.
- Configured time synchronization service enabled and started.
- `/var/log/journal` (root:systemd-journal, 2755) and a journald drop-in
  with `Storage=persistent` and the configured `SystemMaxUse` cap; journald
  is restarted only when the drop-in changes.
- Explicitly named packages installed with `state: present`; the removal
  list is applied with `state: absent`, `autoremove: false` and
  `purge: false`, only when it is non-empty.
- APT daily timers enabled and started.
- A managed APT drop-in, sorted after the vendor `20auto-upgrades` and
  `50unattended-upgrades` conffiles (which are never edited), that:
  - enables periodic updates and unattended upgrades using the shipped
    `20auto-upgrades` values;
  - restricts origins to the Debian security suite only, using the security
    patterns reviewed in the Debian 13 `unattended-upgrades` 2.12 vendor
    configuration and dropping the vendor base-suite origin;
  - forces `Automatic-Reboot` and `Automatic-Reboot-WithUsers` to `false`;
  - forces `Remove-Unused-Dependencies`,
    `Remove-New-Unused-Dependencies` and `Remove-Unused-Kernel-Packages` to
    `false`, overriding the unattended-upgrades code defaults that would
    otherwise remove newly unused dependencies and unused kernel packages
    implicitly.

The role never reboots the host and enables no automatic reboot. Updates
that require a reboot remain pending until an operator reboots through the
applicable change process.

## Privileges

`become: true` is used for `apt`, `timedatectl`, systemd unit state, managed
files and the journald restart.

## Usage (lab only)

Copy `inventory/lab.yml.example` and
`inventory/group_vars/lab_vms.yml.example` to private, untracked files,
replace every `REPLACE_WITH_*` placeholder (the timezone is required), then
run after explicit human approval and a fresh VM snapshot:

```bash
ANSIBLE_ROLES_PATH=roles ansible-playbook \
  -i inventory/lab.yml playbooks/lab-baseline.yml --tags debian_base
```

The tag keeps the validation scoped to this role; a plain apply also runs
`podman_base`.

## Rollback

Rollback is to restore the disposable VM snapshot/checkpoint or rebuild the
lab VM. Installed packages are not removed automatically, and no production
rollback procedure is implied.

## Validation and status

- Static and unit checks only at this stage: strict `make check` (YAML,
  Ansible syntax/lint, shell, Markdown, actionlint and secret scan) and the
  validation-only unit test covering supported/unsupported OS and release,
  missing/invalid required values, malformed package lists, invalid size
  caps and invalid paths/names.
- Disposable Debian 13 VM apply, second-apply idempotence and rollback
  (T-015) completed on 2026-12-27 with explicit human approval, per
  `docs/change-plans/debian-base-lab-integration-test.md`; evidence in
  `tests/integration/debian-base-results.md`.
- Automated Molecule scenarios on the shared QEMU/KVM harness
  (T-016, issues #13/#14, ADR-014): `molecule/qemu/` is this role's first
  consumer scenario, with `molecule/qemu-drift/` (drift repair) and
  `molecule/qemu-negative/` (invalid timezone fails before any change)
  companions. Run via `make integration-debian-base*` only after explicit
  approval for the first local VM run; static checks never start a VM.
  T-016 passed on 2026-12-28 with approval; evidence in
  `tests/integration/debian-base-molecule-results.md`. Note: the Debian 13
  genericcloud image already contains this role's baseline packages, so
  package installation was not exercised by the automated scenario.
- No physical acceptance is claimed by this role.
