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
