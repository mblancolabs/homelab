# Lab SSH bootstrap runbook (ADR-012)

Operational, step-by-step guide for key-only SSH administration on the
disposable Debian lab VM. Follow it end to end when rebuilding the VM or
re-applying the policy. Design rationale: `ADR-012`; exact approved commands
and the 2026-12-26 execution record:
`docs/change-plans/ssh-lab-integration-test.md`; role reference:
`roles/ssh_access/README.md`; VM build details:
`installation/debian/lab-vm/README.md`.

Scope: the disposable QEMU/KVM lab VM only. Production SSH is gated by
`docs/change-plans/ssh-production-approval-gate.md` and is NOT covered here.

## Prerequisites (all untracked, outside Git)

- `installation/debian/lab-vm/preseed.conf` with `EXTRA_PACKAGES` including
  `python3,python3-apt` (Ansible needs an interpreter plus python3-apt for
  the `apt` module on the guest).
- `installation/debian/lab-vm/authorized_keys` built by
  `scripts/prepare-admin-ssh-keys.sh` (public keys only, `0600`).
- Private inventory: `inventory/lab.yml` (VM in both `lab_vms` and
  `ssh_access` groups), `inventory/group_vars/lab_vms.yml`
  (loopback address, forwarded SSH port, pinned
  `ansible_python_interpreter`) and `inventory/group_vars/ssh_access.yml`
  (attestations `false` until an approved window opens).
- Optional `~/.ssh/config` alias for interactive key-only tests:

  ```sshconfig
  Host lab-vm
      HostName 127.0.0.1
      Port 2222
      User <USERNAME>
      IdentityFile ~/.secrets/<ADMIN_KEY>
      IdentitiesOnly yes
      PasswordAuthentication no
      KbdInteractiveAuthentication no
      StrictHostKeyChecking accept-new
  ```

## Rebuild the VM

```bash
cd installation/debian/lab-vm
rm -f -- lab-vm.qcow2 lab-vm-OVMF_VARS.fd preseed.cfg <OLD_PRESEED_ISO>
AUTHORIZED_KEYS_FILE="$PWD/authorized_keys" ./prepare-preseed.sh   # password prompt
PRESEED_FILE=preseed.cfg OUTPUT_ISO="$PWD/<NEW_ISO>" ./make-preseed-iso.sh
./start-lab-vm.sh --create --install "$PWD/<NEW_ISO>"
```

Keep `mini.iso`, `preseed.conf` and `authorized_keys`. The installer reboots
when finished and QEMU exits (`-no-reboot`); that exit means success.

## Verify and snapshot (gates for the apply)

1. `./start-lab-vm.sh` (GUI), log in at the console with the preseed password
   (independent recovery path), then power off cleanly.
2. `qemu-img snapshot -c <SNAPSHOT_NAME> lab-vm.qcow2` and verify with
   `qemu-img snapshot -l`.
3. Clear the stale forward entry after every rebuild (host keys change;
   `accept-new` only handles new keys): `ssh-keygen -R '[127.0.0.1]:2222'`.
4. Key-only proof: `ssh -o BatchMode=yes lab-vm` (or
   `ssh -i <KEY> -p 2222 <USERNAME>@127.0.0.1`) must log in with no prompt.

## Open the approved window

- Record the approval ID, date and approver in the change plan section 8.
- Set `ssh_access_management_scope_verified` and
  `ssh_access_recovery_verified` to `true` in
  `inventory/group_vars/ssh_access.yml` — only for this window.

## Phase 1 (human admin with passworded sudo)

Ansible connects to `ansible_host` directly and ignores the `lab-vm`
ssh_config alias, so the admin key must be reachable: start an agent in the
same shell (`eval "$(ssh-agent -s)"; ssh-add <ADMIN_KEY>`) or pass
`-e ansible_ssh_private_key_file=<ADMIN_KEY>`. The first apply must be real,
not `--check`: Ansible skips `command` tasks in check mode, so the controller
automation key would never be generated and the run fails reading it.

