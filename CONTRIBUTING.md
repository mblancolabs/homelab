# Contributing

Contributions are welcome. Please keep changes safe, reproducible and useful
beyond one specific home network.

## Before opening an issue or pull request

- Search existing issues and decision records.
- Do not post passwords, tokens, private keys, LUKS recovery keys, public IPs,
  personal addresses, private hostnames, serial numbers or unredacted network
  diagrams.
- Use placeholders such as `APP_SERVER_IP`, `STORAGE_SERVER_IP`,
  `HOME_LAN_CIDR` and `SECRET_FROM_VAULT`.
- Explain whether a proposal is generic or depends on particular hardware,
  firmware, ISP, gateway, cloud provider or region.

## Pull requests

- Keep one logical change per PR.
- Explain the problem, proposed change, alternatives, risks and rollback.
- Include validation evidence. Distinguish lint/syntax checks from VM tests and
  physical hardware tests.
- Update the specification, decision log, runbooks and tests when behavior or
  assumptions change.
- Never include a deployment workflow that targets real infrastructure without
  a separate design review and explicit approval gates.

## Tests for new roles and features

Every new role or feature must ship with its corresponding tests in the same
pull request. Do not defer coverage to an untracked "later"; any accepted gap
must be documented and tracked in an issue.

- **Static:** YAML lint, Ansible syntax and `ansible-lint` must cover the new
  files. Extend `Makefile` lint/syntax paths when adding new locations.
- **Unit:** validation/preflight and other pure logic get localhost-only tests
  under `tests/unit/`, wired into `tests/unit/run.sh`, covering both accepted
  and rejected inputs. Validation must fail before any host-changing task.
- **Integration:** roles/features that change host state get a Molecule
  scenario on the shared QEMU/KVM harness (issue #13) with first apply,
  idempotence and state verification, wired into CI per issue #14. Until that
  harness is merged, include static and unit coverage plus an explicit
  integration test/change plan, and record the gap in the pull request and a
  tracking issue.
- Reuse the shared harness and its verification fragments instead of per-role
  VM plumbing. Scenarios must isolate VM resources and use generic test
  values, never private inventory, real hostnames or secrets.
- A test that cannot run because a required tool is missing must fail, not
  silently skip. Integration scenarios stay out of `make check` but get an
  explicit Make target.
- Report exact commands and results, and distinguish static, unit, VM
  integration and physical acceptance. A change is not complete until its own
  tests have actually been executed; see the testing levels in
  [`docs/development-workflow.md`](docs/development-workflow.md).

## Style

- Never hardcode deployment-specific values (hostnames, IPs, CIDRs, domains,
  usernames, paths, disks, ports, timezones, URLs, image tags or secret
  references). Use inventory, variables, arguments, environment variables or an
  untracked local config file.
- Track only sanitized `.example` files; keep real inventory and config
  untracked and listed in `.gitignore`.
- Prefer readable YAML and shell with comments explaining non-obvious safety
  constraints.
- Use Ansible modules rather than shell commands where practical.
- Pin or constrain dependencies deliberately; document update policy.
- Avoid provider-specific or agent-specific assumptions in canonical docs.
- Do not mark examples production-ready unless they have been tested on the
  stated platform.

## Security reports

Do not open a public issue for an exploitable vulnerability or exposed secret.
Follow [`SECURITY.md`](SECURITY.md) for private reporting and sanitized report
requirements.
