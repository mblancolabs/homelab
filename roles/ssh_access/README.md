# ssh_access

Parameterized Debian role for key-only SSH administration with retained human
console/sudo passwords, a dedicated key-only automation account and fail-closed
approval gates (ADR-012).

**Current revision is static/unit checked but requires a fresh T-013 VM run.**
The earlier run validated the superseded password-locking policy and is not
evidence for this revision. No production acceptance is claimed.

## Policy

- Human administrators must already exist. They authenticate to SSH with
  Ed25519 keys and retain their local passwords for console and passworded
  sudo. The role never locks or changes human password hashes.
- Ansible applies the role through a listed human administrator using normal
  `become`. It refuses to apply as the automation account.
- The automation account has a locked local password and key-only SSH. It has
  no sudoers grant by default and cannot run ordinary become-based roles.
- Optional literal `NOPASSWD` commands are for separately reviewed explicit
  `sudo -n` tasks only. They cannot authorize Ansible's become wrapper.
- `sshd` disables password and keyboard-interactive authentication, root login,
  empty passwords, agent forwarding and X11 forwarding, and applies
  `AllowGroups` plus optional `AllowUsers`.

Out of scope: firewall, routing, VLAN, VPN, tunnel or WAN changes; host keys;
disk/LUKS; backups; secret storage; and any direct-WAN fallback.

## Inputs

Use private `inventory/group_vars/ssh_access.yml`, host vars or extra vars based
on `inventory/group_vars/ssh_access.yml.example`. Required values include:

- approval reference plus management-scope and recovery attestations;
- `ssh_access_automation_user`, distinct from root and every human admin;
- human `ssh_access_admin_users` with non-empty Ed25519 key lists;
- non-empty `ssh_access_allow_groups`;
- supplied automation public keys, or a host-specific absolute
  `ssh_access_automation_private_key_path` outside the repository when
  generation is enabled.

`ssh_access_sudoers_commands` defaults to `[]`. Empty means no managed sudoers
file and removes a legacy lock-only file on the next apply. A non-empty list is
validated as literal absolute commands without wildcards or privilege tags and
must be independently reviewed.

Other defaults cover Debian package/service names, file paths, account shell,
exclusive authorized-key management and `MaxAuthTries`. The legacy
`ssh_access_lock_admin_passwords` toggle defaults to false; explicitly enabling
it fails closed because the lock phase has been removed.

## Controller key behavior

Generation runs per host, not once per play. Use a distinct key path for each
host. Existing private/public pairs must both exist as regular files, and the
private key must be `0600` or `0400`. A missing parent directory is created as
`0700`; an existing parent's mode is not changed. The role rejects key paths
inside the repository and validates every public key with `ssh-keygen` on the
controller.

When the generated key is not in an SSH agent, pass it explicitly for direct
automation SSH probes with `ansible_ssh_private_key_file` or the SSH `-i`
option. Do not put private-key contents in variables.

## Privileges and usage

Connect as a managed human admin with a key and use `--ask-become-pass`.
For example, after a fresh snapshot, verified console and specific approval:

```bash
ANSIBLE_ROLES_PATH=roles \
ansible-playbook -i <PRIVATE_INVENTORY> playbooks/ssh-access.yml \
  --limit <APPROVED_HOST> --ask-become-pass
```

The playbook targets only the `ssh_access` group and uses `serial: 1`. Always
review the matched hosts and use `--limit` for the approved host. The full lab
procedure is in `docs/runbooks/ssh-lab-bootstrap.md`.

Human passworded sudo remains the day-to-day administration path. Direct
automation-account SSH can be used for unprivileged tasks or separately
reviewed literal commands only.

## Validation before reload

1. Approval, recovery, management scope, variable and account preflight.
2. Real Ed25519 public-key validation with `ssh-keygen`.
3. Existing human-account checks before privileged account changes.
4. `sshd -t` on the current configuration after ensuring the package exists.
5. `visudo -cf` for any optional sudoers fragment and `sshd -t -f` for the
   staged drop-in.
6. Handler chain: `sshd -t` → effective `sshd -T` policy assertions → reload.

Global `sshd -T` does not prove behavior under every possible `Match` block.
Fresh human and automation key sessions, rejected SSH password attempts and
successful human console/sudo checks are mandatory integration criteria.

## Rollback

Preferred lab rollback is a powered-off snapshot restore or rebuild. Soft
rollback from the verified console can remove the managed drop-in and optional
sudoers file, run `sshd -t`, reload SSH and verify access. Authorized-key and
account changes require separate review; a file revert does not undo them.

The revised role does not lock human passwords. A host left locked by the old
T-013 policy must instead be rolled back or repaired from console/recovery
access; this role does not infer or restore password hashes.

## Validation status

- Static and local unit checks cover role syntax/lint and helper regressions.
- Revised disposable-VM integration (T-013), successful post-apply human sudo,
  legacy sudoers removal and rollback are **pending new approval**.
- The 2026-12-26 execution record is historical evidence for the superseded
  lock policy only.
