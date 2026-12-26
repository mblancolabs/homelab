# ssh_access

Parameterized Debian role for key-only SSH administration, a dedicated
automation account with scoped `NOPASSWD`, and fail-closed approval gates
(ADR-012). This is **design/code only**: it has not been applied to any live
host or VM, and it does not authorize an SSH change by itself.

## Scope

- Ensures `openssh-server` is installed and `ssh` is enabled.
- Creates a dedicated automation user and group with a locked password.
  During the first run, it either installs supplied Ed25519 public keys for the
  automation user or generates an Ed25519 key pair on the Ansible controller
  (untracked path, optional passphrase) and installs only its public key.
- Manages human administrator group membership and Ed25519 `authorized_keys`;
  locks their preseed passwords in phase 2 (connected as the automation user,
  via explicit scoped `sudo -n usermod -L <admin>` commands without become,
  so phase 1 passworded sudo remains available).
- Installs a `visudo -cf`-validated, narrowly scoped `NOPASSWD` sudoers file
  for the automation user only. Human administrators keep passworded sudo via
  Debian's `sudo` group.
- Installs an `sshd -t`-validated drop-in disabling password and
  keyboard-interactive authentication and root login, restricting logins with
  `AllowGroups` (and optional `AllowUsers`), and limiting authentication
  attempts.
- Refuses to proceed unless human approval/reference and management-scope and
  recovery attestations are set in private vars.

Out of scope: firewall, routing, VLAN, VPN, tunnel or WAN exposure changes;
host keys, disk/LUKS, backups, secrets storage, and any direct-WAN SSH
fallback. Management-only or VPN-only reachability must be verified out of
band (see ADR-012 and `docs/change-plans/`).

## Inputs and defaults

`defaults/main.yml` holds only safe generic defaults. All deployment-specific
values come from untracked `inventory/group_vars/ssh_access.yml` (see
`inventory/group_vars/ssh_access.yml.example`), `host_vars/` or `--extra-vars`.

Required (no defaults; assertions fail on missing or `REPLACE_WITH_*` values):

- `ssh_access_approval_reference`: identifier of the explicit human approval
  for this specific SSH change.
- `ssh_access_management_scope_verified`: `true` only after human verification
  of isolated management/VPN-only SSH reachability with no direct-WAN fallback.
- `ssh_access_recovery_verified`: `true` only after human verification of the
  snapshot plus console/OOB recovery path.
- `ssh_access_automation_user`: dedicated Linux username for Ansible.
- `ssh_access_automation_authorized_keys`: optional list of Ed25519 public
  keys offered for the automation user. When empty (default), the first run
  generates an Ed25519 key pair on the controller instead.
- `ssh_access_sudoers_commands`: non-empty list of literal absolute command
  specifications granted `NOPASSWD` to the automation user. No wildcards,
  `ALL`, or `NOPASSWD`/`PASSWD` tags are accepted. With
  `ssh_access_lock_admin_passwords` enabled (default), the list **must**
  contain `{{ ssh_access_usermod_bin }} -L <admin>` for every managed admin;
  the role asserts this. Note the list only authorizes what the role runs
  through explicit `sudo` (phase-2 password locking); it cannot authorize
  Ansible `become` tasks (see Privileges below).
- `ssh_access_allow_groups`: non-empty list of Linux group names allowed to
  log in via SSH. If `ssh_access_allow_users` is also set, OpenSSH requires a
  user to match **both** lists.
- `ssh_access_admin_users`: non-empty list of mappings, each with `name`,
  `authorized_keys` (non-empty list of Ed25519 public keys) and optional
  `groups` (extra local groups). Admin users must already exist on the host
  (for example from the lab preseed) and are added to
  `ssh_access_admin_group` with `append: true`.

Generic overridable defaults include package/service names, `sshd`, `visudo`,
`usermod` and `sudo` binary paths, `sshd_config.d` and `sudoers.d` paths,
drop-in/sudoers file names, `ssh_access_admin_group` (`sudo`),
`ssh_access_automation_group` (`ansible`), `ssh_access_max_auth_tries` (`3`),
`ssh_access_lock_admin_passwords` (`true`) and
`ssh_access_exclusive_authorized_keys` (`true`).

Generic overridable defaults for key generation:
`ssh_access_automation_private_key_path` (empty by default; required on the
controller only when generating), `ssh_access_automation_key_generate` (`true`),
`ssh_access_automation_key_prompt_passphrase` (`true`),
`ssh_access_automation_key_comment` (`ssh-access-automation`) and
`ssh_access_ssh_keygen_bin` (`/usr/bin/ssh-keygen`).

