"""Static 64-bit Mach-O, Universal/Fat, and LC_CODE_SIGNATURE parser."""

from __future__ import annotations

import plistlib
import struct
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Any

# Mach-O magic constants
FAT_MAGIC = 0xCAFEBABE
FAT_CIGAM = 0xBEBAFECA
FAT_MAGIC_64 = 0xCAFEBABF
FAT_CIGAM_64 = 0xBFBAFECA
MH_MAGIC_64 = 0xFEEDFACF
MH_CIGAM_64 = 0xCFFAEDFE

# CPU types & subtypes
CPU_ARCH_ABI64 = 0x01000000
CPU_ARCH_ABI64_32 = 0x02000000
CPU_TYPE_X86_64 = 7 | CPU_ARCH_ABI64
CPU_TYPE_ARM64 = 12 | CPU_ARCH_ABI64
CPU_TYPE_ARM64_32 = 12 | CPU_ARCH_ABI64_32
CPU_SUBTYPE_PTRAUTH_ABI = 0x80000000

# Load commands
LC_REQ_DYLD = 0x80000000
LC_LOAD_DYLIB = 0x0C
LC_ID_DYLIB = 0x0D
LC_LOAD_WEAK_DYLIB = 0x18 | LC_REQ_DYLD
LC_SEGMENT_64 = 0x19
LC_RPATH = 0x1C | LC_REQ_DYLD
LC_CODE_SIGNATURE = 0x1D
LC_REEXPORT_DYLIB = 0x1F | LC_REQ_DYLD
LC_ENCRYPTION_INFO_64 = 0x2C
LC_MAIN = 0x28 | LC_REQ_DYLD
LC_BUILD_VERSION = 0x32

# Code signature blob magics
CSMAGIC_EMBEDDED_SIGNATURE = 0xFADE0CC0
CSMAGIC_CODEDIRECTORY = 0xFADE0C02
CSMAGIC_EMBEDDED_ENTITLEMENTS = 0xFADE7171
CSMAGIC_EMBEDDED_DER_ENTITLEMENTS = 0xFADE7172

FILETYPE_NAMES = {
    0x1: "MH_OBJECT",
    0x2: "MH_EXECUTE",
    0x3: "MH_FVMLIB",
    0x4: "MH_CORE",
    0x5: "MH_PRELOAD",
    0x6: "MH_DYLIB",
    0x7: "MH_DYLINKER",
    0x8: "MH_BUNDLE",
    0xA: "MH_DSYM",
    0xB: "MH_KEXT_BUNDLE",
    0xC: "MH_FILESET",
}

HEADER_FLAGS = {
    0x00000004: "MH_DYLDLINK",
    0x00000080: "MH_TWOLEVEL",
    0x00200000: "MH_PIE",
    0x01000000: "MH_NO_HEAP_EXECUTION",
    0x02000000: "MH_APP_EXTENSION_SAFE",
    0x04000000: "MH_NLIST_OUTOFSYNC_WITH_DYLDINFO",
    0x80000000: "MH_DYLIB_IN_CACHE",
}

PLATFORM_NAMES = {
    1: "macOS",
    2: "iOS",
    3: "tvOS",
    4: "watchOS",
    5: "bridgeOS",
    6: "Mac Catalyst",
    7: "iOS Simulator",
    11: "visionOS",
}

CS_HASH_TYPES = {
    1: "SHA-1",
    2: "SHA-256",
    3: "SHA-256-truncated",
    4: "SHA-384",
}

CS_CD_FLAGS = {
    0x00000001: "host",
    0x00000002: "adhoc",
    0x00000100: "hard",
    0x00000200: "kill",
    0x00000400: "check-expiration",
    0x00000800: "restrict",
    0x00001000: "enforcement",
    0x00002000: "require-lv",
    0x00010000: "runtime",
    0x00020000: "linker-signed",
}

