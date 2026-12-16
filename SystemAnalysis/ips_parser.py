"""Parser and USB collector for modern iOS .ips crash and analytics reports."""

from __future__ import annotations

import json
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Any

from Core.usb_lockdown import connect_lockdown, maybe_await, select_usb_device


@dataclass
class IpsSummary:
    """Structured summary of an iOS .ips JSON or hybrid text report."""

    source: str
    report_format: str = "json_body"
    app_name: str | None = None
    bug_type: str | None = None
    os_version: str | None = None
    incident_id: str | None = None
    capture_time: str | None = None
    proc_name: str | None = None
    proc_path: str | None = None
    cpu_type: str | None = None
    event: str | None = None
    shared_cache: str | None = None
    exception_type: str | None = None
    exception_signal: str | None = None
    exception_subtype: str | None = None
    termination_namespace: str | None = None
    termination_code: Any = None
    termination_indicator: str | None = None
    faulting_thread: int | None = None
    top_frames: list[dict[str, Any]] = field(default_factory=list)
    used_images_count: int = 0
    image_arches: dict[str, int] = field(default_factory=dict)

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)


def _split_ips_sections(text: str) -> tuple[dict[str, Any], dict[str, Any], str]:
    """Decode the JSON header and either JSON body or plain-text body of an .ips file."""
    stripped = text.lstrip()
    if not stripped.startswith("{"):
        raise ValueError("File does not start with a JSON header (.ips v2 expected).")

    decoder = json.JSONDecoder()
    header, end_idx = decoder.raw_decode(stripped)
    if not isinstance(header, dict):
        raise ValueError("Invalid .ips header JSON object.")

    remainder = stripped[end_idx:].lstrip()
    if remainder.startswith("{"):
        parsed_body, _ = decoder.raw_decode(remainder)
        if isinstance(parsed_body, dict):
            return header, parsed_body, ""
    return header, {}, remainder


def _parse_text_body_fields(text: str) -> dict[str, str]:
    """Extract top-level 'Key: Value' metadata from non-JSON .ips resource reports."""
    fields: dict[str, str] = {}
    for line in text.splitlines()[:40]:
        if ":" not in line or line.startswith((" ", "\t")):
            continue
        key, value = line.split(":", 1)
        clean_key = key.strip()
        clean_val = value.strip()
        if clean_key and clean_val and clean_key not in fields:
            fields[clean_key] = clean_val
    return fields


