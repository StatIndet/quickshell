"""Convert structured shortcut actions to Hyprland Lua dispatchers."""

import ctypes
import hashlib
import json
import os
import shlex
import uuid
from pathlib import Path

from hypr_outputs import ctl

# Stable first-setup defaults. Existing fragments, including empty ones, are preserved.
DEFAULT_BINDINGS = (
    ("Mod+Space", "spotlight", "toggle"),
    ("Mod+Slash", "shortcut-map", "toggle"),
    ("Mod+BackSpace", "power-menu", "toggle"),
    ("Mod+Shift+Space", "spotlight", "web"),
    ("Mod+Alt+V", "spotlight", "openMode", "clipboard"),
    ("Mod+Alt+W", "spotlight", "openMode", "wallpapers"),
    ("Mod+N", "sidebar", "toggle", "dashboard"),
    ("Mod+A", "sidebar", "toggle", "quicksettings"),
    ("Mod+Ctrl+Comma", "control-center", "toggle", "general"),
    ("Mod+Shift+W", "keystone", "hub"),
    ("Mod+Shift+T", "keystone", "tools"),
    ("Alt+Shift+L", "lock", "open"),
)


_xkb = ctypes.CDLL("libxkbcommon.so.0")
_xkb.xkb_keysym_from_name.argtypes = [ctypes.c_char_p, ctypes.c_int]
_xkb.xkb_keysym_from_name.restype = ctypes.c_uint32
_xkb.xkb_keysym_to_lower.argtypes = [ctypes.c_uint32]
_xkb.xkb_keysym_to_lower.restype = ctypes.c_uint32


def key_identity(key, mod="Super"):
    parts = key.split("+")
    aliases = {
        "control": "Ctrl",
        "ctrl": "Ctrl",
        "win": "Super",
        "super": "Super",
        "shift": "Shift",
        "alt": "Alt",
        "mod5": "ISO_Level3_Shift",
        "iso_level3_shift": "ISO_Level3_Shift",
        "iso_level5_shift": "ISO_Level5_Shift",
        "mod": mod,
    }
    modifiers = set()
    for part in parts[:-1]:
        if part.lower() not in aliases:
            raise ValueError("Invalid key modifier: " + part)
        modifiers.add(aliases[part.lower()])
    # Hyprland includes the modifier key's own mask in the runtime binding.
    # Super_L and Super+Super_L identify the same standalone key.
    if parts[-1].lower() in ("super_l", "super_r"):
        modifiers.discard("Super")
    mouse = {
        name.lower(): name
        for name in (
            "MouseLeft",
            "MouseMiddle",
            "MouseRight",
            "MouseBack",
            "MouseForward",
        )
    }
    if parts[-1].lower() in mouse:
        return "+".join(sorted(modifiers)) + ":" + mouse[parts[-1].lower()]
    sym = _xkb.xkb_keysym_from_name(parts[-1].encode(), 1)
    if parts[-1].lower() == "xf86screensaver":
        sym = _xkb.xkb_keysym_from_name(
            parts[-1].encode(), 0
        ) or _xkb.xkb_keysym_from_name(b"XF86ScreenSaver", 0)
    if not sym:
        raise ValueError("Unknown XKB key name: " + parts[-1])
    return "+".join(sorted(modifiers)) + ":" + str(_xkb.xkb_keysym_to_lower(sym))


CATALOG = json.loads(Path(__file__).with_name("hypr-actions.json").read_text())
DISPATCHERS = {a["expression"] for a in CATALOG if a["category"] == "hyprland"}


START_ACTION = next(
    a["expression"] for a in CATALOG if a["id"] == "clavis:start-menu:toggle"
)
SUPER_KEYS = ("Super_L", "Super_R")


def start_binding(key):
    return dict(
        id=str(uuid.uuid4()),
        key=key,
        action=START_ACTION,
        props={"repeat": False, "release": True},
    )


def is_start_binding(row):
    return (
        row["action"] == START_ACTION
        and row["key"] in SUPER_KEYS
        and row["props"].get("release", False)
    )


def key_spec(key):
    key_identity(key)
    parts = key.split("+")
    aliases = {"mod": "SUPER", "win": "SUPER", "control": "CTRL"}
    buttons = {
        "mouseleft": 272,
        "mouseright": 273,
        "mousemiddle": 274,
        "mouseback": 275,
        "mouseforward": 276,
    }
    button = buttons.get(parts[-1].lower())
    key = f"mouse:{button}" if button else parts[-1]
    return " + ".join([aliases.get(x.lower(), x.upper()) for x in parts[:-1]] + [key])


def dispatcher(action):
    if action in DISPATCHERS:
        return action
    args = shlex.split(action.removesuffix(";"))
    if len(args) < 2 or args[0] not in ("spawn", "spawn-sh"):
        raise ValueError("Expected a catalog action or spawn command")
    if args[0] == "spawn-sh" and len(args) != 2:
        raise ValueError("Expected one shell command")
    command = shlex.join(args[1:]) if args[0] == "spawn" else args[1]
    return "hl.dsp.exec_cmd(" + json.dumps(command, ensure_ascii=False) + ")"