CS_EXECSEG_FLAGS = {
    0x0001: "MAIN_BINARY",
    0x0010: "ALLOW_UNSIGNED",
    0x0020: "DEBUGGER",
    0x0040: "JIT",
    0x0080: "SKIP_LV",
    0x0100: "CAN_LOAD_CDHASH",
    0x0200: "CAN_EXEC_CDHASH",
}


@dataclass
class SegmentInfo:
    name: str
    vmaddr: str
    vmsize: int
    fileoff: int
    filesize: int
    maxprot: str
    initprot: str
    nsects: int


@dataclass
class CodeSignatureInfo:
    offset: int
    size: int
    identifier: str | None = None
    team_id: str | None = None
    hash_type: str | None = None
    flags: list[str] = field(default_factory=list)
    exec_seg_flags: list[str] = field(default_factory=list)
    entitlements: dict[str, Any] = field(default_factory=dict)
    der_entitlements_size: int = 0


@dataclass
class MachOSliceReport:
    offset: int
    size: int
    arch: str
    cputype: str
    cpusubtype: str
    filetype: str
    flags: list[str] = field(default_factory=list)
    platform: str | None = None
    minos: str | None = None
    sdk: str | None = None
    encrypted: bool | None = None
    segments: list[SegmentInfo] = field(default_factory=list)
    linked_dylibs: list[str] = field(default_factory=list)
    rpaths: list[str] = field(default_factory=list)
    code_signature: CodeSignatureInfo | None = None


@dataclass
class MachOFileReport:
    source: str
    file_size: int
    is_universal: bool
    slices: list[MachOSliceReport] = field(default_factory=list)

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)


def _decode_prot(prot: int) -> str:
    return (
        ("r" if prot & 1 else "-")
        + ("w" if prot & 2 else "-")
        + ("x" if prot & 4 else "-")
    )


def _decode_bitmask(value: int, table: dict[int, str]) -> list[str]:
    return [label for bit, label in table.items() if value & bit]


def _decode_version(packed: int) -> str:
    major = (packed >> 16) & 0xFFFF
    minor = (packed >> 8) & 0xFF
    patch = packed & 0xFF
    return f"{major}.{minor}.{patch}"


def _decode_cpu(cputype: int, cpusubtype: int) -> tuple[str, str, str]:
    base_sub = cpusubtype & 0x00FFFFFF
    has_ptrauth = bool(cpusubtype & CPU_SUBTYPE_PTRAUTH_ABI)

    if cputype == CPU_TYPE_ARM64:
        arch = "arm64e" if base_sub == 2 or has_ptrauth else "arm64"
        sub_label = f"{base_sub}" + (" (PTRAUTH_ABI)" if has_ptrauth else "")
        return arch, "CPU_TYPE_ARM64", sub_label
    if cputype == CPU_TYPE_ARM64_32:
        return "arm64_32", "CPU_TYPE_ARM64_32", str(base_sub)
    if cputype == CPU_TYPE_X86_64:
        return "x86_64", "CPU_TYPE_X86_64", str(base_sub)
    return f"0x{cputype:x}", f"0x{cputype:x}", f"0x{cpusubtype:x}"


def _read_cstr(blob: bytes, offset: int) -> str:
    if offset < 0 or offset >= len(blob):
        return ""
    end = blob.find(b"\x00", offset)
    if end == -1:
        end = len(blob)
    return blob[offset:end].decode("utf-8", errors="replace")


