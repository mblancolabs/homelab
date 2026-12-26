# ADR-012: First-time SSH bootstrap and key-only administration

- Status: Accepted (design and code only; no SSH change authorized yet)
- Date: 2026-12-26
- Owners: Project maintainers; each execution requires separate explicit human
  approval

## Context

`docs/project-specification.md`, section 8, required key-based SSH
administration, least privilege, a reviewed sudo policy, secrets outside Git
and confirmed out-of-band recovery before changing SSH access, but left the
first-time SSH bootstrap unresolved. T-012 (lab baseline VM
apply/idempotence) is paused because the disposable QEMU/KVM Debian 13 VM is
created by `installation/debian/lab-vm/prepare-preseed.sh` with a password-only
administrator account, a password hash in the generated (gitignored)
`preseed.cfg`, membership in `sudo` via `late_command`, and `openssh-server`
installed. There is no provisioned administrator SSH key, no private
inventory, and no approved first-time bootstrap design.

`docs/safety-and-change-control.md` classifies SSH as High risk: explicit
approval for the specific action, verified console/out-of-band recovery, and
tested rollback. A design or automation request is not authorization to change
SSH on any live host or VM. This ADR resolves the design question only; it
authorizes no execution.

## Decision

1. **First-time key provisioning: installer/preseed `authorized_keys`.**
   `installation/debian/lab-vm/prepare-preseed.sh` gains a generic,
   off-by-default `AUTHORIZED_KEYS_FILE` option. When configured by the
   operator, it validates an untracked file of Ed25519 public keys and injects
   them into the installer-created administrator account's
   `~/.ssh/authorized_keys` during `preseed/late_command` (`0700` directory,
   `0600` file, correct ownership). No keys are injected when the option is
   unset. The preseed password remains a console fallback during installation;
   after the key-based session is verified, the `ssh_access` role locks the
   managed admin passwords (`passwd -l` equivalent via `ansible.builtin.user`
   `password_lock: true`) and disables SSH password authentication. Removal is
   verified by `sshd -T` (`passwordauthentication no`,
   `kbdinteractiveauthentication no`), `sshd -t`, a successful key login, and
   an explicitly rejected password login from the isolated management path.
   For the disposable lab VM, the primary adoption path is to drop the
   existing password-only VM and generate a fresh key-provisioned one from
   this preseed. Re-provisioning keys on an already-installed VM without a key
   requires a fresh preseed install or a separately approved console/OOB
   procedure.

2. **Key custody: per-administrator Ed25519 keys; passphrases optional.**
   Each human administrator uses its own Ed25519 key pair, prepared outside
   Git with `scripts/prepare-admin-ssh-keys.sh` (which can point to existing
   keys on the computer). A passphrase is **recommended but optional** for
   convenience; if one is set, it may be loaded into `ssh-agent` for
   interactive Ansible runs. For first-time lab bootstrap, only human admin
   **public** keys are injected through the untracked `authorized_keys` file.
   The automation account's key is **not** created or set up before
   installation: during the first `ssh_access` run, the role generates an
   Ed25519 key pair on the Ansible controller at an operator-chosen,
   untracked path (prompting once for an optional passphrase with
   `no_log: true`, private key `0600` in a `0700` directory; the prompt can
   be disabled with `ssh_access_automation_key_prompt_passphrase: false`) and
   installs only its public key on the host. If the operator offers a key via
   `ssh_access_automation_authorized_keys`, no key pair is generated.
   Private keys and passphrases are never committed; passphrases may be held
   in `ssh-agent`, a password manager or a hardware token. An unencrypted
   private key increases exposure if the controller or key directory is
   compromised and should be protected by filesystem permissions and limited
   to the disposable lab unless a separate approval covers production.
   The role rejects any key that is not an `ssh-ed25519` public key and
   rejects private-key material or `REPLACE_WITH_*` placeholders. Keys are
   never shared between humans or between lab and production.

3. **Account and sudo policy: dedicated automation user with scoped
   `NOPASSWD`.**
   Human administrators remain members of Debian's `sudo` group with
   passworded sudo (no `NOPASSWD`). A dedicated automation user and group are
   created by `roles/ssh_access`, with a locked account password and Ed25519
   keys. Its sudoers file is a separate `visudo -cf`-validated file under
   `/etc/sudoers.d` granting `NOPASSWD` only to an explicit list of literal
   absolute command specifications (no wildcards, `ALL`, or `PASSWD`/
   `NOPASSWD` tags). One parameterized role (`ssh_access`) serves both lab and
   future production hosts with different private vars, avoiding divergent
   policy code. Because the scoped list cannot cover unrestricted bootstrap,
   provisioning the automation account and its sudoers rules is a two-phase
   operation: phase 1 runs under explicit approval with a human admin account
   that has sufficient sudo rights (from the verified preseed key session or
   console) and **creates** the dedicated automation user/group, its key and
   its reviewed sudoers rules during the first role apply; admin password
   locking is deferred to phase 2 (running as the automation user, with
   `usermod -L <admin>` in its reviewed sudoers scope) so phase 1 passworded
   sudo stays usable for all privileged tasks and handlers. Phase 2 runs only
   the lock path, executing explicit literal
   `sudo -n /usr/sbin/usermod -L <admin>` argv with `become: false`:
   Ansible's become wrapper composes `sudo ... /bin/sh -c '... AnsiballZ_*.py'`,
   which a wildcard-free literal sudoers specification can never match, so
   become-based tasks cannot run as the automation user and fail closed
   instead.

