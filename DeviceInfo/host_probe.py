"""Windows host check and read-only iOS USB device probe via pymobiledevice3."""

from __future__ import annotations

import asyncio
import importlib.util
import inspect
import platform
import shutil
import subprocess
import sys
from typing import Any

from Modules.registry import ModuleContext, ResearchModule
from Shared.constants import TARGET_DEVICE
from Shared.models import DeviceSnapshot, ModuleResult


def _find_git_executable() -> str | None:
    """Locate git on PATH or at the standard Windows installation directory."""
    on_path = shutil.which("git")
    if on_path:
        return on_path
    default_win = shutil.which(r"C:\Program Files\Git\cmd\git.exe")
    return default_win


def _query_apple_service_status() -> str:
    """Query the Windows Apple Mobile Device service state without elevation."""
    if platform.system() != "Windows":
        return "not-windows"

    last_state = "not-installed-or-renamed"
    for service_name in ("Apple Mobile Device Service", "Apple Mobile Device"):
        try:
            proc = subprocess.run(
                ["sc", "query", service_name],
                capture_output=True,
                text=True,
                timeout=5,
                check=False,
            )
        except OSError as exc:
            return f"unavailable ({exc})"

        output = proc.stdout + proc.stderr
        if "RUNNING" in output:
            return "running"
        if "STOPPED" in output:
            last_state = "stopped"

    return last_state


class HostEnvironmentModule(ResearchModule):
    """Verifies Windows host prerequisites for A13 Freedom."""

    name = "host_env"
    description = "Verify Windows OS, Python, Git, Apple driver, and pymobiledevice3 availability"
    requires_device = False

    def run(self, context: ModuleContext) -> ModuleResult:
        git_path = _find_git_executable()
        pymobile_installed = importlib.util.find_spec("pymobiledevice3") is not None
        apple_service = _query_apple_service_status()

        warnings: list[str] = []
        if git_path is None:
            warnings.append("Git не найден в PATH.")
        if not pymobile_installed:
            warnings.append("Пакет pymobiledevice3 не установлен (pip install -r requirements.txt).")
        if apple_service not in ("running", "not-windows"):
            warnings.append(f"Служба Apple Mobile Device: {apple_service}. Убедитесь, что iTunes/Apple Devices работает.")

        data = {
            "os": platform.platform(),
            "python_version": sys.version.split()[0],
            "python_executable": sys.executable,
            "git_executable": git_path,
            "apple_mobile_device_service": apple_service,
            "pymobiledevice3_installed": pymobile_installed,
            "target_reference": {
                "device": TARGET_DEVICE.marketing_name,
                "product_type": TARGET_DEVICE.product_type,
                "soc": f"{TARGET_DEVICE.soc_name} ({TARGET_DEVICE.soc_codename})",
                "target_ios": TARGET_DEVICE.target_ios,
            },
        }
        status = "ok" if not warnings else "warning"
        summary = "Host environment ready." if not warnings else "Host environment has missing prerequisites."
        return ModuleResult(
            module_name=self.name,
            status=status,
            summary=summary,
            data=data,
            warnings=warnings,
        )


def _extract_snapshot(serial: str, connection_type: str, values: dict[str, Any]) -> DeviceSnapshot:
    """Map raw lockdownd dictionary keys into a typed DeviceSnapshot."""
    tracked_keys = {
        "DeviceName",
        "ProductType",
        "HardwareModel",
        "ProductVersion",
        "BuildVersion",
        "CPUArchitecture",
        "PasswordProtected",
        "DeviceClass",
        "BoardId",
        "ChipID",
        "UniqueChipID",
        "TimeZone",
    }
    extra = {k: values[k] for k in sorted(tracked_keys) if k in values}

    return DeviceSnapshot(
        udid=serial,
        device_name=str(values.get("DeviceName", "Unknown")),
        product_type=str(values.get("ProductType", "Unknown")),
        hardware_model=str(values.get("HardwareModel", "Unknown")),
        product_version=str(values.get("ProductVersion", "Unknown")),
        build_version=str(values.get("BuildVersion", "Unknown")),
        cpu_architecture=str(values.get("CPUArchitecture", "Unknown")),
        connection_type=connection_type,
        password_protected=values.get("PasswordProtected"),
        extra=extra,
    )


async def _maybe_await(value: Any) -> Any:
    """Resolve both synchronous values and awaitable coroutines."""
    if inspect.isawaitable(value):
        return await value
    return value


