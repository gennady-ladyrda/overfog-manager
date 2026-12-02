# luci-app-overfog-manager

LuCI integration for `overfog-manager`.

The page executes the shared `overfogctl` commands. It provides a compact
status summary, profile table with per-profile test/switch actions, HAPP/Xray
file or paste import, protected deletion, watchdog order and settings,
diagnostics, and rollback. Multi-exit imports appear as one automatic profile
with an exit count. Runtime selection within the group happens inside sing-box.

The status panel puts connectivity, active profile, and exit IP first. On
narrow screens the profile list uses cards with grouped actions. On wider
screens it uses compact rows. Delete is under **More** on inactive profiles.
The stylesheet is scoped to the manager page and uses the active LuCI theme's
text color.

The package expects the CLI and its shared libraries to be installed at:

- `/usr/bin/overfogctl`
- `/usr/bin/overfog-manager-lib/`

The LuCI controller is legacy-Lua compatible with the installed
`luci-compat`; the backend command remains the shared shell CLI.

## Router installation layout

Use the [release installer](../RELEASE.md) for deployment. For development,
`scripts/install-luci.sh` installs the controller and template without
restarting services.

```text
luasrc/controller/overfog-manager.lua
    -> /usr/lib/lua/luci/controller/overfog-manager.lua
luasrc/view/overfog-manager/overview.htm
    -> /usr/lib/lua/luci/view/overfog-manager/overview.htm
```

Find the page in **Services → Overfog Manager** in authenticated LuCI.
Mutations require a session token and use POST/redirect/GET. See
[PROJECT_STATE.md](../PROJECT_STATE.md) for the latest browser verification.
