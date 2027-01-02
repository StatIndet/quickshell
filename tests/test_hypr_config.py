"""Configuration contracts, all writes confined to disposable user profiles."""

import concurrent.futures
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts/system"))
import hypr_config as config


class ConfigurationContracts(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.main = self.root / "hyprland.lua"
        self.original = b"-- user configuration\r\n"
        self.main.write_bytes(self.original)
        env = mock.patch.dict(
            os.environ, CLAVIS_HYPR_CONFIG=str(self.main), XDG_RUNTIME_DIR=temp.name
        )
        env.start()
        self.addCleanup(env.stop)
        os.environ.pop("HYPRLAND_INSTANCE_SIGNATURE", None)

    def run_op(self, operation, feature="binds", **kwargs):
        return config.run(dict(operation=operation, feature=feature, **kwargs))

    def test_global_blur_preserves_live_values_and_rolls_back_on_mismatch(self):
        live = dict(enabled=True, size=7, passes=2, xray=False, noise=0.031)
        live["acrylic:tint"] = "14eef5ff"
        options = [
            dict(
                name="decoration:blur:" + key,
                current=value,
                default=value,
                min=0,
                max=100,
            )
            for key, value in live.items()
        ]
        with mock.patch.object(
            config.blur, "ctl", side_effect=lambda *_: json.dumps(options)
        ):
            first = self.run_op("setup", "effects", manageBlur=True)
            self.assertEqual(first["fragments"]["effects"]["native"], live)
            with self.assertRaises(ValueError):
                self.run_op("update", "effects", manageBlur=True, values={"size": 9})
            with self.assertRaises(ValueError):
                self.run_op(
                    "update", "effects", manageBlur=True, values=dict(live, size=9)
                )
            self.assertEqual(self.run_op("status")["revision"], first["revision"])
            options[1]["current"] = 9
            result = self.run_op(
                "update", "effects", manageBlur=True, values=dict(live, size=9)
            )
            self.assertEqual(
                result["fragments"]["effects"]["native"], dict(live, size=9)
            )

    def test_read_does_not_initialize(self):
        self.assertEqual(
            self.run_op("status")["fragments"]["cursor"]["state"], "missing"
        )
        self.assertEqual(list(self.root.iterdir()), [self.main])

    def test_concurrent_setup_serializes_features(self):
        with concurrent.futures.ThreadPoolExecutor() as pool:
            list(
                pool.map(
                    lambda f: self.run_op("setup", f), ["cursor", "effects", "outputs"]
                )
            )
        state = self.run_op("status")
        for key in ("cursor", "effects", "outputs"):
            self.assertEqual(state["fragments"][key]["state"], "ready")
        self.assertTrue(self.main.read_bytes().startswith(self.original))

    def test_generated_update_never_changes_main(self):
        self.run_op("setup", "cursor")
        before = self.main.read_bytes()
        self.run_op(
            "update",
            "cursor",
            theme='Test "theme"',
            size=32,
            hideTyping=True,
            hideAfter=750,
        )
        self.assertEqual(self.main.read_bytes(), before)
        self.assertEqual(self.run_op("status")["fragments"]["cursor"]["state"], "ready")

    def test_bar_blur_and_shell_effects_update_independently(self):
        initial = self.run_op("setup", "effects", enabled=False, xray=True)
        self.assertFalse(initial["fragments"]["effects"]["barBlur"])
        self.run_op("update", "effects", barBlur=True)
        self.assertTrue(self.run_op("status")["fragments"]["effects"]["barBlur"])
        state = self.run_op("update", "effects", enabled=True, xray=False)
        self.assertTrue(state["fragments"]["effects"]["barBlur"])
        restored = self.run_op("update", "effects", barBlur=False)
        self.assertFalse(restored["fragments"]["effects"]["barBlur"])
        self.assertNotEqual(restored["revision"], initial["revision"])
        original = self.run_op("update", "effects", enabled=False, xray=True)
        self.assertEqual(original["revision"], initial["revision"])

    def test_symlink_write_is_rejected(self):
        target = self.root / "original.lua"
        self.main.rename(target)
        self.main.symlink_to(target)
        with self.assertRaises(ValueError):
            self.run_op("setup")
        self.assertEqual(target.read_bytes(), self.original)

    def test_edit_during_validation_is_not_overwritten(self):
        with mock.patch.object(
            config, "validate", side_effect=lambda _: self.main.write_text("-- changed")
        ):
            with self.assertRaises(ValueError):
                self.run_op("setup", "effects")
        self.assertEqual(self.main.read_text(), "-- changed")

    def test_deleted_or_edited_fragment_is_not_replaced(self):
        result = self.run_op("setup", "effects")
        path = Path(result["fragments"]["effects"]["path"])
        path.write_text("-- custom")
        with self.assertRaises(ValueError):
            self.run_op("update", "effects")
        self.assertEqual(path.read_text(), "-- custom")
        path.unlink()
        self.assertEqual(
            self.run_op("status")["fragments"]["effects"]["state"], "missing"
        )

    def test_first_setup_defaults_are_unique_and_deletions_persist(self):
        rows = self.run_op("setup")["bindings"]
        self.assertTrue(rows)
        self.assertFalse(any(r["collision"] for r in rows))
        self.run_op("delete", id=rows[0]["id"])
        self.assertEqual(self.run_op("setup")["bindings"], rows[1:])

    def test_same_action_multiple_chips_have_independent_title_and_options(self):
        self.run_op("setup")
        action = 'spawn "qs" "-c" "clavis" "ipc" "call" "spotlight" "files"'
        for key in ("Ctrl+F1", "Super+F2"):
            self.run_op(
                "save",
                key=key,
                action=action,
                patch={"hotkey-overlay-title": key, "cooldown-ms": 300},
            )
        rows = [r for r in self.run_op("status")["bindings"] if r["action"] == action]
        self.assertEqual(
            [r["props"]["hotkey-overlay-title"] for r in rows], ["Ctrl+F1", "Super+F2"]
        )
        self.assertFalse(
            any(
                r["action"] == action
                for r in self.run_op("delete-group", group=rows[0]["group"])["bindings"]
            )
        )

    def test_start_menu_switch_preserves_other_bindings_and_rejects_conflicts(self):
        rows = self.run_op("setup")["bindings"]
        start = [r for r in rows if r["startMenu"]]
        self.assertEqual({r["key"] for r in start}, {"Super_L", "Super_R"})
        for row in start:
            self.assertTrue(row["props"]["release"])
            self.assertFalse(row["props"]["repeat"])
        disabled = self.run_op("update", startMenu=False)["bindings"]
        self.assertEqual(disabled, [r for r in rows if not r["startMenu"]])
        self.assertEqual(self.run_op("setup")["bindings"], disabled)
        self.run_op("update", startMenu=True)
        self.run_op("update", startMenu=False)
        custom = self.run_op("save", key="Super_R", action='spawn "true"')
        with self.assertRaises(ValueError):
            self.run_op("update", startMenu=True)
        self.assertEqual(self.run_op("status")["bindings"], custom["bindings"])

    def test_super_release_runtime_identity(self):
        import json

        self.run_op("setup")
        runtime = [
            dict(key=k, modmask=64, release=True, dispatcher="HL.Dispatcher(exec_cmd)")
            for k in ("Super_L", "Super_R")
        ]
        with (
            mock.patch.dict(os.environ, HYPRLAND_INSTANCE_SIGNATURE="test"),
            mock.patch.object(config.binds, "ctl", return_value=json.dumps(runtime)),
        ):
            bindings = self.run_op("status")["bindings"]
            self.assertFalse(any(b["collision"] or not b["managed"] for b in bindings))
            with self.assertRaises(ValueError):
                self.run_op("save", key="Super+Super_L", action='spawn "other"')
        self.run_op("update", startMenu=False)
        with (
            mock.patch.dict(os.environ, HYPRLAND_INSTANCE_SIGNATURE="test"),
            mock.patch.object(config.binds, "ctl", return_value=json.dumps(runtime)),
        ):
            with self.assertRaises(ValueError):
                self.run_op("update", startMenu=True)

    def test_key_conflict_or_invalid_action_preserves_existing_bindings(self):
        initial = self.run_op("setup")
        for key, action in [("Super+Space", 'spawn "echo"'), ("Alt+F11", "unknown")]:
            with self.assertRaises(ValueError):
                self.run_op("save", key=key, action=action)
        self.assertEqual(self.run_op("status")["revision"], initial["revision"])

    def test_stale_revision_never_publishes(self):
        state = self.run_op("setup")
        self.main.write_text(self.main.read_text() + "-- changed")
        with self.assertRaises(ValueError):
            self.run_op(
                "delete", id=state["bindings"][0]["id"], revision=state["revision"]
            )
        self.assertEqual(self.run_op("status")["bindings"], state["bindings"])

    def test_override_preserves_external_lua_binding(self):
        self.run_op("setup")
        item = dict(
            key="F12", modmask=4, dispatcher="HL.Dispatcher(exec_cmd)", arg="19"
        )
        import json

        with (
            mock.patch.dict(os.environ, HYPRLAND_INSTANCE_SIGNATURE="test"),
            mock.patch.object(config.binds, "ctl", return_value=json.dumps([item])),
            mock.patch.object(config, "reload_config"),
        ):
            ext = self.run_op("status")["bindings"][-1]
            self.assertFalse(ext["managed"])
            with self.assertRaises(ValueError):
                self.run_op("save", id=ext["id"], key=ext["key"], action=ext["action"])
            row = self.run_op(
                "save",
                id=ext["id"],
                key=ext["key"],
                action='spawn "qs" "-c" "clavis" "ipc" "call" "lock" "open"',
            )["bindings"][-1]
            self.assertTrue(row["override"])
            self.assertEqual(self.run_op("delete", id=row["id"])["bindings"][-1], ext)

    def test_catalog_actions_round_trip(self):
        self.run_op("setup")
        for entry in self.run_op("catalog")["catalog"]:
            if entry["category"] == "clavis" or entry.get("parameters"):
                continue
            row = self.run_op("save", key="Super+F12", action=entry["expression"])[
                "bindings"
            ][-1]
            self.assertEqual(row["action"], entry["expression"])
            self.run_op("delete", id=row["id"])


if __name__ == "__main__":
    unittest.main()
