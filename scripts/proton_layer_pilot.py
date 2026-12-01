"""Audit one OCI tar stream. Results are diagnostics, never a publish gate."""
import hashlib
import json
import sys
import tarfile
from pathlib import Path


def inventory(stream):
    entries = {}
    with tarfile.open(fileobj=stream, mode="r|") as archive:
        for member in archive:
            name = member.name.removeprefix("./")
            if name in entries:
                raise ValueError(f"duplicate path: {name}")
            data = archive.extractfile(member) if member.isfile() else None
            payload = None
            if data is not None:
                digest = hashlib.sha256()
                for chunk in iter(lambda: data.read(1024 * 1024), b""):
                    digest.update(chunk)
                payload = digest.hexdigest()
            metadata = (
                member.type.hex(), member.mode, member.uid, member.gid, member.uname,
                member.gname, member.linkname, member.devmajor, member.devminor,
                {k: v for k, v in member.pax_headers.items() if k != "mtime"},
            )
            entries[name] = (payload, metadata, member.pax_headers.get("mtime", member.mtime))
    # The decompressor must consume the entire input, including trailing padding.
    while stream.read(1024 * 1024):
        pass
    return entries


def compare(before, after):
    common = before.keys() & after.keys()
    result = {
        "added": sorted(after.keys() - before.keys()),
        "removed": sorted(before.keys() - after.keys()),
        "payload": [], "mtime_only": [], "metadata": [],
        "order_changed": [k for k in before if k in common] != [k for k in after if k in common],
    }
    for name in sorted(common):
        a, b = before[name], after[name]
        if a[0] != b[0]:
            result["payload"].append(name)
        if a[1] != b[1]:
            result["metadata"].append(name)
        elif a[0] == b[0] and a[2] != b[2]:
            result["mtime_only"].append(name)
    return result


def summarize(root):
    def read(case, file):
        return (root / case / file).read_text()

    for a, b in (("fixed-a", "fixed-b"), ("checkpoint-a", "checkpoint-b"), ("checkpoint-a", "checkpoint-control")):
        diff = compare(json.loads(read(a, "paths.json")), json.loads(read(b, "paths.json")))
        (root / f"{a}--{b}.json").write_text(json.dumps(diff, indent=2) + "\n")
        same = read(a, "diffid.txt") == read(b, "diffid.txt")
        counts = ", ".join(f"{kind}: {len(diff[kind])}" for kind in (
            "added", "removed", "payload", "metadata", "mtime_only"))
        rpm_equal = read(a, "rpm.txt") == read(b, "rpm.txt")
        print(f"- **{a} vs {b}**: DiffID equal: {same}; RPM inventory equal: {rpm_equal}; "
              f"{counts}; common-path order changed: {diff['order_changed']}.")
        if b == "checkpoint-control" and (same or rpm_equal):
            raise ValueError("Expected a detected package change in the positive control")
        if b != "checkpoint-control" and not rpm_equal:
            raise ValueError(f"Unexpected package inventory change for {a} vs {b}")


if __name__ == "__main__":
    if sys.argv[1:] == ["inventory"]:
        json.dump(inventory(sys.stdin.buffer), sys.stdout)
    elif len(sys.argv) == 3 and sys.argv[1] == "summarize":
        summarize(Path(sys.argv[2]))
    else:
        raise SystemExit("Usage: proton_layer_pilot.py inventory | summarize REPORT_DIR")