def _parse_codedirectory(cd_bytes: bytes, info: CodeSignatureInfo) -> None:
    if len(cd_bytes) < 44:
        return
    _magic, _length, version, flags, _hash_off, ident_off, _n_spec, _n_code, _code_limit, _hash_size, hash_type, _platform, _page_size, _spare2 = struct.unpack(
        ">IIIIIIIII4B I", cd_bytes[:44]
    )
    info.hash_type = CS_HASH_TYPES.get(hash_type, f"unknown({hash_type})")
    info.flags = _decode_bitmask(flags, CS_CD_FLAGS)
    info.identifier = _read_cstr(cd_bytes, ident_off) or None

    if version >= 0x20200 and len(cd_bytes) >= 52:
        team_off = struct.unpack(">I", cd_bytes[48:52])[0]
        if team_off:
            info.team_id = _read_cstr(cd_bytes, team_off) or None

    if version >= 0x20400 and len(cd_bytes) >= 88:
        exec_seg_flags = struct.unpack(">Q", cd_bytes[80:88])[0]
        info.exec_seg_flags = _decode_bitmask(exec_seg_flags, CS_EXECSEG_FLAGS)


def _parse_code_signature(blob: bytes, sig_offset: int, sig_size: int) -> CodeSignatureInfo:
    info = CodeSignatureInfo(offset=sig_offset, size=sig_size)
    if len(blob) < 12:
        return info

    magic, _length, count = struct.unpack(">III", blob[:12])
    if magic != CSMAGIC_EMBEDDED_SIGNATURE or count > 64:
        return info

    for idx in range(count):
        entry_pos = 12 + idx * 8
        if entry_pos + 8 > len(blob):
            break
        _slot_type, slot_off = struct.unpack(">II", blob[entry_pos : entry_pos + 8])
        if slot_off + 8 > len(blob):
            continue
        sub_magic, sub_len = struct.unpack(">II", blob[slot_off : slot_off + 8])
        if sub_len < 8 or slot_off + sub_len > len(blob):
            continue
        sub_data = blob[slot_off : slot_off + sub_len]

        if sub_magic == CSMAGIC_CODEDIRECTORY:
            _parse_codedirectory(sub_data, info)
        elif sub_magic == CSMAGIC_EMBEDDED_ENTITLEMENTS:
            xml_bytes = sub_data[8:]
            try:
                parsed = plistlib.loads(xml_bytes)
                if isinstance(parsed, dict):
                    info.entitlements = parsed
            except Exception:
                info.entitlements = {"_raw_error": "Failed to parse XML entitlements plist"}
        elif sub_magic == CSMAGIC_EMBEDDED_DER_ENTITLEMENTS:
            info.der_entitlements_size = len(sub_data) - 8

    return info


