#!/usr/bin/env python3
"""Manage only the Clavis-owned Lua fragments. Never interpret the user's Lua."""

import fcntl
import hashlib
import json
import os
import stat
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager
from pathlib import Path

import hypr_bindings as binds
import hypr_outputs as outputs
import hypr_blur as blur

FRAGMENTS = ("effects", "cursor", "binds", "outputs")
HEADER = "-- Clavis v1 "


def read_text(path):
    # Preserve CRLF and every other untouched byte when appending/splicing.
    return path.read_bytes().decode("utf-8")


def safe_target(path, missing=False):
    for parent in [path, *path.parents]:
        if parent.is_symlink():
            raise ValueError("Symbolic links are read-only: " + str(parent))
    if path.exists():
        info = path.stat()
        if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
            raise ValueError("Special or hard-linked files are read-only: " + str(path))
        if not os.access(path, os.W_OK):
            raise ValueError("Configuration is not writable: " + str(path))
    elif not missing:
        raise ValueError("Managed fragment is missing; use Set up")
    parent = path.parent
    while not parent.exists():
        parent = parent.parent
    if not os.access(parent, os.W_OK):
        raise ValueError("Configuration directory is not writable: " + str(parent))


def replace_file(path, text):
    fd, name = tempfile.mkstemp(prefix=".clavis-", dir=path.parent)
    try:
        if path.exists():
            os.fchmod(fd, stat.S_IMODE(path.stat().st_mode))
        with os.fdopen(fd, "w") as out:
            out.write(text)
            out.flush()
            os.fsync(out.fileno())
        os.replace(name, path)
    finally:
        if os.path.exists(name):
            os.unlink(name)