Key policy: every configured key must be an `ssh-ed25519` public key. Private
keys stay outside Git; a passphrase is recommended but optional (ADR-012).
When generating, the role prompts once on the controller for an optional
passphrase (`echo: false`, `no_log: true`; leave blank for an unencrypted key,
or set `ssh_access_automation_key_prompt_passphrase: false` to skip the prompt
entirely), creates the parent directory `0700` and private key `0600`, and
reads the `.pub` file for installation on the host. Generation runs once per
play (`run_once: true`), so use host/group-specific private key paths when
hosts need distinct automation keys. Supplying
`ssh_access_automation_authorized_keys` skips generation entirely.

## Privileges and two-phase bootstrap

`tasks/main.yml` runs the shared preflight assertions and then dispatches on
the effective connection user:

- **Phase 1 — `tasks/apply.yml`** (connection user is a human admin): all
  privileged tasks use `become: true` and rely on the Ansible connection and
  become configuration in the private inventory. The automation user and group
  are **created by the role during the first apply**, after the preflight
  assertions and package/service checks and before `authorized_keys`, sudoers
  and the `sshd` drop-in are installed. Phase 1 must connect as an existing
  key-provisioned human admin with sufficient passworded sudo rights (from
  the lab preseed or console), under explicit human approval.
- **Phase 2 — `tasks/lock.yml`** (connection user is the automation user):
  runs **only** the admin password lock, executing explicit literal
  `{{ ssh_access_sudo_bin }} -n {{ ssh_access_usermod_bin }} -L <admin>`
  argv with `become: false`. Ansible `become` composes
  `sudo ... /bin/sh -c '... AnsiballZ_*.py'`, which a wildcard-free literal
  sudoers specification can never match, so become-based tasks cannot run as
  the automation user; the role deliberately fails closed there instead.

`ssh_access_lock_admin_passwords` defaults to `true`, and the lock is
**gated on the connection user being the automation user**, so it runs only
in phase 2. Locking the human admin's password during phase 1 would invalidate
that user's passworded sudo before the sudoers file, `sshd` drop-in and
handlers finish. Ansible must connect using an SSH **key**, never a
password, before the phase-2 lock. The phase-2 lock task reports `ok`
(`changed_when: false`): `usermod -L` is a no-op on an already-locked
password and a non-root automation user cannot read `/etc/shadow`, so the
change is verified by the rejected password login defined in the change plan.
After phase 2, console password login for managed admin accounts becomes
unavailable; recovery then requires the verified console/rescue procedure
documented in the change plan.

## Validation before any SSH change

1. Shared preflight assertions (approval, recovery, management scope,
   variable types, no placeholders, Ed25519-only keys, scoped sudoers
   commands, sudoers coverage of every admin password lock).
2. `sshd -t` on the existing effective configuration before any modification
   (phase 1 only).
3. `copy`/`template` `validate`: `visudo -cf %s` for sudoers and
   `sshd -t -f %s` for the staged drop-in.
4. Handler chain on drop-in change (definition order, fail-closed):
   `sshd -t` → `sshd -T` effective-policy assertion → `service: state: reloaded`.
   A syntax or policy mismatch aborts before `sshd` is reloaded.

## Usage (requires explicit approval)

The end-to-end lab procedure — rebuild, snapshot and console gates, the
approval window, both phases, validation probes and recovery — is documented
in `docs/runbooks/ssh-lab-bootstrap.md`.

Copy `inventory/group_vars/ssh_access.yml.example` to the untracked
`inventory/group_vars/ssh_access.yml`, replace every `REPLACE_WITH_*` value,
set the attestations only after verification, then (from the repo root)
`ANSIBLE_ROLES_PATH=roles ansible-playbook -i <PRIVATE_INVENTORY>
playbooks/ssh-access.yml`. A fresh VM snapshot and verified console access
are mandatory before execution. No execution is authorized by this README.

## Rollback

Protected rollback (preferred): restore the powered-off VM snapshot/checkpoint
or rebuild the disposable VM; on production, use the separately approved
console/OOB recovery procedure.

Soft rollback when console access is available and only the SSH layer needs
reverting: remove the managed drop-in file and sudoers file, run `sshd -t`,
reload `ssh`, verify `sshd -T` and restore the admin password from the
pre-change recovery record. Restoring the password does **not** undo
`authorized_keys` or sudoers changes; verify with `visudo -cf`, `sshd -T` and
a console/key login check. No production rollback is claimed as tested.

## Validation and status

- Static checks: `make check` (yamllint, Ansible syntax on example
  inventories, ansible-lint, shellcheck, Markdown lint).
- Disposable-VM integration (T-013) was executed on 2026-12-26 under
  approval `T-013-LAB`: key-only policy live on the running `sshd`, scoped
  automation sudo verified, zero-change re-applies for both phases, and
  rollback proven on an exported snapshot copy. See
  `docs/change-plans/ssh-lab-integration-test.md` section 9.
- No production integration or physical acceptance is claimed; production
  remains gated by `docs/change-plans/ssh-production-approval-gate.md`.
