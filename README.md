# Homelab

A reusable, open-source starter template for designing, building, securing and
operating home-server infrastructure.

It is intended to be forked and adapted to different hardware, operating
systems, network layouts and service choices. The repository separates reusable
automation and guidance from each operator's private deployment configuration.

**Status:** experimental starter template, not a ready-to-run installer.
`site.yml` and the physical-host placeholders fail deliberately; standalone
lab playbooks can change hosts and require their documented approvals. Lab
evidence exists for an earlier Debian 13 QEMU/KVM UEFI installer revision and
rootless Podman + Quadlet viability. The checksum/MBR installer changes and
revised key-only SSH policy both need fresh disposable-VM validation. Hardware
discovery, design decisions and recovery procedures must be completed before
configuring physical hosts.

## What this project provides

- A documented, repeatable infrastructure workflow.
- Ansible as an optional configuration-management approach.
- Podman + systemd/Quadlet as the reference container-host pattern (adaptable
  through documented decisions).
- Security, networking, storage, backup and recovery guidance.
- Static validation and a testing strategy.
- Tool-neutral instructions for human contributors and coding assistants.

## Adapt it to your environment

Start by defining your own server roles. A simple deployment might have one
all-in-one server; a larger one might separate application, storage, backup and
network services. Do not assume any example topology matches your equipment.

Record your own verified hardware, operating systems, disks, network interfaces,
IP plan and service requirements in a **private deployment inventory**. Keep
real values, secrets and recovery material out of Git.

## Design principles

- Discover hardware and network facts; never guess device names, IPs, VLAN IDs
  or gateway capabilities.
- Keep reusable code separate from private host inventories and secrets.
- Prefer least privilege, explicit network boundaries and documented recovery.
- Treat VPN-dependent workloads as fail-closed; never allow accidental
  direct-WAN fallback.
- Make storage mount failures explicit; never silently write into an empty local
  mountpoint.
- Backups should be additive by default; do not enable remote deletion without a
  separately reviewed retention design.
- Test changes in a disposable lab before applying them to physical systems.
- Require human review and explicit approval for production-impacting or
  destructive operations.

## Repository map

- `docs/` — canonical specification, safety rules, workflow, decisions and
  runbook templates.
- `inventory/` — safe example Ansible inventory and variables only.
- `playbooks/` and `roles/` — deliberately incomplete Ansible starting points.
- `quadlet/` — container-unit design guidance.
- `tests/` — test plan and lab integration evidence.
- `.github/workflows/` — static CI only; no deployment workflow.
- `AGENTS.md` — optional entry point for coding assistants that recognize it.
  Canonical project rules remain in `docs/`.

## Start here

1. Read [`docs/project-specification.md`](docs/project-specification.md).
2. Read
   [`docs/safety-and-change-control.md`](docs/safety-and-change-control.md).
3. Review [`docs/decisions/decision-log.md`](docs/decisions/decision-log.md).
4. Adapt
   [`docs/runbooks/preflight-inventory.md`](docs/runbooks/preflight-inventory.md)
   to your hardware.
5. Choose a lab environment and complete the recovery design before configuring
   physical hosts.
6. Run `make help` and `make check`.

## Lab evidence

- Debian 13 (Trixie) lab VM preseed:
  [`installation/debian/lab-vm/`](installation/debian/lab-vm/).
- Key-only SSH lab bootstrap runbook (ADR-012):
  [`docs/runbooks/ssh-lab-bootstrap.md`](docs/runbooks/ssh-lab-bootstrap.md).
- Rootless Podman + Quadlet QEMU lab results:
  [`tests/integration/podman-quadlet-results.md`](tests/integration/podman-quadlet-results.md).
- Test plan and status: [`tests/test-plan.md`](tests/test-plan.md).

The lab installer requires an explicit target disk (`DISK`) and automatically
confirms partitioning; the device name depends on the hypervisor's disk bus, so
the ISO must be built for the VM it will install on. It is **not** a production
physical-host installer. It installs SSH and `sudo`, disables root login, and
adds the configured user to the `sudo` group. Generate the local, ignored
`preseed.cfg` with `prepare-preseed.sh`; never commit that generated file
because it contains a password hash. Test the preseed against your selected
Debian ISO and VM hardware before relying on it.

## Development tools

The project can be maintained manually or with any coding assistant. See
[`docs/development-workflow.md`](docs/development-workflow.md) and
[`CONTRIBUTING.md`](CONTRIBUTING.md).

## License

MIT. See [`LICENSE`](LICENSE). Contributions are welcome under
[`CONTRIBUTING.md`](CONTRIBUTING.md).
