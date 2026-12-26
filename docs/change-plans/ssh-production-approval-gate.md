# Change plan: production SSH administration (approval gate only)

- Status: **DRAFT — NOT APPROVED. NO PRODUCTION EXECUTION AUTHORIZED.**
- Related: ADR-012, `docs/safety-and-change-control.md`,
  `docs/runbooks/deployment-readiness.md`, `docs/runbooks/recovery.md`.
- Risk class: High risk (SSH). Requires separate explicit human approval for
  the specific host(s), commands and maintenance window, after all blocking
  discovery and recovery items below are closed.

## 1. Objective and affected host(s)

Introduce key-only SSH administration with a dedicated automation account and
scoped `NOPASSWD` on future physical production host(s). Affected hosts:
`REPLACE_WITH_VERIFIED_PRODUCTION_HOSTS` (from the private, untracked
inventory). No physical host exists in the approved scope yet; this document
is a gate, not authorization.

## 2. Exact commands/files and privilege level

Planned files (all deployment-specific values in untracked private files;
never commit keys, passwords, hostnames, IPs or CIDRs):

- `inventory/hosts.yml`, `inventory/group_vars/ssh_access.yml` (from
  `inventory/group_vars/ssh_access.yml.example`), plus host/group vars.
- `playbooks/ssh-access.yml` with role `roles/ssh_access`.
- Recovery records stored outside Git.

Planned command sequence (execute only after explicit approval):

```bash
source .venv/bin/activate
ANSIBLE_ROLES_PATH=roles \
ansible-playbook -i <PRIVATE_INVENTORY> playbooks/ssh-access.yml --syntax-check
ANSIBLE_ROLES_PATH=roles \
ansible-playbook -i <PRIVATE_INVENTORY> playbooks/ssh-access.yml --check --diff
# Phase 1 (human admin with sufficient sudo, verified key session or console):
ANSIBLE_ROLES_PATH=roles \
ansible-playbook -i <PRIVATE_INVENTORY> playbooks/ssh-access.yml --limit <APPROVED_HOST>
# Phase 2 (dedicated automation user, only after reviewed sudoers scope;
# locks admin passwords via scoped 'usermod -L <admin>'. Override the
# connection user with -e: inventory host-level ansible_user outranks -u):
ANSIBLE_ROLES_PATH=roles \
ansible-playbook -i <PRIVATE_INVENTORY> --limit <APPROVED_HOST> \
  -e "ansible_user=<PRIVATE_AUTOMATION_USER>" \
  -e "ansible_ssh_private_key_file=<PRIVATE_AUTOMATION_KEY_PATH>" \
  playbooks/ssh-access.yml
```

Privileges: Ansible `become: true` (root) via the approved sudo path; physical
or out-of-band console access independent of SSH. No `sshpass`, no
password-based SSH fallback, no direct-WAN SSH exposure.

## 3. Verified current state and assumptions

None verified yet. Blocking discovery before approval:

- Physical host hardware, OS install profile, disk/LUKS layout and recovery
  boot (ADR-001, ADR-007).
- Verified management/VPN topology, VLAN IDs, CIDRs, gateway features and
  fail-closed enforcement; no direct-WAN fallback (ADR-005, ADR-006).
- Independent physical/console/OOB access demonstrated.
- Administrator identities, Ed25519 key custody and passphrase handling, and
  whether the automation key is generated on the controller during the first
  role run or supplied by the operator.
- Reviewed exact `ssh_access_sudoers_commands` list. With admin password
  locking enabled it must contain `/usr/sbin/usermod -L <admin>` for every
  managed admin; the list only authorizes the role's explicit
  `sudo -n` commands (phase 2), never Ansible become tasks.
- Confirmation that locking human admin passwords is compatible with the
  physical console/rescue procedure, or a separately approved break-glass
  console account.

## 4. Expected effect and service impact

- Key-only `sshd` policy with `AllowGroups`, no root login, locked managed
  admin passwords and brief `ssh` reload inside an approved maintenance
  window.
- Dedicated automation user with a `visudo -cf`-validated scoped sudoers rule;
  human admins retain passworded sudo.
- No firewall, routing, VPN, tunnel, storage or backup changes in this plan.
- Service impact: active non-SSH workloads continue; loss of password SSH and
  admin console-password login is intentional and requires the recovery path.

## 5. Backup/recovery point and independent recovery access

- Recovery point: `REPLACE_WITH_TESTED_RECOVERY_POINT` (configuration backup
  and/or verified image/restore), stored outside the host.
- Independent recovery access: `REPLACE_WITH_VERIFIED_CONSOLE_OR_OOB`, tested
  before the change from outside the SSH path.
- Both remain **unresolved**; production SSH changes are blocked until they
  are demonstrated and recorded.

## 6. Validation and success criteria

- `sshd -t` and `sshd -T` confirm key-only policy and expected `AllowGroups`.
- Key login succeeds for human admins and automation user; password login is
  rejected; no direct-WAN SSH reachability exists.
- `sudo -l` confirms the automation scope and human passworded sudo.
- Second apply is idempotent; rollback is demonstrated from the independent
  console/OOB path.
- `docs/runbooks/deployment-readiness.md` and
  `docs/runbooks/recovery.md` items are complete; physical acceptance is
  separately evidenced. Lab or static results alone are not sufficient.

## 7. Rollback steps and verification

From the verified independent console/OOB path: remove the managed `sshd`
drop-in and sudoers file, run `sshd -t`, reload `ssh`, verify `sshd -T`,
restore the pre-change admin password from the recovery record if required,
and verify key/password login behavior and `authorized_keys` state. If config
revert is insufficient, use the tested recovery point and verify boot and
access. Rollback steps remain **untested** until a rehearsal is approved and
documented.

## 8. Explicit human approval

- [ ] All blocking discovery and recovery items in sections 3 and 5 closed.
- [ ] `docs/runbooks/deployment-readiness.md` completed.
- [ ] Approve this specific production SSH change, window, validation and
      rollback: `<APPROVAL_ID>` / `<MAINTENANCE_WINDOW>` / `<APPROVER>`.
