# Quadlet units

This directory will hold reviewed `.container`, `.pod`, `.network`, `.volume`
and related Quadlet source files.

Do not add real secrets or production endpoints. Do not hardcode host paths,
hostnames, IP addresses, usernames, ports, timezones or image tags that vary per
deployment; use templated variables or documented deployment values. Before a
unit is considered ready, document:

- user context (rootless/rootful) and service account;
- image source and update/pinning policy;
- capabilities, devices, read-only paths and resource limits;
- persistent data locations and backup/restore;
- network exposure and VPN policy;
- systemd dependencies, ordering and failure behavior;
- health checks, logs and operational runbook.

No production service units are included in this scaffold.
