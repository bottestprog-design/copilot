from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

from studio import comfy_manager


class ComfyManagerDiscoveryTests(unittest.TestCase):
    def test_portable_layout(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary) / "ComfyUI_windows_portable"
            (root / "ComfyUI").mkdir(parents=True)
            (root / "python_embeded").mkdir()
            (root / "ComfyUI" / "main.py").write_text("# comfy", encoding="utf-8")
            (root / "python_embeded" / "python.exe").write_bytes(b"test")
            result = comfy_manager._candidate(root)
            self.assertEqual(result["kind"], "portable")
            self.assertEqual(Path(result["main_dir"]), root / "ComfyUI")

    def test_source_layout(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary) / "ComfyUI"
            root.mkdir()
            (root / "main.py").write_text("# comfy", encoding="utf-8")
            result = comfy_manager._candidate(root)
            self.assertEqual(result["kind"], "source")
            self.assertEqual(Path(result["path"]), root.resolve())

    def test_official_installation_manifest(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            appdata = root / "AppData"
            local = root / "Local"
            home = root / "Home"
            install = local / "Comfy-Desktop" / "ComfyUI-Installs" / "Studio"
            (appdata / "Comfy Desktop").mkdir(parents=True)
            install.mkdir(parents=True)
            (install / "main.py").write_text("# comfy", encoding="utf-8")
            (appdata / "Comfy Desktop" / "installations.json").write_text(
                json.dumps([{"id": "inst-1", "installPath": str(install)}]),
                encoding="utf-8",
            )
            report = comfy_manager.discover_comfyui(environ={
                "APPDATA": str(appdata), "LOCALAPPDATA": str(local), "USERPROFILE": str(home),
            })
            self.assertEqual(report["candidate_count"], 1)
            self.assertEqual(Path(report["candidates"][0]["path"]), install.resolve())
            self.assertEqual(report["candidates"][0]["kind"], "desktop-managed")

    def test_managed_install_never_falls_back_to_an_unverified_python(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary) / "ComfyManaged"
            (root / "main.py").write_text("# managed", encoding="utf-8")
            python = root / ".venv" / "Scripts"
            python.mkdir(parents=True)
            (python / "python.exe").write_bytes(b"placeholder")
            report = {
                "desktop_app_path": None,
                "candidates": [{"path": str(root), "kind": "desktop-managed"}],
            }
            with self.assertRaisesRegex(RuntimeError, "will not guess another Python executable"):
                comfy_manager.launch_comfyui(str(root), report)

    def test_managed_install_never_falls_back_to_an_unverified_python(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary) / "ComfyManaged"
            (root / "main.py").write_text("# managed", encoding="utf-8")
            python = root / ".venv" / "Scripts"
            python.mkdir(parents=True)
            (python / "python.exe").write_bytes(b"placeholder")
            report = {
                "desktop_app_path": None,
                "candidates": [{"path": str(root), "kind": "desktop-managed"}],
            }
            with self.assertRaisesRegex(RuntimeError, "will not guess another Python executable"):
                comfy_manager.launch_comfyui(str(root), report)

    def test_corrupt_manifest_is_ignored(self):
        with tempfile.TemporaryDirectory() as temporary:
            appdata = Path(temporary) / "AppData"
            manifest = appdata / "Comfy Desktop" / "installations.json"
            manifest.parent.mkdir(parents=True)
            manifest.write_text("{broken", encoding="utf-8")
            self.assertEqual(
                comfy_manager._official_installation_paths({"APPDATA": str(appdata)}),
                [],
            )

    def test_runner_selection_matches_gpu_vendor(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            for name in ("run_nvidia_gpu.bat", "run_amd_gpu.bat", "run_cpu.bat"):
                (root / name).write_text("@echo off", encoding="utf-8")
            self.assertEqual(comfy_manager._portable_runner(root, "nvidia").name, "run_nvidia_gpu.bat")
            self.assertEqual(comfy_manager._portable_runner(root, "amd").name, "run_amd_gpu.bat")
            self.assertEqual(comfy_manager._portable_runner(root, "cpu").name, "run_cpu.bat")
            self.assertIsNone(comfy_manager._portable_runner(root, "unknown"))


if __name__ == "__main__":
    unittest.main()