@contextmanager
def configuration_lock(main, nonblocking=False):
    # Share the same lock across the editor and the ephemeral preview guardian.
    lock_dir = Path(os.environ.get("XDG_RUNTIME_DIR", tempfile.gettempdir()))
    lock_path = lock_dir / (
        "clavis-hypr-"
        + str(os.getuid())
        + "-"
        + hashlib.sha256(str(main).encode()).hexdigest()[:20]
        + ".lock"
    )
    fd = os.open(lock_path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    info = os.fstat(fd)
    if (
        not stat.S_ISREG(info.st_mode)
        or info.st_uid != os.getuid()
        or info.st_nlink != 1
    ):
        os.close(fd)
        raise ValueError("Unsafe configuration lock file")
    with os.fdopen(fd, "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | (fcntl.LOCK_NB if nonblocking else 0))
        yield


def restore_output_publication(main, candidate, previous):
    path = main.parent / "clavis/outputs.lua"
    with configuration_lock(main, nonblocking=True):
        safe_target(path)
        if read_text(path) != candidate:
            raise ValueError(
                "Output configuration changed externally; the preview will not overwrite it"
            )
        replace_file(path, previous)


def main_path(request):
    home = Path(os.getenv("XDG_CONFIG_HOME") or Path.home() / ".config")
    path = Path(os.getenv("CLAVIS_HYPR_CONFIG") or home / "hypr/hyprland.lua")
    signature = os.getenv("HYPRLAND_INSTANCE_SIGNATURE")
    if signature:
        lock = (
            Path(os.environ["XDG_RUNTIME_DIR"]) / "hypr" / signature / "hyprland.lock"
        )
        if not lock.exists() and not os.getenv("CLAVIS_HYPR_CONFIG"):
            raise ValueError("Cannot identify the active Hyprland instance")
        if lock.exists():
            pid = int(read_text(lock).splitlines()[0])
            args = Path(f"/proc/{pid}/cmdline").read_bytes().decode().split("\0")
            for i, arg in enumerate(args):
                if arg in ("--config", "-c") or arg.startswith("--config="):
                    actual = Path(arg.split("=", 1)[1] if "=" in arg else args[i + 1])
                    if not actual.is_absolute():
                        raise ValueError(
                            "Cannot resolve relative compositor configuration"
                        )
                    path = actual
    if request.get("main") and Path(request["main"]) != path:
        raise ValueError("Active Hyprland configuration changed")
    if not path.is_absolute() or path.suffix != ".lua":
        raise ValueError("Expected an absolute Hyprland Lua configuration path")
    return path


def include(path):
    return "dofile(" + json.dumps(str(path), ensure_ascii=False) + ")"


def render(feature, data):
    if feature == "binds":
        lines = binds.render(data)
    elif feature == "outputs":
        lines = [outputs.monitor_rule(r["selector"], r["settings"]) for r in data]
    elif feature == "cursor":
        import shlex

        theme = data["theme"] or "default"
        size = int(data["size"])
        timeout = int(data["hideAfter"])
        if not 12 <= size <= 128 or not 0 <= timeout <= 5000:
            raise ValueError("Invalid cursor settings")
        command = json.dumps(
            shlex.join(["hyprctl", "setcursor", theme, str(size)]), ensure_ascii=False
        )
        lines = [
            "hl.config({cursor={hide_on_key_press="
            + json.dumps(bool(data["hideTyping"]))
            + ",inactive_timeout="
            + str(timeout / 1000)
            + "}})",
            'hl.on("hyprland.start", function() hl.exec_cmd(' + command + ") end)",
        ]
    elif feature == "effects" and "native" in data:
        # Keep eligible surfaces registered even while global blur is off.
        lines = [
            blur.config(data["native"]),
            'hl.layer_rule({name="clavis-shell-blur",match={namespace="^clavis-shell-.*$"},blur=true,xray='
            + json.dumps(data["native"]["xray"]) + "})",
            'hl.layer_rule({name="clavis-sidebar-solid",match={namespace="^clavis-sidebars$"},blur=false})',
            'hl.window_rule({name="clavis-settings",match={title="^(clavis-control-center(-[a-z-]+)?|clavis-file-picker)$"},no_blur=false})',
        ]
    elif feature == "effects":
        flag = json.dumps(bool(data["enabled"]))
        xray = json.dumps(bool(data["xray"]))
        lines = [
            'hl.layer_rule({name="clavis-shell-blur",match={namespace="^clavis-shell-.*$"},blur='
            + flag
            + ",xray="
            + xray
            + "})",
            'hl.window_rule({name="clavis-settings",match={title="^(clavis-control-center(-[a-z-]+)?|clavis-file-picker)$"},no_blur='
            + json.dumps(not data["enabled"])
            + "})",
        ]
        # Keep previous fragments byte-identical until the user opts in.
        # Proportional blending is compositor-wide, but only the bar needs
        # live window blur regardless of the other shell surfaces' X-Ray rule.
        if data.get("barBlur"):
            lines.extend(
                [
                    "hl.config({render={use_shader_blur_blend=true},"
                    "decoration={blur={enabled=true,proportional=true}}})",
                    'hl.layer_rule({name="clavis-bar-blur",'
                    'match={namespace="^clavis-shell-bar-(horizontal|vertical)$"},'
                    "blur=true,xray=false,ignore_alpha=0})",
                ]
            )
    else:
        raise ValueError("Unknown fragment")
    return (
        HEADER
        + json.dumps(data, ensure_ascii=False, sort_keys=True)
        + "\n"
        + "\n".join(lines)
        + "\n"
    )


def validate(candidate):
    # Validate only generated code, never execute arbitrary user Lua for inspection.
    with tempfile.NamedTemporaryFile(mode="w", suffix=".lua") as f:
        f.write(candidate)
        f.flush()
        result = subprocess.run(
            ["Hyprland", "--verify-config", "-c", f.name],
            text=True,
            capture_output=True,
            timeout=8,
        )
        report = result.stdout + result.stderr
        if result.returncode or "config ok" not in report:
            raise ValueError(
                report.split("Config parsing result:")[-1].strip()[-1000:]
                or "Lua validation failed"
            )


class Snapshot:
    def __init__(self, main):
        self.main = main
        self.paths = {f: main.parent / "clavis" / (f + ".lua") for f in FRAGMENTS}
        self.files = {
            p: read_text(p) if p.is_file() else None
            for p in [main, *self.paths.values()]
        }
        self.revision = hashlib.sha256(
            json.dumps(list(self.files.values())).encode()
        ).hexdigest()

    def connected(self, feature):
        return (
            include(self.paths[feature]) in (self.files[self.main] or "").splitlines()
        )

    def data(self, feature):
        text = self.files[self.paths[feature]]
        if not text:
            return [] if feature in ("outputs", "binds") else {}
        if text.startswith(HEADER):
            value = json.loads(text.split("\n", 1)[0][len(HEADER) :])
            if render(feature, value) == text:
                return value
        raise ValueError(
            "Externally edited fragment is read-only: " + str(self.paths[feature])
        )

    def unchanged(self):
        if Snapshot(self.main).revision != self.revision:
            raise ValueError("Configuration changed externally; reload before saving")


def status(request):
    snap = Snapshot(main_path(request))
    fragments = {}
    errors = []
    data = {}
    for feature, p in snap.paths.items():
        try:
            safe_target(snap.main)
            safe_target(p, missing=True)
            data[feature] = snap.data(feature)
            state = (
                "ready"
                if snap.connected(feature) and snap.files[p] is not None
                else "missing"
            )
        except (OSError, ValueError, KeyError, TypeError) as err:
            state = "conflict"
            errors.append(str(err))
        fragments[feature] = dict(state=state, path=str(p))
    fragments["effects"]["barBlur"] = fragments["effects"]["state"] == "ready" and bool(
        data["effects"].get("barBlur")
    )
    fragments["effects"]["native"] = data.get("effects", {}).get("native")
    rows = binds.describe(data.get("binds", []), snap.paths["binds"])
    return dict(
        schemaVersion=1,
        main=str(snap.main),
        revision=snap.revision,
        files=list(map(str, snap.files)),
        fragments=fragments,
        bindings=rows,
        outputs=[
            dict(r, source=str(snap.paths["outputs"]), managed=True, editable=True)
            for r in data.get("outputs", [])
        ],
        diagnostics=dict(
            writable=not errors, conflicts=any(r["collision"] for r in rows)
        ),
        warnings=errors,
    )


def output_candidate(snap, request):
    rows = {r["identifier"]: r for r in snap.data("outputs")}
    for p in request["outputs"]:
        key = p["identifier"]
        if p.get("delete"):
            rows.pop(key, None)
            continue
        display = p.get("identity") or {}
        selector = rows.get(key, {}).get("selector", key)
        if display and key != display["name"]:
            selector = (
                "desc:" + display["description"]
                if display.get("description")
                else display["name"]
            )
        rows[key] = dict(identifier=key, selector=selector, settings=p["settings"])
    return render("outputs", list(rows.values()))


def reload_config():
    if not os.getenv("HYPRLAND_INSTANCE_SIGNATURE"):
        return
    outputs.ctl("reload")
    time.sleep(0.25)
    errors = outputs.ctl("configerrors")
    if errors and errors not in ("ok", "[]"):
        raise ValueError(errors)


def mutate(request):
    main = main_path(request)
    feature = request["feature"]
    with configuration_lock(main):
        snap = Snapshot(main)
        path = snap.paths[feature]
        setup = request["operation"] == "setup"
        if request.get("revision", snap.revision) != snap.revision:
            raise ValueError("Configuration changed externally; reload before saving")
        safe_target(main)
        safe_target(path, missing=setup)
        if not setup and not snap.connected(feature):
            raise ValueError("Connect the fragment first")
        old = snap.files[path]
        current = snap.data(feature)
        native = feature == "effects" and request.get("manageBlur")
        if native:
            options = blur.describe()
            if set(current.get("native", {})) - options.keys():
                raise ValueError("Incomplete blur descriptions")
            if setup:
                values = {key: spec["current"] for key, spec in options.items()}
                if "values" in request and request["values"].keys() != options.keys():
                    raise ValueError("Blur options changed during setup")
            else:
                if "native" not in current:
                    raise ValueError("Set up global blur first")
                if request.get("base", current["native"]) != current["native"]:
                    raise ValueError("Blur configuration changed externally")
                values = request["values"]
            blur.check(options, values)
            candidate = render(feature, {"native": values})
        elif feature == "effects" and "native" in current:
            raise ValueError("Global blur is already managed")
        elif setup and old is not None:
            candidate = old
        elif feature == "outputs":
            candidate = (
                render(feature, []) if setup else output_candidate(snap, request)
            )
        elif feature == "binds":
            candidate = render(feature, binds.edit(current, request))
        elif feature == "cursor":
            candidate = render(
                feature,
                dict(
                    theme=request.get("theme", ""),
                    size=request.get("size", 24),
                    hideTyping=request.get("hideTyping", False),
                    hideAfter=request.get("hideAfter", 0),
                ),
            )
        elif feature == "effects":
            effects = {
                "enabled": request.get("enabled", current.get("enabled", True)),
                "xray": request.get("xray", current.get("xray", True)),
            }
            if request.get("barBlur", current.get("barBlur", False)):
                effects["barBlur"] = True
            candidate = render(feature, effects)
        validate(candidate)
        snap.unchanged()
        path.parent.mkdir(parents=True, exist_ok=True)
        original = snap.files[main]
        published = original
        if not snap.connected(feature):
            if str(path) in original:
                raise ValueError("Ambiguous Lua fragment reference")
            newline = "\r\n" if "\r\n" in original else "\n"
            published = original + newline + include(path) + newline
            with tempfile.NamedTemporaryFile(
                dir=main.parent,
                prefix=main.name + ".clavis-",
                suffix=".bak",
                delete=False,
            ) as f:
                f.write(original.encode())
        snap.unchanged()
        try:
            if candidate != old:
                replace_file(path, candidate)
            if published != original:
                if read_text(main) != original:
                    raise ValueError("Main configuration changed during setup")
                replace_file(main, published)
            reload_config()
            if native:
                blur.verify(values)
            if (
                feature == "cursor"
                and candidate
                and os.getenv("HYPRLAND_INSTANCE_SIGNATURE")
            ):
                data = Snapshot(main).data("cursor")
                outputs.ctl("setcursor", data["theme"] or "default", str(data["size"]))
        except Exception:
            if published != original and read_text(main) == published:
                replace_file(main, original)
            if path.is_file() and read_text(path) == candidate:
                if old is None:
                    path.unlink()
                else:
                    replace_file(path, old)
            reload_config()
            raise
    # The guardian verifies persisted monitor state. Unrelated shortcut
    # queries must not turn a successful write into an untracked failure.
    if feature == "outputs" and not setup:
        return {"schemaVersion": 1}
    return status(request)


def run(request):
    operation = request["operation"]
    if operation == "blur-options":
        return dict(schemaVersion=1, options=blur.describe())
    if operation == "status":
        return status(request)
    if operation == "catalog":
        return dict(
            schemaVersion=1, catalog=[dict(a, supported=True) for a in binds.CATALOG]
        )
    if operation not in ("setup", "update", "save", "delete", "delete-group"):
        raise ValueError("Invalid operation")
    if request["feature"] == "outputs" and operation != "setup":
        raise ValueError("Use the display preview guardian")
    return mutate(request)


if __name__ == "__main__":
    try:
        print(json.dumps(run(json.loads(sys.argv[1]))))
    except Exception as error:
        print(json.dumps(dict(schemaVersion=1, error=str(error))))
        sys.exit(1)
