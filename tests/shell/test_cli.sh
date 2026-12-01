#!/bin/sh

set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
TMP_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/overfog-tests.XXXXXX")
trap 'rm -rf "$TMP_ROOT"' 0 1 2 15

command -v jq >/dev/null 2>&1 || {
    echo "SKIP: jq is not available"
    exit 0
}

FAKE_BIN="$TMP_ROOT/bin"
mkdir -p "$FAKE_BIN"
cat > "$FAKE_BIN/sing-box" <<'EOF'
#!/bin/sh
[ "${1:-}" = "check" ] && exit 0
exit 1
EOF
chmod 0755 "$FAKE_BIN/sing-box"

CONFIG="$TMP_ROOT/config.json"
PROFILES="$TMP_ROOT/profiles"
ACTIVE="$TMP_ROOT/active-profile"
cp "$ROOT/tests/fixtures/config.base.sanitized.json" "$CONFIG"

export OVERFOG_CONFIG="$CONFIG"
export OVERFOG_PROFILE_DIR="$PROFILES"
export OVERFOG_ACTIVE_FILE="$ACTIVE"
export OVERFOG_OPERATION_LOCK_DIR="$TMP_ROOT/operation.lock"
export PATH="$FAKE_BIN:$PATH"

"$ROOT/overfogctl" profile-create finland FI >/dev/null
test -r "$PROFILES/finland.json"
"$ROOT/overfogctl" test finland >/dev/null
"$ROOT/overfogctl" list | grep -F 'finland' >/dev/null

if "$ROOT/overfogctl" profile-create 'bad/name' >/dev/null 2>&1; then
    echo "profile name validation failed" >&2
    exit 1
fi

export OVERFOG_WATCHDOG_CONFIG="$TMP_ROOT/watchdog.conf"
HAPP="$ROOT/tests/fixtures/happ.sanitized.json"
PROFILE_NAME=$(
    . "$ROOT/lib/import.sh"
    derive_happ_profile_name "$HAPP"
)
"$ROOT/overfogctl" import "$HAPP" >/dev/null
test -r "$PROFILES/$PROFILE_NAME.json"

jq '
    .remarks = "password_alias"
    | .outbounds[0].streamSettings.realitySettings |=
        (.password = .publicKey | .publicKey = "ignored-legacy-key")
' "$HAPP" > "$TMP_ROOT/password-alias.json"
"$ROOT/overfogctl" import "$TMP_ROOT/password-alias.json" >/dev/null
jq -e --slurpfile original "$PROFILES/$PROFILE_NAME.json" '
    .outbound.tls.reality.public_key == $original[0].outbound.tls.reality.public_key
' "$PROFILES/password_alias.json" >/dev/null

jq '
    .remarks = "multi"
    | .outbounds[0] as $base
    | .outbounds += [
        ($base | .settings.vnext[0].address = "192.0.2.2"),
        ($base | .streamSettings.security = "tls"),
        ($base | .settings.vnext[0].address = "192.0.2.3"),
        $base
      ]
' "$HAPP" > "$TMP_ROOT/multi.json"

"$ROOT/overfogctl" import "$TMP_ROOT/multi.json" >/dev/null
test -r "$PROFILES/multi_1.json"
test "$(jq -r '.outbound.server' "$PROFILES/multi_2.json")" = 192.0.2.2
test "$(jq -r '.outbound.server' "$PROFILES/multi_3.json")" = 192.0.2.3
test ! -e "$PROFILES/multi_4.json"
test ! -e "$ACTIVE"

# A collision on the second endpoint must prevent creation of the first.
mv "$PROFILES/multi_2.json" "$PROFILES/collision_2.json"
jq '.remarks = "collision"' "$TMP_ROOT/multi.json" > "$TMP_ROOT/collision.json"
if "$ROOT/overfogctl" import "$TMP_ROOT/collision.json" >/dev/null 2>&1; then
    echo "multi-endpoint import overwrote an existing profile" >&2
    exit 1
fi
test ! -e "$PROFILES/collision_1.json"
test ! -e "$PROFILES/collision_3.json"
test "$(jq -r '.outbound.server' "$PROFILES/collision_2.json")" = 192.0.2.2

# A watchdog candidate can create recovery files before failing the switch.
BACKUPS="$TMP_ROOT/automatic"
mkdir "$BACKUPS"
touch "$BACKUPS/20260101-000000-1.config.json"
cat > "$FAKE_BIN/curl" <<'EOF'
#!/bin/sh
exit 1
EOF
cat > "$FAKE_BIN/failing-switch" <<'EOF'
#!/bin/sh
touch "$OVERFOG_BACKUP_DIR/20260101-000001-2.config.json"
touch "$OVERFOG_BACKUP_DIR/20260101-000002-3.config.json"
exit 1
EOF
chmod 0755 "$FAKE_BIN/curl" "$FAKE_BIN/failing-switch"
OVERFOG_WATCHDOG_ENABLED=1 OVERFOG_WATCHDOG_FAILURE_THRESHOLD=1 \
    OVERFOG_WATCHDOG_PROFILE_ORDER=finland OVERFOG_WATCHDOG_STATE_DIR="$TMP_ROOT/state" \
    OVERFOG_AUTOMATIC_BACKUP_DIR="$BACKUPS" OVERFOGCTL_BIN="$FAKE_BIN/failing-switch" \
    "$ROOT/overfogctl" watchdog once >/dev/null 2>&1
test -f "$BACKUPS/20260101-000002-3.config.json"
test ! -e "$BACKUPS/20260101-000001-2.config.json"
test ! -e "$BACKUPS/20260101-000000-1.config.json"
test ! -e "$OVERFOG_OPERATION_LOCK_DIR"

echo "POSIX CLI integration tests passed"
