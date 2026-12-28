# Testing environments

| Layer | Platform | Purpose |
| --- | --- | --- |
| Workstation | Windows + WSL2 | Editing, lint, Ansible control node |
| Disposable guest | Debian on local QEMU/KVM | Automated role scenarios |
| Hosted CI guest | Debian on GitHub-hosted runner | Role scenarios in CI |
| Lab VM | Debian on Hyper-V/QEMU | Manual lab validation, snapshots |
| Physical server | Debian on hardware | Boot, LUKS, disks, NIC, acceptance |
| Cloud VM | Provider VM | Remote access, DNS/Tunnel, ARM portability |

The hosted disposable CI VM (`.github/workflows/integration.yml`, issue #14)
is the same disposable QEMU/KVM harness executed on a GitHub-hosted runner:
`/dev/kvm` is verified up front (no TCG fallback), the guest is booted and
destroyed with the unchanged shared lifecycle, cleanup always runs and no
artifacts are uploaded. Its limits: only reviewed scenarios join the CI
matrix (currently the `debian_base` `qemu` scenario; drift and negative
scenarios remain local-only), the run is unattended integration evidence
only — not production readiness, physical acceptance or a security-update
transaction proof — and the image is downloaded fresh each run (no caching
until measurements justify it).

The disposable QEMU/KVM harness (`make integration-*`, see
[`../../tests/integration/qemu/README.md`](../../tests/integration/qemu/README.md))
is local-first: it boots a fresh official Debian image on a qcow2 overlay with
KVM required, loopback-only SSH, a runtime-generated NoCloud seed and an
ephemeral key, and destroys everything it created. Static checks (`make
check`) never start a VM.

Not suitable for:

- Workstation: proving Debian host behavior; running host integration tests.
- Disposable test guest, hosted disposable CI VM and Lab VM: real firmware,
  disk and thermal behavior, and any claim of production readiness.
- Physical server: disposable experimentation without a backup.
- Cloud VM: replacing local hardware, NFS or VLAN tests.

Never use a public cloud VM to store private media or backup data as part of the
test unless the account, encryption, retention and cost boundaries have been
explicitly reviewed.
