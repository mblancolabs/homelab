#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE="${SCRIPT_DIR}/preseed.cfg.example"
OUTPUT="${SCRIPT_DIR}/preseed.cfg"
CONF_EXAMPLE="${SCRIPT_DIR}/preseed.conf.example"
CONF_FILE="${SCRIPT_DIR}/preseed.conf"

if [[ ! -f "$TEMPLATE" ]]; then
  echo "ERROR: Missing template: $TEMPLATE" >&2
  exit 1
fi

if [[ -e "$OUTPUT" ]]; then
  echo "ERROR: $OUTPUT already exists. Move it aside or remove it deliberately first." >&2
  exit 1
fi

if ! command -v openssl >/dev/null 2>&1; then
  echo "ERROR: OpenSSL is required (available by default on most Linux/WSL installations)." >&2
  exit 1
fi

# Defaults
LOCALE="${LOCALE:-en_US.UTF-8}"
KEYMAP="${KEYMAP:-us}"
HOSTNAME="${HOSTNAME:-debian-lab}"
DOMAIN="${DOMAIN:-}"
TIMEZONE="${TIMEZONE:-Europe/Madrid}"
MIRROR_COUNTRY="${MIRROR_COUNTRY:-manual}"
MIRROR_HOSTNAME="${MIRROR_HOSTNAME:-deb.debian.org}"
MIRROR_DIRECTORY="${MIRROR_DIRECTORY:-/debian}"
USERNAME="${USERNAME:-labuser}"
USER_FULLNAME="${USER_FULLNAME:-Lab User}"
DISK="${DISK:-/dev/sda}"
BOOTDEV="${BOOTDEV:-default}"
EXTRA_PACKAGES="${EXTRA_PACKAGES:-sudo,openssh-server,curl,ca-certificates,git,vim-tiny}"

# Load user config if present (overrides defaults)
if [[ -f "$CONF_FILE" ]]; then
  # shellcheck disable=SC1090
  . "$CONF_FILE"
  # Re-apply env overrides if set (env takes precedence over config)
  LOCALE="${LOCALE_ENV:-${LOCALE}}"
  KEYMAP="${KEYMAP_ENV:-${KEYMAP}}"
  HOSTNAME="${HOSTNAME_ENV:-${HOSTNAME}}"
  DOMAIN="${DOMAIN_ENV:-${DOMAIN}}"
  TIMEZONE="${TIMEZONE_ENV:-${TIMEZONE}}"
  MIRROR_COUNTRY="${MIRROR_COUNTRY_ENV:-${MIRROR_COUNTRY}}"
  MIRROR_HOSTNAME="${MIRROR_HOSTNAME_ENV:-${MIRROR_HOSTNAME}}"
  MIRROR_DIRECTORY="${MIRROR_DIRECTORY_ENV:-${MIRROR_DIRECTORY}}"
  USERNAME="${USERNAME_ENV:-${USERNAME}}"
  USER_FULLNAME="${USER_FULLNAME_ENV:-${USER_FULLNAME}}"
  DISK="${DISK_ENV:-${DISK}}"
  BOOTDEV="${BOOTDEV_ENV:-${BOOTDEV}}"
  EXTRA_PACKAGES="${EXTRA_PACKAGES_ENV:-${EXTRA_PACKAGES}}"
else
  # Env overrides without config file
  LOCALE="${LOCALE_ENV:-${LOCALE}}"
  KEYMAP="${KEYMAP_ENV:-${KEYMAP}}"
  HOSTNAME="${HOSTNAME_ENV:-${HOSTNAME}}"
  DOMAIN="${DOMAIN_ENV:-${DOMAIN}}"
  TIMEZONE="${TIMEZONE_ENV:-${TIMEZONE}}"
  MIRROR_COUNTRY="${MIRROR_COUNTRY_ENV:-${MIRROR_COUNTRY}}"
  MIRROR_HOSTNAME="${MIRROR_HOSTNAME_ENV:-${MIRROR_HOSTNAME}}"
  MIRROR_DIRECTORY="${MIRROR_DIRECTORY_ENV:-${MIRROR_DIRECTORY}}"
  USERNAME="${USERNAME_ENV:-${USERNAME}}"
  USER_FULLNAME="${USER_FULLNAME_ENV:-${USER_FULLNAME}}"
  DISK="${DISK_ENV:-${DISK}}"
  BOOTDEV="${BOOTDEV_ENV:-${BOOTDEV}}"
  EXTRA_PACKAGES="${EXTRA_PACKAGES_ENV:-${EXTRA_PACKAGES}}"
