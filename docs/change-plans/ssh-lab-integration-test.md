# Change plan: disposable lab VM SSH bootstrap and key-only test (T-013)

- Status: **DRAFT — NOT APPROVED. No execution authorized.**
- Related: ADR-012, ADR-011, `roles/ssh_access/README.md`,
  `tests/test-plan.md` (T-012, T-013).
- Risk class: High risk (SSH). Requires specific explicit human approval for
  this action and a separate approval from any production change.

## 1. Objective and affected host(s)

Validate the first-time authorized_keys bootstrap, `ssh_access` role,
idempotence and rollback on the **disposable QEMU/KVM Debian 13 lab VM only**.
Affected host: `<PRIVATE_LAB_INVENTORY_HOST>` from the untracked
`inventory/lab.yml`. Never target physical or production hosts.

## 2. Exact commands/files and privilege level

All deployment-specific values come from untracked local files:
`inventory/lab.yml`, `inventory/group_vars/lab_vms.yml`,
`inventory/group_vars/ssh_access.yml`, `preseed.conf`,
`installation/debian/lab-vm/authorized_keys`, and private Ed25519 key pairs
outside Git. Replace every `REPLACE_WITH_*` placeholder before use.

Static rehearsal (workstation, no live host contact):

```bash
source .venv/bin/activate && make check
ANSIBLE_ROLES_PATH=roles \
ANSIBLE_YAML_FILENAME_EXT='.yml,.yaml,.json,.example' \
ansible-playbook -i inventory/lab.yml.example playbooks/ssh-access.yml --syntax-check
```

1. Prepare **human administrator** Ed25519 key pairs (do not create an
   automation key before installation):

   ```bash
   # From the repository root. Reuses existing keys on this computer when
   # pointed to, or generates a new Ed25519 pair (passphrase optional,
   # recommended; press Enter at the prompt to omit it).
   scripts/prepare-admin-ssh-keys.sh \
     -o "<PRIVATE_ABSOLUTE_AUTHORIZED_KEYS_PATH>" \
     -p "<PRIVATE_ABSOLUTE_NEW_KEY_PATH>"
   # If a passphrase was set, load it into ssh-agent for interactive Ansible runs:
   # ssh-add "<PRIVATE_KEY_PATH>"
   ```

2. Drop the current password-only disposable VM and build a fresh
   key-provisioned one (all artifacts below are gitignored; verify paths before
   deleting):

   ```bash
   cd installation/debian/lab-vm
   # Stop and remove the old disposable VM artifacts first.
   rm -f -- "<OLD_DISK_IMAGE>" "<OLD_OVMF_VARS_FILE>" "<OLD_PRESEED_FILE>" \
          "<OLD_PRESEED_ISO>" preseed.cfg
   # AUTHORIZED_KEYS_FILE points at the helper's public-key output file.
   AUTHORIZED_KEYS_FILE="<PRIVATE_ABSOLUTE_AUTHORIZED_KEYS_PATH>" \
   DISK="<VERIFIED_LAB_DISK>" TARGET_HOSTNAME="REPLACE_WITH_HOSTNAME" \
   TARGET_USERNAME="REPLACE_WITH_USERNAME" ./prepare-preseed.sh
   PRESEED_FILE=preseed.cfg OUTPUT_ISO="<PRESEED_ISO>" ./make-preseed-iso.sh
   ./start-lab-vm.sh --create --install "<PRESEED_ISO>"
   ```

3. Verify key-based login from the loopback forward and check the console
   before continuing.

Snapshot and recovery verification before any SSH change (VM powered off):

```bash
cd installation/debian/lab-vm
qemu-img snapshot -c "<SNAPSHOT_NAME>" "<DISK_IMAGE>"
qemu-img snapshot -l "<DISK_IMAGE>"
# Start the VM with ./start-lab-vm.sh and verify the GUI/VNC console login
# works before continuing.
```