def parse_ips_text(text: str, source: str = "<memory>") -> IpsSummary:
    """Parse an iOS .ips report string (JSON body or hybrid text body) into IpsSummary."""
    header, body, text_body = _split_ips_sections(text)

    if text_body and not body:
        kv = _parse_text_body_fields(text_body)
        return IpsSummary(
            source=source,
            report_format="text_body",
            app_name=header.get("app_name") or kv.get("Command"),
            bug_type=str(header.get("bug_type")) if header.get("bug_type") is not None else None,
            os_version=header.get("os_version") or kv.get("OS Version"),
            incident_id=header.get("incident_id") or kv.get("Incident Identifier"),
            capture_time=header.get("timestamp") or kv.get("Date/Time"),
            proc_name=kv.get("Command") or header.get("name"),
            proc_path=kv.get("Path"),
            cpu_type=kv.get("Architecture"),
            event=kv.get("Event"),
            shared_cache=kv.get("Shared Cache"),
        )

    exception = body.get("exception") if isinstance(body.get("exception"), dict) else {}
    termination = body.get("termination") if isinstance(body.get("termination"), dict) else {}
    used_images = body.get("usedImages") if isinstance(body.get("usedImages"), list) else []

    arch_counts: dict[str, int] = {}
    for img in used_images:
        if isinstance(img, dict):
            arch = str(img.get("arch", "unknown"))
            arch_counts[arch] = arch_counts.get(arch, 0) + 1

    fault_idx = body.get("faultingThread")
    top_frames: list[dict[str, Any]] = []
    threads = body.get("threads") if isinstance(body.get("threads"), list) else []
    if isinstance(fault_idx, int) and 0 <= fault_idx < len(threads):
        frames = threads[fault_idx].get("frames", [])
        if isinstance(frames, list):
            for frame in frames[:10]:
                if not isinstance(frame, dict):
                    continue
                img_idx = frame.get("imageIndex")
                img_name = None
                if isinstance(img_idx, int) and 0 <= img_idx < len(used_images):
                    img_name = used_images[img_idx].get("name")
                top_frames.append(
                    {
                        "image": img_name,
                        "symbol": frame.get("symbol"),
                        "imageOffset": frame.get("imageOffset"),
                    }
                )

    return IpsSummary(
        source=source,
        report_format="json_body",
        app_name=header.get("app_name") or body.get("procName"),
        bug_type=str(header.get("bug_type")) if header.get("bug_type") is not None else None,
        os_version=header.get("os_version"),
        incident_id=header.get("incident_id"),
        capture_time=body.get("captureTime") or header.get("timestamp"),
        proc_name=body.get("procName"),
        proc_path=body.get("procPath"),
        cpu_type=body.get("cpuType"),
        exception_type=exception.get("type"),
        exception_signal=exception.get("signal"),
        exception_subtype=exception.get("subtype"),
        termination_namespace=termination.get("namespace"),
        termination_code=termination.get("code"),
        termination_indicator=termination.get("indicator"),
        faulting_thread=fault_idx if isinstance(fault_idx, int) else None,
        top_frames=top_frames,
        used_images_count=len(used_images),
        image_arches=arch_counts,
    )


def parse_ips_file(path: Path) -> IpsSummary:
    """Read and parse a local .ips report file."""
    return parse_ips_text(path.read_text(encoding="utf-8", errors="replace"), source=str(path))


async def collect_usb_ips_reports(
    udid: str | None,
    output_dir: Path,
    pull_latest: bool = False,
) -> dict[str, Any]:
    """List .ips files on a connected device and optionally pull & parse the newest one."""
    from pymobiledevice3.lockdown import create_using_usbmux
    from pymobiledevice3.services.crash_reports import CrashReportsManager
    from pymobiledevice3.usbmux import list_devices

    selection = await select_usb_device(list_devices, udid=udid)
    if selection is None:
        return {"status": "no_device"}

    serial, _conn_type = selection
    lockdown = await connect_lockdown(create_using_usbmux, serial)
    try:
        async with CrashReportsManager(lockdown) as cr:
            entries = await maybe_await(cr.ls("/", depth=2))
            ips_entries = sorted(e for e in entries if e.lower().endswith(".ips"))
            pulled_file: Path | None = None
            parsed_summary: dict[str, Any] | None = None

            if pull_latest and ips_entries:
                latest_remote = ips_entries[-1].lstrip("/")
                output_dir.mkdir(parents=True, exist_ok=True)
                await maybe_await(
                    cr.pull(str(output_dir), entry=latest_remote, erase=False, progress_bar=False)
                )
                candidate = output_dir / latest_remote
                if not candidate.exists():
                    matches = list(output_dir.rglob(Path(latest_remote).name))
                    if matches:
                        candidate = matches[0]
                if candidate.exists():
                    pulled_file = candidate
                    try:
                        parsed_summary = parse_ips_file(candidate).to_dict()
                    except Exception as exc:
                        parsed_summary = {"parse_error": str(exc)}

            return {
                "status": "ok",
                "udid": serial,
                "total_entries": len(entries),
                "ips_count": len(ips_entries),
                "recent_ips": ips_entries[-15:],
                "pulled_file": str(pulled_file) if pulled_file else None,
                "parsed_latest": parsed_summary,
            }
    finally:
        close_fn = getattr(lockdown, "close", None)
        if callable(close_fn):
            await maybe_await(close_fn())
