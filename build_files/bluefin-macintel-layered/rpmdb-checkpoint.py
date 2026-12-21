"""Let SQLite close idle RPM WAL sidecars without changing the main database."""
from contextlib import closing
import hashlib
from pathlib import Path
import sqlite3
import stat
import sys


def regular_file(path):
    info = path.lstat()
    if not stat.S_ISREG(info.st_mode):
        raise RuntimeError(f"not a regular file: {path}")
    return info


def checksum(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").digest()


def clean(path):
    wal, shm = (Path(f"{path}{suffix}") for suffix in ("-wal", "-shm"))
    if not any(p.exists() or p.is_symlink() for p in (wal, shm)):
        return
    regular_file(path)
    for sidecar in (wal, shm):
        if sidecar.exists() or sidecar.is_symlink():
            info = regular_file(sidecar)
            if sidecar == wal and info.st_size:
                raise RuntimeError("nonempty RPM WAL; refusing to normalize unverified transactions")

    before = checksum(path)
    # The build RUN has finished its RPM/DNF transaction before invoking us.
    # SQLite handles locks and sidecar removal; never unlink them ourselves.
    with closing(sqlite3.connect(path.as_uri() + "?mode=rw", uri=True, timeout=0)) as db:
        if db.execute("PRAGMA journal_mode").fetchone() != ("wal",):
            raise RuntimeError("unexpected RPM database journal mode")
        if db.execute("PRAGMA quick_check").fetchall() != [("ok",)]:
            raise RuntimeError("RPM database failed quick_check")
        result = db.execute("PRAGMA wal_checkpoint(TRUNCATE)").fetchone()
        if result != (0, 0, 0):
            raise RuntimeError(f"RPM database checkpoint failed: {result}")
    if any(p.exists() or p.is_symlink() for p in (wal, shm)):
        raise RuntimeError("RPM sidecars survived SQLite close")
    if checksum(path) != before:
        raise RuntimeError("RPM database bytes changed during checkpoint")
    print("rpmdb: removed idle SQLite sidecars; main database unchanged")


if __name__ == "__main__":
    clean(Path(sys.argv[1]).absolute())
