"""Unit tests for Stage 2 SystemAnalysis (Mach-O arm64e & .ips parsers)."""

from __future__ import annotations

import json
import plistlib
import struct
import tempfile
import unittest
from pathlib import Path

from Interface.cli import main
from SystemAnalysis.ips_parser import parse_ips_text
from SystemAnalysis.macho_parser import (
    CPU_SUBTYPE_PTRAUTH_ABI,
    CPU_TYPE_ARM64,
    CSMAGIC_CODEDIRECTORY,
    CSMAGIC_EMBEDDED_ENTITLEMENTS,
    CSMAGIC_EMBEDDED_SIGNATURE,
    LC_BUILD_VERSION,
    LC_CODE_SIGNATURE,
    LC_LOAD_DYLIB,
    LC_SEGMENT_64,
    MH_MAGIC_64,
    parse_macho_bytes,
)


def _build_synthetic_arm64e_macho() -> bytes:
    """Build a minimal valid 64-bit arm64e Mach-O binary with segment, dylib, build version, and LC_CODE_SIGNATURE."""
    seg_cmd = struct.pack(
        "<II16sQQQQIIII",
        LC_SEGMENT_64,
        72,
        b"__TEXT\x00",
        0x100000000,
        0x4000,
        0,
        0x4000,
        5,
        5,
        0,
        0,
    )

    dylib_path = b"/usr/lib/libSystem.B.dylib\x00"
    pad = (8 - (len(dylib_path) % 8)) % 8
    dylib_cmd_len = 24 + len(dylib_path) + pad
    dylib_cmd = (
        struct.pack("<IIIIII", LC_LOAD_DYLIB, dylib_cmd_len, 24, 2, 0x00010000, 0x00010000)
        + dylib_path
        + (b"\x00" * pad)
    )

    build_cmd = struct.pack(
        "<IIIIII",
        LC_BUILD_VERSION,
        24,
        2,  # iOS
        (26 << 16) | (3 << 8) | 1,
        (26 << 16) | (3 << 8) | 0,
        0,
    )

    # Build CodeDirectory + XML Entitlements inside CS_SuperBlob
    ident = b"com.a13freedom.probe\x00"
    team = b"TEAM123456\x00"
    cd_header_len = 88
    ident_off = cd_header_len
    team_off = ident_off + len(ident)
    cd_total = team_off + len(team)
    cd_blob = (
        struct.pack(
            ">IIIIIIIII4B I",
            CSMAGIC_CODEDIRECTORY,
            cd_total,
            0x20400,
            0x00010000 | 0x00000200,  # runtime | kill
            cd_total,
            ident_off,
            0,
            0,
            0x1000,
            32,
            2,  # SHA-256
            2,
            12,
            0,
        )
        + struct.pack(">IIIQQQQ", 0, team_off, 0, 0, 0, 0, 0x0001)  # MAIN_BINARY
    )
    assert len(cd_blob) == 88
    cd_blob += ident + team

    ent_xml = plistlib.dumps({"get-task-allow": True, "com.apple.developer.team-identifier": "TEAM123456"})
    ent_blob = struct.pack(">II", CSMAGIC_EMBEDDED_ENTITLEMENTS, 8 + len(ent_xml)) + ent_xml

    super_header_len = 12 + 2 * 8
    cd_off = super_header_len
    ent_off = cd_off + len(cd_blob)
    super_len = ent_off + len(ent_blob)
    super_blob = (
        struct.pack(">III", CSMAGIC_EMBEDDED_SIGNATURE, super_len, 2)
        + struct.pack(">II", 0, cd_off)
        + struct.pack(">II", 5, ent_off)
        + cd_blob
        + ent_blob
    )

    pre_cmds = seg_cmd + dylib_cmd + build_cmd
    sig_cmd_size = 16
    sizeofcmds = len(pre_cmds) + sig_cmd_size
    sig_offset = 32 + sizeofcmds
    sig_cmd = struct.pack("<IIII", LC_CODE_SIGNATURE, sig_cmd_size, sig_offset, len(super_blob))

    header = struct.pack(
        "<IIIIIIII",
        MH_MAGIC_64,
        CPU_TYPE_ARM64,
        2 | CPU_SUBTYPE_PTRAUTH_ABI,
        0x2,  # MH_EXECUTE
        4,
        sizeofcmds,
        0x00200084,  # MH_DYLDLINK | MH_TWOLEVEL | MH_PIE
        0,
    )
    return header + pre_cmds + sig_cmd + super_blob


