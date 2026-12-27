"""Synthetic exports only. Never read personal archives or the Yörünge profile."""
import io
import json
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import unittest
import zipfile

SCRIPT = Path(__file__).resolve().parents[1] / "Scripts/chat_archive_check.py"
READER = SCRIPT.with_name("chat_archive_reader.py")
check = runpy.run_path(str(SCRIPT))
MARKER = "SYNTHETIC_PRIVATE_TEXT"


def node(role, parts, parent=None, kind="text", **flags):
    return {"parent": parent, "message": {
        "author": {"role": role}, "content": {"content_type": kind, "parts": parts},
        "metadata": flags}}


def chat(tree, current="end"):
    return {"id": "sample", "title": MARKER, "mapping": tree, "current_node": current}


class ArchivePreviewTests(unittest.TestCase):
    def test_streamed_json_and_malformed_input(self):
        large = "ü" * (check["BLOCK"] * 2)
        value = [{"a": large}, {"b": "ok"}]
        stream = io.StringIO(json.dumps(value, ensure_ascii=False))
        self.assertEqual(list(check["records"](stream)), value)
        for invalid in ('{}', '[{},]', '[null]', '[{}] extra', '[{"a": "incomplete'):
            with self.assertRaises(ValueError):
                list(check["records"](io.StringIO(invalid)))

    def test_only_visible_path(self):
        obj = chat({"a": node("user", ["question"]),
                    "b": node("assistant", ["private"], "a", is_visually_hidden_from_conversation=True),
                    "c": node("assistant", ["not visible"], "b", "thoughts"),
                    "d": node("tool", ["action"], "c"),
                    "e": node("system", ["instructions"], "d"),
                    "alternate": node("assistant", ["alternative"], "a"),
                    "end": node("assistant", ["answer"], "e")})
        report = check["inspect"]([obj, obj])
        self.assertEqual(report["messages"], 2)
        self.assertEqual(report["utf8_bytes"], len("questionanswer"))
        self.assertEqual(report["off_path_nodes"], 1)
        self.assertEqual(report["duplicate_id"], 1)

    def test_transcripts_and_no_fabricated_pairs(self):
        speech = {"content_type": "audio_transcription", "text": "Merhaba"}
        audio = {"content_type": "audio_asset_pointer", "asset_pointer": MARKER}
        obj = chat({"end": node("user", [audio, speech], kind="multimodal_text")})
        report = check["inspect"]([obj])
        self.assertEqual(report["transcript_only_chats"], 1)
        self.assertEqual(report["non_alternating_chats"], 1)
        self.assertEqual(report["assistant_messages"], 0)
        self.assertEqual(report["utf8_bytes"], len("Merhaba"))
        msg = node("user", [speech, "Merhaba"], kind="multimodal_text")["message"]
        self.assertEqual(check["visible"](msg)[1], "Merhaba")

    def test_no_guess_for_broken_or_excluded_chats(self):
        for parent in ("end", "absent"):
            bad = chat({"end": node("user", ["text"], parent)})
            self.assertEqual(check["inspect"]([bad])["invalid_path"], 1)
        for flag in ("is_deleted", "is_do_not_remember"):
            obj = chat({"end": node("user", ["text"])})
            obj[flag] = True
            self.assertEqual(check["inspect"]([obj])["messages"], 0)

    def test_memory_only_no_extraction_or_private_output(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "test.zip"
            for bad in (False, True):
                with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
                    raw = json.dumps([chat({"end": node("user", [MARKER])})])
                    archive.writestr("conversations.json", raw + MARKER if bad else raw)
                    archive.writestr("unrelated/file.txt", MARKER)
                original = path.read_bytes()
                proc = subprocess.run([sys.executable, "-I", "-B", SCRIPT, "--benchmark", path],
                                      cwd=tmp, capture_output=True, text=True)
                self.assertEqual(proc.returncode, int(bad))
                self.assertNotIn(MARKER, proc.stdout + proc.stderr)
                if not bad:
                    report = json.loads(proc.stdout)
                    self.assertEqual(report["messages"], 1)
                    self.assertGreater(report["sqlite_used_bytes"], 0)
                self.assertEqual(list(Path(tmp).iterdir()), [path])
                self.assertEqual(path.read_bytes(), original)

    def test_no_follow_and_exact_entry_name(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "test.zip"
            with zipfile.ZipFile(path, "w") as archive:
                archive.writestr("../conversations.json", "[]")
            with self.assertRaises(ValueError):
                check["check"](path)
            link = Path(tmp) / "link.zip"
            link.symlink_to(path)
            with self.assertRaises(OSError):
                check["check"](link)

    def run_reader(self, path, pipe=True, output=subprocess.PIPE):
        args = [sys.executable, "-I", "-B", READER]
        if pipe:
            args.append("--yorunge-private-v1")
        with path.open("rb") as source:
            return subprocess.run(args, stdin=source, stdout=output, stderr=subprocess.PIPE,
                                  cwd=path.parent, timeout=10)

    def test_private_reader_selection_and_timestamps(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "input.zip"
            audio = {"content_type": "audio_transcription", "text": "ses"}
            first = node("user", ["yazı", audio], kind="multimodal_text", attachments=[MARKER])
            first["message"]["create_time"] = 12.5
            obj = chat({"a": first, "alt": node("assistant", [MARKER], "a"),
                        "b": node("system", [MARKER], "a"),
                        "c": node("assistant", [MARKER], "b", is_redacted=True),
                        "end": node("assistant", ["yanıt\nsatır"], "c")})
            obj.update(title="Başlık", create_time=20, update_time=30, is_archived=True)
            excluded = chat({"end": node("user", [MARKER])})
            empty = dict(chat({"end": node("tool", [MARKER])}), id="empty", title="İçeriksiz")
            rows = [obj, obj, empty, dict(excluded, id="gone", is_deleted=True),
                    dict(excluded, id="private", is_do_not_remember=True),
                    dict(excluded, id="broken", current_node="missing"),
                    dict(excluded, id="../bad"), dict(excluded, id="x" * 257)]
            with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
                archive.writestr("conversations.json", json.dumps(rows))
                archive.writestr("unrelated", MARKER)
            proc = self.run_reader(path)
            self.assertEqual(proc.returncode, 0)
            self.assertEqual(proc.stderr, b"")
            self.assertNotIn(MARKER.encode(), proc.stdout)
            self.assertEqual([json.loads(line) for line in proc.stdout.splitlines()], [
                dict(source="sample", title="Başlık", timestamp=30, archived=True, messages=[
                    dict(user=True, text="yazı\nses", speech=True, timestamp=12.5),
                    dict(user=False, text="yanıt\nsatır", speech=False, timestamp=0)]),
                dict(source="empty", title="İçeriksiz", timestamp=0, archived=False, messages=[]), {}])
            self.assertEqual(list(path.parent.iterdir()), [path])

    def test_reader_rejects_regular_output_and_corruption(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "input.zip"
            with zipfile.ZipFile(path, "w", zipfile.ZIP_STORED) as archive:
                archive.writestr("conversations.json", json.dumps([chat({"end": node("user", [MARKER])})]))
            with tempfile.TemporaryFile(dir=tmp) as file:
                self.assertNotEqual(self.run_reader(path, output=file).returncode, 0)
                self.assertEqual(file.tell(), 0)
            proc = self.run_reader(path, pipe=False)
            self.assertNotEqual(proc.returncode, 0)
            self.assertEqual(proc.stdout + proc.stderr, b"")
            data = bytearray(path.read_bytes())
            data[data.index(MARKER.encode())] ^= 1
            path.write_bytes(data)
            proc = self.run_reader(path)
            self.assertNotEqual(proc.returncode, 0)
            self.assertNotIn(b"{}\n", proc.stdout)
            self.assertEqual(proc.stderr, b"")


if __name__ == "__main__":
    unittest.main()
