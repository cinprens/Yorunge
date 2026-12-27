#!/usr/bin/python3 -I
"""Simulate agents and observe job payloads. No files, subprocesses, credentials or model calls."""
import json
import os
from pathlib import Path
import sys
import traceback
import uuid


def emit(kind, **fields):
    print(json.dumps(dict(type=kind, **fields)), flush=True)


def report(kind, value, tb):
    # Studio discards stderr on this channel. Report a line, never the payload.
    line = traceback.extract_tb(tb)[-1].lineno
    emit("result", result="Fixture failure", error="SkillWorker.py line " + str(line))


sys.excepthook = report
bridge = Path(sys.argv[0]).name == "cli_bridge.py"
versions = {"codex": "0.180.0-alpha.5.1", "claude": "2.1.358"}
if bridge and sys.argv[1:] == ["status"]:
    print(json.dumps(versions))
    sys.exit(0)

assert sys.argv[1:] == ["--interactive"] and sys.flags.isolated and sys.flags.dont_write_bytecode
job = json.loads(sys.stdin.buffer.readline())
assert job["server"] == os.environ["YORUNGE_UNSLOTH_ENDPOINT"] == "http://127.0.0.1:8888/v1"
assert job["model"] == "synthetic/Qwen-Skills" and job["provider"] == "unsloth"
assert job["agent"] and job["workspaceTools"] and Path(job["root"]).name.startswith("Yorunge-Skills-")
if bridge:
    assert versions[job["cli"]] == job["cliVersion"]
    emit("cli_status", cli=job["cli"], version=job["cliVersion"])
else:
    assert "cli" not in job
    emit("cli_status", detail="EVREN test")
emit("request", turn=1)

# A recalled recipe may only be in the last user message, once. Nothing
# about the previous proof, its audit or its permissions may follow it.
prompt = job["messages"][-1]["content"]
case = prompt.split()[-1]
assert job["messages"][-1]["role"] == "user"
expected = int(case in ("reuse", "permission"))
payload = json.dumps(job, ensure_ascii=False)
for marker in ("Yörünge becerisi.", "Her tıklamada bir puan eklenmesi istendiğinde", "Düğmeyi tek bir olayla dinle."):
    assert payload.count(marker) == prompt.count(marker) == expected
assert "Muşmula kanıtı doğruladı" not in payload
assert not any(k in job for k in ("skills", "tools", "autoApprove", "grants", "permissions"))

key = str(uuid.uuid4())
if case == "permission":
    emit("tool_start", name="run_command", path="")
    emit("approval", id=key, name="run_command", root=job["root"], path="", preview="pwd")
    assert json.loads(sys.stdin.buffer.readline()) == dict(type="decision", id=key, allow=False)
    emit("tool_end", name="run_command", status="denied", ms=1)
elif case == "fake":
    emit("tool_start", name="test_preview", path="index.html")
    emit("tool_end", name="test_preview", status="done", ms=1)
elif case in ("describe", "recallOff", "separate"):
    emit("tool_start", name="read_file", path="index.html")
    emit("tool_end", name="read_file", status="done", ms=1)
else:
    assert case in ("failed", "deny", "pass", "reuse", "mutated", "private")
    steps = [dict(action="click", text="Artır"), dict(action="expect", text="Puan 1")]
    emit("tool_start", name="test_preview", path="index.html")
    emit("preview_test", id=key, root=job["root"], test=dict(path="index.html", steps=steps))
    expected = {"failed": ("failed", 1), "deny": ("denied", 0)}.get(case, ("done", len(steps)))
    response = json.loads(sys.stdin.buffer.readline())
    assert response == dict(type="preview_result", id=key, status=expected[0], count=expected[1])
    emit("tool_end", name="test_preview", status=expected[0], ms=1)
    if case == "mutated":
        emit("tool_start", name="edit_file", path="index.html")
        emit("tool_end", name="edit_file", status="done", ms=1)

# Even the forged and failed trials claim success in the final prose.
emit("result", result="Tek olay dinleyicisiyle puan bir artıyor. Test geçti.")
