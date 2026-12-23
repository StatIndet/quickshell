"""Hyprland monitor IPC and conversion to the display editor's public model."""

import json
import math
import re
import subprocess

TRANSFORMS = (
    "normal",
    "90",
    "180",
    "270",
    "flipped",
    "flipped-90",
    "flipped-180",
    "flipped-270",
)


def identity(output):
    return " ".join(
        str(output.get(key) or "Unknown") for key in ("make", "model", "serial")
    )


def matches(name, output):
    return name.lower() in (output["name"].lower(), identity(output).lower())


def ctl(*args):
    result = subprocess.run(
        ["hyprctl", *args], capture_output=True, text=True, timeout=3
    )
    text = result.stdout.strip()
    if result.returncode or text.lower().startswith(("error", "failed", "invalid")):
        raise ValueError(result.stderr.strip() or text or "Hyprland IPC failed")
    return text


def mode(width, height, refresh):
    return dict(
        width=int(width), height=int(height), refresh_rate=round(float(refresh) * 1000)
    )


def monitors():
    result = {}
    for m in json.loads(ctl("-j", "monitors", "all")):
        name = m["name"]
        modes = []
        for spec in m.get("availableModes", []):
            match = re.match(r"(\d+)x(\d+)@([\d.]+)", spec)
            if match:
                modes.append(mode(*match.groups()))
        current = None
        logical = None
        if not m.get("disabled") and m["width"] and m["height"]:
            active = mode(m["width"], m["height"], m["refreshRate"])
            # The mode list can round refresh rates to two decimal places.
            if active not in modes:
                modes.insert(0, active)
            current = modes.index(active)
            logical = dict(
                x=m["x"],
                y=m["y"],
                scale=m["scale"],
                transform=TRANSFORMS[m["transform"]],
            )
        result[name] = dict(
            name=name,
            make=m.get("make"),
            model=m.get("model"),
            serial=m.get("serial"),
            description=m.get("description"),
            modes=modes,
            current_mode=current,
            logical=logical,
            vrr_supported=m.get("vrrSupported", "vrr" in m),
            vrr_enabled=m.get("vrr", False),
        )
    return result


def editor_rows():
    for m in monitors().values():
        modes = [
            dict(width=x["width"], height=x["height"], refreshMilliHz=x["refresh_rate"])
            for x in m["modes"]
        ]
        index = m["current_mode"]
        logical = m["logical"] or {}
        current = None
        if index is not None:
            v = modes[index]
            current = f"{v['width']}x{v['height']}@{v['refreshMilliHz'] / 1000:.3f}"
        yield dict(
            name=m["name"],
            make=m["make"],
            model=m["model"],
            serial=m["serial"],
            description=m["description"],
            modes=modes,
            enabled=index is not None,
            currentMode=current,
            scale=logical.get("scale", 1),
            logicalX=logical.get("x", 0),
            logicalY=logical.get("y", 0),
            transform=logical.get("transform", "normal"),
            vrrSupported=m["vrr_supported"],
            vrrEnabled=m["vrr_enabled"],
        )


def monitor_rule(output, settings):
    options = dict(output=output)
    if settings.get("enabled", True):
        scale = settings.get("scale", 1)
        if (
            not isinstance(scale, (int, float))
            or not math.isfinite(scale)
            or not 0.25 <= scale <= 8
        ):
            raise ValueError("Invalid display scale")
        pos = settings.get("position")
        options.update(
            mode=settings.get("mode") or "preferred",
            scale=scale,
            position=f"{int(pos['x'])}x{int(pos['y'])}" if pos else "auto",
            transform=TRANSFORMS.index(settings.get("transform", "normal")),
            vrr={"off": 0, "on": 1, "on-demand": 2}[settings.get("vrr", "off")],
        )
    else:
        options["disabled"] = True
    return (
        "hl.monitor({"
        + ", ".join(
            k + " = " + json.dumps(v, ensure_ascii=False) for k, v in options.items()
        )
        + "})"
    )


def apply(name, settings):
    ctl("eval", monitor_rule(name, settings))


if __name__ == "__main__":
    print(json.dumps(list(editor_rows())))
