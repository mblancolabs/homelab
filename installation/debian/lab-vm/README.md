# Debian 13 lab VM preseed (Hyper-V and QEMU/KVM)

This bundle prepares a mostly unattended Debian 13 (Trixie) installation for a
**disposable lab VM**, not production hardware. Two hypervisors are documented:
Hyper-V and QEMU/KVM. Both use the same scripts, the same configuration and the
same ISO build process; they differ in the target disk name embedded in the
preseed and in how the VM is started.

## Lab VM assumptions

| Setting | Hyper-V | QEMU/KVM |
| --- | --- | --- |
| Firmware | Generation 2 (UEFI) | UEFI via OVMF, `q35` machine |
| Virtual processors | 4 | 4 |
| Memory | 4096 MB fixed startup memory | 4096 MB |
| Disk | 60 GB dynamically expanding VHDX | 32 GB qcow2 (sparse) |
| Disk bus | IDE/SCSI (`/dev/sda`) | virtio-blk (`/dev/vda`) |
| Network | Hyper-V Default Switch, DHCP | QEMU user-mode networking, DHCP |
| Installer media | preseed ISO for `/dev/sda` | preseed ISO for `/dev/vda` |

The lab target disk must always be set explicitly via `DISK`. There is no
discovery and no safe default.

## The target disk name must match the hypervisor

`partman-auto/disk` takes a literal device name that is baked into the generated
ISO. The device name depends on the disk bus, not on the operating system:

| Hypervisor | Disk bus | Device in the guest | `DISK` value |
| --- | --- | --- | --- |
| Hyper-V Gen2 | IDE or SCSI controller | `/dev/sda` | `/dev/sda` |
| QEMU/KVM | virtio-blk (`if=virtio`) | `/dev/vda` | `/dev/vda` |
| QEMU/KVM (alternative) | SATA/AHCI (`if=ide`) | `/dev/sda` | `/dev/sda` |

Consequences:

- An ISO built for one device name installs only on a VM that presents that
  device name. Build one ISO per hypervisor you use, or rebuild when you switch.
- If the configured device does not exist, the unattended install stops and the
  installer asks for a disk. Treat that prompt as "the `DISK` value does not
  match this VM", not as something to click through.
- The ISO file name only contains the hostname and username, so two variants
  collide by default. Pass `OUTPUT_ISO` to keep them apart.

## What it configures

- Hostname/domain: configurable via `preseed.conf` or environment variables
- Locale/keyboard/time zone: configurable
- Network: DHCP / automatic interface selection
- User account: configurable username/full name (root login disabled; user added
  to `sudo` group)
- Tasks: configurable via `TASKSEL` (default: `ssh-server`; the `standard`
  tasksel collection is not selected by default)
- Explicit packages and upgrade policy: configurable via `EXTRA_PACKAGES` and
  `UPGRADE`
- Debian's essential base system is still installed; add further utilities
  explicitly as the lab needs them
- No desktop environment
- Standard (unencrypted) guided atomic partitioning on GPT
- UEFI/GPT boot via GRUB

## Destructive-disk warning

**The preseed requires an explicit lab target disk (`DISK`) and automatically
confirms partitioning. It will erase that disk.**

Use it only after creating a new virtual disk and confirming that this is the
VM's only attached hard disk. Do not reuse this exact disk-selection setting on
physical hardware or on a VM with additional disks.

The `atomic` recipe lets Debian create the standard layout for the detected UEFI
installation. This is a lab baseline, not the eventual production LUKS layout.

The explicit package list installs `sudo` and `openssh-server`; the selected
tasksel task(s) come from `TASKSEL`, and `UPGRADE` controls the post-install
upgrade. The broader `standard` tasksel collection is not selected by default.
The Debian Installer `late_command` runs `usermod -aG sudo <USERNAME>` inside
the target system so the configured account is a member of the `sudo` group
after installation.

### Optional first-time administrator SSH key (ADR-012)

For the approved first-time SSH bootstrap path, prepare a separate Ed25519 key
pair per **human administrator** outside Git (a passphrase is recommended but
optional). Use the interactive helper from the repository root:

