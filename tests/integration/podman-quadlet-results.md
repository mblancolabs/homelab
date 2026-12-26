# QEMU lab: rootless Podman + Quadlet viability results

- Date: 2026-11-29
- Scope: disposable QEMU/KVM Debian 13 lab VM only. Rootless-first, generic
  tests only. No production hosts, services, firewall rules or VLANs were
  changed.
- Checkpoint: the existing `post-install` qcow2 snapshot was kept as the only
  restore point. No additional snapshots were taken. The VM was booted from disk
  only; the preseed ISO was never reattached.
- Access: lab-only SSH key stored outside the repository. No passwords or
  private keys are recorded here.

## Environment observed

| Item | Result |
| --- | --- |
| Guest OS | Debian 13 (trixie), kernel `6.12.x` |
| systemd | 257, cgroup v2 (`cgroup2fs`) |
| Container stack | Podman 5.4.2, `crun`, `netavark`, overlay storage |
| VM | q35, KVM (`/dev/kvm`), virtio-blk/net |
| Guest networking | ifupdown/DHCP on virtio; NAT + SSH |

## One-off lab setup

Installed `podman`, `uidmap` and `slirp4netns`, then enabled lingering for the
lab user:

```bash
sudo apt install -y podman uidmap slirp4netns
sudo loginctl enable-linger <LAB_USER>
```

`loginctl enable-linger` without `sudo` failed over SSH because
`/usr/bin/pkttyagent` is absent and polkit could not prompt. Root bypassed that;
this is an SSH/polkit detail, not a Podman issue. No real username is recorded
here.

## Results

| Check | Result | Evidence |
| --- | --- | --- |
| KVM acceleration | Pass | `q35,accel=kvm -cpu host`; no TCG fallback |
| Rootless prerequisites | Pass | `/etc/subuid`, `unshare id -u` = `0` |
| Podman runtime | Pass | `rootless=true`, `cgroup=v2`, `crun` |
| Registry pull and run | Pass | `busybox` through NAT; DNS resolved |
| Quadlet generator | Pass | `.container` generated `hello.service` |
| Unit lifecycle | Pass with note | Start/stop works; `stop` takes ~10 s |
| Reboot before fix | Fail | `network-online.target` never active |
| Reboot after fix | Pass | Drop-in (below); unit active after reboot |

Evidence notes:

- Rootless prerequisites: `/etc/subuid` and `/etc/subgid` entries present;
  `podman unshare id -u` returns `0`; `systemd-run --user --scope true`
  succeeds.
- Podman runtime: `podman info` reported `rootless=true`, `cgroup=v2`, runtime
  `crun`, network backend `netavark`, storage `overlay`.
- Registry pull and rootless run: `podman run --rm
  docker.io/library/busybox:latest /bin/echo ...` succeeded through user-mode
  NAT; DNS for `registry-1.docker.io` resolved.
- Quadlet generator: `podman-user-generator` present; a `.container` file
  generated `hello.service` with `Delegate=yes`, `sdnotify=conmon`,
  `SourcePath` and an `ExecStart` calling rootless `podman run`.
- Unit lifecycle: `systemctl --user start hello.service` active, container
  listed by `podman ps`; `stop` removes the container but takes about 10 s and
  ends with SIGKILL/status 137, briefly showing `failed`; `start` again
  succeeds.
- Reboot persistence before fix: on a minimal ifupdown install, system
  `network-online.target` never activated.
  `podman-user-wait-network-online.service` hit its 90 s timeout, the user
  manager became `degraded`, and the unit started only after that delay.
- Reboot persistence after fix: added a lab-only systemd drop-in (below),
  rebooted: `network-online.target` active, user manager `running`, wait
  service active, `hello.service` active, container up, fresh `podman run`
  succeeds.

## Generic Quadlet fixture used

Rootless unit at `~/.config/containers/systemd/hello.container`:

```ini
[Container]
Image=docker.io/library/busybox:latest
Exec=/bin/sleep infinity

[Install]
WantedBy=default.target
```

Generated units are `generated`, not `enable`-able; `systemctl --user enable
hello.service` is correctly rejected. Start the generated `hello.service`
directly.

## Lab-only boot fix

The guest uses ifupdown with no wait-online service, so `network-online.target`
was never started at boot. This drop-in makes it start with `multi-user.target`:

```ini
# /etc/systemd/system/multi-user.target.d/10-network-online.conf
[Unit]
Wants=network-online.target
```

After `sudo systemctl daemon-reload` and a reboot, the rootless user manager and
Quadlet unit came up cleanly and immediately in this run. This is a disposable
lab compatibility workaround: adding `Wants` activates the target but does not
implement a DHCP/connectivity wait. Delayed DHCP and failed-network behavior
were not tested. It is not approved as a production network-readiness fix.

## Limits of this validation

- User-mode NAT only: no bridged LAN, NFS, VPN, device access, privileged ports
  or multi-host networking were tested.
- Rootful containers were not evaluated; rootless-first is the only model
  validated here. The remaining ADR-004 checks (ports, NFS, devices, rootful
  exceptions) were deliberately not pursued in QEMU; a physical NUC-class host
  is the designated fallback if they become blocking.
- The test image tag was not pinned; image update policy was not assessed.
- No Ansible role, production Quadlet unit or service inventory was created.
- This is VM integration, not physical acceptance. See
  `docs/development-workflow.md` for the testing levels.

## Rollback

- Soft: `systemctl --user stop hello.service`, remove the fixture and the
  lab-only drop-in.
- Full: power off the VM, restore `post-install` with `qemu-img snapshot -a`,
  then boot without the ISO. The per-VM OVMF variable store was not separately
  snapshotted, but no UEFI boot entries were changed during this assessment.

## Conclusion

QEMU with KVM is viable as the development environment for rootless Podman +
Quadlet work. The one environment gap found was `network-online.target` on the
minimal ifupdown install; after the lab-only drop-in, boot, linger, systemd user
manager, rootless containers and Quadlet persistence all worked as expected.
