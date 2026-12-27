"""Read-only ChatGPT export preflight. Emits counts only, never extracts files."""
import argparse
from collections import Counter
from contextlib import closing
import io
import json
import os
import re
import resource
import sqlite3
import stat
import sys
import time
import zipfile

BLOCK = 256 * 1024
MAX_RECORD = 16 * 1024 * 1024  # characters, per conversation
MAX_JSON = 512 * 1024 * 1024   # uncompressed bytes
MAX_CONVERSATIONS = 100_000
IDENTIFIER = re.compile(r"[A-Za-z0-9][A-Za-z0-9_-]{0,255}")


def records(stream):
    """Decode an array a conversation at a time, including the final CRC check."""
    decoder = json.JSONDecoder()
    buf, pos = "", 0

    def peek():
        nonlocal buf, pos
        while True:
            if pos == len(buf):
                buf, pos = stream.read(BLOCK), 0
                if not buf:
                    return ""
            if buf[pos] not in " \t\r\n":
                return buf[pos]
            pos += 1

    if peek() != "[":
        raise ValueError()
    pos += 1
    if peek() != "]":
        while True:
            if peek() != "{":
                raise ValueError()
            while True:
                try:
                    obj, end = decoder.raw_decode(buf, pos)
                    if end - pos > MAX_RECORD:
                        raise ValueError()
                    pos = end
                    break
                except json.JSONDecodeError:
                    partial = buf[pos:]
                    if len(partial) >= MAX_RECORD:
                        raise ValueError() from None
                    extra = stream.read(min(MAX_RECORD - len(partial), max(BLOCK, len(partial))))
                    if not extra:
                        raise ValueError() from None
                    buf, pos = partial + extra, 0
            yield obj
            if peek() == "]":
                break
            if peek() != ",":
                raise ValueError()
            pos += 1
    pos += 1
    if peek():
        raise ValueError()


def active_path(chat):
    tree = chat.get("mapping")
    key = chat.get("current_node")
    if not isinstance(tree, dict) or not isinstance(key, str):
        return None
    path, seen = [], set()
    while key is not None:
        if not isinstance(key, str) or not key or key in seen or not isinstance(tree.get(key), dict):
            return None
        seen.add(key)
        node = tree[key]
        if "parent" not in node:
            return None
        path.append(node.get("message"))
        key = node.get("parent")
    return path[::-1]


def visible(message):
    if not isinstance(message, dict):
        return None
    role = (message.get("author") or {}).get("role")
    content = message.get("content") or {}
    metadata = message.get("metadata") or {}
    if (role not in ("user", "assistant") or content.get("content_type") not in ("text", "multimodal_text")
            or message.get("recipient") not in (None, "all")
            or message.get("channel") not in (None, "final")
            or any(metadata.get(flag) for flag in ("is_visually_hidden_from_conversation",
                   "is_hidden_from_conversation", "is_user_system_message", "is_redacted"))):
        return None
    parts = content.get("parts")
    if not isinstance(parts, list):
        return None
    written = {part.strip() for part in parts if isinstance(part, str) and part.strip()}
    fragments, speech = [], 0
    for part in parts:
        if isinstance(part, str) and part.strip():
            fragments.append(part.strip())
        elif isinstance(part, dict) and part.get("content_type") == "audio_transcription":
            transcript = part.get("text")
            if isinstance(transcript, str) and transcript.strip():
                speech += 1
                if transcript.strip() not in written:
                    fragments.append(transcript.strip())
    return role, "\n".join(fragments), bool(written), speech


def included(chats, stats):
    """One selection policy for the counts-only preflight and the private reader."""
    ids = set()
    for chat in chats:
        stats["conversations"] += 1
        if stats["conversations"] > MAX_CONVERSATIONS:
            raise ValueError()
        key = chat.get("conversation_id") or chat.get("id")
        if not isinstance(key, str) or not IDENTIFIER.fullmatch(key):
            stats["missing_id"] += 1
            continue
        if key in ids:
            stats["duplicate_id"] += 1
            continue
        ids.add(key)
        stats["archived"] += bool(chat.get("is_archived"))
        if chat.get("is_deleted") or chat.get("is_do_not_remember"):
            stats["excluded_by_flag"] += 1
            continue
        path = active_path(chat)
        if path is None:
            stats["invalid_path"] += 1
            continue
        stats["with_off_path_nodes"] += len(path) < len(chat["mapping"])
        stats["off_path_nodes"] += len(chat["mapping"]) - len(path)
        yield chat, key, path