```bash
scripts/prepare-admin-ssh-keys.sh \
  -o "<PRIVATE_ABSOLUTE_AUTHORIZED_KEYS_PATH>" \
  -p "<PRIVATE_ABSOLUTE_NEW_KEY_PATH>"
```

The helper looks for Ed25519 public keys already on this computer (under
`$HOME/.ssh` and any `--existing-key` paths), asks you to point to the ones to
reuse, or generates a new Ed25519 key pair when needed (`ssh-keygen` prompts
for an optional passphrase), then writes only public keys to the gitignored
output file (`0600`). If set, load passphrases into `ssh-agent` for interactive
Ansible runs; never commit private keys, passphrases or personal key comments.

`AUTHORIZED_KEYS_FILE` may then point to that untracked, absolute-path file
containing one or more Ed25519 **public** keys (see `authorized_keys.example`;
the real `authorized_keys` file is gitignored). When set,
`prepare-preseed.sh` validates every line and appends a base64-encoded
`late_command` step that creates `.ssh` (`0700`) in the configured user's home
directory (derived via `getent passwd`) and writes `authorized_keys` (`0600`)
owned by that user. When `AUTHORIZED_KEYS_FILE` is unset (the default), the
preseed injects no keys and behaves exactly as before; the generated
`preseed.cfg` still contains the password hash and stays private.

The automation account's SSH key is **not** created or set up before
installation: `roles/ssh_access` generates it on the Ansible controller during
its first run (or uses a key you explicitly supply) after the VM is installed.

To adopt this path on the disposable lab VM, drop the existing password-only
VM (delete its gitignored qcow2 disk, OVMF variable store, generated preseed
and preseed ISO after stopping the VM), regenerate the preseed with
`AUTHORIZED_KEYS_FILE` set, rebuild the custom ISO and reinstall with
`./start-lab-vm.sh --create --install "<PRESEED_ISO>"`.

This option is **off by default**, applies only to disposable lab VMs, and
does not by itself disable password authentication: key-only hardening is
applied separately by the `ssh_access` role after explicit approval, a fresh
snapshot and a verified console recovery path (ADR-012).

## Customize and generate the preseed safely

The repository contains only commit-safe files (`preseed.cfg.example`,
`preseed.conf.example`). Never commit a real password or generated
`preseed.cfg`.

1. Copy the example config:

   ```bash
   cp preseed.conf.example preseed.conf
   ```

2. Edit `preseed.conf` and replace every `REPLACE_WITH_*` placeholder,
   especially the required hostname, timezone, username, full name and lab disk.
   Optionally set `AUTHORIZED_KEYS_FILE` (or pass it as an environment
   variable) to inject first-time Ed25519 public keys; leave it empty to keep
   key injection off.
   You can also override with environment variables (e.g.
   `TARGET_HOSTNAME=<HOSTNAME> DISK=/dev/vda ./prepare-preseed.sh`); environment
   values take precedence over `preseed.conf`. `TARGET_HOSTNAME` is used instead
   of `HOSTNAME` because Bash sets `HOSTNAME` automatically; existing local
   configs must rename `HOSTNAME` to `TARGET_HOSTNAME` and
   `USERNAME`/`USER_FULLNAME` to `TARGET_USERNAME`/`TARGET_USER_FULLNAME`.
3. Generate the preseed:

   ```bash
   chmod +x prepare-preseed.sh
   ./prepare-preseed.sh
   ```

Enter and confirm the password for the configured user. The script uses `openssl
passwd -6` to generate a SHA-512 crypt hash, writes `preseed.cfg` with
permissions `0600` from a private umask, and refuses to overwrite if it already
exists. The current SSH policy deliberately retains this password for console
login and sudo while disabling password authentication in sshd.

`preseed.cfg` is ignored by Git and must remain private. Set `PRESEED_OUTPUT` to
an absolute path to generate outside the repository, for example in a private
temporary directory.

### Keeping one preseed per hypervisor

