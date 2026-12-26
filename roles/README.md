# Ansible roles

Implemented (disposable lab VM only):

- `podman_base` — Podman/Quadlet prerequisites for the disposable
  Debian 13 lab baseline (ADR-011); see
  [`podman_base/README.md`](podman_base/README.md).

Proposed future roles (not implemented yet):

- `debian_base` — minimal packages, time sync, baseline configuration.
- `debian_hardening` — SSH, AppArmor, nftables, unattended upgrades and audit
  tooling.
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
