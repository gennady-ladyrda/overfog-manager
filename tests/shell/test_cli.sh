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
[ "${1:-}" = "check" ] || exit 1
[ "${TEST_REJECT_CONFIG:-0}" = 0 ]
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

GROUP="$PROFILES/multi.json"
"$ROOT/overfogctl" import "$TMP_ROOT/multi.json" >/dev/null
jq -e '
    .outbound.type == "urltest"
    and .outbound.outbounds == [.members[].tag]
    and (.members | length) == 3
    and .members[1].server == "192.0.2.2"
    and .members[2].server == "192.0.2.3"
' "$GROUP" >/dev/null
test ! -e "$PROFILES/multi_1.json"
test ! -e "$ACTIVE"
if "$ROOT/overfogctl" import "$TMP_ROOT/multi.json" >/dev/null 2>&1; then
    echo "import accepted an existing profile name" >&2
    exit 1
fi
"$ROOT/overfogctl" list --json | jq -e '
    any(.[]; .name == "multi" and .mode == "auto" and .endpoint_count == 3)
' >/dev/null
"$ROOT/overfogctl" test multi >/dev/null

# Candidate generation retains unrelated outbounds and cleans up old group members.
(
    . "$ROOT/lib/config.sh"
    generate_candidate "$CONFIG" "$GROUP" "$TMP_ROOT/group-config.json"
    generate_candidate "$TMP_ROOT/group-config.json" "$PROFILES/finland.json" "$TMP_ROOT/single-config.json"
)
jq -e '.log.level == "info"' "$TMP_ROOT/group-config.json" >/dev/null
jq '.log.level = "info"' "$CONFIG" > "$TMP_ROOT/config-with-default-log-level.json"
mv "$TMP_ROOT/config-with-default-log-level.json" "$CONFIG"
jq -e --slurpfile base "$CONFIG" '. == $base[0]' "$TMP_ROOT/single-config.json" >/dev/null
OVERFOG_CONFIG="$TMP_ROOT/group-config.json" "$ROOT/overfogctl" profile-create copied >/dev/null
jq -e --slurpfile group "$GROUP" '
    .outbound == $group[0].outbound and .members == $group[0].members
' "$PROFILES/copied.json" >/dev/null

# Exercise actual transaction commands with an isolated service.
(
    export OVERFOG_LIB_DIR="$TMP_ROOT/lib"
    export OVERFOG_BACKUP_DIR="$TMP_ROOT/manual"
    export TMPDIR="$TMP_ROOT"
    cp -R "$ROOT/lib" "$OVERFOG_LIB_DIR"
    export TEST_RESTARTS="$TMP_ROOT/restarts"
    cat > "$OVERFOG_LIB_DIR/service.sh" <<'STUB'
restart_singbox() { printf 'restart\n' >> "$TEST_RESTARTS"; }
wait_for_basic_runtime() { return 0; }
wait_for_full_runtime() {
    case "${TEST_RUNTIME:-success}" in
        fail) return 1 ;;
        terminate) kill -TERM "$$"; return 1 ;;
        *) return 0 ;;
    esac
}
STUB
    printf '%s\n' finland > "$ACTIVE"
    if TEST_REJECT_CONFIG=1 "$ROOT/overfogctl" switch multi >/dev/null 2>&1; then
        echo "switch accepted a rejected config" >&2
        exit 1
    fi
    test ! -e "$TEST_RESTARTS"
    cmp -s "$CONFIG" "$TMP_ROOT/single-config.json"
    test "$(cat "$ACTIVE")" = finland
    for failure in fail terminate; do
        if TEST_RUNTIME="$failure" "$ROOT/overfogctl" switch multi >"$TMP_ROOT/switch.log" 2>&1; then
            echo "switch unexpectedly accepted $failure" >&2
            exit 1
        fi
        grep -q 'Previous configuration restored' "$TMP_ROOT/switch.log"
        cmp -s "$CONFIG" "$TMP_ROOT/single-config.json"
        test "$(cat "$ACTIVE")" = finland
        test ! -e "$OVERFOG_OPERATION_LOCK_DIR"
    done
    "$ROOT/overfogctl" switch multi >/dev/null
    test "$(cat "$ACTIVE")" = multi
    cmp -s "$CONFIG" "$TMP_ROOT/group-config.json"
    if TEST_RUNTIME=fail "$ROOT/overfogctl" rollback >"$TMP_ROOT/rollback.log" 2>&1; then
        echo "rollback accepted failed connectivity" >&2
        exit 1
    fi
    grep -q 'Previous configuration restored' "$TMP_ROOT/rollback.log"
    test "$(cat "$ACTIVE")" = multi
    cmp -s "$CONFIG" "$TMP_ROOT/group-config.json"
    "$ROOT/overfogctl" rollback >/dev/null
    test "$(cat "$ACTIVE")" = finland
    cmp -s "$CONFIG" "$TMP_ROOT/single-config.json"
    test ! -e "$OVERFOG_OPERATION_LOCK_DIR"
    test -z "$(find "$TMP_ROOT" -maxdepth 1 -name 'overfog-switch.*' -print)"
)
rm -f "$ACTIVE"

# Exit-IP verification requires one valid line and bounded HTTP probes.
(
    . "$ROOT/lib/checks.sh"
    printf '192.0.2.1\n' | valid_ipv4_response
    for response in '' 'not-an-ip' '192.0.2.256' '192.0.2.1
192.0.2.2'; do
        if printf '%s\n' "$response" | valid_ipv4_response; then
            echo "invalid exit IPv4 was accepted" >&2
            exit 1
        fi
    done
    cat > "$FAKE_BIN/curl" <<'EOF'
#!/bin/sh
case " $* " in
    *" --fail "*" --max-time "*) exit "${TEST_CURL_STATUS:-0}" ;;
    *) exit 99 ;;
esac
EOF
    chmod 0755 "$FAKE_BIN/curl"
    check_connectivity
    for status in 22 28; do
        if TEST_CURL_STATUS="$status" check_connectivity; then
            echo "HTTP failure or timeout was accepted" >&2
            exit 1
        fi
    done
)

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
