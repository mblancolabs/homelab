# Ansible roles

Implemented:

- `podman_base` — Podman/Quadlet prerequisites for the disposable
  Debian 13 lab baseline (ADR-011); see
  [`podman_base/README.md`](podman_base/README.md).
- `ssh_access` — parameterized key-only SSH administration with human
  console/sudo passwords retained, a key-only automation user with no default
  sudo grant, and fail-closed approval/recovery gates (ADR-012). The revised
  policy has completed T-013 VM validation; see
  [`ssh_access/README.md`](ssh_access/README.md).
- `debian_base` — Debian 13 lab baseline: required timezone, time
  synchronization, persistent size-bounded journald, explicit package policy
  and unattended security upgrades with no automatic reboot (ADR-013).
  Static and unit checks only; VM apply and idempotence (T-015) are pending;
  see [`debian_base/README.md`](debian_base/README.md).

Proposed future roles (not implemented yet):

- `debian_hardening` — AppArmor, nftables and audit tooling (SSH is handled by
  `ssh_access`; unattended upgrades belong to `debian_base`).
- `podman_host` — production Podman installation and service account/storage
  decisions.
- `quadlet_services` — reviewed Quadlet unit deployment.
- `nfs_client` — safe host-managed mounts with explicit dependency/failure
  behavior.
- `monitoring` — Monit/Glances/Uptime Kuma integration.
- `backup_client` — manual backup commands with no remote deletion.

Role `defaults/main.yml` may contain only safe, generic overridable values.
Deployment-specific values belong in inventory, `group_vars/` or `host_vars/`.
Do not hardcode hostnames, IPs, paths, usernames, ports, device names or
timezones in `tasks/`, `templates/`, `handlers/` or playbooks; fail clearly
when a required value is missing.

Each role needs defaults, validation, handlers, tests, documentation and a
rollback story before it is enabled.

## Operating-system support

ADR-013 defines `debian_base` as the first OS-specific baseline, not a generic
Linux role. Ubuntu requires explicit support and VM validation even though
Ansible classifies it in the Debian OS family. Arch requires a separate
rolling-release update policy rather than Debian's unattended security-upgrade
behavior. A generic dispatcher may be introduced after a second backend exists;
it must use gathered OS facts and fail clearly on unsupported systems.

This boundary does not make the Debian-only lab installer, `podman_base` or
`ssh_access` portable. Each layer needs its own reviewed implementation and
validation before supporting another OS. See
[`ADR-013`](../docs/decisions/ADR-013-debian-baseline-and-os-support.md).