By default `prepare-preseed.sh` writes `preseed.cfg` and refuses to overwrite
it; `PRESEED_OUTPUT` can select another path. `make-preseed-iso.sh` accepts
`PRESEED_FILE` and `OUTPUT_ISO`. To keep a
QEMU and a Hyper-V variant side by side, generate and rename:

```bash
# QEMU/KVM variant: virtio-blk, device /dev/vda
DISK=/dev/vda ./prepare-preseed.sh
mv preseed.cfg preseed-qemu.cfg

# Hyper-V variant: IDE/SCSI, device /dev/sda
DISK=/dev/sda ./prepare-preseed.sh
mv preseed.cfg preseed-hyperv.cfg
```

Then build each ISO from its own preseed with an explicit output name:

```bash
ISO_SHA256="<VERIFIED_QEMU_SOURCE_ISO_SHA256>" \
  PRESEED_FILE=preseed-qemu.cfg OUTPUT_ISO=<QEMU_PRESEED_ISO> \
  ./make-preseed-iso.sh
ISO_SHA256="<VERIFIED_HYPERV_SOURCE_ISO_SHA256>" \
  PRESEED_FILE=preseed-hyperv.cfg OUTPUT_ISO=<HYPERV_PRESEED_ISO> \
  ./make-preseed-iso.sh
```

**Trap:** if `preseed.cfg` exists, `make-preseed-iso.sh` reuses it silently.
After switching hypervisors, either regenerate it with the right `DISK` or pass
`PRESEED_FILE`, otherwise you get an ISO for the wrong device name.

If you use only one hypervisor, ignore the variants and keep a single
`preseed.cfg`.

## Making the preseed available to the installer (HTTP)

For the Debian installer to fetch the preseed over the network instead of from
the embedded ISO, serve it over HTTP on a trusted lab network:

```bash
# From this directory: installation/debian/lab-vm
python3 -m http.server 8000 --bind 0.0.0.0
```

Notes:

- Use `0.0.0.0` only on trusted lab networks; stop the server immediately after
  installation.
- The VM must be able to reach your host IP. On Hyper-V Default Switch, test
  connectivity first. On QEMU user-mode networking, the guest cannot reach the
  host at all unless you forward a port; prefer the embedded ISO (below) for
  QEMU.
- At the installer boot menu, append: `auto
  url=http://<HOST_IP>:8000/preseed.cfg`
- Do **not** serve `preseed.cfg` on a public network. Prefer the custom ISO or
  local media.
- Keep the server running only for the duration of the unattended install.

## Load it in the Debian installer

1. Attach the preseed ISO to the VM's virtual DVD drive. See the QEMU/KVM
   section below for the QEMU command.
2. Start the VM. The embedded preseed ISO carries an "Install" entry with a 1
   second timeout, so it boots unattended without a keypress.
3. If you booted a stock Debian ISO instead, select **Install** and add the
   preseed boot parameter described above (`auto url=...`).
4. Confirm the installer has loaded the file. The install should proceed through
   partitioning and package selection without interactive answers, then reboot.

**Hyper-V Default Switch note:** the guest can usually reach outbound services,
but the host's address as seen by the guest can vary. Test HTTP reachability
before starting the unattended installation. Do not use `localhost` in the
guest's URL to refer to the Windows host.

If the preseed is loaded over HTTP, keep the temporary server on a
trusted/private host-only or lab network, stop it after installation, and never
serve the generated file beyond the lab. The custom ISO or local media method is
preferable for repeated use.

## Embedded ISO (no HTTP server)

You can build a custom ISO with the preseed injected and a new boot entry, so
the installer does not need a network HTTP server.

1. Ensure dependencies are installed: `7z`, `cpio`, `curl`, `fakeroot`, `gzip`,
   `sha256sum`, `xorriso` and the BIOS MBR template. (On Debian/Ubuntu:
   `sudo apt install p7zip-full cpio curl fakeroot gzip xorriso syslinux-utils`)
2. (Optional) Copy `preseed.conf.example` to `preseed.conf` and customize
   values. Obtain the selected source ISO's digest from Debian's signed checksum
   metadata and verify that trust chain independently; do not copy a digest from
   an untrusted mirror or reuse one for a different image.
