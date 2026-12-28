# ADR-014: Disposable local QEMU/KVM integration-test harness

- Status: Accepted; implemented, harness unit-tested, and the debian_base
  scenarios passed on the first approved local VM run (2026-12-28).
  Amended 2026-12-29 (issue #14, PR #27) to add bounded hosted
  disposable-CI wiring for the main scenario.
- Date: 2026-12-28
- Owners: Project maintainers
- Related: ADR-011, ADR-012, ADR-013, GitHub issues #13, #3, #14

## Context

The repository validates host-configuration roles with static checks
(`make check`) and explicit, human-approved manual lab runs (T-015 for
`debian_base`). That proves behavior once, but there is no reusable automated
VM lifecycle: every future role (`podman_base`, `ssh_access` lab scenarios,
storage roles) would otherwise re-implement disposable-VM plumbing or skip
integration evidence entirely.

A host-configuration role can only be meaningfully tested on a real guest OS
boot: systemd unit enablement and restart behavior, timers, journald, APT
periodic machinery, package installation and idempotence are not observable
from lint or unit tests alone.

Containers are not equivalent evidence for this project's baseline roles: a
privileged container is not a booting systemd host, does not exercise systemd
generator/timer machinery the same way, and cannot represent disk, boot, or
reboot behavior. Evidence from containers would create a false impression of
VM-level validation for roles whose entire subject is host state.

The Molecule/QEMU test-tooling ecosystem contains outdated third-party QEMU
drivers that are not maintained against current Molecule; the harness must not
depend on one.

Hosted CI integration was initially out of scope for the harness
(issue #13) and remained a separate decision (issue #14). Standard
GitHub-hosted x64 runners do expose a KVM device with working nested
virtualization, but the runner user lacks access to it by default and the
runner remains a disposable, untrusted-for-production environment, so any
CI wiring needs its own reviewed boundaries.

## Decision

1. **Build a shared, local-first, role-agnostic harness.**
   `tests/integration/qemu/` owns generic VM mechanics (lifecycle playbooks,
   verification fragments, `vm.sh`), and `.config/molecule/config.yml`
   provides project-level Molecule defaults inherited by every scenario. A new
   role scenario adds only its own `molecule.yml`/`converge.yml`/`verify.yml`
   plus a small additive Make target. The harness uses standard Molecule
   lifecycle playbooks with the built-in delegated driver (named `default`
   in Molecule 26.x); no third-party QEMU driver is used.

2. **Disposable QEMU/KVM guests as the backend.**
   Each scenario boots exactly one disposable guest: one virtual hard disk (a
   fresh qcow2 overlay) plus a read-only runtime-generated NoCloud seed ISO,
   KVM acceleration required (no silent TCG fallback), user-mode networking
   with SSH forwarded to `127.0.0.1` on a dynamically allocated port only, and
   per-scenario runtime state (PID file, monitor socket, console log) outside
   Git. There is no preseed ISO, no physical disk and no existing private
   inventory involvement. Molecule's `--destroy=always` tears the guest down,
   including on failure.

3. **Trusted image source with a pinned digest.**
   Scenarios pin a versioned official `cloud.debian.org` image URL together
   with its SHA-512 digest. The harness downloads only when no verified cache
   entry exists, verifies the digest strictly (128-hex comparison) before any
   guest is created, and refuses both a changed download and a cached copy
   that no longer matches the pin. A digest bump must change the URL and the
   digest in the same reviewed change. The image URL/digest are plain scenario
   inputs (`qemu_vm_image_url`, `qemu_vm_image_sha512`), so a future OS
   backend is an additive scenario, not a harness rewrite; no Ubuntu/Arch
   support is added now (ADR-013).

4. **Ephemeral SSH credential lifecycle.**
   Each create generates an Ed25519 key pair at runtime in the scenario's
   ephemeral directory, outside Git, injected into the guest via the NoCloud
   seed for a dedicated ephemeral test user. Keys live and die with the
   scenario: they are generated fresh, used only over loopback, and destroyed
   with the scenario runtime directory. No personal or deployment key material
   is involved, and nothing is committed.

5. **Test-only noninteractive sudo, explicitly bounded.**
   The seed grants the ephemeral test user (default `ansible-test`, never
   root) `NOPASSWD` sudo inside the disposable guest so Ansible `become` can
   configure it. This privilege exists only within a guest that is destroyed
   at the end of the run; it is unrelated to and does not touch ADR-012's
   human passworded-sudo administration path, the automation account's
   sudoers policy, or any real host. The harness neither requires nor
   produces any NOPASSWD grant outside the disposable guest.

6. **Scoped, idempotent, ownership-proven teardown.**
   Destroy reads only the scenario's own PID file, verifies the recorded PID
   is a live `qemu-system` process referencing that scenario's runtime
   directory, and refuses (never kills) foreign or reused PIDs. A failed
   signal is never treated as success: teardown is only considered complete
   once the process is confirmed gone, otherwise the runtime state is
   preserved and destroy fails. File cleanup removes a directory only after
   proving the harness ownership marker (written when the harness creates
   the runtime directory and idempotently by `qvm boot`) and that the
   directory's canonical (real) path is a proper subdirectory of the
   configured runtime base (`QVM_RUNTIME_BASE`, the Molecule ephemeral
   directory); unmarked, foreign, symlinked or outside-base directories are
   refused, never removed, and a missing base fails closed. Cleanup never
   follows symlinks.
   These behaviors are unit-tested with mocked commands in
   `tests/unit/test-qemu-lifecycle.sh`.

7. **Verification data flow.**
   `prepare.yml` records pre-apply evidence (hashes of vendor-managed
   configuration files, `dpkg --verify` output for the scenario-declared
   vendor packages, the full installed package set, and hashed outputs of
   selected SSH/storage/mount/network evidence commands). Scenario verifiers
   re-collect the same evidence after the apply and compare, proving the role
   changed only what it declares — including that nothing present before the
   apply was removed without explicit scenario opt-in, and that the effective
   unattended-upgrade origins match the reviewed patterns exactly.
   Shared fragments cover OS identity, package state, systemd unit state and
   file state; role-specific assertions stay in the role's scenario.

8. **Local-first execution; bounded hosted CI (amended 2026-12-29,
   issue #14).**
   Integration targets are explicit Make targets (`make
   integration-debian-base`, ...) and are never part of `make check` or
   `static-checks`. Locally, VM runs are opt-in and the first run of a
   scenario requires explicit human approval. Issue #14 (PR #27) added a
   separate hosted workflow (`.github/workflows/integration.yml`) that
   runs the unchanged `integration-debian-base` target on a disposable
   GitHub-hosted `ubuntu-24.04` runner: it grants the runner user access
   to the KVM device with the udev rule GitHub documents for hosted
   runners (the device exists there with working nested virtualization,
   but is `root:kvm 0660` and the runner user is not in the `kvm` group),
   keeps the strict readable/writable `/dev/kvm` preflight (no TCG
   fallback, no other runner type), installs only the packages the
   harness needs, cleans up unconditionally through Molecule's destroy
   path followed by a read-only leftover-process audit, uploads no
   artifacts, and currently runs only the main `qemu` scenario via a
   one-entry matrix. The drift and negative scenarios remain local-only
   until a separately reviewed change adds them as further matrix rows.

## Alternatives considered

- **Containers (Podman/Docker) as the integration backend:** rejected; see
  Context. Host-state behavior (timers, journald, boot-adjacent state) is not
  equivalent, and the evidence would be misleading for this project's roles.
- **Third-party Molecule QEMU driver:** rejected as unmaintained/outdated;
  custom create/destroy playbooks on the built-in `delegated` driver give the
  same standard lifecycle with reviewable, unit-testable mechanics.
- **Libvirt/virt-install pool management:** rejected; more host-side state
  (pools, networks, storage volumes) than a test harness should own, and
  harder to scope teardown safely.
- **Per-role VM plumbing:** rejected by issue #13's goal; duplication would
  make each future scenario a new review surface with its own safety risk.
- **Running integration tests in `make check`:** rejected; static validation
  must never boot VMs (issue #13 requirement).

## Consequences

- `requirements-dev.txt` pins Molecule 26.11.1 alongside ansible-core 2.22.1;
  version bumps are deliberate, reviewed changes.
- Scenarios duplicate their variable blocks deliberately so each remains
  self-contained and reviewable.
- The first consumer is `roles/debian_base/molecule/qemu/` with two companion
  scenarios (drift-repair, negative timezone); other roles follow the
  checklist in `tests/integration/qemu/README.md`.
- The image cache (~340 MB per pinned image) lives in the controller user's
  cache directory and is never deleted by scenario teardown.
- Manual T-015 evidence remains the human-approved record for the private lab
  inventory; this harness supplements it and does not close issue #3.

## Security and recovery implications

- No production host, physical disk, SSH policy, firewall, storage or network
  configuration is touched: guests are fresh disposable images, networking is
  user-mode and loopback-only, and teardown is ownership-proven and scoped.
- Ephemeral keys and seeds are generated at runtime outside Git and destroyed
  with the scenario; no secret material enters commits, logs or evidence.
- Digest pinning prevents silently consuming a replaced or tampered image.
- The `NOPASSWD` grant is confined to a disposable guest; it establishes no
  precedent for host automation privilege (ADR-012 boundary preserved).
- A stale, interrupted run leaves a running QEMU process owned by the user;
  the next run's initial destroy or an explicit `vm.sh destroy` cleans it up,
  and never touches other VMs.

## Validation required

- Static: `make check` extended to the new files (YAML, Ansible syntax/lint,
  bash syntax, ShellCheck, Markdown, actionlint, secret scan) — must pass and
  never start a VM (proven by a `make -n check` unit assertion).
- Unit: `tests/unit/test-qemu-lifecycle.sh` covering digest-mismatch refusal,
  KVM-required behavior, path containment, scoped and idempotent destroy,
  foreign/reused-PID refusal and symlink safety, with mocked commands.
- VM integration: the local scenarios run only after explicit human approval,
  with sanitized evidence recorded under `tests/integration/`; a passing run
  is not production readiness or physical acceptance.

## Approval gates

- This ADR authorizes the harness implementation, documentation and local
  static/unit validation only.
- The first host-changing local VM run (any `make integration-*` or Molecule
  create/converge/verify command) required and received explicit human
  approval before execution; the passing debian_base runs are recorded in
  `tests/integration/debian-base-molecule-results.md` (T-016).
- The hosted-CI wiring (issue #14) was reviewed and approved through PR #27
  (including the KVM udev step for hosted runners, approved by the
  repository owner during that review). Changing its boundaries — runner
  type, KVM handling, scenario matrix, triggers, permissions — still
  requires a separately reviewed decision.
