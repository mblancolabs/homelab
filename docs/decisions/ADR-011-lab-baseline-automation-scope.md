# ADR-011: Lab baseline automation scope (Podman/Quadlet prerequisites)

- Status: Accepted (lab only)
- Date: 2026-12-23
- Owners: Project maintainers

## Context

Podman + Quadlet rootless lifecycle behavior was validated on a disposable
QEMU/KVM Debian 13 VM (see ADR-002/ADR-003 and
`tests/integration/podman-quadlet-results.md`). The repository still has no
reusable host-configuration code beyond placeholders. The physical target
hardware is not available yet, but a small, reviewable automation slice can be
prepared for disposable Debian lab VMs without making production or network
assumptions.

## Decision

Allow an initial Ansible automation slice limited to **disposable Debian 13 lab
VM baseline** configuration:

- Manage rootless Podman/Quadlet prerequisites (packages and documented user
  prerequisites) using parameterized role variables.
- Optionally enable systemd user lingering for an explicitly configured lab user
  when requested by inventory/vars.
- Optionally apply the lab-only `network-online.target` workaround documented in
  `tests/integration/podman-quadlet-results.md`, but only when an explicit
  opt-in variable is enabled (default off).
- Provide sanitized example inventory/variable files only; real inventories
  remain untracked.
- Validate with static checks and disposable-VM integration/idempotence tests.

## Out of scope

- Any physical host, production deployment, or production-impacting change.
- Firewall, routing, DNS, VLAN, VPN, tunnel, reverse-proxy, or public-exposure
  configuration.
- Storage, disk, partitioning, LUKS, mount, fstab/crypttab, NFS/Samba exports,
  or backup-data handling.
- Secrets, credentials, Cloudflare, backup providers, or remote-delete/prune
  behavior.
- Service/container workloads beyond the generic Podman/Quadlet viability
  already tested.
- Production hardening claims; VM evidence is not physical acceptance.

## Alternatives considered

- Wait for physical hardware before writing any automation: safer for
  hardware-specific choices, but delays reusable lab baseline work that is
  already evidenced.
- Write full host baseline (firewall/storage/services) now: rejected because it
  would force unresolved network, storage, security and recovery decisions.
- Use shell scripts only: rejected for this slice because Ansible is the
  project's reference configuration-management approach.

## Consequences

- The first role/playbook must be generic and parameterized; missing required
  values fail clearly.
- The lab network-online workaround must not be silently applied; it remains a
  documented, opt-in lab behavior.
- Production-readiness items (LUKS, recovery, network/firewall, VPN fail-closed,
  backups, monitoring, physical acceptance) remain blocking before any real host
  use.

## Security and recovery implications

- Low risk when used only on a disposable lab VM with a snapshot/checkpoint. The
  role may install packages and manage user/systemd settings, so it still
  requires explicit human approval before execution.
- No secret material is needed. No destructive disk or network operations are
  permitted in this slice.
- Rollback is to revert the VM snapshot/checkpoint or rebuild the disposable VM.
  No production rollback procedure is implied.

## Validation required

- `make check` passes for the new automation files.
- Ansible syntax/lint covers the new playbook/role.
- Disposable Debian 13 VM test: apply succeeds, second apply is idempotent, and
  only intended packages/settings change.
- Reboot/persistence behavior is only claimed when separately tested in the VM;
  physical acceptance is not claimed.
- T-012 remains paused until the revised ADR-012 policy passes T-013 with a
  working human key plus passworded-sudo administration path; see
  `docs/project-specification.md`, section 8. The old lock-policy run does not
  satisfy that prerequisite.
