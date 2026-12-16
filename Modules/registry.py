"""Contract and registry for modular A13 Freedom research components."""

from __future__ import annotations

from abc import ABC, abstractmethod
from dataclasses import dataclass
from pathlib import Path

from Diagnostics.logger import DiagnosticLogger
from Shared.models import ModuleResult


@dataclass
class ModuleContext:
    """Runtime dependencies passed to every executing module."""

    workspace_root: Path
    logger: DiagnosticLogger
    udid: str | None = None
    target_file: Path | None = None
    pull_latest: bool = False


class ResearchModule(ABC):
    """Base interface implemented by all A13 Freedom modules."""

    name: str
    description: str
    requires_device: bool = False

    @abstractmethod
    def run(self, context: ModuleContext) -> ModuleResult:
        """Execute the module and return a structured result."""


class ModuleRegistry:
    """Stores and executes registered research modules by name."""

    def __init__(self) -> None:
        self._modules: dict[str, ResearchModule] = {}

    def register(self, module: ResearchModule) -> None:
        """Register a module instance, rejecting duplicate names."""
        if module.name in self._modules:
            raise ValueError(f"Module '{module.name}' is already registered.")
        self._modules[module.name] = module

    def list_modules(self) -> list[ResearchModule]:
        """Return all registered modules in registration order."""
        return list(self._modules.values())

    def get(self, name: str) -> ResearchModule:
        """Look up a registered module by name."""
        if name not in self._modules:
            available = ", ".join(self._modules) or "<none>"
            raise KeyError(f"Unknown module '{name}'. Available: {available}")
        return self._modules[name]

    def run_module(self, name: str, context: ModuleContext) -> ModuleResult:
        """Run a single module with unified logging and error capture."""
        module = self.get(name)
        context.logger.info(module.name, f"Starting module: {module.description}")
        try:
            result = module.run(context)
        except Exception as exc:  # pragma: no cover - defensive boundary
            context.logger.error(module.name, f"Unhandled module failure: {exc}")
            return ModuleResult(
                module_name=module.name,
                status="error",
                summary=f"Unhandled exception: {exc}",
            )
        context.logger.info(module.name, f"Completed with status={result.status}")
        return result

    def run_all(self, context: ModuleContext) -> list[ModuleResult]:
        """Execute all registered modules sequentially."""
        return [self.run_module(name, context) for name in self._modules]
