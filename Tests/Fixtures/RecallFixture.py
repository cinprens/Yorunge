"""Offline relay for AutoRecallTests. Capture one request in the test project."""
import json
import os
from pathlib import Path
import sys

assert sys.flags.isolated and sys.flags.dont_write_bytecode
root = Path.cwd()
assert root.parent.name.startswith("Yorunge-recall-") and root.name == "Project"
args = sys.argv[1:]
if args[0] == "unsloth":
    assert os.environ["YORUNGE_UNSLOTH_ENDPOINT"] == "http://192.168.7.8:8888/v1"
    args = args[1:]
else:
    assert os.environ["YORUNGE_LM_ADDRESS"] == "192.168.7.8:1234"
    assert os.environ["YORUNGE_LM_MODEL"] == "synthetic/QwEn-7B"
assert args[:-1] == ["--mode", "plan", "--no-session", "--max-turns", "8",
                     "--output-format", "stream-json", "-m", "synthetic/QwEn-7B", "-C"]
assert root.samefile(args[-1])
with (root / "delivery.txt").open("x", encoding="utf-8") as delivery:
    delivery.write(sys.stdin.buffer.read().decode("utf-8"))
print(json.dumps(dict(type="result", outcome="done", result="Sınama tamamlandı.")))
