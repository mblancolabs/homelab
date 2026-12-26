# Preflight inventory runbook

Complete this before writing host-specific automation. Keep actual outputs in a
private location; commit only sanitized facts that are safe to publish.

## application server

- [ ] Exact model and BIOS/UEFI version
- [ ] CPU model, architecture and virtualization features
- [ ] RAM and SSD model/capacity/health
- [ ] Current OS and boot mode
- [ ] NIC names, MAC addresses (keep private), link speeds and driver
- [ ] Current IP/DHCP reservation and gateway (keep private)
- [ ] Physical console / recovery access
- [ ] Existing data and verified backup
- [ ] Intended Debian installer and LUKS plan

Read-only discovery commands (verify output before sharing):

```bash
hostnamectl
lscpu
free -h
lsblk -o NAME,SIZE,TYPE,FSTYPE,UUID,MOUNTPOINTS
findmnt
ip -br link
ip -br address
sudo smartctl -a /dev/REPLACE_WITH_VERIFIED_DISK
```

Do not copy a device name from an example into a destructive command. Identify
the correct disk independently.

## storage server

- [ ] OS distribution, version, kernel and architecture
- [ ] Disk model, filesystem, UUID, mount options and SMART health
- [ ] Confirm the intended data mountpoint (`<DATA_MOUNTPOINT>`) is the verified
      data disk
- [ ] Current NFS/Samba/DLNA config and clients
- [ ] Free space and backup status
- [ ] Recovery access and verified backup

## Network

- [ ] Gateway exact model and firmware
- [ ] VLAN IDs, subnet/CIDR, DHCP scopes and reservations
- [ ] Inter-VLAN firewall policy
- [ ] DNS resolver and override behavior per VLAN
- [ ] IPv4 and IPv6 behavior
- [ ] Multicast discovery requirements
- [ ] Cloudflare Tunnel and Zero Trust policy requirements

Do not put live IPs, serial numbers, MAC addresses or credentials in this public
repository.
