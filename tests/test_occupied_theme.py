#!/usr/bin/env python3
"""Headless test for dynamic occupied-workspace theme neutralization and palette overrides.

Run: python3 tests/test_occupied_theme.py
Requires Quickshell and Qt's offscreen platform plugin.
"""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]

STUB_HYPRLAND_DATA = """pragma Singleton
import QtQuick
import Quickshell

Singleton {
    property var windowList: []
    property var activeWorkspace: ({ id: 1 })
    property var monitors: ([{ name: "eDP-1", specialWorkspace: { id: 0 } }])
}
"""

STUB_DIRECTORIES = """pragma Singleton
import Quickshell

Singleton {
    property string shellConfigPath: ""
    property string generatedMaterialThemePath: ""
    property string wallpaperSwitchScriptPath: ""
    property string videos: ""
}
"""


def main():
    with tempfile.TemporaryDirectory(prefix="occupied-theme-qml-") as temporary:
        work = Path(temporary)
        (work / "modules/common/functions").mkdir(parents=True)
        (work / "services").mkdir(parents=True)
        shutil.copy(ROOT / "modules/common/Appearance.qml", work / "modules/common/Appearance.qml")
        shutil.copy(ROOT / "modules/common/Config.qml", work / "modules/common/Config.qml")
        shutil.copy(ROOT / "modules/common/functions/ColorUtils.qml", work / "modules/common/functions/ColorUtils.qml")
        shutil.copy(ROOT / "services/MaterialThemeLoader.qml", work / "services/MaterialThemeLoader.qml")
        (work / "modules/common/Directories.qml").write_text(STUB_DIRECTORIES)
        (work / "services/HyprlandData.qml").write_text(STUB_HYPRLAND_DATA)
        shutil.copy(Path(__file__).with_name("occupied-theme.qml"), work / "shell.qml")
        palette_file = work / "occupied-palette.json"
        palette_file.write_text('{"background":"#040407","surface_container_low":"#0b0b12","primary":"#b7bdf8","secondary":"#f5a97f"}\n')
        (work / "runtime").mkdir(mode=0o700)
        environment = {
            **os.environ,
            "QT_QPA_PLATFORM": "offscreen",
            "XDG_RUNTIME_DIR": str(work / "runtime"),
            "TEST_PALETTE_PATH": str(palette_file),
        }
        for key, name in (("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                          ("XDG_STATE_HOME", "state"), ("XDG_DATA_HOME", "data")):
            (work / name).mkdir()
            environment[key] = str(work / name)
        environment.pop("WAYLAND_DISPLAY", None)
        environment.pop("HYPRLAND_INSTANCE_SIGNATURE", None)
        result = subprocess.run(
            [shutil.which("qs"), "-p", str(work), "--no-color"],
            env=environment, capture_output=True, text=True, timeout=20,
        )
        output = result.stdout + result.stderr
        assert result.returncode == 0 and "PASS:" in output and "FAIL:" not in output, output
        print("PASS: occupied theme background neutralization, workspace tracking, and custom palette override")


if __name__ == "__main__":
    main()
