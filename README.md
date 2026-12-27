<p align="center">
  <img src="assets/homelab-mark.svg" alt="Homelab" width="180">
</p>

<h1 align="center">Homelab</h1>

<p align="center">
  <strong>Build deliberately. Operate securely. Recover confidently.</strong><br>
  A reusable, lab-first starter template for designing, building, securing and operating home-server infrastructure.
</p>

<p align="center">
  <img alt="Debian" src="https://img.shields.io/badge/Debian-13-A81D33?logo=debian&logoColor=white">
  <img alt="Ansible" src="https://img.shields.io/badge/Ansible-automation-EE0000?logo=ansible&logoColor=white">
  <img alt="Podman" src="https://img.shields.io/badge/Podman-containers-892CA0?logo=podman&logoColor=white">
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/license-MIT-blue.svg"></a>
  <img alt="Project status: experimental" src="https://img.shields.io/badge/status-experimental-orange">
</p>

> [!WARNING]
> **Experimental starter template — not a ready-to-run installer.**
>
> Physical-host deployment is intentionally incomplete. Lab evidence applies only to the revisions and environments documented in this repository. Installer changes and the revised key-only SSH policy require fresh disposable-VM validation. Complete hardware discovery, design decisions and recovery planning before configuring physical hosts.

## What is Homelab?

Homelab is an open-source foundation to help you design and operate your own home-server infrastructure. It is intended to be forked and adapted to different hardware, operating systems, network layouts and service choices.

The repository separates reusable automation and guidance from each operator's private deployment configuration. It is deliberately honest about what is implemented, what has only been lab-tested and what remains a placeholder.

### Principles

- **Discover before changing:** never guess disk names, IP addresses, VLAN IDs or gateway capabilities.
- **Security by design:** least privilege, explicit network boundaries and documented recovery.
- **Keep private data private:** real inventories, secrets and recovery material stay out of Git.
- **Fail closed:** VPN-dependent workloads must not silently fall back to direct WAN access.
- **Protect data:** mount failures must be explicit; backups are additive by default; restores must be tested.
- **Validate safely:** use disposable labs before physical systems and require human approval for risky operations.

## Reference architecture

The following illustrates the intended workflow, not a fully automated deployment pipeline.

```mermaid
flowchart TD
    OP[Operator] --> INV[Private deployment inventory]
    DOC[Specifications and runbooks] --> OP
    INV --> ANS[Ansible automation]
    TEST[Static checks and lab validation] --> ANS
    ANS --> HOST[Debian server]
    HOST --> POD[Podman]
    POD --> Q[systemd / Quadlet]
    Q --> SVC[Self-hosted services]
```

## Technology

| Layer | Reference approach |
| --- | --- |
| Operating system | Debian stable; current lab installer targets Debian 13 |
| Configuration management | Ansible |
| Containers | Rootless Podman |
| Container lifecycle | systemd + Quadlet |
| Host security | SSH hardening, least privilege, nftables and AppArmor where appropriate |
| Storage | Explicit mount validation, encryption and tested recovery |
| Validation | Static checks and disposable-VM integration evidence |

These are reference patterns, not universal requirements. Record alternatives and reasons in the decision log before changing them.

## Repository map

| Path | Purpose |
| --- | --- |
| `docs/` | Project specification, safety rules, decisions, workflow and runbooks |
| `installation/` | Debian installation workflows and lab assets |
| `inventory/` | Sanitized example Ansible inventory only |
| `playbooks/`, `roles/` | Ansible starting points; some areas are deliberately incomplete |
| `quadlet/` | Container-unit design guidance and examples |
| `tests/` | Test plan, unit tests and lab integration evidence |
| `.github/workflows/` | Static CI only; no deployment workflow |
| `AGENTS.md` | Optional entry point for coding assistants; canonical rules remain in `docs/` |

## Getting started

1. **Understand the scope:** read [Project specification](docs/project-specification.md).
2. **Understand the safety model:** read [Safety and change control](docs/safety-and-change-control.md).
3. **Review decisions:** read the [decision log](docs/decisions/decision-log.md).
4. **Inventory your environment:** adapt the [preflight inventory runbook](docs/runbooks/preflight-inventory.md) to your own hardware and network.
5. **Plan recovery:** confirm console or out-of-band access, backup coverage and restore procedures before host changes.
6. **Run local checks:** inspect available targets with `make help`, then run `make check` with the documented tools installed.

Clone the repository:

```bash
git clone https://github.com/mblancolabs/homelab.git
cd homelab
make help
```

## Lab evidence and limitations

- **Debian 13 lab VM installer:** assets are in [`installation/debian/lab-vm/`](installation/debian/lab-vm/). The installer requires an explicit target disk and performs partitioning. The device name depends on the VM's disk bus; build and test the ISO for the selected VM.
- **Preseed handling:** generate the local ignored `preseed.cfg` with `prepare-preseed.sh`. It contains a password hash and must never be committed.
- **SSH bootstrap:** see the [SSH lab bootstrap runbook](docs/runbooks/ssh-lab-bootstrap.md) and ADR-012. The revised key-only policy still needs fresh lab validation.
- **Podman + Quadlet:** see the [QEMU lab results](tests/integration/podman-quadlet-results.md).
- **Outstanding validation:** see the [test plan](tests/test-plan.md).

Lab validation is not production acceptance. The physical-host workflow is incomplete, and standalone lab playbooks may change hosts; follow their documented approvals and safeguards.

## Development and contribution

You can work manually or with a coding assistant. Start with [Development workflow](docs/development-workflow.md) and [Contributing](CONTRIBUTING.md).

Small, focused contributions are welcome: documentation, reproducible bug reports, safer defaults and test coverage are especially useful. Never include secrets or identifying details about private infrastructure in public issues or pull requests.

## Security

Do not report exploitable vulnerabilities or exposed secrets in public issues. Follow [SECURITY.md](SECURITY.md) for private reporting guidance. Keep passwords, tokens, private keys, LUKS recovery material, real host inventories and private network diagrams out of this repository.

## License

Released under the [MIT License](LICENSE).

<p align="center">
  <sub>Homelab · Understand every layer of your infrastructure.</sub>
</p>
