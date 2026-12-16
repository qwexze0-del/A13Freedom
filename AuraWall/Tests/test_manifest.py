"""Manifest checks for AuraWall iOS project."""

from __future__ import annotations

import plistlib
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


class AuraWallManifestTests(unittest.TestCase):
    def test_required_files_exist(self) -> None:
        required = [
            "project.yml",
            "../.github/workflows/build-aurawall.yml",
            "Sources/AuraWallApp.swift",
            "Sources/ContentView.swift",
            "Sources/WallpaperModels.swift",
            "Sources/WallpaperRenderer.swift",
            "Sources/LivePhotoExporter.swift",
            "Resources/Info.plist",
        ]
        for rel in required:
            self.assertTrue((ROOT / rel).is_file(), f"Missing file: {rel}")

    def test_info_plist_photo_permissions(self) -> None:
        data = plistlib.loads((ROOT / "Resources/Info.plist").read_bytes())
        self.assertEqual(data["CFBundleDisplayName"], "AuraWall")
        self.assertIn("NSPhotoLibraryAddUsageDescription", data)
        self.assertIn("NSPhotoLibraryUsageDescription", data)


if __name__ == "__main__":
    unittest.main()
