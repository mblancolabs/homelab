# Scripts

Add only reviewed helper scripts. Scripts must:

- take deployment-specific values from arguments, environment variables or an
  untracked config file; never hardcode hostnames, IPs, usernames, paths,
  timezones, devices or URLs;
- derive their own location from `${BASH_SOURCE[0]}` rather than a personal
  absolute path, and document configuration precedence;
- fail safely and return meaningful exit codes;
- quote variables and validate inputs;
- avoid destructive defaults;
- never embed secrets;
- support dry-run where practical;
- document required privileges and recovery implications.

Backup scripts must not delete remote data by default.

## `prepare-admin-ssh-keys.sh`

Interactive helper for per-administrator Ed25519 SSH key pairs (ADR-012).
Discovers authorized Ed25519 public keys under `$HOME/.ssh` and any paths
passed via `--existing-key` or `EXISTING_KEYS`, asks the operator to point to
the keys to reuse, or generates a new Ed25519 pair (passphrase optional but
recommended). It
writes only validated public keys to the required, gitignored
`AUTHORIZED_KEYS_FILE` (`0600`) for the lab preseed. Output is written
atomically; `--force` replaces rather than appends, so stale keys are removed.
Private keys and passphrases never enter Git and are never printed. Supports
`--dry-run`; refuses to overwrite existing output or private key files unless
`--force` is given for the output file. Precedence:
options > environment variables > generic defaults. It does **not** create the
automation user's key; that is handled by `roles/ssh_access` on its first run.
