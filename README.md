# bogoShell

A personal Quickshell configuration for Hyprland, based on end-4's illogical-impulse. It is installed to
`~/.config/quickshell/ii` and started with `qs -c ii`.

## Workarounds to revert

### ScriptModel rows getting another entry's data (Quickshell 0.3.2)

**Revert with Quickshell 0.3.3**, the first release after 0.3.2, which includes the upstream fix
([`d7ee6d12`](https://github.com/quickshell-mirror/quickshell/commit/d7ee6d125c), "core/scriptmodel:
emit row updates for rows changed by only identity", 17 October 2026).

**The bug:** when a `ScriptModel` gets new values, a row that matches an old one only by `objectProp`
or by its fields (not as the same object) is overwritten in place, and so is every following row
until one is the same object. If rows are not all the same object, this overwrites all rows after the
changed one and removes the surplus from the end. Delegates keep their type and state but get another
entry's data. With a `DelegateChooser`, a row then shows a different entry than the one it was made for.

Entries get new objects when the list is rebuilt (a re-read config or command output), and on every
read of a `list<var>` property, which converts its entries again.

**The workaround:** `modules/common/functions/stable_entries.js` (`StableEntries.reuse`) keeps
returning the same object for an entry whose content has not changed, so the model matches rows by
identity. It is used in:

- `modules/ii/sidebarRight/quickToggles/AndroidQuickPanel.qml`: the toggle rows (`toggleRows`,
  `extendedToggleRows`, `unusedToggleRows` and their caches). Without it, removing or moving a toggle
  in edit mode could leave buttons showing the wrong toggle.
- `modules/ii/sidebarRight/wifiNetworks/NetworkDialog.qml`: `vpnList` and `vpnCache`. Without it, a
  VPN profile added or removed while the panel is open could leave a login form's text in another row.

**To revert:** in both files, build the lists from the entries directly again (`toggleRowsForList`
without the cache, `vpnList: Network.vpnConnections`), remove the cache properties and the
`stable_entries.js` imports, then delete `stable_entries.js`, `tests/stable-entries.qml` and
`tests/test_stable_entries.py`.

**To check whether it is still needed:** run `python3 tests/test_stable_entries.py`. Its last line
says whether rows still get mixed without the workaround.

`OverlayContext.availableWidgets` in `modules/ii/overlay/OverlayContext.qml` is a plain `var` instead
of `list<var>` for the same reason. Keep it: its entries never change, so it is correct with any version.
