# Overfog Manager — Architecture and Constraints

## Purpose

`overfog-manager` manages VLESS+REALITY Overfog profiles for the verified
sing-box TUN setup on the GL-MT3000. The manager must preserve the working
router configuration and must never activate an unvalidated profile.

## Runtime architecture

The runtime is POSIX shell with the dependencies already present on the
router: `sh`, `jq`, `sing-box`, `curl`, `pgrep`, `ip`, `uci`, and the
OpenWrt service tools.
Python is not a router dependency.

```text
overfogctl                  CLI entry point and command dispatch
└── lib/
    ├── paths.sh             production paths and test overrides
    ├── profiles.sh          profile discovery and validation
    ├── config.sh            candidate configuration generation
    ├── checks.sh            syntax and runtime checks
    ├── service.sh            restart and basic runtime wait
    ├── import.sh             HAPP/Xray to normalized profile conversion
    ├── transaction.sh       backup, atomic install, restore
    ├── lock.sh              shared mutation lock
    └── watchdog.sh          profile failover and backup retention
```

The service restart operation is centralized in `lib/service.sh`. The
confirmed router command is `/etc/init.d/sing-box restart`.

LuCI invokes `overfogctl`, which uses the shared functions in `lib/`. Keep
profile validation and switching in the CLI.

## State and files

Production defaults remain:

- `/etc/sing-box/config.json` — active sing-box configuration;
- `/etc/sing-box/profiles/` — profile files, directory mode `700`;
- `/etc/sing-box/backups/` — known-good backups, directory mode `700`;
- `/etc/sing-box/active-profile` — active profile name.

Watchdog state is kept in `/var/run/overfog-manager/`. Automatic recovery
snapshots are stored in `/etc/sing-box/backups/automatic/`, separate from
manual and historical transaction backups.

For local tests only, `OVERFOG_CONFIG`, `OVERFOG_PROFILE_DIR`,
`OVERFOG_BACKUP_DIR`, and `OVERFOG_ACTIVE_FILE` may override these paths.

Profiles contain a name, country, and complete normalized `overfog` outbound.
Grouped profiles also contain a `members` array. The router stores these files
with mode `600`. Diagnostics expose only summaries.
An inactive profile can be deleted through `profile-delete`. If a rollback
snapshot records that profile as active, deletion requires the explicit
`--purge-backups` option so rollback is never silently degraded. LuCI's Delete
action requires browser confirmation and uses that explicit option.

`import FILE [--country COUNTRY]` derives the profile name from the source
HAPP/Xray `remarks` field. Leading/trailing whitespace is removed, whitespace
becomes `_`, Cyrillic letters are transliterated to Latin, and decorative
characters are removed. Import is non-activating and refuses to overwrite an
existing profile. For example, `Германия №2` becomes `Germaniya_2`.

`doctor --json` supplies the read-only diagnostics shown in LuCI.

LuCI renders a compact status summary and profile table from
`doctor --json` and `list --json`. Test, import, switch, rollback, and watchdog
order actions are delegated to the shared CLI through the authenticated
controller path. Destructive actions use explicit confirmation dialogs and
POST forms carry the LuCI session token. Raw diagnostics remain available only
inside an expandable details section.
Every state-changing LuCI form uses a POST/redirect/GET response flow, so a
browser refresh cannot repeat a switch, import, delete, rollback, or watchdog
configuration request.
While a LuCI POST is in flight, a full-page progress overlay prevents any
interaction without disabling submitted form fields before the browser sends
them. The same shared server-side operation lock serializes all profile,
switch, rollback, and watchdog mutations across browser tabs and CLI calls.

## Transaction rules

`switch` must follow this order:

1. validate the profile and candidate structure;
2. generate a temporary full config replacing `overfog` and its managed members;
3. run `sing-box check` against the temporary configuration;
4. create an explicit backup of the current known-good state;
5. atomically install the candidate;
6. restart sing-box and run process, interface, and connectivity checks;
7. update `active-profile` only after all checks succeed;
8. on post-install failure or a handled termination signal, restore the backup,
   restart, and verify the restored process and TUN interface. Manual rollback
   validates its target and uses the same recovery path if activation fails.

`test` is non-destructive and must never restart sing-box or update active
state.

Historical `fatal/error` matches from `logread` are reported by `doctor` as a
warning but do not block runtime validation. Process, `tun0`, config, and
connectivity checks remain enforced for switching.

## Automatic failover watchdog

The optional watchdog runs as a separate OpenWrt `procd` service and invokes
the shared `overfogctl` transaction logic. It observes health, selects profile
candidates, and manages cooldown state. The watchdog is disabled by default.

The health check requires a successful HTTPS request to example.com and a
single valid IPv4 response from api.ipify.org. HTTP errors and timeouts fail
the probes. Each probe has an overall timeout, and the same IPv4 validator
is used by CLI diagnostics and the activation path. The watchdog uses three
consecutive failed checks by default to mark the active profile failed. A candidate
must pass the complete post-switch checks before becoming active. Failed
candidates enter a cooldown and must not be retried continuously.

The watchdog remains on the current working profile until a failure or manual
switch. It does not automatically fail back to a higher-priority profile after
that profile recovers. The distributed configuration contains an empty
fallback list and no provider-specific profile names. A newly created or
imported profile is appended automatically to the end of the user's list.
The order can be changed explicitly from LuCI. With one profile, health checks
continue to run, but there is no fallback candidate and no switch is attempted.
An empty list is valid and means that automatic failover has no candidates.
Watchdog enablement, interval, failure threshold, and cooldown are also
editable from the LuCI failover section and are persisted through `overfogctl`.