3. Run the script as a normal user:

   ```bash
   ISO_SHA256="<VERIFIED_SOURCE_ISO_SHA256>" ./make-preseed-iso.sh
   ```

   - If `preseed.cfg` is missing, it calls `prepare-preseed.sh` to generate it.
   - If no local ISO is present, it downloads the Debian 13 amd64 mini ISO from
     `deb.debian.org` unless `ISO_URL` and `ISO_FILE` override it. Download
     failures are fatal. `ISO_SHA256` is mandatory for local and downloaded
     images, and the file must match before repacking.
   - `ISO_MBR_FILE` selects the BIOS MBR template (default
     `/usr/lib/ISOLINUX/isohdpfx.bin`). The source ISO is no longer misused as
     that template.
   - It extracts the ISO, copies `preseed.cfg` to the root as `preseed.cfg`,
     adds a new GRUB menu entry "Install" with `preseed/file=/preseed.cfg`, and
     repacks as `*-preseed.iso` (gitignored).
   - The output is written to
     `debian-trixie-mini-<hostname>-<username>-preseed.iso` in this directory
     unless `OUTPUT_ISO` is set.
   - `fakeroot` is used to preserve device nodes in the initrd without requiring
     root. If `fakeroot` is unavailable, run the script as root.
4. Attach the custom `*-preseed.iso` to the VM and boot. The preseed entry
   starts automatically.

**Notes:**

- The ISO contains UEFI (GRUB) and BIOS (isolinux) entries. Only the UEFI path
  has executed lab evidence. BIOS boot is **unverified** and must pass a
  disposable BIOS VM test before being relied on.
- The custom ISO contains your generated `preseed.cfg` (with the password hash)
  — keep it private and delete it when done.
- Downloaded and custom ISOs are gitignored.
- The kernel command line does not include `console=ttyS0`, so the installer
  needs a graphical console. Serial-only operation would require changing
  `make-preseed-iso.sh`.

**Note (mini.iso):** By default the script downloads `mini.iso` (~64MB) from
`deb.debian.org` (Debian Trixie netboot). This installer downloads packages
during installation, so the VM needs outbound HTTP access to the configured
mirror. Set `ISO_URL` and `ISO_FILE` to use another ISO with the same mini-ISO
layout. The script does not currently support the larger netinst ISO layout.

## QEMU/KVM lab (UEFI, virtio)

This section starts the preseed ISO in a disposable QEMU/KVM VM. It uses UEFI
firmware (OVMF), virtio-blk storage and user-mode networking, which needs no
bridge and no root privileges.

### Prerequisites

```bash
sudo apt update
sudo apt install -y qemu-system-x86 qemu-system-gui qemu-utils ovmf
```

`qemu-system-gui` and `ovmf` are separate packages on Debian/Ubuntu; without the
first there is no window, and without the second no UEFI firmware.

Hardware acceleration needs access to `/dev/kvm`. Add your user to the `kvm`
group and log out and back in (group membership is not applied to the current
session):

```bash
sudo usermod -aG kvm "$USER"
# after re-login:
id -nG | tr ' ' '\n' | grep -x kvm
ls -l /dev/kvm
```

Group membership is not applied to processes that already exist. A full re-login
works, and on WSL2 that also means restarting the WSL session. To apply it in
the current shell only, run `newgrp kvm`, or prefix a single command with `sg
kvm -c '<command>'`.

If `/dev/kvm` is not available, QEMU falls back to software emulation. Replace
`-machine q35,accel=kvm -cpu host` with `-machine q35,accel=tcg -cpu max`, and
expect a netboot installation to take hours instead of minutes. Software
emulation is documented only as a last resort.

### Build the ISO for `/dev/vda`

The documented command attaches the disk with virtio-blk, so the guest device is
`/dev/vda`. The preseed must have been generated with `DISK=/dev/vda` (see
"Keeping one preseed per hypervisor"), otherwise the install stops at the
partitioning step.

### Prepare the VM storage

