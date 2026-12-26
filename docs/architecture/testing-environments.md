# Testing environments

| Layer | Platform | Purpose |
| --- | --- | --- |
| Workstation | Windows + WSL2 | Editing, lint, Ansible control node |
| Lab VM | Debian on Hyper-V/QEMU | Podman, Quadlet, systemd, net simulation |
| Physical server | Debian on hardware | Boot, LUKS, disks, NIC, acceptance |
| Cloud VM | Provider VM | Remote access, DNS/Tunnel, ARM portability |

Not suitable for:

- Workstation: proving Debian host behavior; running host integration tests.
- Lab VM: real firmware, disk and thermal behavior.
- Physical server: disposable experimentation without a backup.
- Cloud VM: replacing local hardware, NFS or VLAN tests.

Never use a public cloud VM to store private media or backup data as part of the
test unless the account, encryption, retention and cost boundaries have been
explicitly reviewed.
