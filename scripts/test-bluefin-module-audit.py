import importlib.util
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location("audit", Path(__file__).with_name("bluefin-module-audit.py"))
audit = importlib.util.module_from_spec(spec)
spec.loader.exec_module(audit)


class AuditTest(unittest.TestCase):
    def test_only_file_backed_named_sections(self):
        sections = """  [ 0]                   NULL            000000 000000 000000 00      0   0  0
  [ 1] .text             PROGBITS        000000 000002 000003 00  AX  0   0  1
  [ 2] .bss              NOBITS          000000 000005 000010 00  WA  0   0  1
  [ 3] .modinfo          PROGBITS        000000 000005 000002 00   A  0   0  1"""
        self.assertEqual(audit.section_hashes(b"abcdefg", sections),
                         {".text": audit.sha(b"cde"), ".modinfo": audit.sha(b"fg")})

    def test_signature_diagnostic_does_not_hide_elf_changes(self):
        elf = b"ELF data"
        header = bytes(8) + (3).to_bytes(4, "big")
        result = audit.signature_summary(elf + b"sig" + header + audit.SIG_MARKER)
        self.assertEqual(result, {"present": True, "elf_before_signature_sha256": audit.sha(elf),
                                  "signature_sha256": audit.sha(b"sig")})
        self.assertFalse(audit.signature_summary(elf)["present"])


if __name__ == "__main__":
    unittest.main()
