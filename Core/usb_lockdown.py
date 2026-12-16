"""Shared usbmuxd/lockdownd connection helpers with Windows SavePairRecord workaround."""

from __future__ import annotations

import inspect
from typing import Any


async def maybe_await(value: Any) -> Any:
    """Resolve synchronous values and awaitable coroutines uniformly."""
    if inspect.isawaitable(value):
        return await value
    return value


async def select_usb_device(list_devices_fn: Any, udid: str | None = None) -> tuple[str, str] | None:
    """Return (serial, connection_type) for the requested or first attached device."""
    devices = await maybe_await(list_devices_fn())
    if not devices:
        return None

    selected = devices[0]
    if udid:
        matching = [d for d in devices if getattr(d, "serial", None) == udid]
        if not matching:
            raise LookupError(f"Device with UDID {udid} not found.")
        selected = matching[0]

    serial = str(getattr(selected, "serial", "unknown"))
    conn_type = str(getattr(selected, "connection_type", "USB"))
    return serial, conn_type


async def connect_lockdown(create_usbmux_fn: Any, serial: str) -> Any:
    """Open a lockdown client, handling Windows Apple usbmuxd SavePairRecord rejections."""
    # Try cached/existing pair record first; on Windows, Apple's usbmuxd rejects
    # SavePairRecord (Number: 22) even after the local plist in ~/.pymobiledevice3
    # has been written during autopair.
    try:
        return await maybe_await(create_usbmux_fn(serial=serial, autopair=False))
    except Exception:
        try:
            return await maybe_await(create_usbmux_fn(serial=serial, autopair=True))
        except Exception as exc:
            if "SavePairRecord" not in str(exc):
                raise
            return await maybe_await(create_usbmux_fn(serial=serial, autopair=False))
