# Testing environments

| Layer | Platform | Purpose |
| --- | --- | --- |
| Workstation | Windows + WSL2 | Editing, lint, Ansible control node |
| Disposable guest | Debian on local QEMU/KVM | Automated role scenarios |
| Lab VM | Debian on Hyper-V/QEMU | Manual lab validation, snapshots |
| Physical server | Debian on hardware | Boot, LUKS, disks, NIC, acceptance |
| Cloud VM | Provider VM | Remote access, DNS/Tunnel, ARM portability |

The disposable QEMU/KVM harness (`make integration-*`, see
[`../../tests/integration/qemu/README.md`](../../tests/integration/qemu/README.md))
is local-first: it boots a fresh official Debian image on a qcow2 overlay with
KVM required, loopback-only SSH, a runtime-generated NoCloud seed and an
ephemeral key, and destroys everything it created. Static checks (`make
check`) never start a VM.

Not suitable for:

- Workstation: proving Debian host behavior; running host integration tests.
- Disposable test guest and Lab VM: real firmware, disk and thermal behavior,
  and any claim of production readiness.
- Physical server: disposable experimentation without a backup.
- Cloud VM: replacing local hardware, NFS or VLAN tests.

Never use a public cloud VM to store private media or backup data as part of the
test unless the account, encryption, retention and cost boundaries have been
explicitly reviewed.
