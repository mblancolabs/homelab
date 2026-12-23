# Testing environments

| Layer | Platform | Purpose | Not suitable for |
|---|---|---|---|
| Developer workstation | Windows + WSL2 | Editing, lint, Ansible control node, unit tests | Proving Debian host behavior |
| Lab VM | Debian on Hyper-V or QEMU/KVM | Podman, Quadlet, systemd, service dependencies, network simulation | Real firmware, disk and thermal behavior |
| Physical application server | Debian on actual hardware | Boot, LUKS, disks, NIC, performance, acceptance | Disposable experimentation without backup |
| Optional cloud VM | Provider VM | Remote access, public DNS/Tunnel experiments, ARM portability | Replacing local hardware/NFS/VLAN tests |

Never use a public cloud VM to store private media or backup data as part of the test unless the account, encryption, retention and cost boundaries have been explicitly reviewed.