Set the per-VM values once in the shell you will use. All commands below are run
from this directory (`installation/debian/lab-vm`):

```bash
cd installation/debian/lab-vm
DISK_IMAGE=lab-vm.qcow2
OVMF_VARS_FILE=lab-vm-OVMF_VARS.fd
PRESEED_ISO=<PRESEED_ISO>
```

Then create the disk and the firmware variable store:

```bash
qemu-img create -f qcow2 "$DISK_IMAGE" 32G
cp /usr/share/OVMF/OVMF_VARS_4M.fd "$OVMF_VARS_FILE"
```

- `"$DISK_IMAGE"` must be a new, empty disk. Because it is disposable and empty,
  the auto-confirmed partitioning has nothing to destroy. Do not point it at an
  existing image.
- `32G` is the guest's maximum capacity, not host disk usage: qcow2 files are
  sparse, so a fresh image occupies roughly 200 KiB and grows only as the guest
  writes. After a base server install the documented VM used about 2 GiB. The
  size is your choice; about 8-10 GB is the practical minimum for this preseed,
  and the image can be grown later with `qemu-img resize`, but not shrunk, so
  start modest if unsure.
- `"$OVMF_VARS_FILE"` must be a **per-VM copy** of the UEFI variable store: it
  holds this VM's NVRAM boot entries. Never share it between VMs, and reuse the
  same file on every start or the saved boot entries are lost.

Both QEMU artifacts are gitignored. The optional `start-lab-vm.sh` helper can do
this step for you with `--create`.

### Install (boot the ISO)

```bash
qemu-system-x86_64 \
  -machine q35,accel=kvm \
  -cpu host -smp 4 -m 4096 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
  -drive if=pflash,format=raw,file="$OVMF_VARS_FILE" \
  -drive file="$DISK_IMAGE",format=qcow2,if=virtio \
  -cdrom "$PRESEED_ISO" \
  -nic user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:2222-:22 \
  -display gtk \
  -no-reboot
```

Why each option is there:

- `-machine q35,accel=kvm` — modern chipset with hardware acceleration. `-cpu
  host` exposes the host CPU features.
- Two `-drive if=pflash` entries — UEFI code (read-only) and this VM's variable
  store (writable). If your distribution only ships the 2 MB firmware, use
  `OVMF_CODE.fd` and `OVMF_VARS.fd` instead; both pflash drives must use the
  same size variant.
- `if=virtio` — paravirtual block device, so the guest sees `/dev/vda`. This is
  what the preseed must match.
- `-cdrom` — read-only attachment of the preseed ISO.
- `-nic user,model=virtio-net-pci,hostfwd=...` — user-mode NAT with DHCP, so the
  netboot installer can download packages from `deb.debian.org` with no bridge
  and no root privileges. Inbound SSH is forwarded only from `127.0.0.1:2222`,
  so the VM is not reachable from other machines. Do not bind the forward to
  `0.0.0.0`. Change `2222` if the port is already in use.
- `-display gtk` — the ISO's kernel command line has no serial console, so the
  installer needs a window. Do not use `-nographic`.
- `-no-reboot` — QEMU exits as soon as the guest reboots, which is how you know
  the unattended install finished. It also prevents the still-attached ISO from
  running the installer a second time and repartitioning the disk.

No `-boot` option is needed on the first start: a fresh variable store has no
bootable disk, so OVMF boots the CD.

### Start the installed VM

The first boot after installation is done by the installer itself; `-no-reboot`
then exits QEMU. From that point on, start the VM from its disk with the same
values as above:

```bash
qemu-system-x86_64 \
  -machine q35,accel=kvm \
  -cpu host -smp 4 -m 4096 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
  -drive if=pflash,format=raw,file="$OVMF_VARS_FILE" \
  -drive file="$DISK_IMAGE",format=qcow2,if=virtio \
  -nic user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:2222-:22 \
  -display gtk
```

**Never add `-cdrom` to this command.** The preseed ISO re-arms the unattended
installer on every boot and would repartition the disk.

