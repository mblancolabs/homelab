# Development and validation workflow

The project is tool-neutral. The same workflow applies whether changes are made
manually, with OpenCode, Claude Code, Codex, an IDE assistant or another tool.

## Environments

1. **Workstation / WSL2:** edit, lint, run Ansible syntax checks and unit tests.
2. **Debian lab VM (Hyper-V or QEMU/KVM):** test systemd, Podman, Quadlet,
   mounts, networking and service behavior.
3. **Physical application/storage servers:** hardware-specific acceptance tests
   and approved deployment only.

## Change lifecycle

1. Clarify requirement and acceptance criteria.
2. Check the specification and decision log.
3. Write a plan with scope, dependencies, risks and rollback.
4. Implement a small change.
5. Run static checks.
6. Run relevant VM integration tests.
7. Review diffs, privilege escalation, secret handling and destructive behavior.
8. Obtain explicit approval for production-impacting actions.
9. Deploy in a controlled window.
10. Verify service behavior and recovery path; update docs.

## Configuration hygiene

- Keep deployment-specific values out of tracked automation. Put Ansible values
  in inventory, `group_vars/` or `host_vars/`; pass script values via arguments,
  environment variables or an untracked config file.
- Never use a real personal value as an example default. Use obvious
  placeholders such as `REPLACE_WITH_*` or `<APP_SERVER_IP>`.
- Every new configuration file needs a committed `.example` file and a matching
  `.gitignore` entry for the real file.
- When adding or renaming a configuration key, update the example file,
  validation, documentation and tests in the same change.
- Missing required values must fail clearly; do not silently fall back to the
  author's machine, network or identity.
- For SSH administration (ADR-012), keep `ssh_access_approval_reference`,
  `ssh_access_management_scope_verified` and `ssh_access_recovery_verified` at
  their unset/`false` defaults in examples and CI. Only a human who has
  verified the isolated management path and the recovery point may set those
  attestations in a private, untracked vars file for a specific approved
  change.

## Local setup (WSL2 Debian/Ubuntu)

Create a virtual environment and install development requirements:

```bash
sudo apt update
sudo apt install -y python3-venv git make shellcheck
python3 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip
pip install -r requirements-dev.txt
```

Install `actionlint` from a pinned release and verify the documented SHA256
checksum before trusting the binary:

```bash
actionlint_version=1.7.12
actionlint_sha256=8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8
curl -fsSLo /tmp/actionlint.tgz \
  "https://github.com/rhysd/actionlint/releases/download/v${actionlint_version}/actionlint_${actionlint_version}_linux_amd64.tar.gz"
echo "${actionlint_sha256}  /tmp/actionlint.tgz" | sha256sum --check --strict -
tar -xzf /tmp/actionlint.tgz -C /tmp actionlint
sudo install -m 0755 /tmp/actionlint /usr/local/bin/actionlint
```

The pinned version and checksum must be updated together with the copy in
`.github/workflows/validate.yml`; treat tool version bumps as deliberate,
reviewed changes under the dependency-update policy.

Run:

```bash
make help
make check
```

`make check` is strict: missing tools fail rather than turning into a passing
skip. Install `markdownlint-cli2` 0.25.0, `actionlint` (pinned release as
above) and `gitleaks` using their documented installation methods before
running the complete target. CI installs the same Markdown and actionlint
versions, so locally and in CI the same checks run from one shared definition
(the `static-checks` Make target).

