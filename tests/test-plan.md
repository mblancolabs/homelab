# Initial test plan

| ID | Scenario | Expected result | Environment |
|---|---|---|---|
| T-001 | Ansible syntax/static validation | Playbooks/roles parse and lint; no deployment occurs | Workstation/CI |
| T-002 | Podman + Quadlet unit lifecycle | Unit starts/stops and survives reboot as designed | Debian VM |
| T-003 | VPN disconnect | VPN-required workloads cannot reach WAN or external DNS | Debian VM / isolated lab |
| T-004 | NFS unavailable | Dependent app does not start or write into empty local mountpoint | Debian VM |
| T-005 | storage server reboot/offline | application server reports dependency failure and recovers cleanly | Lab/physical |
| T-006 | Encrypted volume unavailable | Sensitive service fails closed; no plaintext fallback | Debian VM then physical |
| T-007 | Cloudflare Tunnel disconnect | Alert generated; no alternate inbound exposure | Lab |
| T-008 | Backup authentication/quota failure | Non-zero result and alert; remote data unchanged | Test account |
| T-009 | Restore backup | Restored files match expected content | Isolated restore target |
| T-010 | Disk capacity threshold | Alert before service failure | VM/physical |
| T-011 | Lab baseline automation static checks | `make check`/Ansible syntax+lint covers lab baseline role/playbook with example inventory only | Workstation/CI |
| T-012 | Lab baseline idempotence (disposable VM) | Role applies on fresh disposable Debian 13 VM, second apply reports no unintended changes; only intended packages/settings change; no firewall/storage/network exposure changes | Disposable Debian VM |

## Results

- T-002 (Podman + Quadlet unit lifecycle): passed on the disposable QEMU/KVM Debian 13 VM after a lab-only `network-online.target` fix. Evidence and limits: [`integration/podman-quadlet-results.md`](integration/podman-quadlet-results.md). Reboot persistence was verified; physical acceptance was not.