def render(rows):
    lines = []
    for row in rows:
        spec = json.dumps(key_spec(row["key"]))
        props = row["props"]
        action = dispatcher(row["action"])
        options = {
            "repeating": props.get("repeat", True),
            "locked": props.get("allow-when-locked", False),
            "dont_inhibit": not props.get("allow-inhibiting", True),
            "description": props.get("hotkey-overlay-title") or "",
        }
        if props.get("release"):
            options["release"] = True
        opts = ", ".join(
            k + " = " + json.dumps(v, ensure_ascii=False) for k, v in options.items()
        )
        if row.get("override"):
            lines.append(f"hl.unbind({spec})")
        delay = int(props.get("cooldown-ms", 0))
        if delay > 0:
            lines.append("do local timer")
            action = f'function() if timer then return end timer = hl.timer(function() timer = nil end, {{timeout={delay},type="oneshot"}}) hl.dispatch({action}) end'
        lines.append(f"hl.bind({spec}, {action}, {{{opts}}})")
        if delay > 0:
            lines.append("end")
    return lines


def defaults():
    return [
        dict(
            id=str(uuid.uuid4()),
            key=key,
            action="spawn "
            + " ".join(
                json.dumps(v) for v in ["qs", "-c", "clavis", "ipc", "call", *cmd]
            ),
            props={"repeat": False},
        )
        for key, *cmd in DEFAULT_BINDINGS
    ] + [start_binding(key) for key in SUPER_KEYS]


def runtime(rows):
    if not os.getenv("HYPRLAND_INSTANCE_SIGNATURE"):
        return []
    managed = [key_identity(r["key"]) for r in rows]
    result = []
    for item in json.loads(ctl("-j", "binds")):
        if item.get("submap") or not item.get("key") or item.get("mouse"):
            continue
        mods = [
            m
            for bit, m in ((64, "Super"), (4, "Ctrl"), (1, "Shift"), (8, "Alt"))
            if item["modmask"] & bit
        ]
        if item["key"] in SUPER_KEYS and "Super" in mods:
            mods.remove("Super")
        key = "+".join(mods + [item["key"]])
        try:
            ident = key_identity(key)
        except ValueError:
            continue
        if ident in managed:
            managed.remove(ident)
            continue
        # Lua dispatchers expose an opaque index as "arg". Never turn it or
        # a user-provided description into a command. Require a new action.
        cmd = item.get("arg", "") if item.get("dispatcher") == "exec" else ""
        action = (
            "spawn-sh " + json.dumps(cmd, ensure_ascii=False)
            if cmd
            else item.get("dispatcher") or key
        )
        fingerprint = hashlib.sha256(
            json.dumps(item, sort_keys=True).encode()
        ).hexdigest()
        result.append(
            dict(
                id="external:" + fingerprint,
                key=key,
                action=action,
                managed=False,
                editable=not any(
                    item.get(flag)
                    for flag in ("release", "longPress", "non_consuming", "catch_all")
                ),
                parameters=not bool(cmd),
                source="Hyprland",
                props={
                    "hotkey-overlay-title": item.get("description", ""),
                    "allow-when-locked": item.get("locked", False),
                    "repeat": item.get("repeat", False),
                },
            )
        )
    return result


def describe(rows, path):
    items = [
        dict(
            r,
            managed=True,
            editable=not is_start_binding(r),
            startMenu=is_start_binding(r),
            source=str(path),
        )
        for r in rows
    ] + runtime(rows)
    keys = [key_identity(r["key"]) for r in items]
    return [
        dict(r, group=r["action"] + ";", collision=keys.count(k) > 1)
        for r, k in zip(items, keys)
    ]


def edit(rows, request):
    operation = request["operation"]
    if operation == "setup":
        rows = defaults()
        occupied = {key_identity(r["key"]) for r in runtime([])}
        conflicts = [r["key"] for r in rows if key_identity(r["key"]) in occupied]
        if conflicts:
            raise ValueError("Shortcut conflicts: " + ", ".join(conflicts))
        return rows
    if operation == "update" and "startMenu" in request:
        if not request["startMenu"]:
            return [r for r in rows if not is_start_binding(r)]
        occupied = {
            key_identity(r["key"])
            for r in rows + runtime(rows)
            if not is_start_binding(r)
        }
        existing = {r["key"] for r in rows if is_start_binding(r)}
        result = rows.copy()
        for key in SUPER_KEYS:
            if key_identity(key) in occupied:
                raise ValueError("Shortcut conflict: " + key)
            if key not in existing:
                result.append(start_binding(key))
        return result
    if operation == "delete-group":
        return [r for r in rows if r["action"] + ";" != request["group"]]
    item_id = request.get("id")
    external = runtime(rows)
    old = next((r for r in rows + external if r["id"] == item_id), None)
    if item_id and (not old or not old.get("editable", True)):
        raise ValueError("Shortcut is read-only or has changed")
    if operation == "delete":
        if old not in rows:
            raise ValueError("External binding cannot be deleted")
        return [r for r in rows if r != old]
    key = request["key"].strip()
    ident = key_identity(key)
    if any(key_identity(r["key"]) == ident and r != old for r in rows + external):
        raise ValueError("Shortcut conflict: " + key)
    override = bool(old and (old in external or old.get("override")))
    if override and key_identity(old["key"]) != ident:
        raise ValueError("Remove the override before changing the key")
    if old and old.get("parameters") and request["action"] == old["action"]:
        raise ValueError("Provide an explicit replacement action for this Lua binding")
    props = dict(old["props"] if old else {})
    props.update(request.get("patch", {}))
    for k in request.get("unset", []):
        props.pop(k, None)
    return [r for r in rows if r != old] + [
        dict(
            id=old["id"] if old in rows else str(uuid.uuid4()),
            key=key,
            action=request["action"].strip().removesuffix(";"),
            props=props,
            override=override,
        )
    ]
