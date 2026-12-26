#!/usr/bin/env bash
# Interactive helper for per-administrator Ed25519 SSH key pairs (ADR-012).
# Reuses existing keys on this computer when pointed to, or generates a new
# Ed25519 pair (passphrase optional, recommended); writes only public keys to
# the untracked output.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || fail "Required command not found: $1"
}

usage() {
  cat <<'EOF'
Usage: prepare-admin-ssh-keys.sh [options]

Interactive helper for human administrator Ed25519 SSH key pairs (ADR-012).
Discovers existing *.pub Ed25519 keys under $HOME/.ssh (and any paths given
with --existing-key or EXISTING_KEYS), asks you to point to the keys to reuse,
or generates a new Ed25519 pair (ssh-keygen prompts for a passphrase; leave
blank for none). Writes only public keys to AUTHORIZED_KEYS_FILE for the lab
preseed; never prints or stores passphrases.

Options:
  -o, --authorized-keys-file PATH  Output file for selected public keys.
                                   Required (absolute path, gitignored/outside repo).
  -p, --private-key-path PATH      Path for a new private key when generating.
                                   Required only for generation (absolute path,
                                   gitignored/outside repo; never overwritten).
  -c, --key-comment TEXT           Comment for a generated key (default:
                                   admin-ssh-key; alphanumeric, ._@+- only).
      --existing-key PATH          Additional existing key path (.pub or
                                   private key with matching .pub); repeatable.
      --dry-run                    Discover and report without writing keys.
      --force                      Allow replacing an existing output file.
  -h, --help                       Show this help.

Precedence: command-line options > environment variables >
generic built-in defaults. Environment variables: AUTHORIZED_KEYS_FILE,
PRIVATE_KEY_PATH, KEY_COMMENT, EXISTING_KEYS (colon-separated paths).

Privileges/recovery: runs as a normal user; needs ssh-keygen. Private keys
stay outside Git (or in a hardware token/password manager) and must never be
committed. Generated public keys can be removed by deleting AUTHORIZED_KEYS_FILE
and rebuilding the disposable VM preseed.
EOF
}

AUTHORIZED_KEYS_FILE="${AUTHORIZED_KEYS_FILE-}"
PRIVATE_KEY_PATH="${PRIVATE_KEY_PATH-}"
KEY_COMMENT="${KEY_COMMENT-admin-ssh-key}"
EXISTING_KEYS="${EXISTING_KEYS-}"
FORCE=0
DRY_RUN=0
EXISTING_ARGS=()

