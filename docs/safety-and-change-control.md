# Safety and change control

## Risk classes

| Class | Examples | Minimum control |
| --- | --- | --- |
| Read-only | CPU, memory, OS, `lsblk` | Record, redact |
| Local/static | Lint, Ansible syntax, unit tests | Run locally/CI |
| Lab | Disposable VM, test containers | Snapshot; rollback |
| Production | Service deploy, NFS exports | Approval, window |
| High risk | Partition, LUKS, SSH, firewall | Explicit approval |

Details:

- Read-only discovery covers CPU, memory, OS and interface inventory; record
  the command and redact sensitive output.
- Lab changes cover configuring a disposable Debian VM and creating test
  containers; snapshot/backup first and test rollback.
- Production service changes cover deploy/restart of services and modifying
  NFS exports; require a written plan, explicit approval, a maintenance
  window and rollback.
- High-risk host changes also include format, crypttab/fstab, initramfs,
  routes, VLANs and reboot. They require specific explicit approval, a
  verified recovery path, console access and a tested rollback.

## Never infer authorization

A request to design, write, review or test automation is not authorization to
execute it against a live host. A previous approval does not automatically cover
a different command, host or destructive operation.

## Required change plan

Before any production change, document:

1. Objective and affected host(s).
2. Exact commands/files and privilege level.
3. Verified current state and assumptions.
4. Expected effect and service impact.
5. Backup/recovery point and independent recovery access.
6. Validation and success criteria.
7. Rollback steps and how rollback will be verified.
8. Explicit human approval for that change.

## Secrets and public repository hygiene

Never commit:

- passwords, API tokens, OAuth refresh tokens, cookies or session exports;
- SSH private keys, TLS private keys or certificates containing private keys;
- LUKS keyfiles, recovery keys, vault passwords or backup encryption keys;
- real host inventories, private IP maps, public IPs, personal addresses, serial
  numbers or MAC addresses unless deliberately sanitized and approved.

Use example files with obvious placeholders. Use a password manager or secret
manager for secrets. Ansible Vault may encrypt secret variables, but the vault
password must remain outside Git.

Hardcoded deployment values are also a public-repository hygiene problem, even
when they are not secrets. Keep hostnames, IP addresses, CIDRs, VLAN IDs,
domains, usernames, paths, disk identifiers, ports, timezones and personal
hardware names out of tracked automation and examples; use variables,
placeholders and untracked local configuration.

## Backup safety

- Default to additive/copy-only backup operations.
- Do not use remote delete, sync-with-delete or prune as defaults.
- Test restore before declaring a backup design acceptable.
- Keep recovery material separately from the data it unlocks.