4. **sshd hardening and fail-closed access constraints.**
   `roles/ssh_access` installs a validated drop-in setting
   `PasswordAuthentication no`, `KbdInteractiveAuthentication no`,
   `PermitRootLogin no`, `PubkeyAuthentication yes`,
   `PermitEmptyPasswords no`, `MaxAuthTries` (generic default `3`),
   `X11Forwarding no`, `AllowAgentForwarding no`, and `AllowGroups` from
   private vars (optional `AllowUsers`, with OpenSSH's AND semantics
   documented). Existing configs are checked with `sshd -t` before change;
   the staged drop-in is checked with `sshd -t -f %s`; a fail-closed handler
   chain verifies `sshd -t` and effective settings from `sshd -T` before
   reloading `ssh`. The role does **not** configure firewall, routing, VLAN,
   VPN or WAN exposure and provides no direct-WAN fallback: SSH must remain
   reachable only through the verified isolated management path (lab:
   loopback-only QEMU forward; future production: verified private management
   network or VPN). The role refuses to change anything unless
   `ssh_access_management_scope_verified`, `ssh_access_recovery_verified`, and
   `ssh_access_approval_reference` are attested in private vars.

5. **Verified recovery and rollback gate before any SSH change.**
   For the disposable lab VM: a powered-off qcow2 snapshot/checkpoint and a
   working QEMU GUI/VNC console (or equivalent) must be verified **before**
   any SSH change; rollback is snapshot restore or VM rebuild, with soft
   config revert possible from the console. For future production hosts: a
   separately reviewed and explicitly approved high-risk change plan is
   mandatory, with independently verified physical/console/OOB access and a
   tested recovery point. No production SSH change is permitted until that
   plan is approved and its recovery path demonstrated.

## Alternatives considered

- Temporary password over an isolated management network, then key-only:
  simpler for an already-installed VM, but leaves a password-authentication
  window and requires careful removal; rejected as the primary bootstrap for
  new installs, though a separately approved console/OOB or temporary step may
  be needed for the existing VM.
- Out-of-band console provisioning only: strongest network posture, but the
  documented lab installer already automates account creation and preseed
  injection is repeatable; console-only remains the fallback path.
- Global or broad `NOPASSWD` for Ansible: rejected by least privilege in
  section 8 of the specification; scoped command lists are reviewed instead.
- Shared administrator key or committed public-key list: rejected for key
  custody and public-repository hygiene.
- Listener-level `ListenAddress` restriction inside sshd: deferred; network
  isolation is owned by the verified management/VPN boundary, not by sshd
  fallback rules.

## Consequences

- New lab installs must be built with `AUTHORIZED_KEYS_FILE` set and the
  private key available before Ansible runs. The currently installed
  password-only VM cannot adopt key-only access without a fresh install or an
  explicitly approved console/OOB key-provisioning step.
- Locking the human administrator's password in phase 2 removes console
  password login for that account. Console recovery then requires
  rescue/single-user boot or recovery media, which must be part of the
  verified recovery procedure. The generated automation private key resides on
  the Ansible controller outside Git; controller compromise or key loss
  requires the verified recovery path.
- The automation account's `NOPASSWD` command list must be reviewed against
  the exact privileged tasks in `roles/ssh_access/tasks/main.yml` before
  connecting Ansible as that user; overly broad commands (for example editors
  or interpreters) are not acceptable.
- The role's fail-closed assertions make it refuse to run on example or
  unapproved inventories; this is intentional.

## Security and recovery implications

- High-risk change: explicit human approval, verified console/OOB recovery and
  tested rollback are required for each specific execution, separate from this
  ADR.
- Public keys in untracked files may contain personal comments; treat those
  files as private deployment data. Private keys, passphrases, password hashes
  and generated preseed files must never enter Git.
- No firewall, routing or WAN-exposure change is performed by the role;
  fail-closed management/VPN-only reachability is a precondition, not a
  runtime fallback.
- Static checks and disposable-VM tests are not proof of production
  readiness or physical acceptance.

## Validation required

- Static: `make check` (yamllint, Ansible syntax against example inventories,
  ansible-lint, shellcheck, Markdown lint), `bash -n` and `shellcheck` on
  modified scripts.
- Lab integration (T-013, pending approval): fresh VM snapshot, verified
  console, key-only apply, `sshd -t`/`sshd -T`, key login succeeds, password
  login rejected, scoped `sudo` verified, second apply idempotent, rollback
  verified.
- Physical acceptance: not claimed; requires production recovery design and
  separate approval.

## Residual questions (unresolved)

- Exact administrator identities, Ed25519 public keys and key custody
  arrangements (password manager vs hardware tokens) for lab and production.
- Verified management network/VPN topology, CIDRs and interface facts for any
  physical host (ADR-005/ADR-006 remain open); no direct-WAN fallback.
- Final reviewed `ssh_access_sudoers_commands` list for the automation account,
  including the exact command set used by privileged role tasks.
- Whether locking the human admin password is acceptable for the eventual
  physical console recovery procedure, or whether a separate break-glass
  console account is required.
- Production out-of-band/console hardware, LUKS boot unlock interaction and
  tested recovery point (ADR-007 and `docs/runbooks/recovery.md` remain open).
- Whether a future ADR should add `ListenAddress` or `Match Address`
  restrictions in addition to network-layer isolation.

## Approval gates

- ADR-012 approval covers design and static/code artifacts only.
- Lab execution: separate explicit human approval of
  `docs/change-plans/ssh-lab-integration-test.md`, including fresh snapshot
  and console verification.
- Production execution: separate explicit human approval of
  `docs/change-plans/ssh-production-approval-gate.md` after its unresolved
  discovery and recovery items are closed.