fi

# Basic validation
if [[ -z "$USERNAME" || ! "$USERNAME" =~ ^[a-z][-a-z0-9_]*$ ]]; then
  echo "ERROR: USERNAME must be a valid Linux username (lowercase, start with letter)." >&2
  exit 1
fi

echo "Using configuration:"
echo "  Hostname: $HOSTNAME${DOMAIN:+.$DOMAIN}"
echo "  Locale/Keymap: $LOCALE / $KEYMAP"
echo "  Timezone: $TIMEZONE"
echo "  User: $USERNAME ($USER_FULLNAME)"
echo "  Disk: $DISK (LAB ONLY - WILL BE ERASED)"
echo "  Mirror: $MIRROR_COUNTRY $MIRROR_HOSTNAME$MIRROR_DIRECTORY"
echo "  Packages: $EXTRA_PACKAGES"
echo ""

read -r -s -p "Choose the $USERNAME password: " PASSWORD
printf '\n'
read -r -s -p "Confirm the $USERNAME password: " PASSWORD_CONFIRM
printf '\n'

if [[ -z "$PASSWORD" || "$PASSWORD" != "$PASSWORD_CONFIRM" ]]; then
  unset PASSWORD PASSWORD_CONFIRM
  echo "ERROR: Passwords are empty or do not match." >&2
  exit 1
fi

HASH="$(printf '%s' "$PASSWORD" | openssl passwd -6 -stdin)"
unset PASSWORD PASSWORD_CONFIRM

if [[ -z "$HASH" ]]; then
  echo "ERROR: Could not generate password hash." >&2
  exit 1
fi

# Perform substitutions
sed \
  -e "s|__LOCALE__|${LOCALE}|g" \
  -e "s|__KEYMAP__|${KEYMAP}|g" \
  -e "s|__HOSTNAME__|${HOSTNAME}|g" \
  -e "s|__DOMAIN__|${DOMAIN}|g" \
  -e "s|__TIMEZONE__|${TIMEZONE}|g" \
  -e "s|__MIRROR_COUNTRY__|${MIRROR_COUNTRY}|g" \
  -e "s|__MIRROR_HOSTNAME__|${MIRROR_HOSTNAME}|g" \
  -e "s|__MIRROR_DIRECTORY__|${MIRROR_DIRECTORY}|g" \
  -e "s|__USERNAME__|${USERNAME}|g" \
  -e "s|__USER_FULLNAME__|${USER_FULLNAME}|g" \
  -e "s|__DISK__|${DISK}|g" \
  -e "s|__BOOTDEV__|${BOOTDEV}|g" \
  -e "s|__EXTRA_PACKAGES__|${EXTRA_PACKAGES}|g" \
  -e "s|__USER_PASSWORD_HASH__|${HASH}|g" \
  "$TEMPLATE" > "$OUTPUT"

chmod 600 "$OUTPUT"

# Verify placeholders replaced
if grep -q '__[A-Z_]\+__' "$OUTPUT"; then
  rm -f "$OUTPUT"
  echo "ERROR: Some placeholders were not replaced. Check template variables." >&2
  exit 1
fi

echo "Created $OUTPUT with permissions 600."
echo "Keep this generated file private; do not commit it to Git."
echo ""
echo "To customize without editing files, copy $CONF_EXAMPLE to $CONF_FILE and edit it."
