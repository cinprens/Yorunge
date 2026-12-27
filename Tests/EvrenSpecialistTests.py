"""Specialist routing without sockets, credentials, EVREN or a running model."""
import json
from pathlib import Path
import sys
import threading
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Sources"))
from evren_agent import Failure, Server
from evren_events import EventAdapter
from evren_reviews import PeerReview, valid_review
from evren_specialists import ROLES, SpecialistError, Specialists


def server(mode="manual", roles=("qa", "design")):
    # Exercise the real filtering and validation methods without opening a port.
    api = Server.__new__(Server)
    api.lock = threading.Lock()
    api.specialists = Specialists.for_job(dict(specialists=dict(mode=mode, roles=list(roles))))
    api.checked_catalog, api.rejected, api.workspace = False, False, False
    api.root, api.thinking, api.model = None, None, "test"
    api.evidence, api.images, api.schemas, api.pending = [], [], [], []
    api.tasks = 0
    return api


def offer(api):
    params = dict(properties=dict(model={}, description={}, prompt={}), required=["description", "prompt"])
    schema = dict(type="function", function=dict(name="task", parameters=params))
    payload = dict(tools=[schema], messages=[dict(role="user", content="Deneme")])
    offered = api.prepare(payload)
    if "task" not in offered:
        assert "tools" not in payload
        return []
    return params["properties"]["role"]["enum"]


def call(role, **extra):
    args = dict(role=role, agent="general", model="foreign", description="İncele", prompt="İş")
    args.update(extra)
    return dict(function=dict(name="task", arguments=json.dumps(args)))


def dispatch(api, *calls):
    api.validate_calls(calls, {"task"})
    return [json.loads(c["function"]["arguments"]) for c in calls]