Disposable-VM integration scenarios (ADR-014, issue #13) additionally need
Molecule and QEMU/KVM:

```bash
pip install -r requirements-dev.txt   # includes the pinned Molecule
make integration-debian-base          # NOT part of make check
```

These targets boot and destroy a disposable local guest; missing tools fail
clearly, and the first local VM run requires explicit human approval.

Secret-scanning scopes differ intentionally between environments:

- Local `make secret-scan` always scans the full Git history.
- CI runs on pull requests and pushes scan only the new commits for fast
  feedback on recent changes.
- CI scheduled (weekly) and manually dispatched runs scan the full Git
  history.

`podman` is useful for local investigation, but the Debian VM remains the
authoritative place to validate target Podman/systemd behavior.

## Hosted CI safety constraints

Hosted CI runs only on GitHub-hosted runners and requires **no additional or
deployment secrets**. It may use only the automatic, read-scoped
`GITHUB_TOKEN` where required. Explicitly, CI must not have:

- Self-hosted runners or deployment jobs or deployment environments.
- Private or deployment SSH configuration, cloud credentials, OIDC
  permission or private infrastructure access. The disposable-QEMU
  integration workflow is the explicitly reviewed exception: it may
  generate the harness's scenario-scoped, guest-only ephemeral SSH key
  and NoCloud seed at runtime (ADR-014), confined to the disposable
  guest and destroyed with the scenario; it must never touch personal
  keys, host SSH policy or any real target.
- `pull_request_target` triggers; only `pull_request` is used.

Two separate hosted workflows exist, and their evidence categories differ:

- **Static CI** (`.github/workflows/validate.yml`): lint, syntax, unit and
  secret-scan checks only. It never installs QEMU tooling, never touches
  KVM and never starts a VM.
- **Disposable hosted-QEMU integration CI**
  (`.github/workflows/integration.yml`, issue #14): runs the existing
  `integration-*` Make targets (currently only `integration-debian-base`)
  unchanged on a disposable pinned `ubuntu-24.04` runner. It enables KVM
  device access with GitHub's documented udev rule for hosted runners and
  verifies `/dev/kvm` before doing anything expensive (no TCG fallback, no
  other runner type), installs only the packages the shared harness needs,
  cleans up unconditionally through Molecule's reviewed destroy path and
  uploads no artifacts (no ephemeral directories, keys, seeds, console
  logs, overlays or images). A green integration run is disposable-VM
  evidence only: it is not production readiness, physical acceptance or a
  security-update transaction proof.

Privileged package installation is limited to the disposable GitHub-hosted
runner and does not authorize any change to a real host. These constraints
are safety boundaries: changing any of them requires a separately reviewed
decision.

## Testing levels

- Static: YAML lint, workflow lint (actionlint, including shellcheck linting
  of workflow `run:` blocks where shellcheck is available), Ansible
  syntax/lint (including `playbooks/ssh-access.yml` against example
  inventories), shell lint, secret scan, Markdown lint. Static validation
  never changes SSH access on a host.
- Unit: pure logic and validation helpers.
- Integration: disposable QEMU/KVM Molecule scenarios for host roles
  (`make integration-*`, e.g. `make integration-debian-base`), and
  Podman/Quadlet/systemd behavior on Debian VM. These targets boot and
  destroy disposable guests; they are never part of `make check`. Locally,
  each first run requires explicit human approval; the main `qemu` scenario
  additionally runs unchanged in hosted disposable-QEMU CI (see the hosted
  CI constraints above and ADR-014). See ADR-014 and
  [`../tests/integration/qemu/README.md`](../tests/integration/qemu/README.md)
  for the shared harness and its onboarding checklist.
- Physical acceptance: disk identifiers, UEFI boot, LUKS recovery, real NICs,
  NFS to storage server, transcoding and thermal behavior.

A passing static check does not imply a working service. A passing VM test does
not prove physical hardware behavior.

## Suggested test cases

- VPN disconnect blocks egress and DNS for VPN-required workloads.
- NFS server unavailable: dependent services fail safely and do not write to
  local mountpoint.
- Cloudflare Tunnel disconnect is detected and reported.
- application server reboot restores only expected services and mounts in
  correct order.
- Encrypted volume unavailable: sensitive service does not fall back to
  plaintext storage.
- Backup command fails visibly on authentication, quota, network or storage
  errors.
- SSH key-only change (ADR-012, `playbooks/ssh-access.yml`): only after a
  fresh snapshot, verified console and explicit high-risk approval; fresh key
  logins succeed, SSH password attempts are rejected, human console password
  login and passworded sudo still succeed after apply, the legacy sudoers file
  is absent when no commands are configured, the second apply is idempotent,
  and rollback is demonstrated. The old phase-2 password lock is not run.
- Disk-full conditions generate an alert before critical services fail.
- storage server offline: application server services behave predictably and
  recover when the share returns.
