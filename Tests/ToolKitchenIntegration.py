"""Run with /usr/bin/python3 -I -B Tests/ToolKitchenIntegration.py build/KitchenSession/ToolKitchenTests."""
import json
import re
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from AgentIntegration import answer, calls, names

CREATE, OPEN = "create_local_tool", "open_local_tool"
MAIN = {OPEN, "delegate_task"}
KITCHEN = {OPEN, CREATE}
AUTO = {CREATE}
STEPS = [
    ("main", MAIN), ("discover", AUTO), ("reuse", MAIN), ("private", MAIN),
    ("compare", MAIN), ("none", AUTO), ("queue", MAIN), ("automatic", AUTO),
    ("priority", MAIN), ("question", KITCHEN), ("create", KITCHEN),
    ("refuse", KITCHEN), ("broken", KITCHEN), ("repair", KITCHEN), ("manual", KITCHEN),
    ("upgrade", AUTO), ("regression", AUTO), ("regression-retry", AUTO), ("duplicate", AUTO)
]
BOX = dict(name="Kutu Adedi", description="Kutu sayısı ile her kutudaki parça sayısını çarpar.",
           fields="Kutu|Adet", code="const pieces=num(1); return num(0)*pieces;",
           test_a="3|7", expect_a="21", test_b="8|4", expect_b="32", input="")
FRAME = dict(name="Çerçeve Çevresi", description="Dikdörtgen çerçevenin çevresini hesaplar.",
             fields="En|Boy", code="return 2*(num(0)+num(1));",
             test_a="3|4", expect_a="14", test_b="5|7", expect_b="24", input="13|17")
# The first synthetic check passes. The second deliberately fails in the
# actual factory executable, even after the single allowed repair attempt.
BROKEN = dict(name="Çifte Ölçek", description="Değeri iki katına çıkarır.",
              fields="Değer", code="return num(0)*2;",
              test_a="3", expect_a="6", test_b="4", expect_b="99", input="")
LATE = dict(BROKEN, name="Gecikmiş Araç", expect_b="8")
UPGRADE = dict(BOX, description="Negatif adetleri reddeder ve toplam parça sayısını hesaplar.",
               code="const a=num(0), b=num(1); if(a<0 || b<0) throw 1; return a*b;",
               test_a="0|9", expect_a="0", test_b="11|12", expect_b="132")
# Both new assertions pass for addition. The saved multiplication checks
# must still run first and cannot be replaced by the proposed expectations.
REGRESSION = dict(BOX, code="return num(0)+num(1);",
                  test_a="6|9", expect_a="15", test_b="9|2", expect_b="11")
DUPLICATE = dict(BOX, name="Koli Ürün Sayısı", fields="Koli|Parça", code="return num(1) * num(0);")