class SpecialistTests(unittest.TestCase):
    def test_job_validation(self):
        self.assertIsNone(Specialists.for_job({}))
        for spec in (None, [], {}, dict(mode="bad", roles=[]), dict(mode="manual", roles=[]),
                     dict(mode="solo", roles=["qa"]), dict(mode="auto", roles=["qa", "qa"]),
                     dict(mode="auto", roles=["design", "qa", "game"]), dict(mode="manual", roles=[{}]),
                     dict(mode="manual", roles=["PRIVATE"]), dict(mode="auto", roles="qa")):
            with self.assertRaises(SpecialistError) as caught:
                Specialists.for_job(dict(specialists=spec))
            self.assertNotIn("PRIVATE", str(caught.exception))

    def test_explicit_role_wins_over_defaults(self):
        for requested, expected in [(["qa", "qa"], ["qa", "design"]), ([None, "qa"], ["design", "qa"]),
                                    (["PRIVATE", "other"], ["qa", "design"]), (["design", {}], ["design", "qa"])]:
            api = server()
            args = dispatch(api, *map(call, requested))
            self.assertEqual(list(api.specialists.issued.values()), expected)
            for task, role in zip(args, expected):
                self.assertEqual(set(task), {"agent", "description", "prompt"})
                self.assertEqual(task["agent"], "explore")
                self.assertIn(ROLES[role][1], task["prompt"])
                self.assertNotIn("PRIVATE", str(task))
                self.assertNotIn("foreign", str(task))

    def test_remaining_manual_roles_after_single_call(self):
        api = server()
        self.assertEqual(offer(api), ["qa", "design"])
        first, = dispatch(api, call("design"))
        self.assertEqual(offer(api), ["qa"])
        second, = dispatch(api, call("design", description=first["description"]))
        self.assertEqual(api.specialists.identify(second["description"]), ("qa", "İncele"))
        self.assertEqual(offer(api), [])
        with self.assertRaises(Failure):
            dispatch(api, call("qa"))
        self.assertEqual(list(api.specialists.issued.values()), ["design", "qa"])

    def test_solo_rejected_and_unauthorized_batches(self):
        for api in (server("solo", ()), server()):
            api.rejected = api.specialists.mode != "solo"
            self.assertEqual(offer(api), [])
            with self.assertRaises(Failure):
                dispatch(api, call("qa"))
            self.assertFalse(api.specialists.issued)
        api = server(roles=("qa",))
        with self.assertRaises(Failure):
            dispatch(api, call("qa"), call("qa"))
        self.assertEqual(offer(api), ["qa"])

    def test_limits_and_atomic_commit(self):
        api = server("auto", ("architect",))
        self.assertEqual(set(offer(api)), set(ROLES))
        for bad in (call("qa", prompt=" "), call("qa", prompt="a" * 32500)):
            with self.assertRaises(Failure):
                dispatch(api, call(None), bad)
            self.assertEqual((api.tasks, api.specialists.issued), (0, {}))
        with self.assertRaises(Failure):
            dispatch(api, call(None), call("qa"), call("game"))
        dispatch(api, call(None), call("qa"))
        self.assertNotIn("architect", offer(api))
        dispatch(api, call("game"), call("performance"))
        self.assertEqual(api.tasks, 4)
        self.assertEqual(offer(api), [])
        with self.assertRaises(Failure):
            dispatch(api, call("developer"))

    def test_reversed_starts_with_redacted_identical_titles(self):
        api = server()
        tasks = dispatch(api, *(call(r, description="token=PRIVATE") for r in ("qa", "design")))
        events = []
        adapter = EventAdapter(events.append, specialists=api.specialists)
        for t in tasks:
            adapter.feed(dict(type="tool_start", name="task", summary="task[explore]: " + t["description"]))
        for i in (1, 0):
            adapter.feed(dict(type="subagent_start", call_id=str(i), description=tasks[i]["description"],
                              specialist="forged"))
        for i in (0, 1):
            adapter.feed(dict(type="subagent_end", call_id=str(i), status="done"))
        for text in ("test", "görünüm"):
            adapter.feed(dict(type="tool_end", name="task", output=text))
        adapter.feed(dict(type="result", result="Tamam"))
        self.assertEqual([e["specialist"] for e in events[:2]], ["design", "qa"])
        self.assertEqual([(e["id"], e["summary"]) for e in events[2:-1]],
                         [(events[1]["id"], "test"), (events[0]["id"], "görünüm")])
        for raw in ("[Y:", "PRIVATE", "forged"):
            self.assertNotIn(raw, str(events))

    def test_missing_and_failed_reports(self):
        for result in (None, dict(output=" "), dict(is_error=True, output="PRIVATE")):
            api = server()
            task, = dispatch(api, call("qa"))
            events = []
            adapter = EventAdapter(events.append, specialists=api.specialists)
            adapter.feed(dict(type="subagent_start", call_id="one", description=task["description"]))
            adapter.feed(dict(type="subagent_end", call_id="one", status="done"))
            if result:
                adapter.feed(dict(type="tool_end", name="task", **result))
            adapter.feed(dict(type="result", result="Tamam"))
            self.assertFalse(events[1]["ok"])
            self.assertTrue(events[2]["issue"])
            self.assertIn("Test", events[2]["detail"])
            self.assertIn("Arayüz", events[2]["detail"])
            self.assertNotIn("PRIVATE", str(events))

    def test_only_unreported_manual_role_warns(self):
        api = server()
        task, = dispatch(api, call("qa"))
        events = []
        adapter = EventAdapter(events.append, specialists=api.specialists)
        adapter.feed(dict(type="subagent_start", call_id="one", description=task["description"]))
        adapter.feed(dict(type="tool_end", name="task", output="Beklenen sonuç"))
        adapter.feed(dict(type="subagent_start", call_id="two", description="[Y:fake] X", specialist="design"))
        adapter.feed(dict(type="tool_end", name="task", output="Bir rapor"))
        adapter.feed(dict(type="result", result="Tamam"))
        self.assertNotIn("specialist", events[2])
        self.assertNotIn("Test", events[-2]["detail"])
        self.assertIn("Arayüz", events[-2]["detail"])


