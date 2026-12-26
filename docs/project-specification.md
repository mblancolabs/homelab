# Project specification

**Status:** reusable baseline template. Adapt this document to the actual
deployment before implementation.

## 1. Purpose

Provide a secure, maintainable and reproducible way to build and operate
home-server infrastructure. The project supports single-server and multi-node
deployments, with clear separation between reusable configuration and private
deployment data.

## 2. Deployment model

Define one or more roles for your machines. Common roles include:

- **Application server:** container workloads, media services, web applications
  and compute-heavy tasks.
- **Storage server:** NFS/SMB shares, media libraries, backup targets and file
  services.
- **Backup target:** local or remote encrypted backup storage.
- **Network services:** DNS, monitoring, reverse proxy or tunnel services, where
  appropriate.

A single physical machine may perform several roles. Do not create unnecessary
complexity just to match the example profile.

For every host, document:

- Hardware model, CPU architecture, RAM and storage.
- Operating system, version and update policy.
- Disk identity, filesystem, mountpoints and health.
- Network interfaces, addressing, VLAN membership and firewall boundaries.
- Physical or out-of-band recovery access.
- Services assigned to the host and their dependencies.

Keep actual serial numbers, MAC addresses, IP maps, hostnames and secrets in
private deployment records.

## 3. Reference technology choices

The starter template uses these as reference patterns, not universal
requirements:

- Debian stable minimal server for Linux hosts.
- Podman for containers.
- systemd + Quadlet for container lifecycle management.
- Ansible for repeatable host configuration.
- nftables and AppArmor for host security where supported.
- LUKS for appropriate local encrypted storage.
- Cloudflare Tunnel as one possible remote-access pattern; alternatives should
  be documented in an ADR.

Record alternatives and reasons before replacing a reference choice. Do not
assume Docker Compose semantics map perfectly to Podman/Quadlet.

## 4. Service planning

Create a service inventory for your deployment. For each service record:

| Field | Description |
| --- | --- |
| Service | Name and purpose |
| Host/role | Which machine runs it |
| Runtime | Native package, container, VM or external service |
| Data | Persistent paths and backup coverage |
| Network | Listeners, clients, VLANs and exposure |
| Dependencies | DNS, storage, VPN, database, identity, etc. |
| Secrets | Required credentials and where they are stored |
| Recovery | Restore and validation procedure |
| Health | How actual service functionality is checked |

Avoid treating a running process or container as proof that the application and
its dependencies work.

## 5. Storage and data flow

- Identify disks by verified UUID/model/serial and filesystem; never rely on
  guessed `/dev/sdX` names.
- Document ownership, permissions, mount options and backup coverage for every
  persistent path.
- Remote mount failures must not permit applications to write into empty local
  mountpoint directories.
- Restrict NFS/SMB access to required clients and networks. Avoid wildcard
  exports; use read-only access where practical.
- Keep application databases and caches local unless there is a deliberate,
  tested reason to put them on shared storage.
- Test restores, not merely backup command completion.

## 6. Network and exposure

- Define trusted, server, IoT, guest and other relevant network zones only where
  useful.
- Record verified VLAN IDs, CIDRs, DHCP scopes, DNS and inter-zone firewall
  policy in private deployment configuration.
- Prefer outbound tunnels or carefully controlled reverse-proxy patterns over
  casually opening inbound router ports.
- Document IPv4, IPv6, DNS and multicast behavior.
- Do not expose administration interfaces directly to the public internet.

## 7. VPN policy

If a workload requires a VPN:

- Define exactly which processes/containers must use it.
- Select and document the enforcement mechanism (gateway policy, isolated
  network namespace, sidecar or equivalent).
- Ensure IPv4, IPv6 and DNS cannot bypass the VPN.
- On VPN failure, block traffic rather than falling back to the normal WAN.
- Test from inside the workload's network namespace.

## 8. Security baseline

- SSH key-based administration and least privilege.
- Carefully reviewed sudo policy and firewall rules.
- Security updates with a documented reboot strategy.
- Host security controls appropriate to the OS.
- Container least privilege, minimal capabilities, read-only paths where
  practical, resource limits and image update policy.
- Secrets stored outside Git; encrypted secret files must not have their
  decryption key committed.
- Encryption and key recovery documented before sensitive data is placed on a
  host.
- Physical/out-of-band recovery access confirmed before changing SSH, firewall,
  storage or boot configuration.

### Approved SSH bootstrap baseline (ADR-012)

The first-time administration-access path is decided in
[`ADR-012-ssh-bootstrap-and-administration.md`](decisions/ADR-012-ssh-bootstrap-and-administration.md):

- First-time administrator keys are injected via an opt-in, generic lab
  preseed `authorized_keys` step. SSH password and keyboard-interactive
  authentication are disabled and verified with real accepted-key and
  rejected-password sessions plus `sshd -t`/`sshd -T`.
- Human administrator passwords remain valid for console login and passworded
  sudo; the role never locks their account passwords. The preseed password is
  therefore retained deliberately, not used as an SSH fallback.
- Per-administrator Ed25519 keys are held outside Git, with passphrases
  recommended but optional; only public keys enter untracked inventory
  variables.
- Day-to-day Ansible applies use a human key and passworded sudo. A dedicated
  key-only automation user has no sudoers grant by default; any literal
  `NOPASSWD` commands require separate review and do not authorize normal
  Ansible become tasks.
- `sshd` is key-only with `AllowGroups`, no root login, and fail-closed
  approval/recovery/management-scope attestations; no direct-WAN fallback.
- Any SSH change requires a verified snapshot plus console/OOB recovery path
  and separate explicit high-risk human approval. The ADR design authorizes no
  execution; the revised policy needs fresh lab validation, and residual
  key-custody, network and production-recovery questions remain tracked in
  `docs/decisions/decision-log.md`.

## 9. Backup policy

For every data class define:

- Source and destination.
- Encryption and key custody.
- Frequency and whether operation is manual or automated.
- Versioning and retention.
- Deletion behavior.
- Monitoring and failure notification.
- Restore procedure and test frequency.

Use additive/copy-only behavior by default. Do not enable remote deletion or
pruning without an explicit, reviewed retention decision. A backup is not
accepted until a restore has been tested.

## 10. Monitoring

Monitor both host health and service functionality:

- Disk capacity and health.
- CPU, memory, temperature and load.
- Service health and dependency availability.
- Remote mounts and expected data paths.
- VPN egress and DNS behavior where relevant.
- Backup success and restore verification.
- Tunnel/reverse-proxy availability and alert delivery.

## 11. Implementation order

1. Discover hardware, operating systems, disks, network and recovery access.
2. Define host roles, data flows, threat model and service inventory.
3. Finalize encryption, backup and recovery plans.
4. Build a disposable Linux lab matching the target OS.
5. Implement and test the baseline configuration.
6. Configure storage and network boundaries.
7. Implement services incrementally.
8. Test failure modes and restore procedures.
9. Conduct physical acceptance testing.
10. Deploy only with an approved change plan and rollback.

## 12. Open decisions

Track unresolved choices in `docs/decisions/decision-log.md`. Never silently
resolve an open decision in code.
