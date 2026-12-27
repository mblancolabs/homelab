# ADR-013: Debian host baseline and OS-specific implementations

- Status: Accepted for design; implementation and lab validation pending
- Date: 2026-12-27
- Owners: Project maintainers

## Context

The repository is intended to be adaptable to different operating systems, but
its current reference target and lab evidence are Debian-specific. The proposed
`debian_base` role needs a small, reviewable baseline without implying that
Debian package and update behavior is portable to every Linux distribution.

The existing `podman_base` and `ssh_access` roles assert the Debian family and
use `apt`. The lab installer under `installation/debian/lab-vm/` is also
Debian-specific. Implementing another host-base role would not, by itself, make
those layers support another operating system.

Debian and Ubuntu belong to Ansible's `Debian` OS family, but that fact alone
does not establish compatible package names, service defaults, update origins
or validated behavior. Arch Linux has a rolling, full-system upgrade model and
must not be assigned a fictitious equivalent of Debian's security-only
unattended-upgrade policy.

## Decision

1. **Implement `debian_base` as the first OS-specific baseline.**

   The initial support claim is limited to Debian 13 in a disposable lab VM.
   The role must verify the detected distribution and supported release rather
   than treating every member of the Debian OS family as supported. Ubuntu and
   other derivatives require separate, explicit support decisions and tests.
   The development controller dependency is pinned in `requirements-dev.txt`;
   implementation and CI must use that supported Ansible version rather than
   assuming compatibility with every Ansible release.

2. **Preserve a common operational policy across baseline implementations.**

   Current and future OS-specific roles should provide these semantics where
   the target OS supports them:

   - an explicitly configured timezone, required as a deployment value rather
     than invented or defaulted, and verified time synchronization;
   - persistent, size-bounded journald storage;
   - a safe, generic, overridable package installation set;
   - an empty-by-default removal list containing only explicitly named,
     opt-in removals;
   - no implicit `autoremove`, broad cleanup or unrequested package removal;
   - no automatic reboot by default; and
   - clear failure for missing required values and unsupported OS/releases.

   Deployment-specific values remain in private inventory,
   `group_vars/` or `host_vars/`. The role must not invent a timezone, package
   inventory or other value from an operator's machine.

3. **Use Debian-native mechanisms for the Debian implementation.**

   Manage timezone and time synchronization, persistent journald with a
   reviewed and overridable size cap, explicit packages, and Debian unattended
   security upgrades. The timezone is a required deployment value: the role
   must fail clearly when it is missing, placeholder or invalid, and must not
   infer it from the controller or invent a default. The role itself does not
   reboot the host and configures no automatic reboot by default. Its
   documentation must identify pending reboot handling as an operator
   responsibility rather than claiming that installing updates completes every
   update immediately.

4. **Treat other operating systems as separate backends, not variable
   overrides.**

   A future Ubuntu implementation may share reviewed Debian-family tasks when
   behavior is genuinely identical, but it needs its own support declaration
   and VM evidence. A future Arch implementation needs a deliberately reviewed
   rolling-release update policy; it must not silently reuse Debian's
   security-only unattended-upgrade design. Each backend may have
   implementation-specific variables and mechanisms while preserving the common
   safety policy above.

5. **Defer a generic dispatcher until a second backend exists.**

   Do not add an unproven `linux_base` abstraction now. When at least two
   backends have concrete requirements, a small entry-point role may select one
   from gathered Ansible distribution facts and fail clearly on unsupported
   systems. It must not rely on a user-supplied OS name that can disagree with
   the host, and it must not expose generic settings that a backend cannot
   honor.

6. **Keep the portability boundary explicit.**

   Supporting another OS in a host-base role does not extend support to the
   installer, `podman_base`, `ssh_access`, storage, firewall or service roles.
   Those layers require their own OS-specific review, implementation and
   validation. SSH, storage and firewall changes retain their independent
   approval and recovery gates.

7. **Keep the baseline scope explicitly limited.**

   `debian_base` excludes, and must not silently configure:

   - SSH administration (handled by `ssh_access`);
   - storage, LUKS or mount configuration;
   - firewall, routing, VLAN, VPN or tunnel policy;
   - container or Quadlet workload deployment (prerequisites remain separate,
     for example `podman_base`);
   - application services or their dependencies.

   Adding any of these to `debian_base` requires a separate reviewed decision.

## Alternatives considered

- Build a universal `linux_base` role immediately: rejected because a single
  implementation provides no evidence for a stable cross-OS interface.
- Make one role portable through package-name and service-name variables:
  rejected because update semantics, release models and safety behavior differ
  too much for variable substitution alone.
- Accept every Debian-family distribution in `debian_base`: rejected because an
  OS-family fact is not evidence of Ubuntu or derivative support.
- Rename the role after adding a second OS: avoidable by keeping the explicit
  `debian_base` name and adding a dispatcher only when it has a real purpose.

## Consequences

- The first implementation remains small and Debian-specific, with
  `debian_base_` variable names and no Ubuntu or Arch support claim.
- Concrete Debian package defaults and the journald size cap must be reviewed
  and documented with the role implementation; they are not inferred from a
  private deployment.
- A second supported OS increases the test matrix and may require shared
  Debian-family tasks, a separate backend, or a later dispatcher.
- Existing Debian-only installers and roles remain unchanged and retain their
  current support boundaries.
- Neither implementation nor second-apply idempotence is established by this
  ADR.

## Security and recovery implications

- Package installation and update configuration can change a host. Any lab
  apply requires a fresh snapshot, verified console recovery and explicit
  approval for that specific execution; production use requires a separate
  approved change plan.
- Disabling automatic reboot avoids uncontrolled availability loss but can
  leave updates awaiting a reboot. Reboot need and completion must be monitored
  and handled through the applicable change process.
- An unsupported distribution or release must fail before changing packages or
  configuration. No fallback package manager or direct-WAN behavior is
  permitted.
- Installed packages are not removed automatically for rollback. Lab rollback
  is snapshot restoration or VM rebuild; production rollback is not defined by
  this design.

## Validation required

- Static checks: strict `make check`, Ansible syntax/lint using sanitized
  example inventory, and local unit coverage for reusable validation logic
  where practical.
- Debian lab integration: record the exact role/commit, VM environment and
  Debian release; verify first apply, zero unintended changes on second apply,
  timezone and synchronized time, unattended security upgrades, no automatic
  reboot, persistent bounded journald, expected packages, and no unexpected
  removals.
- Confirm that the baseline does not change SSH policy, storage, firewall,
  networking, VPN or applications, and demonstrate snapshot rollback or
  rebuild.
- Validate every future OS backend independently in a matching disposable lab.
  Static checks and Debian VM evidence do not establish Ubuntu, Arch,
  production or physical-hardware readiness.

## Approval gates

- This ADR authorizes documentation and implementation work only; it does not
  authorize applying the role to a VM or host.
- The disposable Debian VM apply remains subject to the preconditions and
  explicit approval in GitHub issue #3.
- Ubuntu, Arch and production support require separate reviewed decisions;
  none is claimed here.