The current order is user state, not application defaults. Existing order is
preserved during manager updates unless the user explicitly changes it.

The order-management implementation was router-validated on 2026-09-26. It
migrates an existing single UCI option to a UCI list on the first order update,
supports move/remove/re-add operations, and appends a newly created profile.
These operations do not modify sing-box configuration or activate profiles.

Profile mutations and automatic backup pruning acquire the shared operation
lock. Watchdog failover invokes the same backup, atomic replacement, restart,
and runtime checks as manual `switch`.

### Automatic backup retention

Each attempted switch saves the previous config and active marker for recovery.
The watchdog prunes at the start of enabled cycles and after failover attempts,
including failed attempts. Pruning retains the newest automatic snapshot under
the shared operation lock. Manual and historical backups have separate retention.

## Documentation maintenance rule

Every significant implementation, deployment, router verification, or design
decision must update the relevant architecture and handoff artifacts in the
same change. At minimum, update `ARCHITECTURE.md` for design or constraint
changes, `DEVELOPMENT_PLAN.md` for task status, and `PROJECT_STATE.md` for
current behavior, verification, and continuation instructions. Deployment or
router changes also update `DEPLOYMENT_LOG.md`. These files are part of the
handoff contract for future sessions and must remain current.

## Router-side installer

Deployment is performed on the router itself. The primary distribution artifact
is a self-extracting `overfog-manager-installer.run` bundle downloaded from a
GitHub Release. The same file can be copied to the router and executed without
network access when GitHub is unavailable. Online and offline installation use
the same installer code and payload.

The installer must perform inventory and display a change plan before any
write. It must never silently overwrite an existing file or sing-box
configuration. Existing manager files are handled in four independent groups:

1. `CLI` — `/usr/bin/overfogctl` and shared manager libraries;
2. `LuCI` — controller and view files;
3. `watchdog` — watchdog init script and watchdog library/config integration;
4. `configuration` — manager UCI configuration and related manager state.

The installer collects every group choice before applying changes. It shows
which groups will change and asks for confirmation. The backup-and-update
choice creates a deployment backup and prints its path before replacing
manager files. The installer never replaces `/etc/sing-box/config.json`, profile files, or `active-profile` as a
side effect of installing the manager. If the required runtime is absent,
the installer includes its package installation in the confirmed change plan.

When the manager generates a candidate from a sing-box configuration without
an explicit logging level, it sets `log.level` to `info`. Existing explicit
logging levels are preserved. Debug logging is therefore not enabled by
default for newly generated configurations.

Before applying manager files, the installer checks for the `sing-box`
executable, its init service, and a supported runtime version. If the runtime
is missing or older than 1.14.6 on an APK-based OpenWrt firmware, it refreshes
the firmware's package indexes if needed and installs a compatible package.
The firmware package is used only if its version is at least 1.14.6.
Older firmware packages are rejected because they may parse grouped profiles
but fail to establish REALITY connections. The release bundle includes the
official sing-box 1.14.6 OpenWrt APK for `aarch64_cortex-a53`, verified by its
published SHA-256 during release CI and again as part of the bundle, as a
fallback for the verified router architecture. The installer permits this
upstream APK only after the pinned checksum has been checked; other
architectures require a compatible package in their configured firmware
repository. After installation, the installer checks the runtime version and
validates any existing `/etc/sing-box/config.json` with that binary. This
check covers the whole configuration, including `urltest` groups and their
managed members. When a config exists, it also enables and starts sing-box,
then verifies the process and `tun0`. If no compatible package is available,
the binary rejects the existing configuration, or the service does not start,
manager files are left unchanged. The installer never replaces the sing-box
configuration.

Deployment backups are separate from sing-box recovery backups. The explicit
`--prune-backups` option keeps the newest three installer backups. Regular
installation leaves existing backups in place.

Release distribution uses GitHub Actions. A version tag (`v*`) triggers tests,
POSIX shell syntax checks, self-extracting bundle creation, SHA-256 generation,
and publication of the `.run` installer plus its checksum file. Tags with a
version suffix such as `-rc.2` publish as prereleases. The release
bundle is self-contained so offline installation uses exactly the same payload
and installer code as online installation.

## Security and safety constraints

- Never print or commit UUIDs, Reality public/private-related credentials,
  short IDs, or other provider secrets.
- Use sanitized fixtures. Keep real provider exports outside Git and remove any private temporary copies after testing.
- Do not redesign the verified TUN, routing, firewall, or rule-set cache.
- Do not reintroduce Podkop.
- Prefer atomic replacement and explicit, recoverable backups.
- Do not change `active-profile` before a successful switch.
- Do not execute router-changing operations during local development unless
  explicitly requested.
- Any destructive or irreversible operation requires a known rollback path.

## Native server selection

A multi-exit HAPP/Xray import stages and validates one grouped profile under
the shared lock. The profile stores a `urltest` outbound tagged `overfog` and a
`members` array of distinct VLESS+REALITY TCP outbounds. Tags starting with
`overfog-urltest-` are reserved for these members. A single supported exit uses
the legacy profile format. Hysteria 2 and VLESS/XHTTP are outside the current
importer.

Candidate generation removes the old group's managed members, retains
unrelated outbounds, rejects member tag collisions, and adds the new group
and members. Doctor compares the group's definition and full membership
against the profile. The stable `overfog` tag allows existing routes to
target it.

The imported group uses `https://example.com/` as its probe URL, a one-minute
interval, and a 50 ms tolerance. Native selection affects new client
connections; existing client connections are not interrupted by the group.
The optional watchdog handles failures at the whole-profile level.
