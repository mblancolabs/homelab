# Deployment readiness checklist

A physical deployment is not ready until all applicable items are satisfied.

- [ ] Hardware inventory verified.
- [ ] Debian install plan reviewed.
- [ ] LUKS design, key custody and recovery tested.
- [ ] Physical/out-of-band recovery access confirmed.
- [ ] SSH and firewall rollback plan tested (ADR-012 lab test T-013 passed;
      separate production SSH approval gate in
      `docs/change-plans/ssh-production-approval-gate.md` closed).
- [ ] Network/VLAN values verified from the actual gateway.
- [ ] NFS export and mount permissions tested.
- [ ] Missing NFS share failure behavior tested.
- [ ] Podman and Quadlet units tested on Debian VM.
- [ ] Any lab-only workaround (for example the QEMU ifupdown
      `network-online.target` drop-in) is documented as opt-in and not carried
      into production by default.
- [ ] Lab-baseline automation (if used) was validated only on disposable VMs; it
      does not replace host-specific review.
- [ ] VPN kill-switch tested for IPv4, IPv6 and DNS.
- [ ] Cloudflare Tunnel access policies reviewed.
- [ ] Backup copy and restore tested; no remote deletion by default.
- [ ] Monitoring and alert delivery tested.
- [ ] Change plan, maintenance window and rollback approved.
- [ ] Human explicitly approved this specific production change.

Passing this checklist is evidence for a human deployment decision; it does not
authorize a tool or agent to deploy by itself.