while (($# > 0)); do
  case "$1" in
    -o|--authorized-keys-file)
      (($# >= 2)) || fail "$1 requires a path."
      AUTHORIZED_KEYS_FILE="$2"
      shift 2
      ;;
    -p|--private-key-path)
      (($# >= 2)) || fail "$1 requires a path."
      PRIVATE_KEY_PATH="$2"
      shift 2
      ;;
    -c|--key-comment)
      (($# >= 2)) || fail "$1 requires a comment."
      KEY_COMMENT="$2"
      shift 2
      ;;
    --existing-key)
      (($# >= 2)) || fail "$1 requires a path."
      EXISTING_ARGS+=("$2")
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --force)
      FORCE=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      fail "Unknown option: $1 (try --help)."
      ;;
  esac
done

require_cmd ssh-keygen

[[ -n "$AUTHORIZED_KEYS_FILE" ]] || fail "AUTHORIZED_KEYS_FILE (or -o) is required."
[[ "$KEY_COMMENT" =~ ^[A-Za-z0-9._@+-]+$ ]] || \
  fail "KEY_COMMENT contains unsupported characters."

require_absolute_path() {
  local value="$1"
  local label="$2"
  [[ "$value" == /* ]] || fail "$label must be an absolute path: $value"
  [[ "$value" != *'..'* && "$value" != *'REPLACE_WITH_'* ]] || \
    fail "$label contains '..' or a REPLACE_WITH_* placeholder: $value"
}

check_tracked_safety() {
  local path="$1"
  local label="$2"
  local real
  real="$(realpath -m -- "$path")"
  if [[ "$real" == "${REPO_ROOT}/"* ]]; then
    git -C "$REPO_ROOT" check-ignore -q -- "$real" 2>/dev/null || \
      fail "$label is inside the repository but not gitignored: $path"
  fi
}

is_valid_pubkey_file() {
  local file="$1"
  local line
  local found=0
  [[ -f "$file" && -r "$file" ]] || return 1
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    [[ "$line" =~ ^ssh-ed25519\ [A-Za-z0-9+/=]+(\ [^[:space:]]*)?$ ]] || return 1
    [[ "$line" != *"PRIVATE KEY"* && "$line" != *"REPLACE_WITH_"* ]] || return 1
    ssh-keygen -lf /dev/stdin >/dev/null 2>&1 <<< "$line" || return 1
    found=1
  done < "$file"
  (( found > 0 ))
}

require_absolute_path "$AUTHORIZED_KEYS_FILE" "AUTHORIZED_KEYS_FILE"
check_tracked_safety "$AUTHORIZED_KEYS_FILE" "AUTHORIZED_KEYS_FILE"
if [[ -e "$AUTHORIZED_KEYS_FILE" && "$FORCE" -eq 0 ]]; then
  fail "Output file already exists: $AUTHORIZED_KEYS_FILE (use --force to replace)."
fi

declare -a CANDIDATES=()
declare -A SEEN=()

add_candidate() {
  local path="$1"
  local pub="$path"
  [[ -n "$path" ]] || return 0
  require_absolute_path "$path" "Existing key path"
  [[ "$pub" == *.pub ]] || pub="${pub}.pub"
  if is_valid_pubkey_file "$pub" && [[ -z "${SEEN[$pub]:-}" ]]; then
    CANDIDATES+=("$pub")
    SEEN[$pub]=1
  fi
}

if [[ -n "$EXISTING_KEYS" ]]; then
  IFS=: read -r -a ENV_EXISTING <<< "$EXISTING_KEYS"
  for path in "${ENV_EXISTING[@]}"; do
    add_candidate "$path"
  done
fi
for path in "${EXISTING_ARGS[@]}"; do
  add_candidate "$path"
done

shopt -s nullglob
for pub in "${HOME}"/.ssh/*.pub; do
  add_candidate "$pub"
done
shopt -u nullglob

generate_new_key() {
  [[ -n "$PRIVATE_KEY_PATH" ]] || \
    fail "PRIVATE_KEY_PATH (or -p) is required to generate a key pair."
  require_absolute_path "$PRIVATE_KEY_PATH" "PRIVATE_KEY_PATH"
  check_tracked_safety "$PRIVATE_KEY_PATH" "PRIVATE_KEY_PATH"
  [[ ! -e "$PRIVATE_KEY_PATH" && ! -e "${PRIVATE_KEY_PATH}.pub" ]] || \
    fail "Key pair already exists; refusing to overwrite: $PRIVATE_KEY_PATH"
  if (( DRY_RUN == 1 )); then
    echo "[dry-run] Would generate an Ed25519 key pair at $PRIVATE_KEY_PATH" >&2
  else
    local key_dir
    key_dir="$(dirname -- "$PRIVATE_KEY_PATH")"
    if [[ ! -d "$key_dir" ]]; then
      install -d -m 0700 -- "$key_dir"
    fi
    # Interactive passphrase prompt; leaving it blank creates an unencrypted key.
    ssh-keygen -q -t ed25519 -f "$PRIVATE_KEY_PATH" -C "$KEY_COMMENT"
    chmod 600 -- "$PRIVATE_KEY_PATH"
    echo "Generated $PRIVATE_KEY_PATH." >&2
    echo "If you set a passphrase, load it into ssh-agent with: ssh-add \"$PRIVATE_KEY_PATH\"" >&2
    echo "To add a passphrase later: ssh-keygen -p -f \"$PRIVATE_KEY_PATH\"" >&2
  fi
  printf '%s\n' "${PRIVATE_KEY_PATH}.pub"
}

declare -a SELECTED=()

if ((${#CANDIDATES[@]} > 0)); then
  echo "Existing Ed25519 public keys found on this computer:"
  for i in "${!CANDIDATES[@]}"; do
    fingerprint="$(ssh-keygen -lf "${CANDIDATES[$i]}" 2>/dev/null || true)"
    printf '  [%d] %s\n      %s\n' "$((i + 1))" "${CANDIDATES[$i]}" "$fingerprint"
  done
fi
echo "  [g] Generate a new Ed25519 key pair (passphrase optional)"
echo "  [p] Point to another existing public key file"
echo "  [q] Quit without writing anything"

while ((${#SELECTED[@]} == 0)); do
  read -r -p "Select existing key number(s), g, p, or q: " SELECTION || \
    fail "No selection provided."
  case "$SELECTION" in
    q|Q)
      exit 0
      ;;
    g|G)
      SELECTED+=("$(generate_new_key)")
      ;;
    p|P)
      read -r -p "Absolute path to an existing public key (or its private key): " POINTED || \
        fail "No key path provided."
      POINTED_PUB="$POINTED"
      require_absolute_path "$POINTED_PUB" "Existing key path"
      [[ "$POINTED_PUB" == *.pub ]] || POINTED_PUB="${POINTED_PUB}.pub"
      is_valid_pubkey_file "$POINTED_PUB" || \
        fail "Not a valid Ed25519 public key file: $POINTED_PUB"
      SELECTED+=("$POINTED_PUB")
      ;;
    *)
      IFS=, read -r -a PICKS <<< "$SELECTION"
      for pick in "${PICKS[@]}"; do
        [[ "$pick" =~ ^[0-9]+$ ]] || fail "Invalid selection: $pick"
        (( pick >= 1 && pick <= ${#CANDIDATES[@]} )) || fail "Selection out of range: $pick"
        SELECTED+=("${CANDIDATES[$((pick - 1))]}")
      done
      ;;
  esac
done

if (( DRY_RUN == 1 )); then
  echo "[dry-run] Would write these public keys to $AUTHORIZED_KEYS_FILE:"
  for pub in "${SELECTED[@]}"; do
    echo "  $pub"
  done
  exit 0
fi

umask 077
mkdir -p -- "$(dirname -- "$AUTHORIZED_KEYS_FILE")"
tmp_out="$(mktemp -- "${AUTHORIZED_KEYS_FILE}.tmp.XXXXXX")"
cleanup_tmp() {
  if [[ -n "${tmp_out:-}" && -e "$tmp_out" ]]; then
    rm -f -- "$tmp_out"
  fi
}
trap cleanup_tmp EXIT
for pub in "${SELECTED[@]}"; do
  while IFS= read -r key_line || [[ -n "$key_line" ]]; do
    [[ -z "$key_line" || "$key_line" == \#* ]] && continue
    printf '%s\n' "$key_line" >> "$tmp_out"
  done < "$pub"
done
chmod 600 -- "$tmp_out"
mv -f -- "$tmp_out" "$AUTHORIZED_KEYS_FILE"
trap - EXIT
tmp_out=""

echo "Wrote $((${#SELECTED[@]})) public key(s) to $AUTHORIZED_KEYS_FILE (0600)."
echo "Set AUTHORIZED_KEYS_FILE to this path in preseed.conf when generating the lab preseed."
