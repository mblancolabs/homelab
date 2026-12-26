#!/usr/bin/env bash
set -euo pipefail
umask 077

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE="${SCRIPT_DIR}/preseed.cfg.example"
OUTPUT="${PRESEED_OUTPUT:-${SCRIPT_DIR}/preseed.cfg}"
CONF_FILE="${SCRIPT_DIR}/preseed.conf"

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    fail "Required command not found: $1"
  fi
}

if [[ ! -f "$TEMPLATE" ]]; then
  fail "Missing template: $TEMPLATE"
fi

[[ "$OUTPUT" == /* ]] || fail "PRESEED_OUTPUT must be an absolute path."
[[ "$OUTPUT" != *"REPLACE_WITH_"* ]] || fail "PRESEED_OUTPUT contains a placeholder."
require_cmd realpath
OUTPUT="$(realpath -m -- "$OUTPUT")"
if [[ "$OUTPUT" == "${SCRIPT_DIR}/"* ]]; then
  require_cmd git
  git -C "$SCRIPT_DIR" check-ignore -q -- "$OUTPUT" || \
    fail "Generated preseed inside the repository must be gitignored: $OUTPUT"
fi

if [[ -e "$OUTPUT" ]]; then
  fail "$OUTPUT already exists. Move it aside or remove it deliberately first."
fi

require_cmd openssl

# Capture environment values before loading the config file so that
# environment overrides win over preseed.conf.
ENV_LOCALE="${LOCALE-}"
ENV_KEYMAP="${KEYMAP-}"
ENV_TARGET_HOSTNAME="${TARGET_HOSTNAME-}"
ENV_DOMAIN="${DOMAIN-}"
ENV_TIMEZONE="${TIMEZONE-}"
ENV_MIRROR_COUNTRY="${MIRROR_COUNTRY-}"
ENV_MIRROR_HOSTNAME="${MIRROR_HOSTNAME-}"
ENV_MIRROR_DIRECTORY="${MIRROR_DIRECTORY-}"
ENV_TARGET_USERNAME="${TARGET_USERNAME-}"
ENV_TARGET_USER_FULLNAME="${TARGET_USER_FULLNAME-}"
ENV_DISK="${DISK-}"
ENV_BOOTDEV="${BOOTDEV-}"
ENV_EXTRA_PACKAGES="${EXTRA_PACKAGES-}"
ENV_TASKSEL="${TASKSEL-}"
ENV_UPGRADE="${UPGRADE-}"
ENV_AUTHORIZED_KEYS_FILE="${AUTHORIZED_KEYS_FILE-}"

LOCALE="en_US.UTF-8"
KEYMAP="us"
TARGET_HOSTNAME=""
DOMAIN=""
TIMEZONE=""
MIRROR_COUNTRY="manual"
MIRROR_HOSTNAME="deb.debian.org"
MIRROR_DIRECTORY="/debian"
TARGET_USERNAME=""
TARGET_USER_FULLNAME=""
DISK=""
BOOTDEV="default"
EXTRA_PACKAGES="sudo,openssh-server,curl,ca-certificates,git,vim-tiny,python3,python3-apt"
TASKSEL="ssh-server"
UPGRADE="safe-upgrade"
AUTHORIZED_KEYS_FILE=""

if [[ -f "$CONF_FILE" ]]; then
  # shellcheck disable=SC1090
  . "$CONF_FILE"
fi

LOCALE="${ENV_LOCALE:-$LOCALE}"
KEYMAP="${ENV_KEYMAP:-$KEYMAP}"
TARGET_HOSTNAME="${ENV_TARGET_HOSTNAME:-$TARGET_HOSTNAME}"
DOMAIN="${ENV_DOMAIN:-$DOMAIN}"
TIMEZONE="${ENV_TIMEZONE:-$TIMEZONE}"
MIRROR_COUNTRY="${ENV_MIRROR_COUNTRY:-$MIRROR_COUNTRY}"
MIRROR_HOSTNAME="${ENV_MIRROR_HOSTNAME:-$MIRROR_HOSTNAME}"
MIRROR_DIRECTORY="${ENV_MIRROR_DIRECTORY:-$MIRROR_DIRECTORY}"
TARGET_USERNAME="${ENV_TARGET_USERNAME:-$TARGET_USERNAME}"
TARGET_USER_FULLNAME="${ENV_TARGET_USER_FULLNAME:-$TARGET_USER_FULLNAME}"
DISK="${ENV_DISK:-$DISK}"
BOOTDEV="${ENV_BOOTDEV:-$BOOTDEV}"
EXTRA_PACKAGES="${ENV_EXTRA_PACKAGES:-$EXTRA_PACKAGES}"
TASKSEL="${ENV_TASKSEL:-$TASKSEL}"
UPGRADE="${ENV_UPGRADE:-$UPGRADE}"
AUTHORIZED_KEYS_FILE="${ENV_AUTHORIZED_KEYS_FILE:-$AUTHORIZED_KEYS_FILE}"

require_value() {
  local name="$1"
  local value="$2"
  [[ -n "$value" ]] || fail "$name must be set via environment or $CONF_FILE."
  [[ "$value" != REPLACE_WITH_* ]] || fail "$name still contains a REPLACE_WITH_* placeholder."
}

require_value TARGET_HOSTNAME "$TARGET_HOSTNAME"
require_value TIMEZONE "$TIMEZONE"
require_value TARGET_USERNAME "$TARGET_USERNAME"
require_value TARGET_USER_FULLNAME "$TARGET_USER_FULLNAME"
require_value DISK "$DISK"

[[ "$TARGET_HOSTNAME" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*$ ]] || fail "TARGET_HOSTNAME is not a valid hostname: $TARGET_HOSTNAME"
[[ "$DOMAIN" =~ ^[A-Za-z0-9.-]*$ ]] || fail "DOMAIN contains invalid characters: $DOMAIN"
[[ "$TIMEZONE" =~ ^[A-Za-z0-9_+/-]+$ ]] || fail "TIMEZONE is not a valid timezone name: $TIMEZONE"
[[ "$LOCALE" =~ ^[A-Za-z0-9._@-]+$ ]] || fail "LOCALE contains invalid characters: $LOCALE"
[[ "$KEYMAP" =~ ^[A-Za-z0-9._+-]+$ ]] || fail "KEYMAP contains invalid characters: $KEYMAP"
[[ "$MIRROR_COUNTRY" =~ ^[A-Za-z0-9._[:space:]-]+$ ]] || fail "MIRROR_COUNTRY contains invalid characters: $MIRROR_COUNTRY"
[[ "$MIRROR_HOSTNAME" =~ ^[A-Za-z0-9.-]+$ ]] || fail "MIRROR_HOSTNAME is not a valid hostname: $MIRROR_HOSTNAME"
[[ "$MIRROR_DIRECTORY" =~ ^/[A-Za-z0-9._/-]*$ ]] || fail "MIRROR_DIRECTORY must be an absolute path: $MIRROR_DIRECTORY"
[[ "$TARGET_USERNAME" =~ ^[a-z][-a-z0-9_]*$ ]] || fail "TARGET_USERNAME must be a valid Linux username."
[[ "$TARGET_USER_FULLNAME" != *'|'* && "$TARGET_USER_FULLNAME" != *'&'* && "$TARGET_USER_FULLNAME" != *\\* && "$TARGET_USER_FULLNAME" != *$'\n'* ]] || fail "TARGET_USER_FULLNAME contains unsupported characters."
[[ "$DISK" =~ ^/dev/[A-Za-z0-9._/-]+$ ]] || fail "DISK must be an absolute /dev path: $DISK"
[[ "$BOOTDEV" =~ ^[A-Za-z0-9._/-]+$ ]] || fail "BOOTDEV contains invalid characters: $BOOTDEV"
[[ "$EXTRA_PACKAGES" =~ ^[A-Za-z0-9+.-]+(,[A-Za-z0-9+.-]+)*$ ]] || fail "EXTRA_PACKAGES must be a comma-separated package list."
[[ "$TASKSEL" =~ ^[A-Za-z0-9+.-]+(,[A-Za-z0-9+.-]+)*$ ]] || fail "TASKSEL must be a comma-separated task list."
[[ "$UPGRADE" == "none" || "$UPGRADE" == "safe-upgrade" || "$UPGRADE" == "full-upgrade" ]] || fail "UPGRADE must be one of: none, safe-upgrade, full-upgrade."

# Optional, off-by-default first-time Ed25519 public key injection into the
# installer-created user (ADR-012). Keys are base64-encoded into late_command
# to avoid quoting issues; key contents are never printed or committed.
LATE_COMMAND="in-target usermod -aG sudo ${TARGET_USERNAME}"
if [[ -n "$AUTHORIZED_KEYS_FILE" ]]; then
  [[ "$AUTHORIZED_KEYS_FILE" == /* ]] || fail "AUTHORIZED_KEYS_FILE must be an absolute path."
  [[ "$AUTHORIZED_KEYS_FILE" != REPLACE_WITH_* ]] || fail "AUTHORIZED_KEYS_FILE still contains a REPLACE_WITH_* placeholder."
  [[ -f "$AUTHORIZED_KEYS_FILE" && -r "$AUTHORIZED_KEYS_FILE" ]] || fail "AUTHORIZED_KEYS_FILE not found or unreadable: $AUTHORIZED_KEYS_FILE"
  require_cmd base64
  require_cmd ssh-keygen
  while IFS= read -r key_line || [[ -n "$key_line" ]]; do
    [[ -z "$key_line" || "$key_line" == \#* ]] && continue
    [[ "$key_line" =~ ^ssh-ed25519\ [A-Za-z0-9+/=]+(\ [^[:space:]]*)?$ ]] || \
      fail "AUTHORIZED_KEYS_FILE contains an invalid or non-Ed25519 public key line."
    [[ "$key_line" != *"PRIVATE KEY"* && "$key_line" != *"REPLACE_WITH_"* ]] || \
      fail "AUTHORIZED_KEYS_FILE contains private key material or a placeholder."
    ssh-keygen -lf /dev/stdin >/dev/null 2>&1 <<< "$key_line" || \
      fail "AUTHORIZED_KEYS_FILE contains a malformed Ed25519 public key."
  done < "$AUTHORIZED_KEYS_FILE"
  grep -qE '^ssh-ed25519 ' "$AUTHORIZED_KEYS_FILE" || \
    fail "AUTHORIZED_KEYS_FILE does not contain an Ed25519 public key."
  KEYS_B64="$(base64 "$AUTHORIZED_KEYS_FILE" | tr -d '\n')"
  LATE_COMMAND="${LATE_COMMAND}; in-target sh -c 'umask 077; HOME_DIR=\$(getent passwd ${TARGET_USERNAME} | cut -d: -f6); install -d -m 700 \"\$HOME_DIR/.ssh\"; echo ${KEYS_B64} | base64 -d > \"\$HOME_DIR/.ssh/authorized_keys\"; chown -R ${TARGET_USERNAME}:${TARGET_USERNAME} \"\$HOME_DIR/.ssh\"; chmod 600 \"\$HOME_DIR/.ssh/authorized_keys\"'"
  unset KEYS_B64
fi

echo "Using configuration:"
echo "  Hostname: $TARGET_HOSTNAME${DOMAIN:+.$DOMAIN}"
echo "  Locale/Keymap: $LOCALE / $KEYMAP"
echo "  Timezone: $TIMEZONE"
echo "  User: $TARGET_USERNAME ($TARGET_USER_FULLNAME)"
echo "  Disk: $DISK (LAB ONLY - WILL BE ERASED)"
echo "  Packages: $EXTRA_PACKAGES"
echo "  Tasksel: $TASKSEL"
echo "  Upgrade: $UPGRADE"
echo "  First-time authorized_keys: ${AUTHORIZED_KEYS_FILE:+enabled (from $AUTHORIZED_KEYS_FILE)}${AUTHORIZED_KEYS_FILE:-disabled}"
echo ""

read -r -s -p "Choose the $TARGET_USERNAME password: " PASSWORD
printf '\n'
read -r -s -p "Confirm the $TARGET_USERNAME password: " PASSWORD_CONFIRM
printf '\n'

if [[ -z "$PASSWORD" || "$PASSWORD" != "$PASSWORD_CONFIRM" ]]; then
  unset PASSWORD PASSWORD_CONFIRM
  fail "Passwords are empty or do not match."
fi

HASH="$(printf '%s' "$PASSWORD" | openssl passwd -6 -stdin)"
unset PASSWORD PASSWORD_CONFIRM

if [[ -z "$HASH" ]]; then
  fail "Could not generate password hash."
fi

# '#' delimiter for __LATE_COMMAND__: the injected command contains '|'.
sed \
  -e "s|__LOCALE__|${LOCALE}|g" \
  -e "s|__KEYMAP__|${KEYMAP}|g" \
  -e "s|__HOSTNAME__|${TARGET_HOSTNAME}|g" \
  -e "s|__DOMAIN__|${DOMAIN}|g" \
  -e "s|__TIMEZONE__|${TIMEZONE}|g" \
  -e "s|__MIRROR_COUNTRY__|${MIRROR_COUNTRY}|g" \
  -e "s|__MIRROR_HOSTNAME__|${MIRROR_HOSTNAME}|g" \
  -e "s|__MIRROR_DIRECTORY__|${MIRROR_DIRECTORY}|g" \
  -e "s|__USERNAME__|${TARGET_USERNAME}|g" \
  -e "s|__USER_FULLNAME__|${TARGET_USER_FULLNAME}|g" \
  -e "s|__DISK__|${DISK}|g" \
  -e "s|__BOOTDEV__|${BOOTDEV}|g" \
  -e "s|__EXTRA_PACKAGES__|${EXTRA_PACKAGES}|g" \
  -e "s|__TASKSEL__|${TASKSEL}|g" \
  -e "s|__UPGRADE__|${UPGRADE}|g" \
  -e "s|__USER_PASSWORD_HASH__|${HASH}|g" \
  -e "s#__LATE_COMMAND__#${LATE_COMMAND}#g" \
  "$TEMPLATE" > "$OUTPUT"

chmod 600 "$OUTPUT"

if grep -qE '__[A-Z0-9_]+__' "$OUTPUT"; then
  rm -f -- "$OUTPUT"
  fail "Some placeholders were not replaced."
fi

echo "Created $OUTPUT with permissions 600."
