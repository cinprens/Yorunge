"""Compatibility is bound to tested executable bytes, not a version prefix."""
import hashlib
import json
import os
import re
import stat

# The original portable arm64 package, already tested with the local relay.
BASELINE = {"d08d0c3bfca326d7b178b817c04b5ea9f08e8da970c49060f5fb2621865c20d5": "0.2.0-alpha.9.3"}
PROTOCOL = 1


def directory(home):
    return home / "Library/Application Support/Yörünge/CLI"


def fingerprint(path):
    with open(path, "rb") as stream:
        info = os.fstat(stream.fileno())
        if not stat.S_ISREG(info.st_mode) or not 0 < info.st_size <= 256 * 1024 * 1024:
            raise ValueError("EVREN CLI dosyası geçersiz.")
        hasher = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            hasher.update(chunk)
        return hasher.hexdigest()


def recognized(home, digest):
    if digest in BASELINE:
        return BASELINE[digest]
    folder = directory(home)
    record = folder / (digest + ".json")
    try:
        for path in (folder, record):
            info = path.lstat()
            if info.st_uid != os.getuid() or info.st_mode & 0o022 or stat.S_ISLNK(info.st_mode):
                return None
        if not stat.S_ISREG(info.st_mode) or info.st_size > 2048:
            return None
        data = json.loads(record.read_bytes())
        if (isinstance(data, dict) and data.get("protocol") == PROTOCOL and data.get("sha256") == digest
                and isinstance(data.get("version"), str) and re.fullmatch(r"[0-9][0-9A-Za-z.+-]{1,127}", data["version"])):
            return data["version"]
    except (OSError, ValueError):
        pass
    return None
