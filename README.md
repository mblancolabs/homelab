# Homelab

A reusable, lab-first starter template for designing, building, securing
and operating home-server infrastructure.

**Status: experimental.** This repository is not a ready-to-run installer.
`playbooks/site.yml` and physical-host placeholders fail deliberately.
Standalone lab playbooks may change hosts and require their documented
approvals. Do not treat examples or lab evidence as production acceptance.

## What this project provides

- A documented, repeatable infrastructure workflow.
- Ansible automation and validation guidance.
- A **rootless-first Podman** container model, managed through systemd and
  Quadlet (with exceptions requiring explicit decisions).
- Security, networking, storage, backup and recovery guidance.
- Static checks and a staged testing strategy.

## Design principles

- Discover hardware and network facts; never guess disk names, IPs, VLAN IDs
  or gateway capabilities.
- Keep reusable code separate from private host inventories and secrets.
- Prefer least privilege, explicit network boundaries and documented recovery.
- Treat VPN-dependent workloads as fail-closed; never allow accidental
  direct-WAN fallback.
- Make storage mount failures explicit; never silently write into an empty
  local mountpoint.
- Keep backups additive by default; review retention and remote deletion
  separately.
- Test changes in disposable labs before applying them to physical systems.
- Require human review and explicit approval for production-impacting or
  destructive operations.

## Technology

| Layer | Reference approach |
| --- | --- |
| Operating system | Debian stable; current lab installer targets Debian 13 |
| Configuration management | Ansible |
| Containers | Rootless-first Podman |
| Container lifecycle | systemd + Quadlet |
| Host security | SSH hardening; nftables/AppArmor where supported/appropriate |
| Storage | Explicit mount validation, encryption and tested recovery |
| Validation | Static checks and disposable-VM integration evidence |

These are reference patterns, not universal requirements. Record alternatives
and reasons in the decision log before changing them.

## Repository map

- `docs/` — canonical specification, safety rules, workflow, decisions and
  runbook templates.
- `inventory/` — safe example Ansible inventory and variables only.
- `playbooks/` and `roles/` — Ansible starting points; some areas are
  deliberately incomplete.
- `quadlet/` — design guidance only; no service-unit examples are currently
  included.
- `tests/` — test plan, unit tests and lab integration evidence.
- `.github/workflows/` — hosted CI for static checks and disposable-VM
  integration tests (GitHub-hosted runners, no additional secrets, no
  deployment workflow).
- `AGENTS.md` — optional entry point for coding assistants. Canonical project
  rules remain in `docs/`.

## Start here

1. Read the [project specification](docs/project-specification.md).
2. Read [safety and change control](docs/safety-and-change-control.md).
3. Review the [decision log](docs/decisions/decision-log.md).
4. Adapt the [preflight inventory runbook](docs/runbooks/preflight-inventory.md)
   to your hardware.
5. Complete hardware discovery and recovery design before configuring
   physical hosts.
6. Run `make help` and `make check` with the documented tools installed.

Clone the repository:

```bash
git clone https://github.com/mblancolabs/homelab.git
cd homelab
make help
```

## Lab evidence and validation status

Keep these evidence categories distinct:

- **Historical lab evidence:** an earlier Debian 13 QEMU/KVM UEFI installer
  revision and rootless Podman + Quadlet viability were exercised in a
  disposable lab. See the [installer guide](installation/debian/lab-vm/)
  and [Podman/Quadlet results](tests/integration/podman-quadlet-results.md).
  Historical results do not validate later revisions.
- **Current static validation:** the mandatory source-ISO SHA-256 checksum
  verification and explicit BIOS MBR-template selection have static
  validation only. They still require a fresh disposable UEFI VM ISO
  build-and-install test. Static checks do not prove that the generated
  installer boots or installs successfully.
- **SSH policy:** the revised key-only SSH policy has completed a fresh
  disposable VM test under ADR-012 and T-013. The earlier lock-policy run is
  superseded evidence.
- **Physical acceptance:** no physical-host acceptance is claimed. Hardware
  discovery, production storage/encryption, network design and recovery
  procedures remain to be completed before physical deployment.

The installer requires an explicit target disk (`DISK`) and automatically
confirms partitioning. The device name depends on the hypervisor's disk bus;
build and test the ISO for the VM it will install on. It is not a production
physical-host installer. Generate the local, ignored `preseed.cfg` with
`prepare-preseed.sh`; it contains a password hash and must never be committed.
See the installer guide for the full destructive-disk warning and procedure.

## Development and contribution

You can work manually or with a coding assistant. Start with the
[development workflow](docs/development-workflow.md) and
[contributing guide](CONTRIBUTING.md).

Small, focused contributions are welcome: documentation, reproducible bug
reports, safer defaults and test coverage are especially useful. Never include
secrets or identifying details about private infrastructure in public issues
or pull requests.

## Security

Do not report exploitable vulnerabilities or exposed secrets in public issues.
See [SECURITY.md](SECURITY.md) for the reporting policy and guidance. GitHub
Private vulnerability reporting is currently disabled; the Security page
does not provide a direct private-reporting channel. Follow the fallback
instructions in the policy without including sensitive material in an
unverified channel.

Keep passwords, tokens, private keys, LUKS recovery material, real host
inventories and private network diagrams out of this repository.

## License

MIT. See [LICENSE](LICENSE).
