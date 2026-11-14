# Debian 13 preseed (Hyper-V lab)

This bundle prepares a mostly unattended Debian 13 (Trixie) installation for a **disposable Hyper-V lab VM**, not production hardware.

## VM assumptions

- Hyper-V Generation 2 (UEFI)
- 4 virtual processors
- 4096 MB fixed startup memory
- 60 GB dynamically expanding VHDX
- Hyper-V Default Switch
- Debian 13 amd64 mini ISO (or another ISO with the same layout)
- Installer target disk must be set explicitly via `DISK`

## What it configures

- Hostname/domain: configurable via `preseed.conf` or environment variables
- Locale/keyboard/time zone: configurable
- Network: DHCP / automatic interface selection
- User account: configurable username/full name (root login disabled; user added to `sudo` group)
- Tasks: configurable via `TASKSEL` (default: `ssh-server`; the `standard` tasksel collection is not selected by default)
- Explicit packages and upgrade policy: configurable via `EXTRA_PACKAGES` and `UPGRADE`
- Debian's essential base system is still installed; add further utilities explicitly as the lab needs them
- No desktop environment
- Standard (unencrypted) guided atomic partitioning
- UEFI/GPT boot via GRUB

## Destructive-disk warning

**The preseed requires an explicit lab target disk (`DISK`) and automatically confirms partitioning. It will erase that disk.**

Use it only after creating a new VHDX and confirming in Hyper-V Settings that this is the VM's only attached hard disk. Do not reuse this exact disk-selection setting on physical hardware or on a VM with additional disks.

The `atomic` recipe lets Debian create the standard layout for the detected UEFI installation. This is a lab baseline, not the eventual production LUKS layout.

The explicit package list installs `sudo` and `openssh-server`; the selected tasksel task(s) come from `TASKSEL`, and `UPGRADE` controls the post-install upgrade. The broader `standard` tasksel collection is not selected by default. The Debian Installer `late_command` runs `usermod -aG sudo <USERNAME>` inside the target system so the configured account is a member of the `sudo` group after installation.

## Customize and generate the preseed safely

The repository contains only commit-safe files (`preseed.cfg.example`, `preseed.conf.example`). Never commit a real password or generated `preseed.cfg`.

1. Copy the example config:
   ```bash
   cp preseed.conf.example preseed.conf
   ```
2. Edit `preseed.conf` and replace every `REPLACE_WITH_*` placeholder, especially the required hostname, timezone, username, full name and lab disk. You can also override with environment variables (e.g. `TARGET_HOSTNAME=lab01 DISK=/dev/sdb ./prepare-preseed.sh`); environment values take precedence over `preseed.conf`. `TARGET_HOSTNAME` is used instead of `HOSTNAME` because Bash sets `HOSTNAME` automatically; existing local configs must rename `HOSTNAME` to `TARGET_HOSTNAME` and `USERNAME`/`USER_FULLNAME` to `TARGET_USERNAME`/`TARGET_USER_FULLNAME`.
3. Generate the preseed:
   ```bash
   chmod +x prepare-preseed.sh
   ./prepare-preseed.sh
   ```
   Enter and confirm the password for the configured user. The script uses `openssl passwd -6` to generate a SHA-512 crypt hash, writes `preseed.cfg` with permissions `0600`, and refuses to overwrite if it already exists.

`preseed.cfg` is ignored by Git and must remain private.

## Making the preseed available to the installer (HTTP)

For the Debian installer to fetch the preseed over the network (e.g. from WSL2/host), serve it over HTTP on a trusted lab network:

```bash
# From this directory (installation/debian/hyperv)
python3 -m http.server 8000 --bind 0.0.0.0
```

Notes:
- Use `0.0.0.0` only on trusted lab networks; stop the server immediately after installation.
- The VM must be able to reach your host IP (on Hyper-V Default Switch, test connectivity).
- At the installer boot menu, append: `auto url=http://<HOST_IP>:8000/preseed.cfg`
- Do **not** serve `preseed.cfg` on a public network. Prefer custom ISO/local media if possible.
- Keep the server running only for the duration of the unattended install.