Approved apply — phase 1 connects as the key-provisioned human admin with
passworded sudo (the automation user and its key do not yet exist; only after
section 5 and section 8 are satisfied). The role generates the automation
key pair on the controller at `ssh_access_automation_private_key_path` unless
`ssh_access_automation_authorized_keys` supplies one. Ansible skips `command`
tasks in check mode, so on a fresh controller the first run must be a real
apply (it creates the automation key); `--check --diff` is only meaningful
once that key exists:

```bash
source .venv/bin/activate
# First (real) apply: prompts once for the admin sudo password
# (--ask-become-pass) and, if enabled, the optional automation key passphrase.
ANSIBLE_ROLES_PATH=roles \
ansible-playbook -i inventory/lab.yml playbooks/ssh-access.yml \
  --ask-become-pass
# Idempotence: a second real apply must report zero changed tasks.
ANSIBLE_ROLES_PATH=roles \
ansible-playbook -i inventory/lab.yml playbooks/ssh-access.yml \
  --ask-become-pass
# Optional no-change rehearsal for any later apply (key already exists):
ANSIBLE_ROLES_PATH=roles \
ansible-playbook -i inventory/lab.yml playbooks/ssh-access.yml \
  --check --diff --ask-become-pass
# If a passphrase was set on the generated automation key, load it for phase 2.
# ssh-add "<PRIVATE_AUTOMATION_KEY_PATH>"
# To omit the passphrase prompt entirely, set
# ssh_access_automation_key_prompt_passphrase: false in private vars.
```

Phase 2 (connecting as `ssh_access_automation_user`; the role dispatches to
the lock-only path and runs explicit `sudo -n /usr/sbin/usermod -L <admin>`
argv without become). Extra vars are required: the inventory's host-level
`ansible_user` outranks the CLI `-u` flag, so the connection user must be
overridden with `-e`, and the automation key must be passed explicitly
unless an `ssh-agent` already holds it:

```bash
ANSIBLE_ROLES_PATH=roles \
ansible-playbook -i inventory/lab.yml \
  -e "ansible_user=<AUTOMATION_USER>" \
  -e "ansible_ssh_private_key_file=<PRIVATE_AUTOMATION_KEY_PATH>" \
  playbooks/ssh-access.yml
```

Privileges: phase 1 uses Ansible `become: true` (root) on the lab VM via the
human admin's passworded sudo; phase 2 runs without become, using only the
reviewed scoped `NOPASSWD` sudoers rule; normal user privileges on the
workstation for QEMU/snapshot operations. No `sshpass`, no password-based SSH,
no direct-WAN exposure.

## 3. Verified current state and assumptions

- Lab VM is created by `prepare-preseed.sh` with an installer-created admin
  user, a password hash in gitignored `preseed.cfg`, membership in `sudo`, and
  `openssh-server`; SSH is exposed only through the loopback-bound QEMU
  forward documented in `installation/debian/lab-vm/README.md`.
- No public key, private inventory or private vars exist in the repository.
- The `ssh_access` role has passed static checks only; no VM apply has run.
- The current password-only VM is dropped and replaced with a fresh
  key-provisioned install (step 2 above) so no temporary password SSH step is
  needed. A separately approved console/OOB key installation remains the only
  alternative for an already-installed VM.

## 4. Expected effect and service impact

- Creates the dedicated automation user/group with a locked password during
  the **first role apply** (phase 1), generates its controller-side Ed25519
  key pair with an optional passphrase (or installs supplied keys) and
  installs the reviewed scoped `NOPASSWD` sudoers file validated by
  `visudo -cf`.
- Adds human admin users to the configured admin group and installs their
  Ed25519 keys in phase 1; locks their passwords in **phase 2** once connected
  as the automation user, executing explicit
  `sudo -n /usr/sbin/usermod -L <admin>` argv with `become: false` (the
  reviewed scoped sudoers list contains the matching literal
  `usermod -L <admin>` entry), so phase 1 passworded sudo remains functional.
- Installs the `sshd` drop-in with key-only settings and `AllowGroups`;
  `sshd -t`, `sshd -T` and the handler chain gate the service reload.
