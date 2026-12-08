#!/bin/sh

set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
DIST=${DIST:-$ROOT/dist}
OUTPUT=${OUTPUT:-$DIST/overfog-manager-installer.run}
STAGE=${TMPDIR:-/tmp}/overfog-manager-installer-stage-$$
SINGBOX_APK=${SINGBOX_APK:-}
SINGBOX_APK_NAME=sing-box_1.14.6_openwrt_aarch64_cortex-a53.apk

trap 'rm -rf "$STAGE"' 0 1 2 15
rm -rf "$STAGE"
mkdir -p "$STAGE/installer" "$DIST"

cp "$ROOT/installer/install.sh" "$STAGE/installer/install.sh"
cp "$ROOT/overfogctl" "$STAGE/overfogctl"
cp -R "$ROOT/lib" "$STAGE/lib"
cp -R "$ROOT/config" "$STAGE/config"
cp -R "$ROOT/etc" "$STAGE/etc"
cp -R "$ROOT/luci-app-overfog-manager" "$STAGE/luci-app-overfog-manager"
if [ -n "$SINGBOX_APK" ]; then
    [ -r "$SINGBOX_APK" ] || {
        echo "ERROR: SINGBOX_APK is not readable: $SINGBOX_APK" >&2
        exit 1
    }
    cp "$SINGBOX_APK" "$STAGE/$SINGBOX_APK_NAME"
fi

VERSION=${VERSION:-dev}
printf '{"name":"overfog-manager","version":"%s","format":1}\n' "$VERSION" \
    > "$STAGE/manifest.json"

(
    cd "$STAGE"
    sha256sum \
        manifest.json \
        installer/install.sh \
        overfogctl \
        lib/*.sh \
        config/overfog-manager \
        etc/init.d/overfog-manager-watchdog \
        luci-app-overfog-manager/luasrc/controller/overfog-manager.lua \
        luci-app-overfog-manager/luasrc/view/overfog-manager/overview.htm \
        > checksums.sha256
)
if [ -r "$STAGE/$SINGBOX_APK_NAME" ]; then
    (
        cd "$STAGE"
        sha256sum "$SINGBOX_APK_NAME" >> checksums.sha256
    )
fi

rm -f "$OUTPUT"
cat "$ROOT/installer/launcher.sh" > "$OUTPUT"
PAYLOAD_ITEMS="installer overfogctl lib config etc luci-app-overfog-manager manifest.json checksums.sha256"
if [ -r "$STAGE/$SINGBOX_APK_NAME" ]; then
    PAYLOAD_ITEMS="$PAYLOAD_ITEMS $SINGBOX_APK_NAME"
fi
tar -czf - -C "$STAGE" $PAYLOAD_ITEMS >> "$OUTPUT"
chmod 0755 "$OUTPUT"
(
    cd "$(dirname -- "$OUTPUT")"
    sha256sum "$(basename -- "$OUTPUT")"
) > "$OUTPUT.sha256"
echo "Built $OUTPUT"