The command must use the same `"$DISK_IMAGE"` and `"$OVMF_VARS_FILE"` as the
installation. Starting with a different variable store loses the saved UEFI boot
entries; the disk may still be found by the fallback boot path, but do not rely
on it.

Variations:

- **Headless, SSH only:** replace `-display gtk` with `-display none`. Add
  `-daemonize` to return the terminal and leave QEMU running in the background.
- **Graphical console without a window on the host:** use `-display none -vnc
  127.0.0.1:1` and connect a VNC viewer to `127.0.0.1:5901`.
- **Different or additional host port:** every running VM needs its own local
  port. Check with `ss -ltn` before starting, then change
  `hostfwd=tcp:127.0.0.1:2222-:22` to another local port; the guest port stays
  `22`.
- **Find a backgrounded VM:** `pgrep -af qemu-system-x86_64`.
- **Shut down:** run `sudo poweroff` in the guest. Close the window only after
  the guest has halted, and never kill QEMU during a disk write.

### Start script

`start-lab-vm.sh` in this directory builds the same QEMU command from options or
environment variables, so a VM can be started without copying a long command
line:

```bash
./start-lab-vm.sh --help                    # options and variables
./start-lab-vm.sh --create --install "$PRESEED_ISO"  # create, then install
./start-lab-vm.sh                           # GUI window, SSH 127.0.0.1:2222
./start-lab-vm.sh --headless --daemonize    # background VM, SSH only
./start-lab-vm.sh --vnc :2 --port 2223      # second VM beside the first
./start-lab-vm.sh --install "$PRESEED_ISO"  # unattended reinstall
```

Behaviour worth knowing:

- It detects `/dev/kvm`; without access to it the script warns and falls back to
  software emulation instead of failing silently.
- It refuses to start if the forwarded host port is already taken, which is the
  usual failure when a second VM is launched with the default port.
- The ISO is only attached with `--install`, which prints a repartition warning
  and adds `-no-reboot`. The normal start path never touches the ISO.
- `--create` only creates what is missing and never overwrites an existing disk
  image or variable store. If it had to create the disk, the script stops and
  asks you to add `--install`, rather than booting an empty VM.
- Extra QEMU arguments can be appended after `--`, for example `--headless --
  -S` to prepare a VM without running it.
- Settings can be given as environment variables instead of options, e.g.
  `SSH_PORT=2223 ./start-lab-vm.sh --headless`. Options take precedence.
- `DISK_SIZE` defaults to `32G` and is only used by `--create`.

### After first boot

From the VM console verify (replace `<USERNAME>` with your configured user):

```bash
hostnamectl
ip -br address
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS
findmnt /
systemctl is-enabled ssh
systemctl status ssh --no-pager
id <USERNAME>
getent group sudo
sudo -v
```

With virtio-blk the disk is `vda` with an EFI system partition (`vda1`) and the
root filesystem (`vda2`). On Hyper-V the same layout appears as `sda`.

From the host, over the forwarded port:

```bash
ssh -p 2222 <USERNAME>@127.0.0.1
```

For Ansible, the untracked `inventory/lab.yml` places this VM in both the
`lab_vms` and `ssh_access` groups, with
`lab_vm_management_address: "127.0.0.1"` and `lab_vm_ssh_port` matching the
`SSH_PORT` of `start-lab-vm.sh` (see `inventory/group_vars/lab_vms.yml.example`
and `inventory/group_vars/ssh_access.yml.example`). Ansible modules need a
Python interpreter on the guest: keep `python3` (stdlib modules) and
`python3-apt` (the `ansible.builtin.apt` module) in `EXTRA_PACKAGES`, or
install them on an already-installed guest before the first apply. The full
rebuild-and-key-only procedure, retained human console/sudo passwords, the
approval window and recovery are documented in
`docs/runbooks/ssh-lab-bootstrap.md`.

Then perform the baseline update and checkpoint procedure from the project VM
guide. Keep the VM isolated from production VLANs and production credentials.

### QEMU as a container dev environment

