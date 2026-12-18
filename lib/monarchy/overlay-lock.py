#!/usr/bin/env python3
"""Patch Omarchy lock QML and the system menu.

On SDDM, Super+Ctrl+U switches user. With --vts (greetd, one VT per person),
the lock instead says whose session it is and which Ctrl+Alt+F key reaches
everyone else's; nothing is switched for them.

Fails if the clone files no longer contain the expected anchors.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

KEYS_OLD = """          if (event.key === Qt.Key_Escape || (event.modifiers & Qt.ControlModifier && event.key === Qt.Key_U)) {
"""

KEYS_NEW = """          var ctrl = event.modifiers & Qt.ControlModifier
          var meta = event.modifiers & Qt.MetaModifier
          if (root.inputEnabled && ctrl && meta && event.key === Qt.Key_U) {
            root.switchUserRequested()
            event.accepted = true
            return
          }
          if (event.key === Qt.Key_Escape || (ctrl && !meta && event.key === Qt.Key_U)) {
"""

SIGNAL_OLD = "  signal wakeRequested()\n"
SIGNAL_NEW = "  signal wakeRequested()\n  signal switchUserRequested()\n"

# Qt 6.12 ships a QtQuick `Color` that shadows the shell's, so the hint names
# the shell's through a qualified import. Adding it to a file that already has
# it, or that still uses bare Color, is harmless.
COMMONS_IMPORT = "import qs.Commons as Commons\n"
COMMONS_ANCHOR = "import qs.Commons\n"

HINT_MARK = 'objectName: "fingerprintIndicator"'
HINT_END = "\n      }\n    }"

HINT_NEW = """

    Shortcut {
      enabled: root.inputEnabled
      sequences: ["Ctrl+Meta+U", "Meta+Ctrl+U"]
      onActivated: root.switchUserRequested()
    }

    Text {
      id: switchUserHint
      objectName: "switchUserHint"
      anchors.horizontalCenter: inputField.horizontalCenter
      anchors.top: inputField.bottom
      anchors.topMargin: Math.round(root.fieldHeight * 0.35)
      visible: root.inputEnabled
      text: "Super+Ctrl+U to switch user"
      color: Commons.Color.lock.placeholder
      font.family: Style.font.family
      font.pixelSize: Math.round(root.fieldFontSize * 0.55)
      horizontalAlignment: Text.AlignHCenter
    }"""

# greetd: whose session this is, and the keys to everyone else's. The entries
# are baked in at apply time, as JSON, so the lock reads no file to show them.
LEGEND_TEMPLATE = """

    Text {
      id: vtLegend
      objectName: "vtLegend"
      readonly property var entries: %s
      readonly property string who: Quickshell.env("USER") ?? ""
      anchors.horizontalCenter: inputField.horizontalCenter
      anchors.top: inputField.bottom
      anchors.topMargin: Math.round(root.fieldHeight * 0.35)
      visible: root.inputEnabled
      text: {
        var self = who
        var others = []
        for (var i = 0; i < entries.length; i++) {
          if (entries[i].user === who) self = entries[i].name
          else others.push((others.length ? "F" : "Ctrl+Alt+F") + entries[i].vt + " " + entries[i].name)
        }
        return others.length ? self + " \u00b7 Not you? " + others.join(" \u00b7 ") : self
      }
      color: Commons.Color.lock.placeholder
      font.family: Style.font.family
      font.pixelSize: Math.round(root.fieldFontSize * 0.55)
      horizontalAlignment: Text.AlignHCenter
    }"""

QUICKSHELL_IMPORT = "import Quickshell\n"
QTQUICK_ANCHOR = "import QtQuick\n"

FINISH_LEGEND = """    Qt.callLater(function() { root.unlockSettled++ })
    logEvent("unlocked")
    runWake()
  }

  function armBlankTimer("""

WAKE_OLD = "        onWakeRequested: root.runWake()\n"
WAKE_NEW = (
    "        onWakeRequested: root.runWake()\n"
    "        onSwitchUserRequested: root.runSwitchUser()\n"
)

# Anchored on the last two lines of finishUnlock up to the name of the next
# function; its opening guard, armBlankTimer's parameters and (4.6.0rc2, with
# syncSessionLocked) the lines before logEvent have all changed upstream.
FINISH_OLD = """    logEvent("unlocked")
    runWake()
  }

  function armBlankTimer("""

FINISH_NEW = """    Qt.callLater(function() { root.unlockSettled++ })
    logEvent("unlocked")
    runWake()
  }

  function runSwitchUser() {
    if (!root.lockRequested) return
    root.runWake()
    if (!switchUserProc.running) switchUserProc.running = true
  }

  function armBlankTimer("""

# Since Quickshell 0.3.2 no lockStateChanged arrives when the shell unlocks, so
# `locked` last re-evaluates on secureStateChanged, while sessionLock.locked
# still reads true, and stays true. Every later lock request is then a no-op. A
# counter the binding reads, bumped once the unlock has settled, forces it to
# look again. Remove once upstream re-evaluates `locked` on unlock.
LOCKED_OLD = "  readonly property bool locked: lockRequested || sessionLock.locked || sessionLock.secure\n"
LOCKED_NEW = (
    "  property int unlockSettled: 0\n"
    "  readonly property bool locked: unlockSettled >= 0 && (lockRequested || sessionLock.locked || sessionLock.secure)\n"
)

BLANK_PROC = """  Process {
    id: blankProcess
    command: ["bash", "-c", "omarchy-brightness-keyboard off; omarchy-brightness-display off"]
  }
"""

SWITCH_PROC = """  Process {
    id: blankProcess
    command: ["bash", "-c", "omarchy-brightness-keyboard off; omarchy-brightness-display off"]
  }

  Process {
    id: switchUserProc
    command: ["/usr/local/bin/monarchy-switch-user", "--already-locked"]
  }
"""

# switchUser() goes in just before isLocked(), the IPC function after lock().
# Anchoring on lock()'s body broke each time upstream changed it.
LOCK_IPC = """    function isLocked(): string {
"""

SWITCH_IPC = """    function switchUser(): string {
      if (!root.lockRequested) return "not-locked"
      root.runSwitchUser()
      return "ok"
    }

    function isLocked(): string {
"""

MENU_LOCK = (
    '  "system.lock": {"icon":"","label":"Lock","action":"omarchy-system-lock"},\n'
)
MENU_SWITCH = (
    MENU_LOCK
    + '  "system.switch-user": {"icon":"󰡉","label":"Switch User","action":"monarchy-switch-user"},\n'
)


def must_replace(content: str, old: str, new: str, label: str) -> str:
    if old not in content:
        raise SystemExit(f"overlay-lock: {label} missing from clone file")
    if content.count(old) != 1:
        raise SystemExit(f"overlay-lock: {label} matched {content.count(old)} times")
    return content.replace(old, new, 1)


# The fingerprint Text's body changes between releases; only its objectName
# and the close of it and the field around it are stable enough to anchor on.
def insert_hint(content: str, hint: str = HINT_NEW) -> str:
    if content.count(HINT_MARK) != 1:
        raise SystemExit(f"overlay-lock: fingerprintIndicator matched {content.count(HINT_MARK)} times")
    end = content.find(HINT_END, content.index(HINT_MARK))
    if end < 0:
        raise SystemExit("overlay-lock: end of the fingerprintIndicator block missing from clone file")
    end += len(HINT_END)
    return content[:end] + hint + content[end:]


def patch_lock_view(content: str, vts: list | None) -> str:
    if vts is None:
        content = must_replace(content, SIGNAL_OLD, SIGNAL_NEW, "signal wakeRequested")
        content = must_replace(content, KEYS_OLD, KEYS_NEW, "Keys.onPressed Ctrl+U")
        content = insert_hint(content)
    else:
        content = insert_hint(content, LEGEND_TEMPLATE % json.dumps(vts, ensure_ascii=False))
        if QUICKSHELL_IMPORT not in content:
            content = must_replace(content, QTQUICK_ANCHOR, QTQUICK_ANCHOR + QUICKSHELL_IMPORT, "import QtQuick")
    if COMMONS_IMPORT not in content:
        content = must_replace(content, COMMONS_ANCHOR, COMMONS_ANCHOR + COMMONS_IMPORT, "import qs.Commons")
    return content


def patch_service(content: str, vts: list | None) -> str:
    content = must_replace(content, LOCKED_OLD, LOCKED_NEW, "locked binding")
    if vts is not None:
        return must_replace(content, FINISH_OLD, FINISH_LEGEND, "finishUnlock")
    content = must_replace(content, FINISH_OLD, FINISH_NEW, "finishUnlock")
    content = must_replace(content, WAKE_OLD, WAKE_NEW, "onWakeRequested")
    content = must_replace(content, BLANK_PROC, SWITCH_PROC, "blankProcess")
    content = must_replace(content, LOCK_IPC, SWITCH_IPC, "IpcHandler isLocked()")
    return content


def patch_menu(content: str, vts: list | None) -> str:
    if vts is not None or '"system.switch-user"' in content:
        return content
    return must_replace(content, MENU_LOCK, MENU_SWITCH, "system.lock menu row")


def write_if_apply(path: Path, content: str, apply: bool) -> None:
    if apply:
        path.write_text(content)


def cmd_lock(lock_dir: Path, apply: bool, vts: list | None) -> None:
    view = lock_dir / "LockView.qml"
    service = lock_dir / "Service.qml"
    if not view.is_file() or not service.is_file():
        raise SystemExit(f"overlay-lock: missing LockView.qml or Service.qml in {lock_dir}")
    view_out = patch_lock_view(view.read_text(), vts)
    service_out = patch_service(service.read_text(), vts)
    write_if_apply(view, view_out, apply)
    write_if_apply(service, service_out, apply)


def cmd_menu(menu: Path, apply: bool, vts: list | None) -> None:
    if not menu.is_file():
        raise SystemExit(f"overlay-lock: missing {menu}")
    out = patch_menu(menu.read_text(), vts)
    write_if_apply(menu, out, apply)


# --vts FILE: "<vt>\t<user>\t<name>" lines, one per person with a login screen.
def read_vts(path: str | None) -> list | None:
    if path is None:
        return None
    vts = []
    for line in Path(path).read_text().splitlines():
        if not line.strip():
            continue
        vt, user, name = line.split("\t", 2)
        vts.append({"vt": int(vt), "user": user, "name": name})
    return vts


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("mode", choices=("check", "apply"))
    p.add_argument("kind", choices=("lock", "menu"))
    p.add_argument("path")
    p.add_argument("--vts")
    args = p.parse_args()
    apply = args.mode == "apply"
    path = Path(args.path)
    vts = read_vts(args.vts)
    if args.kind == "lock":
        cmd_lock(path, apply, vts)
    else:
        cmd_menu(path, apply, vts)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except SystemExit:
        raise
    except Exception as e:
        print(f"overlay-lock: {e}", file=sys.stderr)
        raise SystemExit(1)
