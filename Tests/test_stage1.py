"""Unit tests for Stage 1 A13 Freedom infrastructure."""

from __future__ import annotations

import asyncio
import json
import tempfile
import unittest
from pathlib import Path

from DeviceInfo.host_probe import HostEnvironmentModule, _extract_snapshot, _fetch_lockdown_values
from Diagnostics.logger import DiagnosticLogger
from Interface.cli import build_default_registry, main
from Modules.registry import ModuleContext, ModuleRegistry, ResearchModule
from Shared.models import ModuleResult


class _DummyModule(ResearchModule):
    name = "dummy"
    description = "Test module"
    requires_device = False

    def run(self, context: ModuleContext) -> ModuleResult:
        context.logger.info(self.name, "Inside dummy module")
        return ModuleResult(module_name=self.name, status="ok", summary="Done", data={"ok": True})


class Stage1Tests(unittest.TestCase):
    def test_logger_writes_jsonl(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            log_path = Path(tmp) / "logs" / "events.jsonl"
            logger = DiagnosticLogger(log_file=log_path, echo=False)
            logger.info("test", "hello", {"k": 1})

            self.assertEqual(len(logger.events), 1)
            lines = log_path.read_text(encoding="utf-8").splitlines()
            self.assertEqual(len(lines), 1)
            record = json.loads(lines[0])
            self.assertEqual(record["level"], "INFO")
            self.assertEqual(record["details"]["k"], 1)

    def test_registry_executes_module(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            registry = ModuleRegistry()
            registry.register(_DummyModule())
            logger = DiagnosticLogger(echo=False)
            ctx = ModuleContext(workspace_root=Path(tmp), logger=logger)
            results = registry.run_all(ctx)
            self.assertEqual(len(results), 1)
            self.assertEqual(results[0].status, "ok")
            self.assertTrue(results[0].data["ok"])

    def test_snapshot_matches_iphone11(self) -> None:
        snap = _extract_snapshot(
            serial="00008030-TEST",
            connection_type="USB",
            values={
                "DeviceName": "Test iPhone 11",
                "ProductType": "iPhone12,1",
                "HardwareModel": "N104AP",
                "ProductVersion": "26.3.1",
                "BuildVersion": "23D8133",
                "CPUArchitecture": "arm64e",
            },
        )
        self.assertTrue(snap.matches_target_hardware())
        self.assertEqual(snap.cpu_architecture, "arm64e")

    def test_cli_list_and_host_env(self) -> None:
        registry = build_default_registry()
        names = [m.name for m in registry.list_modules()]
        self.assertIn("host_env", names)
        self.assertIn("device_info", names)

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            code = main(["run", "--module", "host_env"], workspace_root=root)
            self.assertEqual(code, 0)
            self.assertIsInstance(HostEnvironmentModule().name, str)

    def test_async_lockdown_helper(self) -> None:
        class FakeMuxDevice:
            serial = "00008030-MOCK"
            connection_type = "USB"

        class FakeLockdown:
            def __init__(self) -> None:
                self.closed = False

            async def get_value(self) -> dict[str, object]:
                return {
                    "DeviceName": "Mock iPhone 11",
                    "ProductType": "iPhone12,1",
                    "ProductVersion": "26.3.1",
                }

            async def get_developer_mode_status(self) -> bool:
                return True

            async def close(self) -> None:
                self.closed = True

        fake_lockdown = FakeLockdown()

        async def fake_list() -> list[FakeMuxDevice]:
            return [FakeMuxDevice()]

        async def fake_create(serial: str | None = None, autopair: bool = True) -> FakeLockdown:
            self.assertEqual(serial, "00008030-MOCK")
            self.assertFalse(autopair)
            return fake_lockdown

        serial, conn_type, values, dev_mode = asyncio.run(_fetch_lockdown_values(fake_list, fake_create, None))
        self.assertEqual(serial, "00008030-MOCK")
        self.assertEqual(conn_type, "USB")
        self.assertEqual(values["ProductType"], "iPhone12,1")
        self.assertTrue(dev_mode)
        self.assertTrue(fake_lockdown.closed)


if __name__ == "__main__":
    unittest.main()
