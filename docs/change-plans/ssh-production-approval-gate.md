# Change plan: production SSH administration (approval gate only)

- Status: **DRAFT — NOT APPROVED. NO PRODUCTION EXECUTION AUTHORIZED.**
- Related: ADR-012, safety/change-control, deployment-readiness and recovery
  runbooks.
- Risk: High. Requires separate approval for specific hosts, commands and a
  maintenance window after every blocker below is closed.

## 1. Objective and scope

Introduce key-only SSH with human local passwords retained for console/sudo and
a dedicated key-only automation account with no default sudo grant. Affected
hosts: `REPLACE_WITH_VERIFIED_PRODUCTION_HOSTS` from private inventory. The
revised policy has completed the current T-013 lab test; production review
remains separately gated.

## 2. Planned command and privilege

Private inventory, host/group vars and recovery records remain untracked. After
static rehearsal and an approved window:

```bash
source .venv/bin/activate
ANSIBLE_ROLES_PATH=roles \
ansible-playbook -i <PRIVATE_INVENTORY> playbooks/ssh-access.yml \
  --limit <APPROVED_HOST> --ask-become-pass
```

The playbook targets only `ssh_access` and uses `serial: 1`; `--limit` is still
mandatory for the approved host. Connect as the verified human admin with a key
and passworded sudo. There is no phase-2 password lock and no automation-user
apply command. Optional literal automation sudo commands, if any, require an
independent exact review and are not Ansible become grants.

Physical or OOB console access must be independent of SSH. No `sshpass`,
password-based SSH fallback or direct-WAN exposure is permitted.

## 3. Blocking discovery

None is verified yet. Close all applicable items before approval:

- Hardware, OS install, disk/LUKS layout and recovery boot (ADR-001/007).
- Management/VPN topology, VLANs, CIDRs and gateway enforcement (ADR-005/006).
- Independent physical/OOB access demonstrated before the change.
- Administrator identities, key custody, per-host controller key paths and
  private-key storage outside Git.
- Existing human accounts and working console/sudo passwords; the role does not
  create missing human admins or recover locked passwords.
- Exact `ssh_access_sudoers_commands`, normally empty. Non-empty literal rules
  support only separately reviewed explicit `sudo -n` tasks, never normal
  become-based Ansible roles.
- Revised T-013 evidence, including successful post-apply human console/sudo,
  rejected password SSH, idempotence and rollback.
- Any host-specific `Match` blocks and real per-account connection tests.

## 4. Expected effect and impact

- Key-only SSH with `AllowGroups`, no root login and a brief reviewed reload.
- Human local passwords remain valid for console and passworded sudo; their
  hashes are not managed by the role.
- Dedicated automation account with locked local password and no sudoers file
  by default. No network, VPN, storage or backup changes are included.

## 5. Recovery point and independent access

- Recovery point: `REPLACE_WITH_TESTED_RECOVERY_POINT`, stored outside the host.
- Independent access: `REPLACE_WITH_VERIFIED_CONSOLE_OR_OOB`, demonstrated
  before approval with working human console login and sudo.
- Production changes remain blocked until both are demonstrated and recorded.

## 6. Success criteria

- Fresh human and automation key logins succeed; password-only SSH attempts are
  rejected for every managed account and no direct-WAN SSH path exists.
- Human console password login and passworded sudo succeed after apply.
- `sshd -t` and effective policy pass for reviewed connection contexts.
- Optional automation sudo scope is exact; with empty scope no managed sudoers
  file exists and normal automation sudo fails.
- Second apply is idempotent and rollback is demonstrated independently.
- Deployment-readiness and recovery documents are complete; physical acceptance
  is separately recorded. Static/lab evidence alone is insufficient.

## 7. Rollback

From independent console/OOB, remove only reviewed managed files, run
`sshd -t`, reload, and verify all account/key states, or use the tested recovery
point. Authorized-key and account changes are not undone by a simple file
revert. Human passwords should remain unchanged; investigate any deviation
rather than attempting to invent credentials. Rollback remains untested until
rehearsed and evidenced.

## 8. Explicit human approval

- [ ] Every discovery and recovery blocker closed.
- [ ] Revised T-013 evidence reviewed.
- [ ] Deployment-readiness checklist complete.
- [ ] Approve this exact host, window, command, validation and rollback:
      `<APPROVAL_ID>` / `<MAINTENANCE_WINDOW>` / `<APPROVER>`.
