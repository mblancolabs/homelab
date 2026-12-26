# Recovery plan index

Create and test detailed procedures before production deployment.

Lab-only note: disposable Debian VM baseline automation (ADR-011) may be rolled
back by restoring the VM snapshot/checkpoint or rebuilding the VM. That is not a
production recovery procedure and does not satisfy the physical-host recovery
items below.

SSH note (ADR-012): key-only hardening locks managed administrator passwords,
so console password login for those accounts is unavailable. Test SSH lockout
rollback from the verified console on the disposable VM (T-013) before any
production change; the lab procedure, including the non-destructive snapshot
rollback proof, is documented in
[`ssh-lab-bootstrap.md`](ssh-lab-bootstrap.md). Production SSH recovery
requires separate explicit approval and an independently verified
out-of-band path.

Required procedures:

- [ ] Physical console access and rescue boot
- [ ] SSH lockout / firewall rollback
- [ ] Failed network/VLAN/routing change
- [ ] LUKS unlock failure and recovery-key use
- [ ] Failed `/etc/fstab` or systemd mount configuration
- [ ] Podman/Quadlet unit fails to start
- [ ] NFS server unavailable or wrong export mounted
- [ ] VPN failure and traffic-leak response
- [ ] Cloudflare Tunnel outage
- [ ] Backup authentication/quota failure
- [ ] Restore application server configuration and application state
- [ ] Restore storage server data and encrypted backup

For each procedure document symptoms, prerequisites, safe diagnostics, recovery
steps, verification and escalation. Store recovery keys separately from this
repository and the systems they unlock.
