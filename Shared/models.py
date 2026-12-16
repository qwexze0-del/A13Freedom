"""Shared data models exchanged across A13 Freedom modules."""

from __future__ import annotations

import json
from dataclasses import asdict, dataclass, field
from datetime import datetime, timezone
from typing import Any


def utc_now_iso() -> str:
    """Return current UTC timestamp in ISO-8601 format."""
    return datetime.now(timezone.utc).isoformat()


@dataclass
class DiagnosticEvent:
    """Single structured diagnostic log event."""

    level: str
    source: str
    message: str
    details: dict[str, Any] = field(default_factory=dict)
    timestamp: str = field(default_factory=utc_now_iso)

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)


@dataclass
class DeviceSnapshot:
    """Read-only telemetry collected from a connected iOS device via lockdownd."""

    udid: str
    device_name: str
    product_type: str
    hardware_model: str
    product_version: str
    build_version: str
    cpu_architecture: str
    connection_type: str
    developer_mode_enabled: bool | None = None
    password_protected: bool | None = None
    extra: dict[str, Any] = field(default_factory=dict)
    collected_at: str = field(default_factory=utc_now_iso)

    def matches_target_hardware(self) -> bool:
        """Check whether the connected device matches iPhone 11 (iPhone12,1)."""
        return self.product_type == "iPhone12,1"

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)


@dataclass
class ModuleResult:
    """Standard execution result returned by every ResearchModule."""

    module_name: str
    status: str  # "ok", "warning", "error"
    summary: str
    data: dict[str, Any] = field(default_factory=dict)
    warnings: list[str] = field(default_factory=list)
    executed_at: str = field(default_factory=utc_now_iso)

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)

    def to_json(self, indent: int = 2) -> str:
        return json.dumps(self.to_dict(), indent=indent, ensure_ascii=False)
