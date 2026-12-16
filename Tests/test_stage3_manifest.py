"""Structural consistency checks for Stage 3 iOS project files."""

from __future__ import annotations

import plistlib
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


class Stage3ManifestTests(unittest.TestCase):
    def test_required_ios_sources_exist(self) -> None:
        required = [
            "project.yml",
            ".github/workflows/build-ios.yml",
            "Core/A13CoreBridge.h",
            "Core/A13CoreBridge.c",
            "Core/A13ObjCBridge.h",
            "Core/A13ObjCBridge.m",
            "Core/A13Freedom-Bridging-Header.h",
            "Shared/FreedomModels.swift",
            "Diagnostics/FreedomLogger.swift",
            "Modules/FreedomModule.swift",
            "DeviceInfo/DeviceInfoModule.swift",
            "SystemAnalysis/ProcessAnalysisModule.swift",
            "SecurityResearch/SandboxAndSigningProbeModule.swift",
            "Interface/A13FreedomApp.swift",
            "Interface/ContentView.swift",
            "Interface/Info.plist",
        ]
        for rel in required:
            self.assertTrue((ROOT / rel).is_file(), f"Missing iOS file: {rel}")

    def test_info_plist_valid(self) -> None:
        plist_data = plistlib.loads((ROOT / "Interface/Info.plist").read_bytes())
        self.assertEqual(plist_data["CFBundleDisplayName"], "A13 Freedom")
        self.assertIn("UILaunchScreen", plist_data)

    def test_bridging_header_imports_match(self) -> None:
        header = (ROOT / "Core/A13Freedom-Bridging-Header.h").read_text(encoding="utf-8")
        self.assertIn('#import "A13CoreBridge.h"', header)
        self.assertIn('#import "A13ObjCBridge.h"', header)


if __name__ == "__main__":
    unittest.main()