- Service impact: one brief `ssh` reload; console remains available. No
  firewall, routing, storage, mount or network-forward changes.

## 5. Backup/recovery point and independent recovery access

- Recovery point: fresh powered-off qcow2 snapshot created and listed in
  section 2 immediately before the apply.
- Independent recovery access: QEMU GUI/VNC console verified by logging in
  before the SSH change (record the verification timestamp in the approval).
- Note: after admin passwords are locked, console password login for those
  accounts is unavailable; recovery uses the snapshot or rescue boot.

## 6. Validation and success criteria

- `sshd -t` exits 0; `sshd -T` shows `passwordauthentication no`,
  `kbdinteractiveauthentication no`, `permitrootlogin no`,
  `pubkeyauthentication yes`, `permitemptypasswords no` and expected
  `allowgroups`.
- Key-based SSH login succeeds for the human admin and the automation user;
  password authentication is rejected from the loopback forward.
- `sudo -l` for the automation user shows only the reviewed scoped
  `NOPASSWD` commands; human admin sudo still requires a password.
- A second phase-1 apply (human admin connection) reports zero changed tasks;
  a repeated phase-2 apply reports the lock task as `ok` with no host
  modification (`usermod -L` is a no-op on an already-locked password).
- Password login attempts for every managed admin are rejected from the
  loopback forward after phase 2.
- No unintended firewall, storage or network exposure changes.

## 7. Rollback steps and verification

Protected rollback (preferred): power off the VM, run
`qemu-img snapshot -a "<SNAPSHOT_NAME>" "<DISK_IMAGE>"`, verify with
`qemu-img snapshot -l`, restart without `--install`, and confirm pre-change
SSH behavior from the console.

Soft rollback from the verified console (if only the SSH layer needs
reverting): remove the managed `sshd` drop-in and sudoers file, run
`sshd -t`, reload `ssh`, verify `sshd -T` and login behavior, and restore the
admin password from the pre-change recovery record if needed. Verify that
`authorized_keys` and sudoers state are as intended; do not assume a soft
revert undoes all role changes.

## 8. Explicit human approval

- [x] Approve this specific lab SSH change, snapshot, console verification
      and rollback procedure: `T-013-LAB` / `2026-12-26` / `Manuel`.
- [x] Confirm private key custody, `ssh_access.yml` values (including controller
      key path or supplied automation key) and the reviewed
      `ssh_access_sudoers_commands` list (including `usermod -L <admin>`).
- [x] Confirm attestation variables are set only for this approved window.

## 9. Execution record (2026-12-26, T-013-LAB)

- Fresh key-provisioned install from the updated preseed (python3,
  python3-apt added to `EXTRA_PACKAGES`); console and key logins verified
  by the approver; snapshot `post-install-keys` taken powered off.
- Phase 1 (human admin, `--ask-become-pass`): controller automation key
  generated passphrase-less, automation user/group, authorized_keys,
  scoped sudoers rule and key-only `sshd` drop-in installed; handler chain
  `sshd -t` -> `sshd -T` assert -> reload passed after fixing the
  per-value `allowgroups` dump format (commits `1183975`, `1a9a40e`).
  Re-apply reported `changed=0`.
- §6 probes: admin key-only login OK; running `sshd` offers `publickey`
  only; automation key login OK; `sudo -l` for the automation user shows
  exactly `(root) NOPASSWD: /usr/sbin/usermod -L <admin>`.
- Phase 2 (automation user via extra vars, no become): lock task `ok`,
  `changed=0`, repeated apply `changed=0`.
- Rollback verified without touching the live VM: exported the
  `post-install-keys` snapshot to a copy, booted it on a second loopback
  forward, confirmed the pre-change permissive policy (`publickey,password`
  offered) and the absent automation account, then destroyed the copy.
- Attestations were reset to `false` after the window closed. Console
  password login for the locked admin account is expected to fail; that
  final check and any post-policy snapshot remain with the approver.
