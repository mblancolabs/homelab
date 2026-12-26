# Change plan: disposable lab VM SSH bootstrap and key-only test (T-013)

- Status: **REVISED POLICY — NEW EXECUTION NOT APPROVED**
- Related: ADR-012, `docs/runbooks/ssh-lab-bootstrap.md`,
  `roles/ssh_access/README.md`, `tests/test-plan.md`
- Risk: High (SSH). Requires a new explicit approval for this revision.

## 1. Objective and scope

Validate the revised key-only SSH policy on one disposable QEMU/KVM Debian 13
VM: human local passwords remain valid for console and sudo, no phase-2 lock
exists, and the automation account has no sudoers grant by default. Target only
`<PRIVATE_LAB_INVENTORY_HOST>` in the untracked inventory. Never target a
physical or production host.

## 2. Commands, files and privileges

Private inputs: `inventory/lab.yml`, private group vars, `preseed.conf`,
`authorized_keys`, per-human and per-host keys outside Git, and the verified
installer SHA-256 digest. Replace every placeholder deliberately.

Static and local unit rehearsal (no VM contact):

```bash
source .venv/bin/activate
make check
ANSIBLE_ROLES_PATH=roles \
ANSIBLE_YAML_FILENAME_EXT='.yml,.yaml,.json,.example' \
ansible-playbook -i inventory/lab.yml.example playbooks/ssh-access.yml --syntax-check
```

Prepare or repair the disposable VM according to
`docs/runbooks/ssh-lab-bootstrap.md`. If the historical run left its admin
locked, restore the pre-lock snapshot or rebuild; do not run the old phase-2
command. Build ISO media with verified input:

```bash
cd installation/debian/lab-vm
AUTHORIZED_KEYS_FILE="<PRIVATE_AUTHORIZED_KEYS>" ./prepare-preseed.sh
ISO_SHA256="<VERIFIED_MINI_ISO_SHA256>" \
  PRESEED_FILE=preseed.cfg OUTPUT_ISO="<PRESEED_ISO>" \
  ./make-preseed-iso.sh
./start-lab-vm.sh --create --install "<PRESEED_ISO>"
```

Before any SSH change, verify console password login and `sudo -v && sudo -n
true`, power off, create and list a fresh qcow2 snapshot, restart and prove a
fresh human key login.

Open the approval window in section 10 and set both recovery/management
attestations true only for this host and window. Apply through the human admin:

```bash
source .venv/bin/activate
ANSIBLE_ROLES_PATH=roles \
ansible-playbook -i inventory/lab.yml playbooks/ssh-access.yml \
  --limit <PRIVATE_LAB_INVENTORY_HOST> --ask-become-pass
```

The first apply must be real if it generates the controller key. Run the same
command again and require `changed=0`. There is no phase 2. If the admin key is
not in an agent, add `-e ansible_ssh_private_key_file=<PRIVATE_ADMIN_KEY>`.
The generated automation key is needed only for direct automation login probes.

Phase 1 uses human key authentication and passworded sudo. No `sshpass`, SSH
password fallback or direct-WAN exposure is allowed.

## 3. Verified state and assumptions

- The target is a disposable key-provisioned VM with `python3`, `python3-apt`,
  `sudo` and `openssh-server`.
- SSH is reachable only through the reviewed loopback QEMU forward.
- The revised role has static/unit checks but no integration evidence yet.
- The old execution evidence is historical and does not satisfy this plan.

## 4. Expected effect

- Existing human admins retain their password hashes, console access and
  passworded sudo while their exact reviewed SSH keys are managed.
- A dedicated automation account receives a locked local password and reviewed
  key. Empty `ssh_access_sudoers_commands` leaves no sudoers file and removes
  the legacy lock-only managed file.
- The validated key-only drop-in is installed and SSH is reloaded once only if
  effective policy checks pass. No firewall, storage, mount or network-forward
  changes are made.

## 5. Recovery point and independent access

- Fresh powered-off qcow2 snapshot listed before apply.
- QEMU GUI/VNC console independently verified with the human password and sudo
  before apply; record the verification in the approval.
- Preferred rollback is snapshot restore or rebuild. Soft file revert does not
  undo keys or accounts and must not be treated as complete rollback.

## 6. Success criteria

- Fresh human and automation key logins succeed.
- Password-only SSH attempts are rejected for every human and the automation
  account; expected effective policy and `sshd -t` pass.
- Human console password login still succeeds **after apply**.
- Human `sudo -v && sudo -n true` succeeds after apply over a fresh key session
  and at the console.
- The legacy lock-only sudoers file is absent and, with no optional commands,
  `sudo -n true` as automation fails.
- The second apply reports `changed=0`; no unintended network/storage changes
  occur; snapshot rollback is demonstrated and access behavior verified.

## 7. Rollback

Power off, run `qemu-img snapshot -a "<SNAPSHOT_NAME>" "<DISK_IMAGE>"`, list
the snapshot, restart without `--install`, and verify pre-change console, sudo
and SSH behavior. Any console repair or soft revert requires the same approved
window and independent validation.

## 8. Historical approval (closed)

- [x] `T-013-LAB` / 2026-12-26 / project maintainer (approver identity
      sanitized in this template). This approval covered the superseded lock
      policy and is closed; it does not authorize the revised run. Historical
      Git commits may still contain the original record and require review
      before public publication.

## 9. Historical execution record (superseded policy)

On 2026-12-26 the old implementation installed the automation account and
key-only drop-in, verified its effective policy and zero-change reapplies, and
then used phase 2 to lock the human password. Scoped `usermod -L` behavior and
rollback of an exported snapshot copy were demonstrated. Commits `1183975` and
`1a9a40e` fixed issues found during that run.

That result is retained to explain the ADR revision. It is not evidence that
human console/sudo access works, that the current role is idempotent, or that
the legacy sudoers file is removed. No current approval or validation claim is
derived from it.

## 10. New approval for revised T-013

- [ ] Verify private key custody, host-specific key paths, exact inventory and
      empty/reviewed automation sudoers scope.
- [ ] Verify fresh snapshot, independent console, human password and sudo.
- [ ] Approve this exact revised test, validation and rollback:
      `<NEW_APPROVAL_ID>` / `<DATE>` / `<APPROVER>`.
- [ ] Reset both attestations to false and record results after the window.