A rootless Podman + Quadlet viability run is recorded in
[`tests/integration/podman-quadlet-results.md`](../../../tests/integration/podman-quadlet-results.md).
On a minimal ifupdown install, system `network-online.target` was not started at
boot, so Podman's rootless Quadlet wait unit timed out after 90 s and delayed the
user manager. A disposable-lab-only drop-in adding
`Wants=network-online.target` to `multi-user.target` avoided the delay in that
run. It does not implement a real DHCP/connectivity wait. The existing
`post-install` snapshot remained the only restore point; this is lab evidence,
not production configuration or a network-readiness guarantee.

### Snapshots and teardown

Take a qcow2 snapshot before baseline changes, with the VM powered off:

```bash
qemu-img snapshot -c <SNAPSHOT_NAME> "$DISK_IMAGE"
qemu-img snapshot -l "$DISK_IMAGE"
qemu-img snapshot -a <SNAPSHOT_NAME> "$DISK_IMAGE"
```

When the lab VM is no longer needed, delete `"$DISK_IMAGE"`, `"$OVMF_VARS_FILE"`
and the preseed ISO. All three are gitignored, and the ISO contains the password
hash of the configured user.

## Historical verified lab run

The QEMU/KVM procedure was executed end to end on 2026-11-15, before the
mandatory checksum and explicit MBR-template changes. Those newer input and
repack changes have static validation only and require a fresh disposable UEFI
build/install test before reliance:

| Item | Value |
| --- | --- |
| Host | WSL2 on Windows, `kvm_intel` loaded, nested virtualization enabled |
| QEMU | 10.0.13 (Debian package) |
| Firmware | OVMF 4 MB: `OVMF_CODE_4M.fd`, per-VM `OVMF_VARS_4M.fd` |
| Guest disk | virtio-blk `/dev/vda` (preseed `DISK=/dev/vda`) |
| Network | user-mode NAT, SSH on `127.0.0.1:2222` |
| Result | Unattended install; QEMU exited at reboot (`-no-reboot`) |
| Boot | VM booted from disk and accepted SSH via port forward |
| Disk growth | 32 GiB max; ~2 GiB used on host after base install |

The installer completed without prompts. After QEMU exited at the installer
reboot because of `-no-reboot`, the VM booted from its own disk and accepted
SSH over the forwarded port.

WSL2 specifics, from that run:

- WSL2 exposes `/dev/kvm` only when nested virtualization is enabled. Add the
  following to `%UserProfile%\.wslconfig`, then run `wsl --shutdown` and reopen
  the terminal:

  ```ini
  [wsl2]
  nestedVirtualization=true
  ```

  Without it, `-accel kvm` fails and only very slow software emulation is left.
- Your Linux user still needs membership in the `kvm` group; see Prerequisites
  for the `newgrp kvm` / `sg kvm -c` workaround.
- The installer window appears through WSLg. If no window appears, use the VNC
  variation under "Start the installed VM".
- Each running VM needs its own forwarded host port. Starting a second VM with
  `127.0.0.1:2222` fails with `Could not set up host forwarding rule`.

## Validation notes

- This is a Debian Installer preseed, not a shell script.
- Preseeding can automate most installer answers, but a real install test is
  still required for the selected Debian ISO and for each hypervisor and disk
  bus you use.
- Debian's installer documentation recommends checking preseed syntax with
  `debconf-set-selections -c preseed.cfg` where that utility is available. That
  check is useful but does not prove that every installer question is correctly
  answered.
- The Hyper-V path has not been re-tested since the folder was renamed to
  `lab-vm/`, and the `/dev/vda` ISO does not apply to it; use an ISO built with
  `DISK=/dev/sda` there.
- If you change the ISO release, disk bus, disk controller, attached disks,
  locale, keyboard or partition recipe, re-test in a disposable VM.

## References

- Debian 13 (Trixie) Installation Guide, Appendix B:
  <https://www.debian.org/releases/trixie/amd64/apb.en.html>
- Debian Installer preseed overview:
  <https://wiki.debian.org/DebianInstaller/Preseed>
- QEMU documentation: <https://www.qemu.org/docs/master/>