class PeerReviewTests(unittest.TestCase):
    def setUp(self):
        self.events = []
        self.server = server()
        self.review = PeerReview.for_job({"peerReview": True}, self.server.specialists, self.events.append)
        self.server.reviews = self.review
        self.tasks = dispatch(self.server, call("qa"), call("design"))

    def test_optional_and_bounded(self):
        for api in (server("solo", ()), server("manual", ("qa",))):
            self.assertIsNone(PeerReview.for_job({"peerReview": True}, api.specialists, print))
        for option in (None, 1, "true", [], {}):
            with self.assertRaises(SpecialistError):
                PeerReview.for_job({"peerReview": option}, self.server.specialists, print)
        self.assertIsNone(PeerReview.for_job({}, self.server.specialists, print))
        self.assertEqual(offer(self.server), [])
        self.assertIsNone(self.review.advance(allowed=False))
        self.assertIsNone(self.review.advance(allowed=True))
        self.assertEqual(self.events, [dict(type="peer_review", stage="skipped")])

    def test_format_needs_one_verdict_and_evidence(self):
        for text in ("BULGU: UYGUN\nBaşka bir görüş", "BULGU: \n[alt ajan explore: 0 araç çağrısı]",
                     "UYGUN: **", "BELİRSİZ: <tool_call>bad", "Yok", "UYGUN: BULGU: kanıt"):
            self.assertFalse(valid_review(text), text)
        for text in ("**UYGUN:** Örnek doğru.", "BELİRSİZ: veri yok", "Bulgu: toplam yanlış"):
            self.assertTrue(valid_review(text))

    def test_redacted_input_does_not_cross(self):
        adapter = EventAdapter(self.events.append, specialists=self.server.specialists, reviews=self.review)
        for task, output in zip(self.tasks, ("Hata yok", "token=PRIVATE")):
            adapter.feed(dict(type="subagent_start", call_id="x", description=task["description"]))
            adapter.feed(dict(type="tool_end", name="task", output=output, reviewOf="qa"))
        self.assertIsNone(self.review.advance(allowed=True))
        self.assertEqual(self.review.stage, "skipped")
        self.assertNotIn("PRIVATE", str(self.events))
        self.assertNotIn("reviewOf", str(self.events))

    def pair(self):
        self.review.record("design", "", "design_report")
        self.review.record("qa", "", "qa_report")
        batch = self.review.advance(allowed=True)
        self.assertEqual(len(batch), 2)
        self.review.record("qa", "design", "BULGU: hata var")
        self.review.record("design", "qa", "UYGUN: sorun yok")
        self.assertIsNone(self.review.advance(allowed=True))
        self.assertEqual(self.review.stage, "assessing")
        return batch

    def test_distinct_untrusted_quotes_and_transcript(self):
        batch = self.pair()
        self.assertNotIn("qa_report", str(batch[0]))
        self.assertIn("design_report", str(batch[0]))
        self.assertNotIn("design_report", str(batch[1]))
        self.assertIn("qa_report", str(batch[1]))
        parked = [dict(role="assistant", tool_calls=batch), dict(role="tool", content="untrusted")]
        outgoing = list(parked)
        self.review.describe_calls(outgoing)
        self.assertNotIn("_report", str(outgoing))
        self.assertIn("qa_report", str(parked))
        self.assertIn("untrusted", str(outgoing))
        self.assertEqual([c["id"] for c in outgoing[0]["tool_calls"]], [c["id"] for c in batch])
        self.assertIsNone(self.review.advance(allowed=True))

    def test_all_current_edits_must_be_reread_in_a_later_batch(self):
        self.pair()
        self.review.action("edit_file", "a", "failed")
        self.assertEqual(self.review.stage, "assessing")
        for path in ["a", "b"]:
            self.review.action("edit_file", path, "done")
        self.review.begin_reads(["a", "b"])
        self.review.read("a")
        self.review.action("edit_file", "b", "done")
        self.review.read("b")
        self.assertEqual(self.review.stage, "edited")
        self.review.begin_reads(["b"])
        self.review.read("b")
        self.assertEqual(self.review.stage, "readback")
        self.review.action("edit_file", "a", "denied")
        self.review.action("edit_file", "a", "done")
        self.assertEqual(self.review.stage, "denied")


if __name__ == "__main__":
    unittest.main()
