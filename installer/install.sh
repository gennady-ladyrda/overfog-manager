#!/bin/sh

set -eu

PAYLOAD_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
BACKUP_ROOT=${OVERFOG_DEPLOY_BACKUP_DIR:-/etc/sing-box/backups/overfog-manager-deploy}
BACKUP_ID=$(date +%Y%m%d-%H%M%S)-installer-$$
BACKUP_DIR="$BACKUP_ROOT/$BACKUP_ID"
SINGBOX_CONFIG=${OVERFOG_SINGBOX_CONFIG:-/etc/sing-box/config.json}
SINGBOX_INIT=${OVERFOG_SINGBOX_INIT:-/etc/init.d/sing-box}
SINGBOX_MIN_VERSION=1.14.6
SINGBOX_UPSTREAM_VERSION=1.14.6
SINGBOX_UPSTREAM_ARCH=aarch64_cortex-a53
SINGBOX_UPSTREAM_APK="sing-box_${SINGBOX_UPSTREAM_VERSION}_openwrt_${SINGBOX_UPSTREAM_ARCH}.apk"
CHECK_ONLY=0
PRUNE_BACKUPS=0

die() {
    echo "ERROR: $*" >&2
    exit 1
}

for argument in "$@"; do
    case "$argument" in
        --check) CHECK_ONLY=1 ;;
        --prune-backups) PRUNE_BACKUPS=1 ;;
        --help|-h)
            echo "Usage: installer.run [--check] [--prune-backups]"
            echo "  --check  show inventory without changing files"
            echo "  --prune-backups  retain only the newest three installer backups"
            exit 0
            ;;
        *) die "Unknown option: $argument" ;;
    esac
done

read_choice() {
    prompt="$1"
    while :; do
        printf '%s' "$prompt" >&2
        IFS= read -r answer < /dev/tty || die "Interactive terminal is required"
        case "$answer" in
            k|K|u|U|s|S|a|A|i|I) printf '%s\n' "$answer"; return 0 ;;
            *) echo "Choose k, u, s, a, or i." >&2 ;;
        esac
    done
}

backup_file() {
    source="$1"
    relative="$2"
    [ -e "$source" ] || return 0
    destination="$BACKUP_DIR/$relative"
    mkdir -p "$(dirname -- "$destination")"
    cp -p "$source" "$destination"
}

