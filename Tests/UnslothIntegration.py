"""Test the EVREN relay, native HTTP code and OpenAI SSE using synthetic credentials."""
import os
import json
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from LocalEvren import Model, ThreadingHTTPServer, serve, stream, encode, CHAT, MODELS, tested_version, ANSWER

root = Path(__file__).resolve().parents[1]
harness = root / "build/UnslothTest"
launcher = harness / "Resources/evren-yerel.py"
helper = harness / "MacOS/yorunge-unsloth"
identity = "unsloth/fixture"
fake = "dummy-local-key-for-automated-tests"

class Auth(Model):
    def do_GET(self):
        assert self.headers.get("Authorization") == "Bearer " + fake
        assert self.headers.get("Cookie") is None
        self.server.paths.append(self.path)
        if self.server.mode != 200:
            self.send_response(self.server.mode)
            self.send_header("Location", f"http://127.0.0.1:{self.server.server_port}/leak")
            self.end_headers()
            self.wfile.write(fake.encode())
            return
        if self.path==MODELS:
            data=encode({"data":[{"id":identity},{"id":fake}]})
            mime="application/json"
        else:
            assert self.path==CHAT
            payload=json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            assert payload["model"]==identity and "evren_tools" not in payload
            assert fake not in str(payload)
            data=b"".join(stream()).replace(b"qwen/qwen4-35b-a3b", identity.encode())
            mime="text/event-stream"
        self.send_response(200)
        self.send_header("Content-Type",mime)
        self.send_header("Content-Length",str(len(data)))
        self.end_headers()
        self.wfile.write(data)
    do_POST=do_GET

with tempfile.TemporaryDirectory() as d, serve(ThreadingHTTPServer(("127.0.0.1",0),Auth)) as s:
    s.mode=200
    s.paths=[]
    (helper.parent / "port").write_text(str(s.server_port))
    addr = f"http://127.0.0.1:{s.server_port}/v1"
    env={"HOME":str(Path.home()),"PATH":"/usr/bin:/bin:/usr/sbin:/sbin","LANG":"en_US.UTF-8","TMPDIR":d,
         "YORUNGE_EVREN_HOME":d+"/profile","YORUNGE_UNSLOTH_ENDPOINT":addr}
    def run(command,ok=True,**overrides):
        p=subprocess.run(command,cwd=d,env={**env,**overrides},input="",timeout=25,text=True,capture_output=True)
        assert fake not in p.stdout+p.stderr
        assert (p.returncode==0)==ok,(p.stdout,p.stderr)
        return p.stdout
    run([helper,"validate"])
    invoke = [sys.executable, "-I", "-B", launcher, "unsloth"]
    assert identity in run(invoke+["durum"])
    run(invoke+["kontrol"],False,YORUNGE_UNSLOTH_ENDPOINT="http://127.0.0.1:23/v1")
    run(invoke+["-m", "other"],False)
    assert not s.paths
    for code in [401,307]:
        s.mode=code
        run(invoke+["kontrol"],False)
    assert s.paths==[MODELS,MODELS]
    s.mode=200
    assert identity in run(invoke+["kontrol"])
    print("OK Unsloth • local addresses, pinned host and model, Bearer, errors and redirect refusal")
    exe=Path.home()/".local/bin/evren"
    if exe.is_file() and tested_version(exe):
        policy="(version 1)(allow default)(deny network-outbound)(allow network-outbound (remote ip \"localhost:*\"))"
        offline=["/usr/bin/sandbox-exec","-p",policy]
        assert run(offline+[exe,"--version"]).strip()==tested_version(exe)
        cmd=offline+invoke
        assert identity in run(cmd+["models","--refresh"])
        assert ANSWER in run(cmd+["--mode","plan","--no-session","-p","Yerel prova"])
        assert s.paths[-2:]==[MODELS,CHAT]
        print("OK EVREN CLI → native Unsloth helper → authenticated fixture → streamed answer")
        project=Path(d)/"project"
        project.mkdir()
        # The production GUI sets the project as the actual working directory.
        desktop = subprocess.run(invoke+["--mode","plan","--no-session","-m",identity,
                                         "-C",str(project),"-p","Yerel prova"],
                                 cwd=project,env={**env,"YORUNGE_DESKTOP_PLAN":"1"},
                                 capture_output=True,text=True,timeout=25)
        assert desktop.returncode == 0 and ANSWER in desktop.stdout and s.paths[-1]==CHAT
        assert fake not in desktop.stdout+desktop.stderr and not list(project.iterdir())
        print("OK desktop EVREN CLI → restricted relay → local Unsloth helper")
