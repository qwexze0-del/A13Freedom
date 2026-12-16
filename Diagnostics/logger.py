"""Structured console and JSON-lines logger for A13 Freedom."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

from Shared.models import DiagnosticEvent


class DiagnosticLogger:
    """Records diagnostic events to memory, console, and an append-only JSONL file."""

    def __init__(self, log_file: Path | None = None, echo: bool = True) -> None:
        self._log_file = log_file
        self._echo = echo
        self._events: list[DiagnosticEvent] = []
        if self._log_file is not None:
            self._log_file.parent.mkdir(parents=True, exist_ok=True)

    @property
    def events(self) -> list[DiagnosticEvent]:
        """Return a shallow copy of recorded diagnostic events."""
        return list(self._events)

    def log(
        self,
        level: str,
        source: str,
        message: str,
        details: dict[str, Any] | None = None,
    ) -> DiagnosticEvent:
        """Create, store, optionally print, and persist a diagnostic event."""
        event = DiagnosticEvent(
            level=level.upper(),
            source=source,
            message=message,
            details=details or {},
        )
        self._events.append(event)

        if self._echo:
            print(f"[{event.level}] {event.source}: {event.message}")

        if self._log_file is not None:
            with self._log_file.open("a", encoding="utf-8") as fh:
                fh.write(json.dumps(event.to_dict(), ensure_ascii=False) + "\n")

        return event

    def info(self, source: str, message: str, details: dict[str, Any] | None = None) -> DiagnosticEvent:
        return self.log("INFO", source, message, details)

    def warning(self, source: str, message: str, details: dict[str, Any] | None = None) -> DiagnosticEvent:
        return self.log("WARNING", source, message, details)

    def error(self, source: str, message: str, details: dict[str, Any] | None = None) -> DiagnosticEvent:
        return self.log("ERROR", source, message, details)
