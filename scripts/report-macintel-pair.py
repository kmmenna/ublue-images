"""List changed descriptors and their build steps for the report-only pilot."""
import itertools
import json
from pathlib import Path
import sys

first, second = map(Path, sys.argv[1:])
a, b = (json.loads((p / "manifest.json").read_text()) for p in (first, second))
config = json.loads((second / "config.json").read_text())
history = [x.get("created_by") for x in config.get("history", []) if not x.get("empty_layer")]
for i, (src, dst) in enumerate(itertools.zip_longest(a["layers"], b["layers"])):
    if src != dst:
        step = history[i] if len(history) == len(b["layers"]) and i < len(history) else None
        print(f"layer {i}: {src} -> {dst}; step={step}")
if a["layers"] == b["layers"]:
    print("Layer descriptors match; comparator rejected configuration or manifest metadata.")
