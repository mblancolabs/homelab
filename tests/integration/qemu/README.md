# Disposable QEMU/KVM integration-test harness (issues #13/#14)

Reusable, local-first Molecule scenarios backed by disposable Debian QEMU/KVM
guests. The shared lifecycle lives here; role scenarios only add their own
scenario files. Static checks (`make check`) never start a VM — every target
here is opt-in.

## Layout

| Path | Purpose |
| --- | --- |
| `playbooks/create.yml` | Role-agnostic VM creation (Molecule `create` step) |
| `playbooks/prepare.yml` | Guest prep + pre-apply evidence (`prepare`) |
| `playbooks/destroy.yml` | Scoped, idempotent teardown (Molecule `destroy`) |
| `fragments/*.yml` | Reusable verification task fragments for scenarios |
| `vm.sh` | VM mechanics: image verification, seed, boot, destroy |
| `.config/molecule/config.yml` | Project-level defaults for scenarios |

Project-level defaults are in `.config/molecule/config.yml` at the repository
root; Molecule automatically loads it as the base configuration and merges
each scenario's `molecule.yml` on top.

## Safety properties

- **Trusted image source.** The scenario pins a versioned official image URL
  plus its SHA-512 digest. `vm.sh image-verify` fails before any guest exists
  when the digest does not match — for the download and for a cached copy. The
  verified image is cached read-only and never booted directly; guests always
  boot a fresh qcow2 overlay. `destroy` never deletes the shared cache.
- **KVM required.** A usable KVM device is required before anything expensive
  happens; there is no silent TCG fallback.
- **Ephemeral guest identity.** The NoCloud seed and the SSH key are generated
  at runtime, outside Git, into Molecule's per-scenario ephemeral directory.
  The seed grants the ephemeral test user (default `ansible-test`)
  noninteractive sudo inside the disposable guest only. This is a
  test-only privilege model
  and is unrelated to ADR-012's human key + passworded-sudo administration path,
  which this harness neither exercises nor changes.
- **Loopback-only SSH.** One dynamically allocated free port is forwarded on
  `127.0.0.1` only; no WAN or LAN exposure. Exactly one virtual hard disk (the
  overlay) plus the read-only NoCloud seed ISO. No preseed ISO, no physical
  disk, no preseed installer.