```bash
source .venv/bin/activate
ANSIBLE_ROLES_PATH=roles \
ansible-playbook -i inventory/lab.yml playbooks/ssh-access.yml --ask-become-pass
```

Prompts: admin sudo password, then an optional passphrase for the generated
automation key (blank = none). Then re-run the same command: it must report
`changed=0`. Expect the handler chain `sshd -t` -> `sshd -T` policy assert
-> `ssh` reload; the role refuses to reload `sshd` on any policy mismatch.

## Phase 2 (automation user; locks admin passwords)

Override the connection user with extra vars — the inventory's host-level
`ansible_user` outranks the CLI `-u` flag — and pass the automation key
explicitly unless an agent holds it:

```bash
ANSIBLE_ROLES_PATH=roles \
ansible-playbook -i inventory/lab.yml \
  -e "ansible_user=<AUTOMATION_USER>" \
  -e "ansible_ssh_private_key_file=<PRIVATE_AUTOMATION_KEY_PATH>" \
  playbooks/ssh-access.yml
```

Expect the lock-only dispatch (all policy tasks skipped) and `changed=0`;
a repeat apply also reports `changed=0`. After this, the human admin's
console password login and passworded sudo are dead **by design**; day-2
Ansible runs connect as the automation user within its one-command scope,
and anything broader needs the snapshot or console.

## Validation probes (controller, no secrets)

```bash
ssh -o BatchMode=yes lab-vm                            # admin key works
ssh -o PubkeyAuthentication=no -o BatchMode=yes \
    -p 2222 <USERNAME>@127.0.0.1                        # -> (publickey) only
ssh -i <AUTOMATION_KEY> -o IdentitiesOnly=yes -o BatchMode=yes \
    -p 2222 <AUTOMATION_USER>@127.0.0.1 'sudo -n -l'    # one usermod rule
```

Remaining human check: at the next boot, the locked admin's old password
must fail at the console.

## Recovery

- Half-applied state (handler chain aborted before reload: policy files
  present, running `sshd` still permissive): remove
  `/etc/ssh/sshd_config.d/<DROP_IN>` on the guest (console or
  `ssh -t lab-vm 'sudo rm ...'`) and re-run phase 1 to re-trigger the chain.
- Rollback: power off, `qemu-img snapshot -a <SNAPSHOT_NAME> lab-vm.qcow2`,
  restart, verify pre-change behavior from the console.
- Non-destructive rollback proof (no touch to the live VM):

  ```bash
  qemu-img convert -U -l <SNAPSHOT_NAME> -O qcow2 lab-vm.qcow2 <COPY>.qcow2
  cp lab-vm-OVMF_VARS.fd <COPY>-OVMF_VARS.fd
  DISK_IMAGE=<COPY>.qcow2 OVMF_VARS_FILE=<COPY>-OVMF_VARS.fd SSH_PORT=2223 \
    ./start-lab-vm.sh --headless --daemonize
  # Expect 'Permission denied (publickey,password)' for the admin (old policy
  # back) and a refusal for the automation account (absent at snapshot time).
  # Stop the copy, then delete <COPY>.qcow2 and <COPY>-OVMF_VARS.fd.
  ```

## Close the window

Reset both attestations to `false` in
`inventory/group_vars/ssh_access.yml`. The role's approval gate fails closed
again; the next apply requires a new recorded approval.

## Known pitfalls (all hit during the 2026-12-26 run)

- No `ssh-agent` in the playbook shell -> `Permission denied (publickey)`.
- Inventory `ansible_user` beats CLI `-u`; phase 2 needs `-e ansible_user=`.
- `--check` before the first apply fails (controller key never generated).
- Guest without `python3`/`python3-apt` -> every module fails at facts.
- Stale `known_hosts` entry after a rebuild blocks the connection.
- A failed handler leaves files installed but `sshd` not reloaded.
