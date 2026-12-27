# Repository instructions for coding assistants

This file is a convenience entry point for tools that recognize `AGENTS.md`. It
is not the sole source of project governance; humans and all tools should follow
the canonical documents linked below.

Before proposing or changing infrastructure code, read:

1. `docs/project-specification.md`
2. `docs/safety-and-change-control.md`
3. `docs/development-workflow.md`
4. Relevant architecture, decision records, runbooks and tests.

## Mandatory behavior

- Discover before configuring. Never invent hostnames, IP addresses, interfaces,
  disk names, UUIDs, VLAN IDs, gateway features, provider capabilities or
  secrets.
- Preserve undecided items as explicit questions or variables. Do not choose a
  value merely to make an example executable.
- Parameterize deployment values; see "Configuration and no hardcoded values".
- Plan first. State scope, assumptions, affected systems, privilege
  requirements, risks, rollback and validation.
- Make small, reviewable changes. Do not combine unrelated host, network,
  storage and service changes.
- Do not perform production deployment, SSH to production, reboot, partition,
  format, encrypt, mount, unmount, alter firewall/routing, change SSH access,
  delete backups or rotate credentials without explicit human approval for that
  specific action.
- Never include real secrets, private keys, LUKS recovery material, personal
  addresses, public IPs or private network details in commits, prompts, logs or
  examples.
- Use Debian + Podman + Quadlet/systemd as the current reference target. Do not
  assume Docker Compose behavior is identical under Podman. Keep OS support
  explicit per ADR-013: never infer Ubuntu support from Debian-family facts,
  reuse Debian update semantics on Arch, or add generic dispatch before a
  second backend exists. Unsupported OSs/releases must fail before changes.
- Treat VPN-required workloads as fail-closed. No direct-WAN fallback.
- Never configure wildcard NFS exports. Require least privilege, `root_squash`
  where appropriate, and read-only access for media consumers where feasible.
- Never make backup deletion the default. Preserve the no-remote-delete policy
  unless a separately reviewed decision changes it.
- Static checks and VM tests are not proof of production readiness.

## Configuration and no hardcoded values

Write automation as reusable code plus external configuration. A
deployment-specific value must never be embedded in a playbook, role, template,
script, Makefile, Quadlet unit or CI workflow.

Deployment-specific values include hostnames, IP addresses, CIDRs, VLAN IDs,
domains, usernames, UIDs/GIDs, paths, mountpoints, disk
devices/UUIDs/partitions, ports, URLs, timezones, locales, package lists,
service/container names, image tags/registries, hardware identifiers and secret
references.

- Use generic, overridable defaults. Missing required values must fail with a
  clear message; never fall back to the author's machine, network or identity.
- Track only sanitized `.example` files (`*.example`, `.env.example`). Real
  inventory, `group_vars`, `.env`, local config and generated files stay
  untracked and must be listed in `.gitignore`.
- Ansible: use role `defaults/` only for safe generic defaults. Put deployment
  values in inventory, `group_vars/` or `host_vars/`; use `--extra-vars` or
  Vault for overrides/secrets. Never hardcode values in `tasks/`, `templates/`,
  `handlers/`, playbooks or conditionals.
- Scripts: derive paths from `${BASH_SOURCE[0]}` or their own location; accept
  values via arguments, environment variables or an untracked config file; and
  document precedence. Do not hardcode `/home/...`, usernames, timezones,
  network ranges or device names. Use `set -euo pipefail`, quote expansions and
  validate inputs before use.
- Use obvious placeholders such as `REPLACE_WITH_*` or `<APP_SERVER_IP>` in
  examples. Never use a real personal value as an example default.
- Any new configuration file must ship with a committed example and a matching
  `.gitignore` entry.
- Treat hardcoded deployment values as a defect, even if they currently work on
  one machine.

## Testing for new roles and features

- Every new role or feature must ship with its corresponding tests in the same
  change. Do not defer coverage to an untracked "later"; any accepted gap must
  be documented and tracked in an issue.
- Minimum coverage per change:
  - Static: YAML lint, Ansible syntax and `ansible-lint` must cover the new
    files. Extend `Makefile` lint/syntax paths when adding new locations.
  - Unit: validation/preflight and other pure logic get localhost-only tests
    under `tests/unit/`, wired into `tests/unit/run.sh`, covering both accepted
    and rejected inputs. Validation must fail before any host-changing task.
  - Integration: roles/features that change host state get a Molecule scenario
    on the shared QEMU/KVM harness (issue #13) with first apply, idempotence
    and state verification; wire it into CI per issue #14.
- Until the shared harness (#13) is merged, host-changing roles still require
  static and unit coverage plus an explicit integration test/change plan.
  Record the integration gap in the completion report and a tracking issue;
  never claim integration validation that was not executed.
- Reuse the shared harness and its verification fragments. Do not fork per-role
  VM plumbing. New scenarios must isolate VM resources (ports, PID files,
  runtime directories) and use generic test values, never private inventory,
  real hostnames or secrets.
- A test that cannot run because a required tool is missing must fail, not
  silently skip. Keep integration scenarios out of `make check` so static
  checks stay fast, but provide an explicit Make target for each scenario.
- Report exact commands and results, and distinguish static, unit, VM
  integration and physical acceptance. A change is not complete until its own
  tests have actually been executed.

## Required completion report

For every meaningful change, report:

- Files changed and intent.
- Decisions made versus assumptions and unresolved questions.
- Commands/tests run and their actual results.
- Security and operational risks.
- Whether validation was static, VM integration, or physical acceptance.
- What requires human review or explicit approval next.

Do not claim a task is complete when tests were not run or when production
behavior remains unverified.

## Debian installer boundary

- Treat `installation/debian/lab-vm/` as a disposable lab installer only. It
  targets Hyper-V and QEMU/KVM lab VMs, never production hardware.
- Before using it, verify the VM has exactly one intended virtual disk; its
  preseed requires an explicit target disk and automatically confirms
  partitioning.
- The target device name depends on the disk bus (`/dev/sda` on Hyper-V
  IDE/SCSI, `/dev/vda` on QEMU virtio-blk). Never assume the name; match it to
  the hypervisor and verify.
- Never reuse this preseed unchanged on physical hardware or a VM with
  additional disks.
- Never commit the generated `installation/debian/lab-vm/preseed.cfg` or
  `preseed-*.cfg` variants; they contain a password hash and are ignored by Git.
- Do not describe the preseed as production-ready until it has been tested
  against the selected Debian ISO and VM hardware.
- Keep production encryption/LUKS installation and recovery as a separately
  reviewed design.
