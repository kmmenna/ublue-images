"""Anchor the Fedora akmodsbuild workspace and RPM metadata for this RUN only."""

import re
import sys
from pathlib import Path

TEMP_CALL = re.compile(
    r'mktemp -d -p /tmp (?:"\$\{myprog\}\.XXXXXXXX"|\$\{myprog\}\.XXXXXXXX)'
)
RPMBUILD_CALL = re.compile(r'(?m)^(\s*/usr/bin/time [^\n]* )rpmbuild \\\n')


def prepare(script: str) -> str:
    # The directory is on the RUN's private /tmp mount and is only used by
    # this single unprivileged build. mkdir fails if it already exists.
    script, temp_calls = TEMP_CALL.subn(
        'mkdir -m 0700 -- /tmp/bluefin-pilot-wl-build && '
        'printf %s /tmp/bluefin-pilot-wl-build',
        script,
    )
    script, rpm_calls = RPMBUILD_CALL.subn(
        lambda m: m[0]
        + '        --define "_buildhost bluefin-pilot" \\\n'
        + '        --define "use_source_date_epoch_as_buildtime 1" \\\n',
        script,
    )
    if (temp_calls, rpm_calls) != (1, 1):
        raise ValueError(
            f"Unexpected akmodsbuild shape: {temp_calls=} {rpm_calls=}"
        )
    return script


if __name__ == "__main__":
    src, dst = map(Path, sys.argv[1:])
    with dst.open("x") as output:
        output.write(prepare(src.read_text()))
