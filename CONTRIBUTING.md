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
Contact the maintainers privately through the repository's configured security
reporting channel, if enabled.