def inspect(chats, db=None):
    stats = Counter()
    for chat, key, path in included(chats, stats):
        cid = stats["conversations"]
        if db is not None:
            db.execute("INSERT INTO chats VALUES(?,?,?)", (cid, key, chat.get("title")))
        roles, has_written = [], False
        for item in path:
            row = visible(item)
            if row is None:
                continue
            role, body, written, transcripts = row
            stats["transcript_parts"] += transcripts
            stats["with_attachment_metadata"] += bool((item.get("metadata") or {}).get("attachments"))
            if not body:
                stats["no_readable_body"] += 1
                continue
            has_written |= written
            roles.append(role)
            stats["messages"] += 1
            stats["written_messages"] += written
            stats["user_messages" if role == "user" else "assistant_messages"] += 1
            stats["utf8_bytes"] += len(body.encode())
            if db is not None:
                mid = stats["messages"]
                db.execute("INSERT INTO messages VALUES(?,?,?,?)", (mid, cid, role, body))
                db.execute("INSERT INTO search(rowid,body) VALUES(?,?)", (mid, body.replace("ı", "i")))
        stats["transcript_only_chats"] += bool(roles) and not has_written
        stats["empty_chats"] += not roles
        stats["non_alternating_chats"] += bool(roles) and roles != ["user", "assistant"] * (len(roles) // 2)
    return stats


def benchmark(chats):
    # No files, model requests or user-derived SQL. This schema is for sizing only.
    start = time.monotonic()
    with closing(sqlite3.connect(":memory:")) as db:
        db.executescript("""
            PRAGMA temp_store=MEMORY;
            PRAGMA journal_mode=MEMORY;
            CREATE TABLE chats(id INTEGER PRIMARY KEY, source TEXT UNIQUE, title TEXT);
            CREATE TABLE messages(id INTEGER PRIMARY KEY, chat INTEGER, role TEXT, body TEXT);
            CREATE INDEX by_chat ON messages(chat,id);
            CREATE VIRTUAL TABLE search USING fts5(body, content='', tokenize='unicode61 remove_diacritics 2');
        """)
        stats = inspect(chats, db)
        db.execute("INSERT INTO search(search) VALUES('optimize')")
        db.commit()
        stats["preview_ms"] = round((time.monotonic() - start) * 1000)
        pages = db.execute("PRAGMA page_count").fetchone()[0] - db.execute("PRAGMA freelist_count").fetchone()[0]
        stats["sqlite_used_bytes"] = pages * db.execute("PRAGMA page_size").fetchone()[0]
        times = []
        for term in ("dosya", "zaman", "nasıl", "yazı", "örnek", "bugün", "uygulama", "soru"):
            then = time.monotonic()
            db.execute("SELECT rowid FROM search WHERE search MATCH ? ORDER BY rank LIMIT 20",
                       (term.replace("ı", "i"),)).fetchall()
            times.append((time.monotonic() - then) * 1000)
        stats["eight_searches_max_ms"] = round(max(times), 2)
        if sys.platform == "darwin":
            stats["process_peak_bytes"] = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
        return stats


def read_archive(src, consume):
    """Read only the allowed member. A successful visitor must exhaust the array."""
    info = os.fstat(src.fileno())
    if not stat.S_ISREG(info.st_mode):
        raise ValueError()
    with zipfile.ZipFile(src) as archive:
        candidates = [entry for entry in archive.infolist() if entry.filename == "conversations.json"]
        if len(candidates) != 1:
            raise ValueError()
        entry = candidates[0]
        if (entry.orig_filename != entry.filename or entry.flag_bits & 1
                or stat.S_IFMT(entry.external_attr >> 16) not in (0, stat.S_IFREG)
                or entry.compress_type not in (zipfile.ZIP_DEFLATED, zipfile.ZIP_STORED)
                or not 0 < entry.file_size <= MAX_JSON):
            raise ValueError()
        with archive.open(entry) as raw, io.TextIOWrapper(raw, encoding="utf-8-sig") as stream:
            chats = records(stream)
            stats = consume(chats)
            if next(chats, None) is not None or raw.tell() != entry.file_size:
                raise ValueError()
        stats.update(zip_bytes=info.st_size, json_bytes=entry.file_size, other_entries=len(archive.infolist())-1)
        return stats


def check(path, measure=False):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as src:
        return read_archive(src, benchmark if measure else inspect)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Sohbet içeriğini kaydetmeden ZIP yapısını ve adetleri denetler.")
    parser.add_argument("zip")
    parser.add_argument("--benchmark", action="store_true", help="RAM içinde geçici SQLite FTS5 araması ölçer.")
    args = parser.parse_args()
    try:
        print(json.dumps(check(args.zip, args.benchmark), indent=2, sort_keys=True))
    except Exception:
        # Parser errors can include paths, titles or message content.
        sys.exit("ZIP okunamadı, içerik desteklenmiyor veya denetim sınırı aşıldı.")
