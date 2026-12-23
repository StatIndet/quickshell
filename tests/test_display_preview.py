#!/usr/bin/env python3
"""Preview public contract against a temporary simulated Hyprland IPC peer."""

import copy
import json
import os
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts/system"))
import display_preview as preview
import hypr_config as config


class PreviewContracts(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="clavis-preview-test-")
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)
        self.main = self.directory / "hyprland.lua"
        self.main.write_text("")
        self.environment = mock.patch.dict(
            os.environ,
            {
                "XDG_RUNTIME_DIR": str(self.directory),
                "CLAVIS_HYPR_CONFIG": str(self.main),
            },
        )
        self.environment.start()
        self.addCleanup(self.environment.stop)
        os.environ.pop("HYPRLAND_INSTANCE_SIGNATURE", None)
        config.run(dict(operation="setup", feature="outputs", main=str(self.main)))
        self.before_file = (self.directory / "clavis/outputs.lua").read_bytes()
        self.peer = socket.socket(socket.AF_UNIX)
        self.peer.bind(str(self.directory / "test.sock"))
        self.peer.listen()
        self.peer.settimeout(0.1)
        self.addCleanup(self.peer.close)
        os.environ["CLAVIS_TEST_SOCKET"] = str(self.directory / "test.sock")
        os.environ["PATH"] = (
            str(ROOT / "tests/fixtures") + os.pathsep + os.environ["PATH"]
        )
        os.environ["HYPRLAND_INSTANCE_SIGNATURE"] = "test"
        self.state = {}
        for index, name in enumerate(("DP-1", "DP-2")):
            self.state[name] = dict(
                name=name,
                make="Test",
                model="Panel",
                serial=str(index),
                modes=[
                    dict(width=1920, height=1080, refresh_rate=59951, is_preferred=True)
                ],
                current_mode=0,
                vrr_supported=True,
                vrr_enabled=False,
                logical=dict(
                    x=index * 1920,
                    y=0,
                    width=1920,
                    height=1080,
                    scale=1,
                    transform="normal",
                ),
            )
        self.initial = copy.deepcopy(self.state)
        self.actions = []
        self.fail_mode = False
        self.stop = threading.Event()
        self.addCleanup(self.stop.set)
        self.thread = threading.Thread(target=self.serve, daemon=True)
        self.thread.start()
        self.token = None
        self.addCleanup(self.finish)

    def serve(self):
        while not self.stop.is_set():
            try:
                connection, _ = self.peer.accept()
            except (TimeoutError, OSError):
                continue
            with connection:
                connection.settimeout(2)
                try:
                    data = bytearray()
                    while b"\n" not in data:
                        part = connection.recv(65536)
                        if not part:
                            break
                        data.extend(part)
                    if not data:
                        continue
                    request = json.loads(data.split(b"\n")[0])
                    code, result = 0, "ok"
                    if request == ["-j", "monitors", "all"]:
                        result = json.dumps(
                            [
                                dict(
                                    name=name,
                                    make=row["make"],
                                    model=row["model"],
                                    serial=row["serial"],
                                    width=1920,
                                    height=1080,
                                    refreshRate=59.951,
                                    availableModes=["1920x1080@59.95Hz"],
                                    disabled=row["current_mode"] is None,
                                    vrr=False,
                                    transform=0,
                                    scale=row["logical"]["scale"],
                                    x=row["logical"]["x"],
                                    y=0,
                                )
                                for name, row in self.state.copy().items()
                            ]
                        )
                    elif request == ["-j", "binds"]:
                        result = "[]"
                    elif request[0] == "eval":
                        if self.fail_mode:
                            self.fail_mode = False
                            code, result = 1, "Simulated mode failure"
                        else:
                            import re

                            # Simulate the monitor API on this disposable peer.
                            values = dict(
                                re.findall(r'(\w+) = ("[^"]*"|[^,}]+)', request[1])
                            )
                            row = self.state[json.loads(values["output"])]
                            row["current_mode"] = None if "disabled" in values else 0
                            if "scale" in values:
                                row["logical"]["scale"] = float(values["scale"])
                    elif request == ["reload"]:
                        self.state = copy.deepcopy(self.initial)
                        for row in config.Snapshot(self.main).data("outputs"):
                            self.state[row["identifier"]]["logical"]["scale"] = row[
                                "settings"
                            ]["scale"]
                        if "scale=1.5" in self.main.read_text():
                            self.state["DP-1"]["logical"]["scale"] = 1.5
                    elif request != ["configerrors"]:
                        code, result = 1, "Unexpected request"
                    connection.sendall(
                        (json.dumps(dict(result=result, code=code)) + "\n").encode()
                    )
                except (OSError, ValueError):
                    pass

    def request(self):
        graph = config.Snapshot(self.main)
        settings = [
            dict(
                identifier=name,
                identity=dict(
                    name=name,
                    make=row["make"],
                    model=row["model"],
                    serial=row["serial"],
                ),
                settings=dict(preview.live_settings(row), vrr="off"),
            )
            for name, row in self.initial.items()
        ]
        settings[0]["settings"]["scale"] = 1.25
        return dict(
            operation="start",
            main=str(self.main),
            revision=graph.revision,
            outputs=settings,
        )

    def start(self, request=None):
        process = subprocess.run(
            [
                sys.executable,
                str(ROOT / "scripts/system/display_preview.py"),
                json.dumps(request or self.request()),
            ],
            capture_output=True,
            text=True,
            check=True,
        )
        self.token = json.loads(process.stdout)["token"]
        return self.until("confirming", "reverted")

    def status(self):
        return preview.run(dict(operation="status", token=self.token))

    def until(self, *phases):
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline:
            state = self.status()
            if state["phase"] in phases:
                return state
            time.sleep(0.05)
        self.fail_test("Preview did not reach " + str(phases))

    def fail_test(self, message):
        raise AssertionError(message)

    def finish(self):
        if not self.token:
            return
        try:
            if self.status()["phase"] not in ("kept", "reverted"):
                preview.run(dict(operation="revert", token=self.token))
                self.until("reverted")
            preview.run(dict(operation="cleanup", token=self.token))
        except (OSError, ValueError):
            pass

    def test_revert_and_timeout_leave_disk_untouched(self):
        self.assertEqual(self.start()["phase"], "confirming")
        preview.run(dict(operation="revert", token=self.token))
        self.until("reverted")
        self.assertEqual(self.state, self.initial)
        self.finish()
        self.token = None
        self.assertEqual(self.start()["phase"], "confirming")
        self.until("reverted")
        self.assertEqual(self.state, self.initial)
        self.assertEqual(
            (self.directory / "clavis/outputs.lua").read_bytes(), self.before_file
        )

    def test_keep_persists_and_verifies(self):
        self.assertEqual(self.start()["phase"], "confirming")
        preview.run(dict(operation="keep", token=self.token))
        state = self.until("kept", "reverted")
        self.assertEqual(state["phase"], "kept", state)
        self.assertEqual(self.state["DP-1"]["logical"]["scale"], 1.25)
        rows = config.status(dict(main=str(self.main)))["outputs"]
        self.assertEqual(
            next(row for row in rows if row["identifier"] == "DP-1")["settings"][
                "scale"
            ],
            1.25,
        )

    def test_partial_failure_and_last_output(self):
        self.fail_mode = True
        self.assertEqual(self.start()["phase"], "reverted")
        self.assertEqual(self.state, self.initial)
        self.finish()
        self.token = None
        request = self.request()
        for patch in request["outputs"]:
            patch["settings"]["enabled"] = False
        state = self.start(request)
        self.assertEqual(state["phase"], "reverted")
        self.assertIn("At least one", state["error"])
        self.assertEqual(self.state, self.initial)

    def test_external_edit_and_unplug_do_not_overwrite(self):
        self.assertEqual(self.start()["phase"], "confirming")
        self.main.write_text(self.main.read_text() + "-- user edit\n")
        self.until("reverted")
        self.assertTrue(self.main.read_text().endswith("-- user edit\n"))
        self.finish()
        self.token = None
        self.assertEqual(self.start()["phase"], "confirming")
        del self.state["DP-2"]
        self.until("reverted")
        self.assertEqual(self.state["DP-1"], self.initial["DP-1"])

    def test_external_output_setting_is_not_replaced_by_old_snapshot(self):
        self.assertEqual(self.start()["phase"], "confirming")
        self.main.write_text(
            self.main.read_text() + 'hl.monitor({output="DP-1",scale=1.5})\n'
        )
        state = self.until("reverted")
        self.assertEqual(self.state["DP-1"]["logical"]["scale"], 1.5, state)
        self.assertIn("scale=1.5", self.main.read_text())

    def test_recovery_publication_preserves_external_edits(self):
        path = self.directory / "clavis/outputs.lua"
        path.write_text("// external edit\n")
        with self.assertRaises(ValueError):
            config.restore_output_publication(
                self.main, "// candidate\n", "// original\n"
            )
        self.assertEqual(path.read_text(), "// external edit\n")

    def test_shell_exit_is_recovered_by_independent_guard(self):
        # This disposable parent stands in for the shell. Only this test process
        # is terminated; the guardian and simulated compositor are separate.
        code = (
            "import subprocess,sys,time; subprocess.run(sys.argv[1:]); time.sleep(30)"
        )
        parent = subprocess.Popen(
            [
                sys.executable,
                "-c",
                code,
                sys.executable,
                str(ROOT / "scripts/system/display_preview.py"),
                json.dumps(self.request()),
            ],
            stdout=subprocess.PIPE,
            text=True,
        )
        try:
            self.token = json.loads(parent.stdout.readline())["token"]
            self.until("confirming")
            parent.terminate()
            parent.wait(timeout=2)
            self.until("reverted")
            self.assertEqual(self.state, self.initial)
        finally:
            if parent.poll() is None:
                parent.terminate()
                parent.wait(timeout=2)
            parent.stdout.close()


if __name__ == "__main__":
    unittest.main()
