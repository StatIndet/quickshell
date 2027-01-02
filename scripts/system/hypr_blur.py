"""Hyprland blur descriptions, validation and deterministic Lua serialization."""

import json
import math
import re

from hypr_outputs import ctl


def config(values):
    groups = {}
    for key, value in sorted(values.items()):
        if not re.fullmatch(r"[a-z][a-z0-9_]*(:[a-z][a-z0-9_]*)*", key):
            raise ValueError("Invalid blur option")
        if isinstance(value, str):
            if not re.fullmatch("[0-9a-fA-F]{8}", value):
                raise ValueError("Expected AARRGGBB")
            value = "0x" + value
        elif not isinstance(value, (int, float)) or not math.isfinite(value):
            raise ValueError("Invalid blur value")
        target = groups
        *parts, name = key.split(":")
        for part in parts:
            target = target.setdefault(part, {})
        target[name] = value

    def lua(obj):
        if isinstance(obj, dict):
            return "{" + ",".join(k + "=" + lua(v) for k, v in obj.items()) + "}"
        return json.dumps(obj)

    return "hl.config({decoration={blur=" + lua(groups) + "}})"


def describe():
    options = {}
    for item in json.loads(ctl("-j", "descriptions")):
        name = item["name"]
        if not name.startswith("decoration:blur:"):
            continue
        key = name.removeprefix("decoration:blur:")
        default = item["default"]
        spec = dict(current=item["current"], initial=default)
        if isinstance(default, bool):
            spec["kind"] = "toggle"
        elif isinstance(default, str):
            spec["kind"] = "color"
        else:
            spec.update(low=item["min"], high=item["max"])
            if item.get("map"):
                choices = {k: v for row in item["map"] for k, v in row.items()}
                spec.update(kind="choice", choices=choices)
            else:
                spec["kind"] = "integer" if "map" in item else "number"
        options[key] = spec
    if not {"enabled", "xray", "size", "passes"} <= options.keys():
        raise ValueError("Incomplete Hyprland blur descriptions")
    for field in ("current", "initial"):
        check(options, {k: s[field] for k, s in options.items()})
    return options


def check(options, values):
    if values.keys() != options.keys():
        raise ValueError("Blur options changed. Reopen settings before saving.")
    for key, value in values.items():
        spec = options[key]
        kind = spec["kind"]
        if kind == "toggle":
            valid = isinstance(value, bool)
        elif kind == "color":
            valid = isinstance(value, str) and re.fullmatch("[0-9a-fA-F]{8}", value)
        else:
            valid = type(value) in (float, int) and spec["low"] <= value <= spec["high"]
            if kind == "integer":
                valid = valid and int(value) == value
            if kind == "choice":
                valid = valid and value in spec["choices"].values()
        if not valid:
            raise ValueError("Invalid blur setting: " + key)


def verify(values):
    live = describe()
    check(live, values)
    for key, value in values.items():
        current = live[key]["current"]
        if isinstance(value, float) or isinstance(current, float):
            if math.isclose(current, value, abs_tol=0.00001):
                continue
        if current != value:
            raise ValueError("Hyprland did not apply " + key)
