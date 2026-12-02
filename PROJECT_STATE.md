# Overfog Manager — Current state

## Release and live router

- The latest published candidate is
  [v0.1.12-rc.2](https://github.com/gennady-ladyrda/overfog-manager/releases/tag/v0.1.12-rc.2),
  tagged at `864db0c` from `feat/native-urltest-profile`. GitHub Actions
  completed successfully. The published installer and its SHA-256 were
  downloaded and verified.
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
  from an authenticated LuCI session with the native group implementation.
- Repository unit tests and the POSIX CLI integration suite passed.

## Next verification

- Import a new grouped export using the authorized LuCI file and paste forms.
- Run the published rc.2 installer on another supported OpenWrt installation.
  Record versions, installer inventory, group import, connectivity, switch,
  and rollback results.
- Track broader compatibility in [DEVELOPMENT_PLAN.md](DEVELOPMENT_PLAN.md).
  See [DEPLOYMENT_LOG.md](DEPLOYMENT_LOG.md) for older milestones and evidence.