class Stage2Tests(unittest.TestCase):
    def test_macho_arm64e_and_signature_parser(self) -> None:
        raw = _build_synthetic_arm64e_macho()
        report = parse_macho_bytes(raw, source="synthetic_arm64e")
        self.assertFalse(report.is_universal)
        self.assertEqual(len(report.slices), 1)

        sl = report.slices[0]
        self.assertEqual(sl.arch, "arm64e")
        self.assertIn("PTRAUTH_ABI", sl.cpusubtype)
        self.assertEqual(sl.filetype, "MH_EXECUTE")
        self.assertEqual(sl.platform, "iOS")
        self.assertEqual(sl.minos, "26.3.1")
        self.assertIn("MH_PIE", sl.flags)
        self.assertEqual(sl.segments[0].name, "__TEXT")
        self.assertEqual(sl.linked_dylibs, ["/usr/lib/libSystem.B.dylib"])

        self.assertIsNotNone(sl.code_signature)
        assert sl.code_signature is not None
        self.assertEqual(sl.code_signature.identifier, "com.a13freedom.probe")
        self.assertEqual(sl.code_signature.team_id, "TEAM123456")
        self.assertEqual(sl.code_signature.hash_type, "SHA-256")
        self.assertIn("runtime", sl.code_signature.flags)
        self.assertIn("MAIN_BINARY", sl.code_signature.exec_seg_flags)
        self.assertTrue(sl.code_signature.entitlements.get("get-task-allow"))

    def test_ips_parser_and_cli_integration(self) -> None:
        header = {
            "app_name": "SampleProbe",
            "bug_type": "309",
            "os_version": "iPhone OS 26.3.1 (23D8133)",
            "incident_id": "1111-2222",
        }
        body = {
            "procName": "SampleProbe",
            "procPath": "/private/var/containers/Bundle/Application/SampleProbe",
            "cpuType": "ARM-64",
            "faultingThread": 0,
            "exception": {"type": "EXC_BAD_ACCESS", "signal": "SIGSEGV", "subtype": "KERN_INVALID_ADDRESS"},
            "termination": {"namespace": "SIGNAL", "code": 11, "indicator": "Segmentation fault: 11"},
            "threads": [
                {"frames": [{"imageIndex": 0, "symbol": "main", "imageOffset": 128}]}
            ],
            "usedImages": [
                {"name": "SampleProbe", "arch": "arm64e"},
                {"name": "libsystem_kernel.dylib", "arch": "arm64e"},
            ],
        }
        ips_text = json.dumps(header) + "\n" + json.dumps(body)
        summary = parse_ips_text(ips_text, source="sample.ips")

        self.assertEqual(summary.app_name, "SampleProbe")
        self.assertEqual(summary.exception_type, "EXC_BAD_ACCESS")
        self.assertEqual(summary.image_arches, {"arm64e": 2})
        self.assertEqual(summary.top_frames[0]["image"], "SampleProbe")

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            ips_file = root / "sample.ips"
            ips_file.write_text(ips_text, encoding="utf-8")
            code = main(["run", "--module", "ips_analyze", "--file", str(ips_file)], workspace_root=root)
            self.assertEqual(code, 0)

            bin_file = root / "probe.macho"
            bin_file.write_bytes(_build_synthetic_arm64e_macho())
            code_bin = main(["run", "--module", "macho_inspect", "--file", str(bin_file)], workspace_root=root)
            self.assertEqual(code_bin, 0)

    def test_ips_hybrid_text_body(self) -> None:
        text = (
            '{"bug_type":"202","os_version":"iPhone OS 26.3.1 (23D8133)","incident_id":"ABC-123","app_name":"signpost_reporter"}\n'
            "Date/Time:        2026-12-13 02:22:11.021 +0400\n"
            "Architecture:     arm64e\n"
            "Command:          signpost_reporter\n"
            "Path:             /usr/libexec/signpost_reporter\n"
            "Event:            cpu usage\n"
        )
        summary = parse_ips_text(text, source="resource.ips")
        self.assertEqual(summary.report_format, "text_body")
        self.assertEqual(summary.cpu_type, "arm64e")
        self.assertEqual(summary.proc_path, "/usr/libexec/signpost_reporter")
        self.assertEqual(summary.event, "cpu usage")


if __name__ == "__main__":
    unittest.main()