def _parse_slice(data: bytes, slice_offset: int, slice_size: int) -> MachOSliceReport:
    if len(data) < 32:
        raise ValueError("Slice too small for 64-bit Mach-O header.")

    raw_magic = struct.unpack(">I", data[:4])[0]
    if raw_magic == 0xCFFAEDFE:  # little-endian 0xfeedfacf on disk
        endian = "<"
    elif raw_magic == MH_MAGIC_64:
        endian = ">"
    else:
        raise ValueError(f"Unsupported Mach-O magic: 0x{raw_magic:08x}")

    magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, _reserved = struct.unpack(
        f"{endian}IIIIIIII", data[:32]
    )
    if magic != MH_MAGIC_64:
        raise ValueError(f"Expected MH_MAGIC_64, got 0x{magic:08x}")

    arch, cpu_label, sub_label = _decode_cpu(cputype, cpusubtype)
    report = MachOSliceReport(
        offset=slice_offset,
        size=slice_size,
        arch=arch,
        cputype=cpu_label,
        cpusubtype=sub_label,
        filetype=FILETYPE_NAMES.get(filetype, f"0x{filetype:x}"),
        flags=_decode_bitmask(flags, HEADER_FLAGS),
    )

    cursor = 32
    end_cmds = min(len(data), 32 + sizeofcmds)
    for _ in range(ncmds):
        if cursor + 8 > end_cmds:
            break
        cmd, cmdsize = struct.unpack(f"{endian}II", data[cursor : cursor + 8])
        if cmdsize < 8 or cursor + cmdsize > len(data):
            break
        cmd_bytes = data[cursor : cursor + cmdsize]

        if cmd == LC_SEGMENT_64 and len(cmd_bytes) >= 72:
            segname_raw, vmaddr, vmsize, fileoff, filesize, maxprot, initprot, nsects, _segflags = struct.unpack(
                f"{endian}16sQQQQIIII", cmd_bytes[8:72]
            )
            segname = segname_raw.split(b"\x00", 1)[0].decode("utf-8", errors="replace")
            report.segments.append(
                SegmentInfo(
                    name=segname,
                    vmaddr=f"0x{vmaddr:x}",
                    vmsize=vmsize,
                    fileoff=fileoff,
                    filesize=filesize,
                    maxprot=_decode_prot(maxprot),
                    initprot=_decode_prot(initprot),
                    nsects=nsects,
                )
            )
        elif cmd in (LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB, LC_REEXPORT_DYLIB) and len(cmd_bytes) >= 24:
            str_off = struct.unpack(f"{endian}I", cmd_bytes[8:12])[0]
            dylib_name = _read_cstr(cmd_bytes, str_off)
            if dylib_name:
                report.linked_dylibs.append(dylib_name)
        elif cmd == LC_RPATH and len(cmd_bytes) >= 12:
            str_off = struct.unpack(f"{endian}I", cmd_bytes[8:12])[0]
            rpath = _read_cstr(cmd_bytes, str_off)
            if rpath:
                report.rpaths.append(rpath)
        elif cmd == LC_BUILD_VERSION and len(cmd_bytes) >= 24:
            platform_id, minos, sdk, _ntools = struct.unpack(f"{endian}IIII", cmd_bytes[8:24])
            report.platform = PLATFORM_NAMES.get(platform_id, f"platform({platform_id})")
            report.minos = _decode_version(minos)
            report.sdk = _decode_version(sdk)
        elif cmd == LC_ENCRYPTION_INFO_64 and len(cmd_bytes) >= 24:
            _cryptoff, _cryptsize, cryptid, _pad = struct.unpack(f"{endian}IIII", cmd_bytes[8:24])
            report.encrypted = cryptid != 0
        elif cmd == LC_CODE_SIGNATURE and len(cmd_bytes) >= 16:
            sig_off, sig_size = struct.unpack(f"{endian}II", cmd_bytes[8:16])
            if sig_off + sig_size <= len(data):
                report.code_signature = _parse_code_signature(
                    data[sig_off : sig_off + sig_size], sig_off, sig_size
                )

        cursor += cmdsize

    return report


def parse_macho_bytes(data: bytes, source: str = "<memory>") -> MachOFileReport:
    """Parse a 64-bit Mach-O or Universal (Fat) binary from raw bytes."""
    if len(data) < 8:
        raise ValueError("Input is smaller than a valid Mach-O header.")

    be_magic = struct.unpack(">I", data[:4])[0]
    if be_magic in (FAT_MAGIC, FAT_MAGIC_64):
        is_64 = be_magic == FAT_MAGIC_64
        nfat = struct.unpack(">I", data[4:8])[0]
        entry_fmt = ">IIQQI" if is_64 else ">IIIII"
        entry_size = struct.calcsize(entry_fmt)
        slices: list[MachOSliceReport] = []

        for idx in range(nfat):
            pos = 8 + idx * entry_size
            if pos + entry_size > len(data):
                break
            fields = struct.unpack(entry_fmt, data[pos : pos + entry_size])
            offset, size = fields[2], fields[3]
            if offset + size <= len(data):
                slices.append(_parse_slice(data[offset : offset + size], offset, size))

        return MachOFileReport(
            source=source,
            file_size=len(data),
            is_universal=True,
            slices=slices,
        )

    return MachOFileReport(
        source=source,
        file_size=len(data),
        is_universal=False,
        slices=[_parse_slice(data, 0, len(data))],
    )


def parse_macho_file(path: Path) -> MachOFileReport:
    """Read and parse a Mach-O / Universal binary from disk."""
    raw = path.read_bytes()
    return parse_macho_bytes(raw, source=str(path))