async def _fetch_lockdown_values(
    list_devices_fn: Any,
    create_usbmux_fn: Any,
    udid: str | None,
) -> tuple[str, str, dict[str, Any]] | tuple[str, str, str]:
    """Query usbmuxd and lockdownd for device identity and read-only values."""
    devices = await _maybe_await(list_devices_fn())
    if not devices:
        return ("none", "", {})

    selected = devices[0]
    if udid:
        matching = [d for d in devices if getattr(d, "serial", None) == udid]
        if not matching:
            return ("missing_udid", udid, {})
        selected = matching[0]

    serial = str(getattr(selected, "serial", "unknown"))
    conn_type = str(getattr(selected, "connection_type", "USB"))

    # Try reusing an existing local/usbmux pair record first; on Windows, Apple's
    # proprietary usbmuxd rejects SavePairRecord (Number: 22) even after the local
    # cache plist in ~/.pymobiledevice3 has been written during autopair.
    try:
        lockdown = await _maybe_await(create_usbmux_fn(serial=serial, autopair=False))
    except Exception:
        try:
            lockdown = await _maybe_await(create_usbmux_fn(serial=serial, autopair=True))
        except Exception as exc:
            if "SavePairRecord" not in str(exc):
                raise
            lockdown = await _maybe_await(create_usbmux_fn(serial=serial, autopair=False))

    try:
        if hasattr(lockdown, "get_value"):
            raw_values = await _maybe_await(lockdown.get_value())
        else:
            raw_values = getattr(lockdown, "all_values", {})
        return (serial, conn_type, dict(raw_values))
    finally:
        close_fn = getattr(lockdown, "close", None)
        if callable(close_fn):
            await _maybe_await(close_fn())


class DeviceProbeModule(ResearchModule):
    """Connects to an attached iOS device via usbmuxd/lockdownd and collects read-only info."""

    name = "device_info"
    description = "Collect read-only iOS device telemetry over USB (lockdownd)"
    requires_device = True

    def run(self, context: ModuleContext) -> ModuleResult:
        try:
            from pymobiledevice3.lockdown import create_using_usbmux
            from pymobiledevice3.usbmux import list_devices
        except ImportError:
            return ModuleResult(
                module_name=self.name,
                status="error",
                summary="pymobiledevice3 is not installed.",
                warnings=["Установите зависимости: pip install -r requirements.txt"],
            )

        try:
            serial, conn_type, values = asyncio.run(
                _fetch_lockdown_values(list_devices, create_using_usbmux, context.udid)
            )
        except Exception as exc:
            return ModuleResult(
                module_name=self.name,
                status="error",
                summary=f"USB / Lockdown query failed: {exc}",
                warnings=[
                    "Проверьте кабель USB, службу Apple Mobile Device и подтвердите 'Доверять этому компьютеру' на iPhone."
                ],
            )

        if serial == "none":
            return ModuleResult(
                module_name=self.name,
                status="warning",
                summary="No iOS devices detected over USB.",
                warnings=["Подключите iPhone 11 по USB, разблокируйте экран и нажмите 'Доверять этому компьютеру'."],
            )

        if serial == "missing_udid":
            return ModuleResult(
                module_name=self.name,
                status="error",
                summary=f"Device with UDID {conn_type} not found.",
            )

        snapshot = _extract_snapshot(serial=serial, connection_type=conn_type, values=values)
        warnings: list[str] = []
        if not snapshot.matches_target_hardware():
            warnings.append(
                f"Подключено устройство {snapshot.product_type}, ожидался {TARGET_DEVICE.product_type} (iPhone 11)."
            )
        if snapshot.product_version != TARGET_DEVICE.target_ios:
            warnings.append(
                f"Версия iOS на устройстве: {snapshot.product_version} (целевой профиль: {TARGET_DEVICE.target_ios})."
            )

        context.logger.info(
            self.name,
            f"Detected {snapshot.device_name} ({snapshot.product_type}) running iOS {snapshot.product_version}",
        )
        return ModuleResult(
            module_name=self.name,
            status="ok" if not warnings else "warning",
            summary=f"Collected snapshot for {snapshot.device_name} ({snapshot.product_type}, iOS {snapshot.product_version}).",
            data={"snapshot": snapshot.to_dict()},
            warnings=warnings,
        )
