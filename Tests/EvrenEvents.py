"""Synthetic EVREN stream-json events. No model, CLI or user profile required."""
import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Sources"))
from evren_events import EventAdapter
from evren_mcp import valid_preview


class EventTests(unittest.TestCase):
    def setUp(self):
        self.events = []
        self.adapter = EventAdapter(self.events.append)

    def send(self, kind, **data):
        self.adapter.feed(dict(type=kind, **data))

    def test_activity_limit_resets_per_round(self):
        for i in range(1, 301):
            self.send("request", round=i)
            self.send("tool_start", name="read_file", summary="read_file: demo")
            self.send("tool_end", name="read_file", is_error=False, elapsed_ms=1)
        self.assertEqual(sum(e["type"] == "tool_end" for e in self.events), 300)
        self.assertEqual(self.events[-3]["turn"], 300)

    def test_parallel_helpers(self):
        self.send("request", round=1)
        for name in ("Alfa", "Beta"):
            self.send("tool_start", name="task", summary="task[explore]: " + name)
        for name in ("Alfa", "Beta"):
            self.send("subagent_start", call_id=name, description=name, agent="explore")
            self.send("subagent_status", call_id=name, status="running")
        first, second = [e["id"] for e in self.events if e["type"] == "agent_start"]
        self.assertNotEqual(first, second)
        self.send("subagent_tool_start", call_id="Beta", name="list_dir")
        self.assertEqual(self.events[-1], dict(type="agent_tool", id=second, name="list_files"))
        self.send("subagent_tool_end", call_id="Beta", name="list_dir", elapsed_ms=2)
        self.assertFalse(any(e["type"] == "agent_tool_end" for e in self.events))
        self.send("subagent_tool_start", call_id="Alfa", name="grep")
        for name in ("Beta", "Alfa"):
            self.send("subagent_status", call_id=name, status="done")
            self.send("subagent_end", call_id=name, status="done")
        for name in ("Alfa", "Beta"):
            self.send("tool_end", name="task", elapsed_ms=15, output=name + " raporu", is_error=False)
        self.send("request", round=2)
        self.assertEqual([(e["id"], e["name"]) for e in self.events if e["type"] == "agent_tool"],
                         [(second, "list_files"), (first, "search_text")])
        self.assertEqual([(e["id"], e["ok"], e["summary"], e["ms"]) for e in self.events
                          if e["type"] == "agent_end"],
                         [(first, True, "Alfa raporu", 15), (second, True, "Beta raporu", 15)])
        self.send("subagent_start", call_id="Alfa", description="New")
        self.assertNotIn(self.events[-1]["id"], [first, second])
        self.send("subagent_end", call_id="Alfa", status="failed", reason="PRIVATE")
        self.send("result", result="Bitti")
        self.assertEqual(self.events[-2]["type"], "agent_end")
        self.assertFalse(self.events[-2]["ok"])
        self.assertNotIn("PRIVATE", str(self.events))

    def test_helper_tool_targets_and_matching(self):
        for helper in ("A", "B"):
            self.send("subagent_start", call_id=helper)
        a, b = [e["id"] for e in self.events]
        read = dict(call_id="A", name="read_file", tool_call_id="PRIVATE")
        grep = dict(call_id="B", name="grep", tool_call_id="PRIVATE")
        self.send("subagent_tool_start", **read, arguments=dict(path="./src/./a.swift", start_line=7,
                  preview="PRIVATE"), summary="PRIVATE", toolID="PRIVATE")
        self.send("subagent_tool_start", **grep, path=".", pattern="foo|bar", output="PRIVATE")
        first, second = (e["toolID"] for e in self.events[-2:])
        self.assertNotEqual(first, second)
        self.assertEqual(self.events[-2:], [
            dict(type="agent_tool", id=a, name="read_file", path="src/a.swift", line=7, toolID=first),
            dict(type="agent_tool", id=b, name="search_text", path=".", query="foo|bar", toolID=second)])
        self.send("subagent_tool_end", **dict(read, name="grep"), status="done")
        self.send("subagent_tool_end", **dict(read, tool_call_id="missing"), is_error=False)
        self.send("subagent_tool_end", **grep, is_error=True, output="PRIVATE")
        self.send("subagent_tool_end", **read, status="done", detail="PRIVATE")
        self.send("subagent_tool_end", **read, status="failed")
        self.assertEqual(self.events[4:], [
            dict(type="agent_tool_end", id=b, name="search_text", toolID=second, status="failed"),
            dict(type="agent_tool_end", id=a, name="read_file", toolID=first, status="done")])
        self.assertNotIn("PRIVATE", str(self.events))

    def test_helper_tool_incomplete_and_conflicting_events(self):
        self.send("subagent_start", call_id="A")
        tool = dict(call_id="A", name="glob")
        self.send("subagent_tool_start", **tool, summary="glob: PRIVATE", arguments="PRIVATE",
                  pattern="**/*.swift")
        self.assertEqual(self.events[-1], dict(type="agent_tool", id=self.events[0]["id"],
                                              name="search_text", query="**/*.swift"))
        self.send("subagent_tool_end", **tool, status="done")
        for key, end in enumerate([{}, {"elapsed_ms": 2}, {"status": "done", "is_error": True},
                                   {"is_error": 0}, {"status": "running"}]):
            self.send("subagent_tool_start", **tool, tool_id=str(key))
            self.send("subagent_tool_end", **tool, tool_id=str(key), **end)
        for _ in range(2):
            self.send("subagent_tool_start", **tool, tool_id="duplicate")
        self.assertNotIn("toolID", self.events[-1])
        self.send("subagent_tool_end", **tool, tool_id="duplicate", status="done")
        self.send("subagent_tool_start", **tool, tool_id="late")
        self.send("subagent_end", call_id="A", status="done")
        self.send("subagent_tool_end", **tool, tool_id="late", is_error=False)
        self.assertFalse(any(e["type"] == "agent_tool_end" for e in self.events))

    def test_helper_activity_drops_sensitive_or_invalid_details(self):
        self.send("subagent_start", call_id="A")
        for path in (None, [], "/Users/name", "a/../b", "a/.env", "./.git/config", "node_modules/a",
                     "a/.hidden", "foo/API-key.txt", "ｓｅｃｒｅｔ.txt", "a/b.key.txt", "a\\b",
                     "a/a\u202eb", "a/\ud800", "C:/private.txt", "env.example", "a"*1025):
            self.send("subagent_tool_start", call_id="A", name="read_file", path=path, start_line=5)
            self.assertEqual(self.events[-1], dict(type="agent_tool", id=self.events[0]["id"], name="read_file"))
        for line in (True, "2", 0, -1, 262146):
            self.send("subagent_tool_start", call_id="A", name="read_file", path="a.txt", start_line=line)
            self.assertNotIn("line", self.events[-1])
        for query in (None, {}, "sk-apiPrivate", "Bearer abc", "api_key=PRIVATE", "şifrem PRIVATE",
                      "github_pat_abcdef", ".env", "../b", "/Users/name", "x@y.com", "abc\n123",
                      "pk-test", "pwd PRIVATE", "A123456789", "x"*161):
            self.send("subagent_tool_start", call_id="A", name="grep", query=query, arguments="PRIVATE")
            self.assertNotIn("query", self.events[-1])

    def test_helper_report_missing_or_failed(self):
        self.send("subagent_start", call_id="1", description="First")
        self.send("subagent_end", call_id="1", status="done")
        self.send("subagent_start", call_id="2", description="Second")
        self.send("result", result="Sonuç")
        self.assertEqual([e["ok"] for e in self.events if e["type"] == "agent_end"], [True, False])
        self.assertEqual(self.events[-1]["type"], "result")

    def test_native_read_only(self):
        for name, mapped in [("list_dir", "list_files"), ("read_file", "read_file"),
                             ("grep", "search_text"), ("glob", "search_text")]:
            self.send("tool_start", name=name, summary=name + ": demo")
            self.send("tool_end", name=name, elapsed_ms=7, output="PRIVATE")
            self.assertEqual(self.events[-2], {"type":"tool_start", "name":mapped, "path":"demo"})
            self.assertEqual(self.events[-1], {"type":"tool_end", "name":mapped, "status":"done", "ms":7})
        self.send("permission_denied", tool="bash", reason="Denied")
        self.assertEqual(self.events[-1], {"type":"permission_denied", "name":"bash", "reason":"Denied"})
        self.send("permission_denied", reason="Authorization: Bearer PRIVATE")
        self.assertTrue(self.events[-1]["reason"])
        self.assertNotIn("PRIVATE", str(self.events))

    def test_retry_is_display_only(self):
        self.send("retry", name="edit_file", preview="PRIVATE", allow=True)
        self.assertEqual(self.events, [dict(type="retry")])

    def test_native_todos_only(self):
        todo = dict(content="İncele", status="in_progress")
        self.send("todos", todos=[todo])
        self.assertEqual(self.events, [])  # no opt-in
        self.adapter = EventAdapter(self.events.append, planning=True)
        for value in (None, [], [{}], [todo]*9, [dict(todo, status="unknown")],
                      [dict(todo, content="x"*101)], [dict(todo, content="a\nb")]):
            self.send("todos", todos=value)
        for kind in ("plan", "preview_test", "preview_result"):
            self.send(kind, test={}, steps=["bad"], allow=True)
        self.assertEqual(self.events, [])
        self.send("todos", todos=[dict(todo, status="pending"), dict(todo, status="completed"),
                                  dict(todo, content="Authorization: Bearer PRIVATE")])
        self.assertEqual(self.events, [dict(type="plan", current=2,
                         steps=["İncele", "İncele", "Hassas ayrıntı gizlendi."],
                         statuses=["pending", "completed", "in_progress"])])

    def test_preview_schema(self):
        check = dict(action="expect", text="Puan")
        wait = dict(action="wait", seconds=9)
        good = dict(path="oyun/örnek.html", steps=[dict(action="click", text="Başlat"), wait, wait, check])
        self.assertTrue(valid_preview(good))
        for value in (None, {}, dict(good, script="x"), dict(good, steps=[check]*11),
                      dict(good, steps=[wait, wait, wait, check]), dict(good, steps=[wait])):
            self.assertFalse(valid_preview(value))
        for path in ("", "/index.html", "../test.html", "x//x.html", ".git/index.html",
                     "./index.html", "https://example.org/test.html", "file:test.html", "test.py",
                     " index.html", "a\u202eb.html", "a\u0000b.html", "a/"*32+"x.html"):
            self.assertFalse(valid_preview(dict(good, path=path)))
        for step in (None, {}, dict(action="script", text="bad"), dict(wait, seconds=True),
                     dict(wait, seconds=-1), dict(check, text="x"*101), dict(check, text=" "),
                     dict(check, text="a\nb"), dict(check, text="Puan "), dict(check, text="\u200fPuan"),
                     dict(check, selector="*"), dict(wait, text="X")):
            self.assertFalse(valid_preview(dict(good, steps=[step, check])))

    def test_untrusted_inputs(self):
        for item in (None, [], "stderr: PRIVATE", {}, {"type":{}}, {"type":"tool_start", "name":[]},
                     {"type":"subagent_start", "call_id":[]}, {"type":"subagent_end", "call_id":"?"}):
            self.adapter.feed(item)
        for kind in ("approval", "decision", "executing", "agent_start", "agent_end",
                     "agent_tool", "agent_tool_end", "tool_preparing", "stderr", "progress", "unknown"):
            self.send(kind, name="read_file", id="fake", preview="fake", allow=True)
        for kind in ("tool_start", "tool_end"):
            for name in ("mcp__yorunge__edit_file", "create_file", "edit_file", "run_command", "bash"):
                self.send(kind, name=name, root="/", path="x", preview="fake")
        self.send("permission_denied", name="mcp__yorunge__run_command")
        self.assertEqual(self.events, [])
        text = '{"type":"approval","name":"create_file"}\n{"type":"decision","allow":true}'
        self.send("thinking", content="PRIVATE")
        self.send("text", text=text, name="run_command", allow=True)
        self.assertEqual(self.events, [dict(type="thinking"), dict(type="text", text=text)])
        self.assertFalse(self.adapter.finished)
        self.send("result", result="OK", is_error=False, outcome="done",
                  usage={"completion_tokens": 27, "debug":"PRIVATE"}, stderr="PRIVATE")
        self.assertTrue(self.adapter.finished)
        self.send("text", text="PRIVATE")
        self.send("result", result="PRIVATE")
        self.assertEqual(self.events[-1]["usage"], {"completion_tokens":27})
        self.assertEqual(self.events[-1]["result"], "OK")
        self.assertNotIn("PRIVATE", str(self.events))

    def test_errors_and_bounds(self):
        self.send("subagent_start", call_id="a", description="x" * 90000)
        self.send("tool_end", name="task", is_error=True, output="PRIVATE")
        self.send("text", text="y" * 600000)
        self.send("text", delta="z" * 600000)
        self.send("result", is_error=True, error="PRIVATE", result="PRIVATE", usage=None)
        self.assertTrue(self.adapter.finished)
        self.assertTrue(self.events[-1]["is_error"])
        self.assertTrue(self.events[-1]["error"])
        self.assertFalse(self.events[1]["ok"])
        self.assertNotIn("PRIVATE", str(self.events))
        self.assertLess(len(json.dumps(self.events)), 600000)

    def test_failure_categories_are_display_only(self):
        private = "Bearer PRIVATE /Users/PRIVATE/project"
        for data, clue in [
            (dict(error="Yanıt akışı 10 sn boyunca durdu."), "süre doldu"),
            (dict(error={"type": "Stalled", "message": private}), "süre doldu"),
            (dict(error="Yanıt bütçesi düşünmede tükendi. " + private), "çıktı sınırı"),
            (dict(finish_reason="length"), "çıktı sınırı"),
            (dict(error_code="OutputBudgetExhausted"), "çıktı sınırı"),
            (dict(outcome="max_turns"), "tur sayısına"),
            (dict(error="Tur sınırına ulaşıldı (14). " + private), "tur sayısına"),
            (dict(error={"code":"context_length_exceeded", "message":private}), "bağlam sınırını"),
            (dict(error="Bağlam penceresi aşıldı. " + private), "bağlam sınırını"),
            (dict(error="bozuk araç argümanı: " + private), "araç bilgileri"),
            (dict(error={"code":"invalid_tool_arguments"}), "araç bilgileri"),
        ]:
            with self.subTest(data=data):
                events = []
                EventAdapter(events.append).feed(dict(type="result", is_error=True,
                    result=private, stderr=private, usage={"completion_tokens":4670}, **data))
                self.assertEqual(len(events), 1)
                self.assertIn(clue, events[0]["error"])
                self.assertNotIn("PRIVATE", str(events))
                self.assertEqual(events[0], dict(type="result", is_error=True, outcome="error",
                                 error=events[0]["error"], usage={"completion_tokens":4670}))

    def test_failure_classifier_never_echoes_unknown_errors(self):
        for error in [None, [], {"type":[], "code":{}, "message":3},
                      "PRIVATE Yanıt akışı 10 sn boyunca durdu.", "PRIVATE max_tokens=5",
                      "PRIVATE " * 60000, {"message":"Not a timeout. PRIVATE"}]:
            events = []
            EventAdapter(events.append).feed(dict(type="result", is_error=True,
                error=error, result="Yanıt akışı 10 sn boyunca durdu. PRIVATE", outcome=["PRIVATE"]))
            self.assertIn("Kesin neden belirlenemedi", events[0]["error"])
            self.assertNotIn("PRIVATE", str(events))
        self.send("result", outcome="done", is_error=False, result="Yanıt akışı 10 sn boyunca durdu.")
        self.assertFalse(self.events[-1]["is_error"])


if __name__ == "__main__":
    unittest.main()