def reply(step, expected, req, root):
    assert req["model"] == "kitchen-fixture" and req["stream"] is True
    assert names(req) == expected and len(req["tools"]) == len(expected), step
    system, *history = req["messages"]
    assert system["role"] == "system" and history[-1]["role"] == "user"
    prompt = history[-1]["content"]
    if expected == MAIN:
        assert CREATE not in str(req) and "PROFIL_IZI" in prompt
        assert "MUTFAK_TASLAK" not in str(req)
    else:
        assert "Araç Mutfağı" in system["content"]
        for marker in ("PROFIL_IZI", "ANA_YANIT", "ANA_TASLAK", "MUTFAK_TASLAK", "Deniz", "10904"):
            assert marker not in str(req), (step, marker)
    if expected == AUTO:
        assert len(history) == 1 and set(history[0]) == {"role", "content"}
        hint = prompt.splitlines()[0] if step == "regression-retry" else prompt
        assert not any(c.isdigit() for c in hint) and "deniz" not in prompt.lower()
        assert OPEN not in str(req)
    if step in ("upgrade", "regression", "regression-retry", "duplicate"):
        rules = system["content"]
        menu, = [json.loads(line) for line in rules.splitlines() if line.startswith("[{")]
        assert [entry["name"] for entry in menu].count(BOX["name"]) == 1
        assert all(row["code"] not in str(req) for row in (BOX, UPGRADE, REGRESSION))
        assert ("t2 aracını yerinde" in rules) == (step != "duplicate")
        if step == "duplicate":
            assert "ambalaj" in prompt
            return calls((CREATE, DUPLICATE))
        assert menu[1]["id"] == "t2" and menu[1]["name"] == BOX["name"]
        assert menu[1]["description"].endswith("Girdi Kutu|Adet")
        assert ("Önceki taslak testi geçemedi" in prompt) == (step == "regression-retry")
        if step == "upgrade":
            assert "negatif" in prompt
            return calls((CREATE, UPGRADE))
        assert "ondalık" in prompt and UPGRADE["description"] in menu[1]["description"]
        if step == "regression-retry":
            assert "1. testte" in prompt and BOX["test_a"] not in prompt
        return calls((CREATE, REGRESSION))
    if step == "main":
        assert "376" in prompt and "Deniz" in prompt
        return answer("ANA_YANIT 10904")
    if step == "discover":
        assert "paket" in prompt and "toplam" in prompt
        return calls((CREATE, BOX))
    if step == "reuse":
        assert "altışar" in prompt
        menu, = [item["function"] for item in req["tools"] if item["function"]["name"] == OPEN]
        entry = re.search(r"(?m)^(t\d+) · Kutu Adedi — ", menu["description"])
        assert entry, "The newly verified tool is absent from the next model catalog"
        return calls((OPEN, dict(tool_id=entry[1], input="7|6")))
    if step == "private":
        assert "gizli maliyeti" in prompt
        return answer("Tamam.")
    if step == "compare":
        assert "film sürelerini" in prompt
        return answer("Karşılaştırıldı.")
    if step == "none":
        assert "film" in prompt and "kıyasla" in prompt
        return answer("YOK")
    if step == "queue":
        assert "raf dizilimini" in prompt
        return answer("Gruplandı.")
    if step in ("automatic", "manual"):
        # Signal only once the real child has reached the model. The Swift test
        # can then interrupt an in-flight call without depending on a sleep.
        assert ("raf" in prompt if step == "automatic" else "Durdurulacak" in prompt)
        (root / (step + ".waiting")).touch()
        deadline = time.monotonic() + 12
        while not (root / (step + ".release")).exists():
            if time.monotonic() > deadline:
                raise AssertionError("Timed out while waiting for cancellation: " + step)
            time.sleep(0.02)
        return calls((CREATE, LATE))
    if step == "priority":
        assert "Sadece selam" in prompt
        (root / "automatic.release").touch()
        return answer("Selam.")
    if step == "question":
        assert history == [dict(role="user", content="Bir ölçü aracı önerir misin?")]
        return answer("Hangi ölçüleri kullanacaksın?")
    if step == "create":
        assert history == [dict(role="user", content="Bir ölçü aracı önerir misin?"),
                           dict(role="assistant", content="Hangi ölçüleri kullanacaksın?"),
                           dict(role="user", content="Çerçeve için en ve boy kullan. Değerler 13 ve 17.")]
        return calls((CREATE, FRAME))
    if step == "refuse":
        assert "Yetkisiz çağrı" in prompt
        return calls(("run_command", dict(command="pwd")))
    assert step in ("broken", "repair") and prompt.startswith("Bozuk hesap örneğini dene.")
    assert ("Önceki taslak testi geçemedi" in prompt) == (step == "repair")
    if step == "repair":
        assert "2. testte" in prompt and BROKEN["code"] not in prompt
    return calls((CREATE, BROKEN))


class Model(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        srv = self.server
        step = None
        try:
            with srv.lock:
                step, expected = STEPS[len(srv.seen)]
                srv.seen.append(step)
            assert self.path == "/v1/chat/completions" and self.client_address[0] == "127.0.0.1"
            assert "Authorization" not in self.headers and "Cookie" not in self.headers
            request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            status, data, headers = reply(step, expected, request, srv.root)
        except Exception as error:
            srv.errors.append((step, error))
            status, data, headers = 500, b"unexpected request", {}
        try:
            self.send_response(status)
            for key, value in headers.items():
                self.send_header(key, value)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
        except (ConnectionResetError, BrokenPipeError) as error:
            if step not in ("automatic", "manual"):
                srv.errors.append((step, error))
        finally:
            if step in ("automatic", "manual"):
                (srv.root / (step + ".done")).touch()


def main():
    binary = Path(sys.argv[1]).resolve(strict=True)
    for name in ("yorunge-local", "yorunge-factory"):
        sibling = binary.with_name(name)
        assert sibling.is_file() and not sibling.is_symlink(), "Missing local test executable: " + name
    with tempfile.TemporaryDirectory(prefix="YorungeKitchen-") as tmp, ThreadingHTTPServer(("127.0.0.1", 0), Model) as server:
        server.root = Path(tmp).resolve()
        server.seen, server.errors, server.lock = [], [], threading.Lock()
        thread = threading.Thread(target=server.serve_forever, args=(0.05,), daemon=True)
        thread.start()
        try:
            proc = subprocess.run([str(binary), str(server.server_port), str(server.root)], cwd=tmp, timeout=80)
        finally:
            server.shutdown()
            thread.join()
        if server.errors:
            step, error = server.errors[0]
            raise AssertionError(f"Loopback fixture failed at {step}: {server.seen}") from error
        proc.check_returncode()
        assert server.seen == [step for step, _ in STEPS], server.seen
        print("OK loopback request sequence, isolated scopes and single repair")


if __name__ == "__main__":
    main()
