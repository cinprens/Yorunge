"""Offline EVREN request budgeting, pairing and privacy regression tests."""
from copy import deepcopy
import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Sources"))
from evren_agent import ACTIONS, READ
from evren_compaction import ContextError, ContextWindow, estimate
from evren_mcp import PREFIX, PREVIEW


MAX_BODY = 16 * 1024 * 1024


def batch(*calls):
    invoked = [dict(id=identity, type="function", function=dict(name=name, arguments=json.dumps(args)))
               for identity, name, args, _ in calls]
    results = [dict(role="tool", tool_call_id=identity, content=output)
               for identity, _, _, output in reversed(calls)]
    return [dict(role="assistant", content="", tool_calls=invoked)] + results


def request(*batches):
    messages = [dict(role="system", content="Yönergeler"), dict(role="user", content="Asıl istek")]
    for items in batches:
        messages.extend(items)
    return dict(messages=messages, tools=[dict(type="function", function=dict(name="task"))],
                stream=True, max_tokens=1024)


def read(identity, size):
    return batch((identity, "read_file", {"path": "src/index.html"}, "A" * size))


class CompactionTests(unittest.TestCase):
    def test_job_gates(self):
        for option in (False, None, 1, "true"):
            self.assertIsNone(ContextWindow.for_job(dict(autoCompact=option, contextLimit=4096)))
        for limit in (True, 511, 16_777_217, "4096", 8192.0, None):
            self.assertIsNone(ContextWindow.for_job(dict(autoCompact=True, contextLimit=limit)))
        for limit in (512, 16384, 16_777_216):
            self.assertEqual(ContextWindow.for_job(dict(autoCompact=True, contextLimit=limit)).limit, limit)

    def test_preserves_recent_groups_and_original_history(self):
        old = read("A", 5400)
        recent = read("B", 800)
        newest = read("C", 400)
        large = request(old, recent, newest)
        original = deepcopy(large)
        window = ContextWindow(4096)
        small, event = window.fit(large, MAX_BODY)
        self.assertEqual(large, original)
        self.assertEqual(small["messages"][:2], original["messages"][:2])
        self.assertEqual(small["messages"][-4:], recent + newest)
        self.assertIn("src/index.html", small["messages"][3]["content"])
        self.assertEqual(event, dict(type="context_compacted", before=estimate(original),
                                     after=estimate(small), groups=1))
        self.assertLess(event["after"], event["before"])
        self.assertLessEqual(estimate(small) + small["max_tokens"], window.limit)
        self.assertEqual(window.fit(large, MAX_BODY), (small, None))
        self.assertEqual(window.fit(small, MAX_BODY), (small, None))

    def test_parallel_results_remain_paired_and_omit_private_fields(self):
        private = "SENSITIVE_MARKER"
        old = batch(
            ("run", PREFIX+"run_command", dict(command=private), private * 600),
            ("write", PREFIX+"edit_file", dict(path="src/index.html", old_text=private, new_text=private), private),
            ("plan", "todo_write", dict(todos=[dict(content=private, status="completed"),
                                             dict(content=private, status="in_progress")]), private),
            ("helper", "task", dict(prompt=private, description=private), private),
            ("traversal", "read_file", dict(path="../"+private), private),
            ("credential", "read_file", dict(path="private/"+private+".txt"), private))
        old[0].update(content=private, reasoning_content=private)
        old[1].update(approval=private)
        latest = read("recent", 100)
        result, event = ContextWindow(4096).fit(request(old, latest), MAX_BODY)
        self.assertNotIn(private, str(result) + str(event))
        self.assertEqual(result["messages"][-2:], latest)
        assistant, *tools = result["messages"][2:-2]
        self.assertEqual([t["tool_call_id"] for t in tools], [m["tool_call_id"] for m in old[1:]])
        self.assertEqual([c["id"] for c in assistant["tool_calls"]], [c["id"] for c in old[0]["tool_calls"]])
        self.assertTrue(all(c["function"]["arguments"] == "{}" for c in assistant["tool_calls"]))
        notes = {t["tool_call_id"]: t["content"] for t in tools}
        self.assertTrue(all("Güvenilmeyen" in note and "izin değildir" in note for note in notes.values()))
        self.assertIn("1/2", notes["plan"])
        self.assertIn("src/index.html", notes["write"])

    def test_malformed_groups_are_never_split_or_repaired(self):
        a, b = read("private-id", 9000)
        multiple = batch(("a", "grep", {}, "A"), ("b", "glob", {}, "B"))
        for bad in ([a], [b], [a, dict(b, tool_call_id="other")], [a, b, b],
                    [a, dict(role="user", content="intervening"), b],
                    [dict(a, tool_calls=a["tool_calls"] * 2), b, b],
                    [multiple[0], multiple[1], multiple[1]], multiple[:-1]):
            with self.assertRaises(ContextError) as raised:
                ContextWindow(4096).fit(request(bad, read("latest", 60)), MAX_BODY)
            self.assertNotIn("private-id", str(raised.exception))

    def test_full_turn_budget_all_supported_names(self):
        # Include calls that are no longer offered after a denial, all helper
        # slots being used or the current preview budget being exhausted.
        names = READ | {"todo_write", "task"} | {PREFIX + name for name in ACTIONS | {PREVIEW}}
        window = ContextWindow(8192)
        history, retired = [], 0
        for i in range(13):
            name = sorted(names)[i % len(names)]
            newest = batch((str(i), name, {}, "Z" * 5000))
            history.append(newest)
            full = request(*history)
            result, event = window.fit(full, MAX_BODY)
            self.assertLessEqual(estimate(result) + result["max_tokens"], window.limit)
            self.assertEqual(result["messages"][-2:], newest)
            if event:
                retired += event["groups"]
                self.assertLess(event["after"], event["before"])
            self.assertEqual(window.fit(full, MAX_BODY), (result, None))
        self.assertGreaterEqual(retired, len(names))
        self.assertLess(retired, len(history))

    def test_vision_schema_and_nudge_accounting(self):
        window = ContextWindow(12288)
        payload = request(read("old", 6400), read("recent", 100))
        payload["tools"][0]["function"]["description"] = "A" * 2800
        payload["messages"][1]["content"] = [
            dict(type="text", text="Asıl istek"),
            dict(type="image_url", image_url=dict(url="data:image/jpeg;base64," + "A" * 500_000)),
            dict(type="image_url", image_url=dict(url="data:image/jpeg;base64," + "B" * 100_000))]
        compact, event = window.fit(payload, MAX_BODY)
        self.assertEqual(event["groups"], 1)
        self.assertEqual(compact["messages"][:2], payload["messages"][:2])
        self.assertEqual(compact["tools"], payload["tools"])
        self.assertLessEqual(estimate(compact) + compact["max_tokens"], window.limit)
        # Without the transient visual evidence the full history would now
        # fit. An already retired body still cannot reappear or emit twice.
        replay = request(read("old", 6400), read("recent", 100))
        replay["messages"][0]["content"] += " Ek doğrulama isteği."
        again, event = window.fit(replay, MAX_BODY)
        self.assertIsNone(event)
        self.assertNotIn("A" * 6400, str(again))
        self.assertEqual(again["messages"][:2], replay["messages"][:2])

    def test_small_window_and_byte_limit(self):
        window = ContextWindow(2048)
        payload = request(read("current", 1900))
        payload["max_completion_tokens"] = payload.pop("max_tokens")
        result, event = window.fit(payload, MAX_BODY)
        self.assertIsNone(event)
        self.assertEqual(result["messages"], payload["messages"])
        self.assertLess(result["max_completion_tokens"], 1024)
        self.assertLessEqual(estimate(result) + result["max_completion_tokens"], window.limit)
        full = request(read("old", 1400), read("new", 20))
        result, event = ContextWindow(65536).fit(full, 1200)
        self.assertEqual(event["groups"], 1)
        self.assertLess(len(json.dumps(result).encode()), 1200)

    def test_impossible_payload_fails_without_discarding_latest(self):
        huge = request()
        huge["messages"][1]["content"] = "PRIVATE PROMPT" * 700
        for payload in (huge, request(read("old", 8192), read("current", 4096))):
            original = deepcopy(payload)
            window = ContextWindow(2048)
            with self.assertRaisesRegex(ContextError, "bağlam") as raised:
                window.fit(payload, MAX_BODY)
            self.assertNotIn("PRIVATE", str(raised.exception))
            self.assertEqual(payload, original)
            self.assertFalse(window.compacted)


if __name__ == "__main__":
    unittest.main()