- **Scenario-scoped resources.** Each scenario gets its own runtime directory
  (a subdirectory of Molecule's per-scenario ephemeral directory, outside Git)
  containing the PID file, monitor socket, console log, overlay, seed, keys and
  port record. `destroy` acts only there.
- **Destroy only removes harness-owned directories.** The harness marks the
  runtime directory with an ownership marker when it creates it (create.yml
  and `qvm boot`, idempotently); `destroy` removes a directory only after
  proving that marker and that the directory's canonical (real) path is a
  proper subdirectory of the expected runtime base (`QVM_RUNTIME_BASE`,
  which the destroy playbook sets to Molecule's ephemeral directory).
  Unmarked, foreign, symlinked or outside-base directories are refused,
  never removed, and a missing base fails closed.
- **Refuses foreign work.** The destroy step reads the scenario's own PID file,
  verifies the PID is a live `qemu-system` process whose command line
  references this scenario's runtime directory, and only then signals it. A
  reused PID, another scenario's VM or a corrupt/foreign PID file is an error,
  never a kill. A failed signal is never treated as successful teardown:
  destroy reports failure and leaves the runtime state intact unless the
  process is confirmed gone. There is no `pkill`/pattern-based cleanup
  anywhere.
- **Fail closed.** Missing tools, missing inputs, missing KVM, digest
  mismatches and unusable paths fail with clear errors. Nothing is silently
  skipped.

These behaviors are unit-tested with mocked commands in
`tests/unit/test-qemu-lifecycle.sh` (part of `make unit`); no VM is started
there.

## Verification fragments

Scenario verifiers `include_tasks` fragments with values from their own
scenario variables:

| Fragment | Keyed by |
| --- | --- |
| `fragments/os.yml` | `qemu_verify_os_distribution` and major version |
| `fragments/packages.yml` | packages present (+ removal allowlist) |
| `fragments/systemd-units.yml` | `qemu_verify_units_enabled_active` |
| `fragments/files.yml` | `qemu_verify_files` (path/owner/group/mode) |
| `fragments/vendor-config-integrity.yml` | vendor hashes, vendor dpkg verify |
| `fragments/scope-integrity.yml` | `qemu_vm_scope_checks` |

The generic VM inputs (image URL/digest, guest user, resource sizes) use the
`qemu_vm_*` namespace; verification inputs use `qemu_verify_*`. Role-specific
variables keep their own role prefix (`debian_base_*`, `podman_base_*`, ...).

`prepare.yml` also records pre-apply evidence for every scenario: SHA-256
hashes of vendor-managed files (`qemu_vm_vendor_hashes`), `dpkg --verify`
output for vendor packages (`qemu_verify_vendor_packages`), the full
installed package set (compared post-apply so nothing is removed without
the scenario's explicit `qemu_verify_packages_removals_allowed` opt-in),
and hashed outputs of selected scope commands (`qemu_vm_scope_checks`,
e.g. SSH, storage, mount and network state). Scenario verifiers re-collect
all of it after the apply and prove it is unchanged, so a role can only
change what it declares.

## Onboarding checklist: adding a future role scenario

Only role-specific files plus one small additive Make target are needed:

1. Create `roles/<role>/molecule/<scenario>/molecule.yml` with:
   - the platform (`platforms: [{name: <scenario>}]`; the instance name must
     match the platform name, which equals the scenario name),
   - `provisioner.inventory.group_vars.all:` with the harness inputs
     (`qemu_vm_image_url`/`qemu_vm_image_sha512` for the target OS image,
     `qemu_vm_vendor_hashes`, `qemu_vm_scope_checks`, and any
     `qemu_verify_*` lists the verifier will use) plus the role's own
     `<role>_*` test variables (generic test values only, e.g. `Etc/UTC`).
   The delegated driver, shared playbooks and verifier are inherited from
   `.config/molecule/config.yml`. A different OS later means only a different
   pinned image URL/digest in a new scenario — no harness change.
2. Add the scenario `converge.yml` (typically `hosts: all`, `become: true`,
   `include_role: name: <role>`), plus `verify.yml` that:
   - includes the shared fragments above with the scenario's lists,
   - adds role-specific assertions (effective behavior, not just file state),
   - adds any run-wide invariants it records in `converge.yml` (see the
     `debian_base` boot-ID and journald-PID markers as the pattern).
   Optional actions (`side_effect.yml` for drift-repair, custom
   `scenario.test_sequence` for expected-failure scenarios) are supported.
3. Add one Make target (not in `make check`), following the
   `integration-debian-base` pattern (recipe lines must use a literal tab in
   the Makefile; shown with spaces here for readability):

   ```make
   integration-<role>:
       @command -v molecule >/dev/null 2>&1 || \
         { echo "ERROR: molecule is required"; exit 1; }
       @command -v qemu-system-x86_64 >/dev/null 2>&1 || \
         { echo "ERROR: qemu-system-x86_64 is required"; exit 1; }
       cd roles/<role> && \
         MOLECULE_PROJECT_DIRECTORY=$(CURDIR) \
         ANSIBLE_ROLES_PATH=$(CURDIR)/roles \
         molecule test --scenario-name <scenario> --destroy=always
   ```

4. Extend the static-check scopes for any new script or task file:
   `bash -n`/`shellcheck` (Makefile `bash-syntax`/`shellcheck` find paths) and
   `.ansible-lint` `kinds` for task-file fragments outside conventional
   directories.
5. Run `make check` (must still pass and never start a VM), then run the new
   `make integration-<role>` target only with explicit human approval, and
   record sanitized evidence under `tests/integration/`.

## Hosted CI (issue #14)

The main `qemu` scenario also runs in GitHub Actions on disposable
GitHub-hosted runners (`.github/workflows/integration.yml`, job
`molecule-qemu`), via the same Make target used locally:

- CI target: `make integration-debian-base` (role `debian_base`, scenario
  `qemu`).
- Triggers: `pull_request`, `push` to `main` and `workflow_dispatch`; pinned
  `ubuntu-24.04` runner, pinned action SHAs, `contents: read` only, a
  30-minute job timeout and concurrency cancellation for superseded PR runs.
- The runner installs only what the harness needs (QEMU system emulator and
  `qemu-img`, one NoCloud ISO builder, the SSH client, curl and CA
  certificates) and enables KVM device access with the udev rule GitHub
  documents for hosted runners (the `runner` user is not in the `kvm`
  group by default); the strict `/dev/kvm` readable/writable preflight
  still runs before anything expensive, and there is no TCG fallback or
  other runner type.
- Cleanup runs unconditionally (`if: always()`) through Molecule's reviewed
  `molecule destroy` path, followed by a read-only audit that fails if any
  QEMU process was left behind. Nothing is ever killed by the workflow and no
  ephemeral directory, key, seed, console log, overlay or image is uploaded
  as an artifact.
- Evidence from hosted runs is recorded, sanitized, in
  [`../debian-base-molecule-results.md`](../debian-base-molecule-results.md).

**Adding a future role's scenario to CI:** follow the onboarding checklist
above (scenario files plus one Make target), then add exactly one matrix row
to the `molecule-qemu` job — `target` (the new Make target), `role` (the
directory under `roles/`) and `scenario` (the Molecule scenario name). The
checkout, KVM preflight, dependency installation, run, cleanup and audit
steps are matrix-driven and need no changes.

**Local-only scenarios:** the `qemu-drift` and `qemu-negative` scenarios are
not in the CI matrix for now; they remain local-only targets
(`make integration-debian-base-drift` and
`make integration-debian-base-negative`), to be added as further matrix rows
in a separately reviewed change.

## Running and evidence

- `make integration-debian-base` — first apply, idempotence, verify, destroy
  (also run in hosted CI; see above).
- `make integration-debian-base-drift` — drift-repair scenario (local-only).
- `make integration-debian-base-negative` — invalid timezone must fail before
  any change (local-only).

Each run boots one disposable guest and destroys it (including on failure,
via `molecule --destroy=always`). Runtime state lives outside the repository.
The recorded debian_base run results (T-016) are in
[`../debian-base-molecule-results.md`](../debian-base-molecule-results.md).

## Limits

- Disposable-VM lab integration only. A passing run is not production
  readiness, physical acceptance or a security-update transaction proof.
- Hosted CI is intentionally narrow: only the main `qemu` scenario runs
  there (see "Hosted CI (issue #14)" above). Drift, negative and future
  scenarios stay local-only until separately reviewed; hosted VM integration
  is not production readiness, physical acceptance or a security-update
  transaction proof.
- The manual T-015 change-plan path
  (`docs/change-plans/debian-base-lab-integration-test.md`)
  remains the human-approved evidence trail for the private lab inventory;
  this harness does not replace it.
