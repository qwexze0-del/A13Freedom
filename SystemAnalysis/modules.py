"""ResearchModule implementations for Stage 2 SystemAnalysis."""

from __future__ import annotations

import asyncio
from pathlib import Path

from Modules.registry import ModuleContext, ResearchModule
from Shared.models import ModuleResult
from SystemAnalysis.ips_parser import collect_usb_ips_reports, parse_ips_file
from SystemAnalysis.macho_parser import parse_macho_file


class MachOAnalysisModule(ResearchModule):
    """Static analyzer for 64-bit Mach-O, Universal binaries, and code signatures."""

    name = "macho_inspect"
    description = "Inspect Mach-O headers, ARM64e slices, segments, dylibs, and LC_CODE_SIGNATURE"
    requires_device = False

    def run(self, context: ModuleContext) -> ModuleResult:
        target = context.target_file
        if target is None:
            return ModuleResult(
                module_name=self.name,
                status="warning",
                summary="No binary specified. Pass --file <path-to-macho> to inspect a Mach-O file.",
                warnings=["Укажите путь к локальному Mach-O файлу через флаг --file."],
            )

        if not target.exists() or not target.is_file():
            return ModuleResult(
                module_name=self.name,
                status="error",
                summary=f"Target file not found: {target}",
            )

        try:
            report = parse_macho_file(target)
        except Exception as exc:
            return ModuleResult(
                module_name=self.name,
                status="error",
                summary=f"Failed to parse Mach-O file: {exc}",
            )

        context.logger.info(
            self.name,
            f"Parsed {target.name}: {len(report.slices)} slice(s), universal={report.is_universal}",
        )
        return ModuleResult(
            module_name=self.name,
            status="ok",
            summary=f"Parsed Mach-O binary {target.name} ({len(report.slices)} slice(s)).",
            data=report.to_dict(),
        )


class CrashReportAnalysisModule(ResearchModule):
    """Lists/pulls iOS .ips reports over USB or parses a local .ips report."""

    name = "ips_analyze"
    description = "List/pull iOS .ips crash reports over USB or analyze a local .ips file"
    requires_device = False

    def run(self, context: ModuleContext) -> ModuleResult:
        if context.target_file is not None:
            if not context.target_file.exists():
                return ModuleResult(
                    module_name=self.name,
                    status="error",
                    summary=f"IPS file not found: {context.target_file}",
                )
            try:
                summary = parse_ips_file(context.target_file)
            except Exception as exc:
                return ModuleResult(
                    module_name=self.name,
                    status="error",
                    summary=f"Failed to parse .ips report: {exc}",
                )
            return ModuleResult(
                module_name=self.name,
                status="ok",
                summary=f"Parsed local .ips report {context.target_file.name}.",
                data={"report": summary.to_dict()},
            )

        out_dir = context.workspace_root / "reports" / "crash_logs"
        try:
            usb_result = asyncio.run(
                collect_usb_ips_reports(
                    udid=context.udid,
                    output_dir=out_dir,
                    pull_latest=context.pull_latest,
                )
            )
        except Exception as exc:
            return ModuleResult(
                module_name=self.name,
                status="error",
                summary=f"Failed to query device crash reports: {exc}",
            )

        if usb_result.get("status") == "no_device":
            return ModuleResult(
                module_name=self.name,
                status="warning",
                summary="No iOS device connected; pass --file <report.ips> or connect iPhone via USB.",
                warnings=["Подключите iPhone по USB или укажите локальный файл --file <path.ips>."],
            )

        return ModuleResult(
            module_name=self.name,
            status="ok",
            summary=(
                f"Found {usb_result['ips_count']} .ips report(s) on device "
                f"({usb_result['total_entries']} total entries)."
            ),
            data=usb_result,
        )
