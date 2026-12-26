# podman_base

Lab-only Ansible role for the Debian 13 Podman/Quadlet prerequisite baseline
validated in the disposable QEMU/KVM lab (see `ADR-011` and
`tests/integration/podman-quadlet-results.md`).

**Scope:** installs Podman rootless prerequisites and, only when explicitly
opted in, manages systemd user lingering or the lab-only
`network-online.target` drop-in. This role does **not** configure production
hosts, network/firewall/VPN/tunnels, storage/mounts/LUKS, backups, secrets,
or any container/Quadlet workload.

## Inputs and defaults

All values are overridable in an untracked inventory, `group_vars/` or
`host_vars/`. `defaults/main.yml` contains only generic values.

- `podman_base_packages`: `podman`, `uidmap`, `slirp4netns` — Debian
  packages for rootless Podman prerequisites.
- `podman_base_apt_update_cache`: `false` — optionally refresh the apt
  cache before installing.
- `podman_base_enable_linger`: `false` — opt in to systemd user lingering.
- `podman_base_linger_user`: *(unset)* — required when linger is enabled;
  must be an existing valid Debian username.
- `podman_base_enable_network_online_dropin`: `false` — opt in to the
  lab-only compatibility drop-in. It activates `network-online.target` but
  does not implement a real DHCP/connectivity wait and is not a production
  network-readiness solution.
- `podman_base_network_online_drop_in_path`: generic, overridable systemd
  drop-in path (see `defaults/main.yml`); must be absolute without `..`.

Validation fails clearly when the host is not Debian-family, when the package
list is empty/invalid, when linger is enabled without a valid existing user,
or when the drop-in is enabled with an invalid path. No service is started
unconditionally.

## Privileges

`become: true` is required for `apt`, `loginctl`, systemd drop-in files and
the `daemon_reload` handler. `loginctl enable-linger` is run with privilege
escalation because the lab SSH session lacks a polkit prompt
(`/usr/bin/pkttyagent` absent). Linger is only invoked when the check shows
`Linger` is not already `yes`.

## Usage (lab only)

Copy `inventory/lab.yml.example` and
`inventory/group_vars/lab_vms.yml.example` to private, untracked files,
replace all `REPLACE_WITH_*` placeholders, then run (from the repo root)
`ANSIBLE_ROLES_PATH=roles ansible-playbook -i inventory/lab.yml
playbooks/lab-baseline.yml` after explicit human approval and a VM snapshot.

## Rollback

Rollback is to restore the disposable VM snapshot/checkpoint or rebuild the
lab VM. Soft removal of optional changes would mean disabling linger for the
configured user and deleting the opt-in drop-in file, then reloading systemd;
installed packages are not removed automatically. No production rollback
procedure is implied.

## Validation and status

- Static checks only at this stage: `make check`, Ansible syntax-check with
  `inventory/lab.yml.example`, and `ansible-lint playbooks roles` (T-011).
- Disposable Debian 13 VM apply and second-apply idempotence (T-012) are
  **pending** and require explicit human approval.
- No VM integration or physical acceptance is claimed by this role.
