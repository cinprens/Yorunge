"""App-only ZIP reader. The parent supplies a read-only descriptor and an anonymous pipe."""
from collections import Counter
import importlib.util
import json
import math
import os
from pathlib import Path
import stat
import sys

# -I deliberately excludes both the working directory and the script directory.
spec = importlib.util.spec_from_file_location("chat_archive_check",
                                              Path(__file__).with_name("chat_archive_check.py"))
check = importlib.util.module_from_spec(spec)
spec.loader.exec_module(check)


def unix_time(value):
    if type(value) in (int, float) and 0 < value < 253402300800 and math.isfinite(value):
        return value
    return 0


def normalize(chat, source, path):
    title = chat.get("title")
    if not isinstance(title, str):
        title = ""
    if len(title.encode()) > 16 * 1024 or "\0" in title:
        raise ValueError()
    messages = []
    for item in path:
        row = check.visible(item)
        if not row or not row[1]:
            continue
        role, text, _, speech = row
        if "\0" in text:
            raise ValueError()
        messages.append(dict(user=role == "user", text=text, timestamp=unix_time(item.get("create_time")),
                             speech=bool(speech)))
    timestamp = unix_time(chat.get("update_time")) or unix_time(chat.get("create_time"))
    return dict(source=source, title=title, timestamp=timestamp, archived=bool(chat.get("is_archived")),
                messages=messages)


def transfer(chats):
    stats = Counter()
    for chat, key, path in check.included(chats, stats):
        obj = normalize(chat, key, path)
        line = json.dumps(obj, ensure_ascii=False, separators=(",", ":"), allow_nan=False).encode()
        if len(line) > 64 * 1024 * 1024:
            raise ValueError()
        sys.stdout.buffer.write(line + b"\n")
    return stats


def main():
    out = os.fstat(1)
    if (sys.argv[1:] != ["--yorunge-private-v1"] or not sys.flags.isolated
            or not sys.dont_write_bytecode or not stat.S_ISFIFO(out.st_mode)
            or out.st_nlink != 0 or not stat.S_ISREG(os.fstat(0).st_mode)):
        raise ValueError()
    check.read_archive(sys.stdin.buffer, transfer)
    # Only written after successful parsing and ZIP CRC validation.
    sys.stdout.buffer.write(b"{}\n")
    sys.stdout.buffer.flush()


if __name__ == "__main__":
    try:
        main()
    except Exception:
        # Never include exception text, a source path, or a partial message.
        os._exit(1)
