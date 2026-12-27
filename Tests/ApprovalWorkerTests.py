"""Exercise the worker's automatic decision checks without a GUI, model or server."""
import json
from pathlib import Path
import re
import select
import stat
import subprocess
import sys
from tempfile import TemporaryDirectory


def line(value):
    return json.dumps(value, ensure_ascii=False).encode() + b"\n"


def snapshot(tree):
    """Only inspect the synthetic tree. Never read through a link."""
    entries = {}
    for path in tree.rglob("*"):
        info = path.lstat()
        data = path.read_bytes() if stat.S_ISREG(info.st_mode) else None
        entries[path.relative_to(tree)] = (info.st_ino, info.st_mode, info.st_mtime_ns, data)
    return entries


AUTO = object()


def invoke(tree, root, name, args, expected, *, digest=AUTO, change=None, decide=None, contains=None):
    """Distinguish an invalid call, an invalid decision and a policy refusal."""
    before = snapshot(tree)
    arguments = json.dumps(args, ensure_ascii=False)
    job = dict(name=name, root=str(root), arguments=arguments)
    with subprocess.Popen([worker, "--evren-tool"], cwd=root, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as proc:
        try:
            proc.stdin.write(line(job))
            proc.stdin.flush()
            assert select.select([proc.stdout], [], [], 8)[0], "Missing worker response"
            first = json.loads(proc.stdout.readline())
            assert snapshot(tree) == before, "Proposal changed the fixture"
            stamp = first.get("undoDigest")
            reply = None
            if expected == "invalid call":
                assert first["type"] == "tool_result" and first["status"] == "failed"
            else:
                assert first["type"] == "approval" and first["name"] == name
                assert first["root"] == str(root) and first["id"]
                if name == "run_command":
                    assert first["preview"] == args["command"] and "undoDigest" not in first
                    assert "fileArguments" not in first
                    stamp = first.get("safeDigest")
                else:
                    assert "safeDigest" not in first
                    assert first["path"] == args["path"] and first["fileArguments"] == arguments
                    assert isinstance(stamp, str) and stamp.count(".") == 1
                if change:
                    change()
                    before = snapshot(tree)
                decision = dict(type="decision", id=first["id"], allow=True)
                decision.update(decide(first) if decide else dict(autoDigest=stamp if digest is AUTO else digest))
                reply = line(decision)
            rest, _ = proc.communicate(reply, timeout=8)
        finally:
            if proc.poll() is None:
                proc.kill()
        events = [json.loads(raw) for raw in rest.splitlines()]
        if expected != "done" or name == "run_command":
            assert snapshot(tree) == before, "Rejected or read-only proposal changed the fixture"
        if expected == "invalid call":
            assert proc.returncode == 0 and not events
        elif expected == "invalid decision":
            assert proc.returncode == 1 and len(events) == 1
            assert events[0]["type"] == "result" and events[0]["is_error"] is True
        else:
            assert proc.returncode == 0 and events[-1]["type"] == "tool_result"
            assert events[-1]["status"] == expected
            if expected == "done" and name == "run_command":
                assert events[:-1] == [dict(type="executing", name=name)]
                assert events[-1]["text"] and stamp not in str(events)
                assert "HIDDEN_FIXTURE" not in str(events)
                if contains:
                    assert contains in events[-1]["text"]
            elif expected == "denied":
                assert len(events) == 1
        return stamp


def terminal(tree, root, file_digest):
    (root / "README.md").write_text("Yörünge örneği\n", encoding="utf-8")
    (root / ".env").write_text("HIDDEN_FIXTURE")

    def command(text, expected="invalid decision", *, eligible=True, manual=False, contains=None, **extra):
        def decide(request):
            if eligible:
                assert re.fullmatch("[a-f0-9]{64}", request["safeDigest"])
            else:
                assert "safeDigest" not in request
            fields = {} if manual else dict(safeDigest=request.get("safeDigest"))
            fields.update(extra)
            return fields
        return invoke(tree, root, "run_command", dict(command=text), expected, decide=decide, contains=contains)

    pwd = command("pwd", "done")
    command("ls -la", "done", contains="README.md")
    command("cat README.md", "done", contains="Yörünge örneği")
    command("ls -la", safeDigest=pwd)
    command("pwd", id="wrong")
    command("pwd", allow=False)
    command("pwd", unexpected=True)
    command("pwd", autoDigest=file_digest)
    for malformed in (None, 17, "", "broken", "0" * 64):
        command("pwd", safeDigest=malformed)
    # The original three-field decision still denies either kind of proposal.
    command("pwd", "denied", manual=True, allow=False)
    command("printf test", "denied", eligible=False, manual=True, allow=False)
    for unsafe in ("pwd > changed.txt", "pwd; ls", "cat .env", "cat ../outside.txt"):
        command(unsafe, eligible=False, safeDigest=pwd)
    return pwd


def exercise(tree):
    root = tree / "Project"
    root.mkdir()
    content = "<h1>Merhaba</h1>\n"

    def create(path, expected, **kwargs):
        return invoke(tree, root, "create_file", dict(path=path, content=content), expected, **kwargs)

    def edit(path, expected, **kwargs):
        return invoke(tree, root, "edit_file", dict(path=path, old_text="Merhaba", new_text="Merhaba Dünya"),
                      expected, **kwargs)

    good = create("index.html", "done")
    page = root / "index.html"
    assert page.read_text() == content
    invoke(tree, root, "run_command", dict(command="pwd"), "invalid decision", digest=good)
    safe = terminal(tree, root, good)
    create("other.html", "invalid decision", decide=lambda _: dict(safeDigest=safe))
    create("other.html", "invalid decision", decide=lambda req: dict(safeDigest=safe, autoDigest=req["undoDigest"]))
    create("other.html", "invalid decision", digest=good)
    create("broken.html", "invalid decision", digest="broken")
    create("malformed.html", "invalid decision", digest=17)
    create("null.html", "invalid decision", digest=None)
    create("helper.py", "failed")
    create("../outside.html", "invalid call")
    edit("missing.txt", "invalid call")
    (root / "link.html").symlink_to(page)
    edit("link.html", "invalid call")
    excluded = tree / "Example.app"
    excluded.mkdir()
    invoke(tree, excluded, "create_file", dict(path="index.html", content=content), "failed")

    executable = root / "script.txt"
    executable.write_text(content)
    executable.chmod(0o700)
    edit("script.txt", "failed")

    # Even a matching decision cannot overwrite a newer user edit. Replaying
    # the old digest on a fresh request also fails with the correct request ID.
    revised = content + "<p>Kullanıcı ekledi</p>\n"
    stale = edit("index.html", "failed", change=lambda: page.write_text(revised))
    assert page.read_text() == revised
    edit("index.html", "invalid decision", digest=stale)
    edit("index.html", "done")
    assert page.read_text() == revised.replace("Merhaba", "Merhaba Dünya")


if __name__ == "__main__":
    worker = str(Path(sys.argv[1]).resolve(strict=True))
    work = Path(__file__).resolve().parent.parent / "work"
    work.mkdir(exist_ok=True)
    with TemporaryDirectory(prefix="Yorunge-worker-fixture-", dir=work) as directory:
        exercise(Path(directory))
    print("OK worker automatic decisions, path policy, executable files, stale snapshots and safe terminal")
