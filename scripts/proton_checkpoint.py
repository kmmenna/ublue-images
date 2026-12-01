"""Test-only SQLite finalization for DNF history, with no manual deletion."""
import hashlib
import sqlite3
import sys
from contextlib import closing
from pathlib import Path


def fingerprint(db):
    if db.execute("PRAGMA integrity_check").fetchall() != [('ok',)]:
        raise RuntimeError("DNF history failed SQLite integrity_check")
    digest = hashlib.sha256()
    for statement in db.iterdump():
        digest.update(statement.encode() + b'\n')
    return digest.hexdigest()


def checkpoint(path):
    uri = path.resolve().as_uri()
    with closing(sqlite3.connect(f"{uri}?mode=rw", uri=True, timeout=0)) as db:
        if db.execute("PRAGMA journal_mode").fetchone() != ('wal',):
            raise RuntimeError("Unexpected DNF history journal mode")
        before = fingerprint(db)
        result = db.execute("PRAGMA wal_checkpoint(TRUNCATE)").fetchone()
        if result != (0, 0, 0):
            raise RuntimeError(f"DNF history checkpoint failed: {result}")
    with closing(sqlite3.connect(f"{uri}?mode=rw", uri=True, timeout=0)) as db:
        if fingerprint(db) != before:
            raise RuntimeError("DNF history changed after checkpoint")
        if db.execute("PRAGMA journal_mode").fetchone() != ('wal',):
            raise RuntimeError("DNF history journal mode changed")
    for suffix in ('-wal', '-shm'):
        if Path(f'{path}{suffix}').exists():
            raise RuntimeError(f"SQLite retained {suffix} on clean close")


if __name__ == '__main__':
    checkpoint(Path(sys.argv[1]))
