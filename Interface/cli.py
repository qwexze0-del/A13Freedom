"""Command-line interface for A13 Freedom host diagnostics."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
from typing import Sequence

from DeviceInfo.host_probe import DeviceProbeModule, HostEnvironmentModule
from Diagnostics.logger import DiagnosticLogger
from Modules.registry import ModuleContext, ModuleRegistry
from Shared.models import ModuleResult
from SystemAnalysis.modules import CrashReportAnalysisModule, MachOAnalysisModule


def build_default_registry() -> ModuleRegistry:
    """Create and populate the default module registry."""
    registry = ModuleRegistry()
    registry.register(HostEnvironmentModule())
    registry.register(DeviceProbeModule())
    registry.register(MachOAnalysisModule())
    registry.register(CrashReportAnalysisModule())
    return registry


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="a13freedom",
        description="A13 Freedom — Stage 1 Windows Host & iOS Diagnostics CLI",
    )
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("list", help="List available research modules")

    run_parser = sub.add_parser("run", help="Execute one or all research modules")
    target = run_parser.add_mutually_exclusive_group(required=True)
    target.add_argument("--module", help="Name of a single module to run")
    target.add_argument("--all", action="store_true", help="Run all registered modules")
    run_parser.add_argument("--udid", help="Optional target device UDID")
    run_parser.add_argument("--file", type=Path, help="Optional input file for analysis modules")
    run_parser.add_argument("--pull-latest", action="store_true", help="Pull latest .ips report over USB")
    run_parser.add_argument("--export", type=Path, help="Save JSON report to file")
    return parser


def _print_results(results: list[ModuleResult]) -> None:
    print("\n=== A13 Freedom Execution Summary ===")
    for res in results:
        print(f"\n[{res.status.upper()}] {res.module_name}: {res.summary}")
        if res.warnings:
            for warn in res.warnings:
                print(f"  ! {warn}")
        print(json.dumps(res.data, indent=2, ensure_ascii=False))


def main(argv: Sequence[str] | None = None, workspace_root: Path | None = None) -> int:
    """CLI entry point; returns 0 when no module reports status='error'."""
    parser = _build_parser()
    args = parser.parse_args(argv)
    root = workspace_root or Path(__file__).resolve().parent.parent
    registry = build_default_registry()

    if args.command == "list":
        for mod in registry.list_modules():
            dev_flag = "USB device" if mod.requires_device else "Host only"
            print(f"- {mod.name:<14} [{dev_flag}] {mod.description}")
        return 0

    logger = DiagnosticLogger(log_file=root / "logs" / "a13freedom.jsonl", echo=True)
    context = ModuleContext(
        workspace_root=root,
        logger=logger,
        udid=args.udid,
        target_file=args.file,
        pull_latest=args.pull_latest,
    )

    if args.all:
        results = registry.run_all(context)
    else:
        results = [registry.run_module(args.module, context)]

    _print_results(results)

    if args.export:
        args.export.parent.mkdir(parents=True, exist_ok=True)
        payload = [r.to_dict() for r in results]
        args.export.write_text(json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8")
        print(f"\nReport exported to: {args.export}")

    has_errors = any(r.status == "error" for r in results)
    return 1 if has_errors else 0
