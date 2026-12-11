# Overfog Manager — Current state

## 2026-12-12 current router check

The Beryl AX has stable Overfog Manager `v0.2.2`, OpenWrt 25.12.6, and
sing-box 1.14.6. The manager reports sing-box running and `tun0` up. Sing-box
logging is set to `info`, and candidate configs default an unspecified
`log.level` to `info`.

The owner installed `amneziawg-tools`, `kmod-amneziawg`, `kmod-wireguard`, and
`wireguard-tools`. The AmneziaWG command is present, but `luci-proto-amneziawg`
is not installed, no AmneziaWG network interface is configured, and the
configured APK index did not return that LuCI package. No AmneziaWG routing or
firewall changes were made. Preserve the existing sing-box TUN and routing
until a separate AmneziaWG routing plan is agreed.

All installer backup directories were removed at the owner's request. The
current recovery snapshots are `/etc/sing-box/backups/20261209-pre-v022rc1-install`
and `/etc/sing-box/backups/20261209-log-level`; the former's
`MANIFEST.sha256` passed verification on 2026-12-12. The installer-backup
directory contains no installer backups; it retains a LuCI template recovery
directory. The previous sing-box package archive remains under
`/etc/sing-box/backups/sing-box-upgrade.OjgCpg`.

## 2026-12-09 router recovery and installer update

After the firmware update, the Beryl AX was on OpenWrt 25.12.6 with the
manager installed but sing-box absent. The sing-box config, active marker, and
two profile files remained on disk. Firmware `apk` offered sing-box 1.12.22;
that version parsed the grouped config but Doctor reported failed connectivity
and no valid exit IPv4. It was stopped before the compatible runtime was
installed.

The installer now requires sing-box 1.14.6 or newer. The release includes the
official 1.14.6 OpenWrt APK for `aarch64_cortex-a53`, verified by its pinned
upstream SHA-256. It rejects older firmware packages, checks the installed
version and full grouped config, and enables/starts the service when a config
exists. `v0.2.2-rc.4` was installed on Beryl AX. Doctor passed config,
process, tun0, connectivity, profile drift, firewall, and exit IPv4 checks.
The live config, active marker, and manager UCI settings matched their
pre-install hashes. The protected recovery snapshot is
`/etc/sing-box/backups/20261209-pre-v022rc1-install`.

Stable `v0.2.2` was then published and control-installed on Beryl AX. Its
installer updated CLI, LuCI, and watchdog while keeping manager UCI settings.
Final Doctor passed all runtime, connectivity, profile, and firewall checks.

## Release and live router

- The initial stable release was
  [v0.1.12](https://github.com/gennady-ladyrda/overfog-manager/releases/tag/v0.1.12)
  from `main`. Its implementation was verified as rc.2 on the Beryl AX.
  The earlier rc.2 tag, `864db0c`, remains available for comparison.
- On 2026-12-03, the Beryl AX ran OpenWrt 25.12.5 and sing-box 1.14.6. A
  read-only check confirmed `Avtovybor` active, its group and members matching
  the live configuration, and successful connectivity with a valid exit IPv4.
  The profile-level watchdog was disabled. Native `urltest` selection runs
  inside sing-box independently.
- The published rc.2 installer was installed on the Beryl AX. CLI, LuCI, and
  watchdog were updated while the existing manager settings were kept.
  Checksums verified that the sing-box config, active profile marker, and
  manager UCI settings were unchanged. Doctor confirmed working connectivity
  after installation. The deployment backup is recorded in the log.
- On 2026-12-03, the owner requested removal of all manager and sing-box
  configuration backups. Only the previous sing-box package archive
  (`rollback.apk`) remains in the backup directory. A future configuration
  change needs a fresh recovery snapshot. The live configuration and all
  profiles were preserved.

## Current behavior

- CLI and LuCI share the same import, validation, switching, rollback,
  deletion, and diagnostics logic. `test` is a configuration check.
  `switch` requires runtime and connectivity checks before activation.
- Each HAPP/Xray import creates one profile named from `remarks`. One
  distinct VLESS+REALITY TCP exit uses the legacy format. Multiple exits use
  a single `urltest` group with one managed member per distinct exit. Existing
  single-exit profiles remain usable. Hysteria 2 and VLESS/XHTTP are outside
  the current importer.
- The native group periodically probes through each exit and selects one by
  latency. The watchdog optionally switches between profiles using a
  user-managed order and cooldown. Its automatic backups use separate
  retention from manual recovery snapshots.
- `doctor --json` covers configuration, process, TUN, firewall, cache,
  active-profile drift, reachability, and exit IPv4 format. The exit IP is
  observed rather than checked against a fixed provider address.

## Verified scenarios

- Live import and activation of one group with 23 VLESS+REALITY exits.
- Live CLI switch from the group to a single profile and rollback to the
  byte-identical group configuration.
- Native failover in an isolated sing-box instance with two SOCKS relays.
  Stopping the selected relay caused the other to serve HTTP 200.
- Automatic restoration after an emulated post-install connectivity failure,
  and active-profile deletion protection, in isolated router paths.
- Deployed Lua controller and template parsed. The owner confirmed switching
  from an authenticated LuCI session with the native group implementation,
  and file upload through LuCI after installing the published rc.2 bundle.
  The uploaded test profile contained 23 exits and was removed after verification.
- Repository unit tests and the POSIX CLI integration suite passed.

## Next verification

- Verify grouped import by pasting JSON in an authorized LuCI session.
- Run the published stable installer on another OpenWrt installation.
  Record versions, installer inventory, group import, connectivity, switch,
  and rollback results.
- Track broader compatibility in [DEVELOPMENT_PLAN.md](DEVELOPMENT_PLAN.md).
  See [DEPLOYMENT_LOG.md](DEPLOYMENT_LOG.md) for older milestones and evidence.

## Responsive LuCI release

`v0.2.0` is the minor release from `feat/luci-responsive-ui`. The router Lua
parser rendered the template with synthetic data. Firefox checked 320, 390,
and 1024 px layouts with the Beryl AX theme stylesheet, including long names,
disclosures, and the submit guard. The LuCI group from rc.1 and the follow-up
status rendering were deployed on Beryl AX. The owner confirmed that Test
shows Last Operation on the phone and approved the updated layout. Doctor
confirmed that `Avtovybor` remains healthy.

## Recovery release candidate

`v0.2.1-rc.1` from `fix/reliable-recovery` tightens the runtime checks and
restores the previous state after a failed rollback or an interrupted
activation. LuCI stages imports privately and shows safe error categories.
The installer collects all choices before writing any group.

Local tests covered rejected candidates, failed and interrupted switching,
rollback recovery, invalid IPv4, and HTTP failure and timeout status. Beryl AX
validated the staged CLI against the running connection, the Lua controller
with synthetic upload and paste, and the installer in check-only and Abort
modes. The published bundle was then installed on Beryl AX. CLI and LuCI
were updated, and watchdog service files and settings were kept. The
configuration and active marker matched their checksums. Doctor confirmed
connectivity on Avtovybor. Authenticated browser operations on the installed
candidate remain unverified.
