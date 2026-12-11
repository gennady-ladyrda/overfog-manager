# overfog-manager

CLI and LuCI manager for sing-box VLESS+REALITY profiles on OpenWrt. The
verified target is the GL.iNet Beryl AX (GL-MT3000) running OpenWrt 25.12.6
and sing-box 1.14.6. For the latest stable release and installation
instructions, see [RELEASE.md](RELEASE.md).

## Commands

- `status`
- `list [--json]`
- `profile-create NAME [COUNTRY]`
- `profile-delete PROFILE [--purge-backups]` (never deletes the active profile)
- `test PROFILE`
- `switch PROFILE` (router only)
- `rollback` (router only)
- `doctor [--json]` (read-only)
- `import FILE [--country COUNTRY]` (adds one profile without activating it)
- `watchdog config`, `watchdog configure`, `watchdog state`, `watchdog profiles`,
  `watchdog profile-add`, `watchdog profile-remove`, `watchdog profile-move`,
  `watchdog once`, and `watchdog monitor`
  (the monitor is disabled by default)

The CLI defaults to production paths. Integration tests use
`OVERFOG_CONFIG`, `OVERFOG_PROFILE_DIR`, `OVERFOG_BACKUP_DIR`,
`OVERFOG_ACTIVE_FILE`, and an isolated `OVERFOG_OPERATION_LOCK_DIR`.
Path overrides do not disable real service commands. The tests supply their
own isolated environment. Optional direct-route probes use
`OVERFOG_DIRECT_PROBE_RU` and `OVERFOG_DIRECT_PROBE_BY`.

The release installer is the canonical deployment path because it inventories
existing files, asks per-group before updating, and creates recoverable
deployment backups. The older `scripts/install.sh`, `scripts/deploy.sh`, and
`scripts/install-luci.sh` helpers remain for development use. The install
helpers preserve existing files by default and require
`OVERFOG_ALLOW_OVERWRITE=1` for an explicit replacement; `deploy.sh` creates a
remote backup before its deliberate replacement.

## Local checks

```text
python3 -m unittest discover -s tests -v
make test-shell
git diff --check
```

The shell CLI itself requires the router's existing `jq`, `sing-box`, `pgrep`,
and `ip` dependencies when run against the router. The release installer
checks the sing-box executable, init service, and version, and installs a
compatible package on APK-based OpenWrt when sing-box is missing or too old.
It validates the existing configuration and, when one exists, starts the
service before installing or updating manager files. It requires sing-box
1.14.6 or newer. Older builds can parse grouped profiles but fail with some
REALITY endpoints. For firmware feeds
that only provide an older version, the release includes the official 1.14.6
OpenWrt APK for `aarch64_cortex-a53`, verified against the upstream SHA-256.

## Import, automatic selection, and failover

Rollback is available as a separate command and is also used automatically by
`switch`. HAPP/Xray import derives one profile name from `remarks` and supports
VLESS+REALITY over TCP. With multiple distinct exits, it creates a sing-box
`urltest` group. Once activated, sing-box checks the exits every minute and
selects one by measured latency. The group leaves existing client connections
on their current exit when the selection changes. A single exit retains the
original profile format. Import leaves existing profiles and the active profile
untouched. The importer accepts both the Xray
`password` field and its older name, `publicKey`, for the REALITY client key.
Some newer REALITY servers require a sing-box build that retains the hybrid
X25519MLKEM768 key share. Version 1.14.6 was verified with such profiles on Beryl AX. Mixed exports
currently contribute only their supported VLESS+REALITY TCP exits.

The disabled-by-default watchdog handles failover between whole profiles. The
distributed fallback list is empty and contains no provider-specific names.
Newly created or imported profiles are appended automatically. With one
profile, the watchdog still checks health but cannot switch; with an empty
fallback list it reports that no candidates are configured. The order is
managed explicitly from LuCI and is preserved during manager updates.