install_file() {
    source="$1"
    destination="$2"
    mode="$3"
    mkdir -p "$(dirname -- "$destination")"
    staged="$(mktemp "$destination.XXXXXX")"
    if ! (
        case "$destination" in
            /usr/bin/overfogctl|/usr/bin/overfog-manager-lib/*.sh|/etc/init.d/*)
                sed 's/\r$//' "$source" > "$staged" ;;
            *) cat "$source" > "$staged" ;;
        esac &&
        chmod "$mode" "$staged" &&
        mv -f "$staged" "$destination"
    ); then
        rm -f "$staged"
        die "Cannot install $destination"
    fi
}

group_exists() {
    group="$1"
    case "$group" in
        cli)
            [ -e /usr/bin/overfogctl ] || [ -d /usr/bin/overfog-manager-lib ] ;;
        luci)
            [ -e /usr/lib/lua/luci/controller/overfog-manager.lua ] ||
            [ -e /usr/lib/lua/luci/view/overfog-manager/overview.htm ] ;;
        watchdog)
            [ -e /etc/init.d/overfog-manager-watchdog ] ;;
        configuration)
            [ -e /etc/config/overfog-manager ] ;;
        *) return 1 ;;
    esac
}

singbox_runtime_present() {
    command -v sing-box >/dev/null 2>&1 && [ -x "$SINGBOX_INIT" ]
}

version_at_least() {
    printf '%s\n' "$1" | awk -F '[.-]' '
        ($1 + 0) > 1 ||
        (($1 + 0) == 1 && ($2 + 0) > 14) ||
        (($1 + 0) == 1 && ($2 + 0) == 14 && ($3 + 0) >= 6) { ok=1 }
        END { exit !ok }
    '
}

singbox_runtime_version() {
    sing-box version 2>/dev/null | awk 'NR == 1 {print $NF}'
}

singbox_runtime_compatible() {
    singbox_runtime_present || return 1
    version_at_least "$(singbox_runtime_version)"
}

singbox_service_running() {
    pgrep -f '/usr/bin/sing-box run' >/dev/null 2>&1 &&
        ip link show tun0 >/dev/null 2>&1
}

start_singbox_service() {
    [ -r "$SINGBOX_CONFIG" ] || return 0
    "$SINGBOX_INIT" enable || die "Cannot enable the sing-box service"
    "$SINGBOX_INIT" start || die "Cannot start the sing-box service"
    attempts=10
    while [ "$attempts" -gt 0 ]; do
        singbox_service_running && return 0
        attempts=$((attempts - 1))
        [ "$attempts" -gt 0 ] || break
        sleep 1
    done
    die "sing-box did not start with the existing configuration"
}

singbox_package_candidate() {
    command -v apk >/dev/null 2>&1 || return 1
    apk search -x sing-box 2>/dev/null | grep -Eq '^sing-box-[0-9]'
}

singbox_package_version() {
    apk search -x sing-box 2>/dev/null |
        sed -n 's/^sing-box-//p' | head -n 1
}

singbox_config_valid() {
    [ -r "$SINGBOX_CONFIG" ] || return 0
    sing-box check -c "$SINGBOX_CONFIG" >/dev/null 2>&1
}

install_singbox() {
    if singbox_runtime_compatible; then
        echo "sing-box $(singbox_runtime_version) is already installed."
        singbox_config_valid ||
            die "Installed sing-box cannot validate the existing configuration; manager files were not changed"
        start_singbox_service
        return 0
    fi
    command -v apk >/dev/null 2>&1 ||
        die "sing-box is missing and this firmware has no supported apk package manager"

    if ! singbox_package_candidate; then
        echo "Refreshing package indexes to find sing-box $SINGBOX_MIN_VERSION or newer..."
        apk update || die "Cannot refresh firmware package indexes; sing-box was not installed"
    fi
    package_version=$(singbox_package_version)
    if [ -n "$package_version" ] && version_at_least "$package_version"; then
        echo "Installing sing-box $package_version from the firmware repositories..."
        apk add sing-box || die "Cannot install the sing-box package"
    else
        case "$(sed -n '1p' /etc/apk/arch 2>/dev/null || true)" in
            "$SINGBOX_UPSTREAM_ARCH")
                upstream_apk="$PAYLOAD_ROOT/$SINGBOX_UPSTREAM_APK"
                [ -r "$upstream_apk" ] ||
                    die "Firmware offers sing-box ${package_version:-none}, below $SINGBOX_MIN_VERSION, and no verified compatible package is bundled"
                echo "Firmware package ${package_version:-none} is too old; installing verified sing-box $SINGBOX_UPSTREAM_VERSION for $SINGBOX_UPSTREAM_ARCH..."
                apk add --allow-untrusted "$upstream_apk" ||
                    die "Cannot install the verified sing-box package"
                ;;
            *)
                die "Firmware offers sing-box ${package_version:-none}, below $SINGBOX_MIN_VERSION, and no verified package is bundled for this architecture"
                ;;
        esac
    fi

    singbox_runtime_present ||
        die "sing-box package installed but its executable or init service is missing"
    installed_version=$(singbox_runtime_version)
    version_at_least "$installed_version" ||
        die "Installed sing-box $installed_version is below the required version $SINGBOX_MIN_VERSION"
    if [ -r "$SINGBOX_CONFIG" ]; then
        sing-box check -c "$SINGBOX_CONFIG" ||
            die "Installed sing-box cannot validate the existing configuration, including grouped outbounds; configuration was left untouched"
        start_singbox_service
    fi
    echo "Installed sing-box $installed_version and validated the existing configuration."
}

show_inventory() {
    echo "Overfog Manager installer"
    echo "========================="
    echo "Router: $(ubus call system board 2>/dev/null | jsonfilter -e '@.model' 2>/dev/null || echo unknown)"
    echo "OpenWrt: $(ubus call system board 2>/dev/null | jsonfilter -e '@.release.version' 2>/dev/null || echo unknown)"
    echo
    for group in cli luci watchdog configuration; do
        if group_exists "$group"; then
            printf '%-14s: installed\n' "$group"
        else
            printf '%-14s: not installed\n' "$group"
        fi
    done
    if singbox_runtime_present; then
        current_version=$(singbox_runtime_version)
        if version_at_least "$current_version"; then
            echo "sing-box runtime: installed ($current_version; supported)"
        else
            echo "sing-box runtime: installed ($current_version; requires $SINGBOX_MIN_VERSION or newer)"
        fi
        if [ -r "$SINGBOX_CONFIG" ]; then
            if singbox_config_valid; then
                echo "sing-box config: valid for the installed version"
            else
                echo "sing-box config: not accepted by the installed version"
            fi
            if singbox_service_running; then
                echo "sing-box service: running"
            else
                echo "sing-box service: stopped (the installer will start it)"
            fi
        fi
    else
        echo "sing-box runtime: missing (the installer will try the firmware apk repository)"
    fi
    if singbox_package_candidate; then
        candidate_version=$(singbox_package_version)
        if version_at_least "$candidate_version"; then
            printf 'sing-box package: available (%s)\n' "$candidate_version"
        else
            printf 'sing-box package: too old (%s; requires %s or newer)\n' "$candidate_version" "$SINGBOX_MIN_VERSION"
        fi
    elif command -v apk >/dev/null 2>&1; then
        echo "sing-box package: not in the current index; the installer will refresh indexes"
    else
        echo "sing-box package: automatic installation unavailable"
    fi
    if [ "$(sed -n '1p' /etc/apk/arch 2>/dev/null || true)" = "$SINGBOX_UPSTREAM_ARCH" ] &&
        [ -r "$PAYLOAD_ROOT/$SINGBOX_UPSTREAM_APK" ]; then
        echo "verified compatible package fallback: bundled"
    fi
    echo "sing-box config: $([ -e "$SINGBOX_CONFIG" ] && echo present || echo missing)"
    echo "active profile : $([ -r /etc/sing-box/active-profile ] && cat /etc/sing-box/active-profile || echo unknown)"
    echo
}

install_cli() {
    install_file "$PAYLOAD_ROOT/overfogctl" /usr/bin/overfogctl 0755
    for file in "$PAYLOAD_ROOT"/lib/*.sh; do
        install_file "$file" "/usr/bin/overfog-manager-lib/$(basename "$file")" 0644
    done
}

install_luci() {
    install_file "$PAYLOAD_ROOT/luci-app-overfog-manager/luasrc/controller/overfog-manager.lua" \
        /usr/lib/lua/luci/controller/overfog-manager.lua 0644
    install_file "$PAYLOAD_ROOT/luci-app-overfog-manager/luasrc/view/overfog-manager/overview.htm" \
        /usr/lib/lua/luci/view/overfog-manager/overview.htm 0644
}

install_watchdog() {
    install_file "$PAYLOAD_ROOT/etc/init.d/overfog-manager-watchdog" \
        /etc/init.d/overfog-manager-watchdog 0755
}

install_configuration() {
    install_file "$PAYLOAD_ROOT/config/overfog-manager" \
        /etc/config/overfog-manager 0644
}

prune_deployment_backups() {
    remaining=0
    for directory in "$BACKUP_ROOT"/*-installer-*; do
        [ -d "$directory" ] || continue
        remaining=$((remaining + 1))
    done
    [ "$remaining" -gt 3 ] || return 0

    remove_count=$((remaining - 3))
    for directory in "$BACKUP_ROOT"/*-installer-*; do
        [ -d "$directory" ] || continue
        [ "$remove_count" -gt 0 ] || break
        echo "Removing old deployment backup: $directory"
        rm -rf "$directory"
        remove_count=$((remove_count - 1))
    done
}

apply_group() {
    group="$1"
    choice="$2"
    [ "$choice" = "k" ] || [ "$choice" = "K" ] || [ "$choice" = "s" ] || [ "$choice" = "S" ] || {
        mkdir -p "$BACKUP_DIR"
        case "$group" in
            cli)
                backup_file /usr/bin/overfogctl overfogctl
                for file in /usr/bin/overfog-manager-lib/*.sh; do
                    [ -e "$file" ] || continue
                    backup_file "$file" "lib/$(basename "$file")"
                done
                install_cli
                ;;
            luci)
                backup_file /usr/lib/lua/luci/controller/overfog-manager.lua luci/controller/overfog-manager.lua
                backup_file /usr/lib/lua/luci/view/overfog-manager/overview.htm luci/view/overfog-manager/overview.htm
                install_luci
                ;;
            watchdog)
                backup_file /etc/init.d/overfog-manager-watchdog watchdog/overfog-manager-watchdog
                install_watchdog
                ;;
            configuration)
                backup_file /etc/config/overfog-manager configuration/overfog-manager
                install_configuration
                ;;
        esac
        echo "Updated group: $group"
    }
}

[ "$(id -u)" = "0" ] || die "Run installer as root"
command -v ubus >/dev/null 2>&1 || die "OpenWrt ubus is required"
for required in cp mkdir mktemp tar chmod sed sha256sum; do
    command -v "$required" >/dev/null 2>&1 || die "$required not found"
done

[ -r "$PAYLOAD_ROOT/manifest.json" ] || die "Bundle manifest is missing"
[ -r "$PAYLOAD_ROOT/checksums.sha256" ] || die "Bundle checksums are missing"
(cd "$PAYLOAD_ROOT" && sha256sum -c checksums.sha256 >/dev/null) ||
    die "Bundle checksum verification failed"

show_inventory
echo "No existing file or sing-box configuration will be overwritten silently."
echo

if [ "$CHECK_ONLY" -eq 1 ]; then
    echo "Check-only mode: no files changed."
    exit 0
fi

if singbox_runtime_compatible && [ -r "$SINGBOX_CONFIG" ] && ! singbox_config_valid; then
    die "Installed sing-box cannot validate the existing configuration; no manager files were changed"
fi

PLAN=
if ! singbox_runtime_compatible; then
    command -v apk >/dev/null 2>&1 ||
        die "sing-box is missing and this firmware has no supported apk package manager"
    PLAN="$PLAN sing-box:install"
elif [ -r "$SINGBOX_CONFIG" ] && ! singbox_service_running; then
    PLAN="$PLAN sing-box:start"
fi
for group in cli luci watchdog configuration; do
    if group_exists "$group"; then
        choice="$(read_choice "$group exists: [k]eep [u]pdate [s]kip [a]bort: ")"
    else
        choice="$(read_choice "$group is absent: [i]nstall [s]kip [a]bort: ")"
    fi
    case "$choice" in
        a|A) die "Installation aborted before applying changes" ;;
        i|I|u|U) PLAN="$PLAN $group:$choice" ;;
    esac
done

if [ -n "$PLAN" ]; then
    echo "Groups to install or update:"
    for step in $PLAN; do printf '  %s\n' "${step%:*}"; done
    printf 'Apply these changes? [y/N]: ' >&2
    IFS= read -r answer < /dev/tty || die "Interactive terminal is required"
    case "$answer" in y|Y) ;; *) die "Installation aborted before applying changes" ;; esac

    umask 077
    mkdir -p "$BACKUP_DIR"
    cat > "$BACKUP_DIR/manifest.txt" <<EOF2
installer_backup=$BACKUP_ID
created_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
EOF2
    echo "Deployment backup: $BACKUP_DIR"
    APPLIED=
    APPLY_COMPLETE=0
    trap 'if [ "$APPLY_COMPLETE" = 0 ]; then
        echo "Installation interrupted. Completed groups:${APPLIED:- none}" >&2
        echo "Group in progress: ${step%:*}. Deployment backup: $BACKUP_DIR" >&2
    fi' 0
    trap 'exit 1' 1 2 15

    for step in $PLAN; do
        if [ "${step%:*}" = "sing-box" ]; then
            case "${step#*:}" in
                install) install_singbox ;;
                start) start_singbox_service ;;
            esac
        else
            apply_group "${step%:*}" "${step#*:}"
        fi
        APPLIED="$APPLIED ${step%:*}"
    done
    APPLY_COMPLETE=1
fi

if [ "$PRUNE_BACKUPS" -eq 1 ]; then
    prune_deployment_backups
fi

echo "Installation choices completed. sing-box configuration was not changed."
