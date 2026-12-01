"""Read-only diagnostics for an extracted `wl.ko.xz` from the test image."""
import hashlib
import json
import lzma
import re
import subprocess
import sys
import tempfile
from pathlib import Path

SIG_MARKER = b"~Module signature appended~\n"
SECTION = re.compile(r"^\s*\[\s*[1-9][0-9]*\]\s+(\S+)\s+(\S+)\s+[0-9a-f]+\s+([0-9a-f]+)\s+([0-9a-f]+)\s", re.I)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def section_hashes(data, table):
    result = {}
    for line in table.splitlines():
        entry = SECTION.match(line)
        if entry is None:
            continue
        name, kind, start, size = entry.groups()
        if kind == "NOBITS":
            continue
        pos, length = int(start, 16), int(size, 16)
        if pos + length > len(data) or name in result:
            raise ValueError(f"invalid or duplicate section {name}")
        result[name] = sha(data[pos:pos + length])
    if ".text" not in result:
        raise ValueError("not a sectioned module")
    return result


def signature_summary(data):
    if not data.endswith(SIG_MARKER):
        return {"present": False, "elf_before_signature_sha256": sha(data)}
    body = data[:-len(SIG_MARKER)]
    size = int.from_bytes(body[-4:], "big")
    length = 12 + size
    if size <= 0 or length > len(body) or body[-9:-7] != bytes(2):
        raise ValueError("unsupported module signature trailer")
    return {"present": True, "elf_before_signature_sha256": sha(body[:-length]),
            "signature_sha256": sha(body[-length:-12])}


def main(path):
    compressed = path.read_bytes()
    elf = lzma.decompress(compressed)
    with tempfile.TemporaryDirectory() as tmp:
        module = Path(tmp) / "wl.ko"
        module.write_bytes(elf)
        sections = subprocess.check_output(["readelf", "-SW", str(module)], text=True)
    print(json.dumps({"compressed_sha256": sha(compressed), "elf_sha256": sha(elf),
                      "signature": signature_summary(elf), "sections": section_hashes(elf, sections)},
                     indent=2, sort_keys=True))


if __name__ == "__main__":
    main(Path(sys.argv[1]))