## Load it in the Debian installer

1. Attach the Debian 13 amd64 ISO you intend to install to the VM's virtual DVD drive.
2. Start the VM and select the **Install** (text installer) entry.
3. At the installer boot menu, press `Esc` or `Tab` as appropriate for the menu to edit boot parameters.
4. Add a boot parameter that loads the preseed file (see HTTP instructions above).
5. Confirm the installer has loaded the file. The install should proceed through partitioning and package selection without interactive answers, then reboot.

**Hyper-V Default Switch note:** the guest can usually reach outbound services, but the host's address as seen by the guest can vary. Test HTTP reachability before starting the unattended installation. Do not use `localhost` in the guest's URL to refer to the Windows host.

If the preseed is loaded over HTTP, keep the temporary server on a trusted/private host-only or lab network, stop it after installation, and never serve the generated file beyond the lab. A custom ISO or local media method is preferable for repeated use.

## After first boot

From the Hyper-V console, verify (replace `<USERNAME>` with your configured user):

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

From WSL2, connect using the VM's IP address:

```bash
ssh <USERNAME>@<VM_IP_ADDRESS>
```

Then perform the baseline update and checkpoint procedure from the project VM guide. Keep the VM isolated from production VLANs and production credentials.

## Validation notes

- This is a Debian Installer preseed, not a shell script.
- Preseeding can automate most installer answers, but a real install test is still required for the selected Debian ISO and Hyper-V virtual hardware.
- Debian's installer documentation recommends checking preseed syntax with `debconf-set-selections -c preseed.cfg` where that utility is available. That check is useful but does not prove that every installer question is correctly answered.
- If you change the ISO release, disk controller, attached disks, locale, keyboard or partition recipe, re-test in a disposable VM.

## References

- Debian 13 (Trixie) Installation Guide, Appendix B: https://www.debian.org/releases/trixie/amd64/apb.en.html
- Debian Installer preseed overview: https://wiki.debian.org/DebianInstaller/Preseed

## Embedded ISO (no HTTP server)

You can build a custom ISO with the preseed injected and a new boot entry, so the installer doesn't need a network HTTP server.

1. Ensure dependencies are installed: `7z`, `cpio`, `curl`, `fakeroot`, `gzip`, `xorriso`. (On Debian/Ubuntu: `sudo apt install p7zip-full cpio curl fakeroot gzip xorriso`)
2. (Optional) Copy `preseed.conf.example` to `preseed.conf` and customize values.
3. Run the script as a normal user:
   ```bash
   ./make-preseed-iso.sh
   ```
   - If `preseed.cfg` is missing, it will call `prepare-preseed.sh` to generate it.
   - If no local ISO is present, it downloads the Debian 13 amd64 mini ISO from `deb.debian.org` unless `ISO_URL` and `ISO_FILE` override it.
   - It extracts the ISO, copies `preseed.cfg` to the root as `preseed.cfg`, adds a new GRUB menu entry "Install Debian with preseed (unattended)", and repacks as `*-preseed.iso` (gitignored).
   - The output is written to `debian-trixie-mini-<hostname>-<username>-preseed.iso` in this directory unless `OUTPUT_ISO` is set.
   - `fakeroot` is used to preserve device nodes in the initrd without requiring root. If `fakeroot` is unavailable, run the script as root.
4. Attach the custom `*-preseed.iso` to your Hyper-V Gen2 VM and boot. Select the new unattended entry.

**Notes:**
- This is Hyper-V Gen2 (UEFI) focused. The ISO still contains the original boot entries.
- The custom ISO contains your generated `preseed.cfg` (with password hash) — keep it private and delete when done.
- Downloaded and custom ISOs are gitignored.

**Note (mini.iso):** By default the script downloads `mini.iso` (~64MB) from `deb.debian.org` (Debian Trixie netboot). Set `ISO_URL` and `ISO_FILE` to use another ISO with the same mini-ISO layout. The script does not currently support the larger netinst ISO layout.
