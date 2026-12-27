#!/usr/bin/python3 -I
"""A per-session loopback endpoint for the original EVREN CLI."""
import hmac
import http.client
import ipaddress
import json
import os
from pathlib import Path
import secrets
import signal
import subprocess
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from evren_compat import fingerprint, recognized
UNSLOTH = Path(__file__).resolve().parents[1] / "MacOS" / "yorunge-unsloth"
DEFAULT_MODEL = "qwen/qwen4-35b-a3b"
DEFAULT_ADDRESS = "127.0.0.1:1234"
LOCAL = [ipaddress.ip_network(net) for net in
         ("127.0.0.1/32", "192.168.0.0/16", "10.0.0.0/8", "172.16.0.0/12")]


def saved_address():
    if "YORUNGE_LM_ADDRESS" in os.environ:
        return os.environ["YORUNGE_LM_ADDRESS"]
    # Follow the user's LM Studio selection without embedding a private LAN address.
    saved = subprocess.run(["/usr/bin/defaults", "read", "local.yorunge.desktop", "lmAddress"],
                           capture_output=True, text=True, timeout=4)
    return saved.stdout.strip() if saved.returncode == 0 else DEFAULT_ADDRESS


def destination(address):
    url = urlsplit(address if "://" in address else "http://" + address)
    if (url.scheme != "http" or url.username is not None or url.password is not None
            or url.query or url.fragment or url.path not in ("", "/", "/v1", "/v1/")
            or url.port == 0):
        raise ValueError("LM Studio için yerel bir HTTP adresi gerekli.")
    host = ipaddress.IPv4Address("127.0.0.1" if url.hostname == "localhost" else (url.hostname or ""))
    if not any(host in network for network in LOCAL):
        raise ValueError("Yalnızca bu Mac veya özel ağdaki LM Studio kullanılabilir.")
    return str(host), url.port or 1234


class LocalServer(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = False
    unsloth = False

    def __init__(self, address, model):
        self.upstream = destination(address)
        self.model = model
        self.ticket = secrets.token_hex(32)
        super().__init__(("127.0.0.1", 0), Relay)


class UnslothServer(LocalServer):
    """Secret handling and upstream transport stay inside the native helper."""
    unsloth = True

    def __init__(self, address, model):
        url = urlsplit(address)
        if url.scheme not in ("https", "http") or not url.port or url.path != "/v1":
            raise ValueError("Unsloth profili geçersiz.")
        self.address = address
        self.upstream = destination("http" + address[len(url.scheme):])
        self.model = model
        self.ticket = secrets.token_hex(32)
        self.lock = threading.Lock()
        self.running = set()
        self.closed = False
        ThreadingHTTPServer.__init__(self, ("127.0.0.1", 0), Relay)

    def forward(self, handler, body, stream):
        cmd = [str(UNSLOTH), "models" if body is None else "chat", self.address, self.model]
        with self.lock:
            if self.closed:
                return
            proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                    stderr=subprocess.DEVNULL, env=helper_environment())
            self.running.add(proc)
        try:
            try:
                if body:
                    proc.stdin.write(body)
                proc.stdin.close()
            except BrokenPipeError:
                pass
            part = proc.stdout.read1(32768)
            if not part:
                return handler.error(502, "Unsloth yanıt vermedi. Adresi, modeli ve API anahtarını kontrol et.")
            handler.send_response(200)
            handler.send_header("Content-Type", "text/event-stream" if stream else "application/json")
            handler.send_header("Connection", "close")
            handler.end_headers()
            while part:
                handler.wfile.write(part)
                part = proc.stdout.read1(32768)
        finally:
            if proc.poll() is None:
                proc.terminate()
            proc.wait()
            proc.stdout.close()
            with self.lock:
                self.running.discard(proc)

    def server_close(self):
        with self.lock:
            self.closed = True
            for proc in self.running:
                if proc.poll() is None:
                    proc.terminate()
        super().server_close()


class Relay(BaseHTTPRequestHandler):
    # Do not log prompts, headers, paths or model output.
    def log_message(self, *args):
        pass

    def setup(self):
        super().setup()
        self.connection.settimeout(12)

    def error(self, code, message):
        data = json.dumps({"error": {"message": message}}, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def handle_api(self):
        sent = False
        conn = None
        try:
            auth = self.headers.get("Authorization", "").encode("latin-1")
            if not hmac.compare_digest(auth, ("Bearer " + self.server.ticket).encode()):
                return self.error(401, "Yerel oturum doğrulanamadı.")
            if (self.command, self.path) not in {("GET", "/v1/models"), ("POST", "/v1/chat/completions")}:
                return self.error(404, "Bu hizmet yerel modelde sunulmuyor.")
            if self.headers.get("Transfer-Encoding") or len(self.headers.get_all("Content-Length", [])) > 1:
                return self.error(400, "Desteklenmeyen istek.")
            body = None
            headers = {"Accept": "application/json"}
            if self.command == "POST":
                length = int(self.headers.get("Content-Length", 0))
                if not 0 < length <= 16 * 1024 * 1024:
                    return self.error(413, "İstek boyutu sınır dışında.")
                payload = json.loads(self.rfile.read(length))
                if not isinstance(payload, dict) or payload.get("model") != self.server.model:
                    return self.error(400, "Yalnızca seçili LM Studio modeli kullanılabilir: " + self.server.model)
                # LM Studio handles OpenAI function tools. EVREN-hosted tools are unavailable.
                payload.pop("evren_tools", None)
                if not self.server.unsloth and "qwen4" in self.server.model.lower():
                    payload.setdefault("reasoning_effort", "low")
                body = json.dumps(payload, ensure_ascii=False).encode()
                headers["Content-Type"] = "application/json"
                if payload.get("stream"):
                    headers["Accept"] = "text/event-stream"
            if self.server.unsloth:
                return self.server.forward(self, body, headers["Accept"] == "text/event-stream")
            # Direct only. Never forward client authorization, cookies, or redirects.
            conn = http.client.HTTPConnection(*self.server.upstream, timeout=8)
            conn.connect()
            conn.sock.settimeout(240)
            conn.request(self.command, self.path, body, headers)
            res = conn.getresponse()
            if 300 <= res.status < 400:
                return self.error(502, "LM Studio yönlendirmesi reddedildi.")
            if res.status == 200 and self.command == "GET":
                listing = json.loads(res.read(2097152))
                items = [m for m in listing.get("data", []) if isinstance(m, dict) and m.get("id") == self.server.model]
                if not items:
                    return self.error(404, "LM Studio'da seçilen model bulunamadı.")
                data = json.dumps({"object": "list", "data": items}).encode()
            else:
                data = None
            sent = True
            self.send_response(res.status)
            mime = res.getheader("Content-Type", "").split(";")[0].strip().lower()
            self.send_header("Content-Type", "text/event-stream" if mime == "text/event-stream" else "application/json")
            self.send_header("Connection", "close")
            self.end_headers()
            if data is not None:
                self.wfile.write(data)
            else:
                while True:
                    block = res.read1(32768)
                    if not block:
                        break
                    self.wfile.write(block)
        except (BrokenPipeError, ConnectionResetError):
            pass
        except (ValueError, OSError, http.client.HTTPException, AttributeError):
            if not sent:
                self.error(502, "LM Studio'ya ulaşılamadı veya geçersiz yanıt alındı.")
        finally:
            if conn is not None:
                conn.close()
            self.close_connection = True

    do_GET = handle_api
    do_POST = handle_api


def local_env(server, profile):
    # A GUI plan gets a clean process environment, without proxy settings or
    # unrelated credentials. The user's interactive Terminal keeps its setup.
    if os.environ.get("YORUNGE_DESKTOP_PLAN") == "1":
        env = dict(HOME=str(profile), TMPDIR=str(profile), PATH="/usr/bin:/bin:/usr/sbin:/sbin",
                   LANG="en_US.UTF-8", NO_COLOR="1")
    else:
        env = os.environ.copy()
    for name in list(env):
        if (name.startswith("EVREN_") and name != "EVREN_SIMPLE_UI") or name.upper().startswith(("UNSLOTH_", "YORUNGE_")):
            del env[name]
    for key in ("NO_PROXY", "no_proxy"):
        env[key] = "127.0.0.1,localhost"
    env.update(EVREN_API_BASE="http://127.0.0.1:%d/v1" % server.server_port,
               EVREN_LLM_API_KEY=server.ticket, EVREN_CREDENTIAL_STORE="none",
               EVREN_MODEL=server.model, EVREN_HOME=str(profile))
    return env


def desktop_command(exe, profile, port):
    # Reuse the agent sandbox. The Python parent owns the allowlisted upstream.
    # The CLI can only talk to this request's relay and read the project.
    from evren_probe import _POLICY
    binary = str(exe.resolve(strict=True))
    policy = (_POLICY % port) + """
(allow file-read* (subpath (param "PROJECT")))
(deny file-write* (subpath (param "PROJECT")))
"""
    return ["/usr/bin/sandbox-exec", "-D", "BIN=" + binary,
            "-D", "TEST=" + str(profile.resolve(strict=True)),
            "-D", "PROJECT=" + str(Path.cwd().resolve(strict=True)), "-p", policy, binary]


def selected_model(args, default=None):
    # Preserve the native CLI argument vector. Pin the relay to the same model.
    for index, arg in enumerate(args):
        if arg == "--":
            break
        if arg in ("-m", "--model"):
            return args[index + 1] if index + 1 < len(args) else ""
        if arg.startswith(("--model=", "-m=")):
            return arg.split("=", 1)[1]
        if arg.startswith("-m") and len(arg) > 2:
            return arg[2:]
    return default if default is not None else os.environ.get("YORUNGE_LM_MODEL", DEFAULT_MODEL)


def helper_environment():
    return {k: os.environ[k] for k in ("LANG", "HOME", "TMPDIR", "USER", "LOGNAME") if k in os.environ}


def unsloth_profile():
    if not UNSLOTH.is_file():
        raise ValueError("Unsloth bağlantı programı bulunamadı.")
    status = subprocess.check_output([str(UNSLOTH), "status"], env=helper_environment(),
                                     timeout=12, stderr=subprocess.DEVNULL)
    saved = json.loads(status)
    if not saved.get("address") or not saved.get("model"):
        raise ValueError("Önce evren-yerel unsloth kur çalıştır ve modeli seç.")
    pinned = os.environ.get("YORUNGE_UNSLOTH_ENDPOINT", saved["address"])
    if pinned != saved["address"]:
        raise ValueError("Unsloth adresi değişti. Yeni bir sohbet aç.")
    return saved


def launch(args):
    exe = Path.home() / ".local/bin/evren"
    unsloth = args[:1] == ["unsloth"]
    if unsloth:
        args = args[1:]
        if args[:1] == ["kur"]:
            if len(args) > 2:
                raise ValueError("Kurulumda yalnızca sunucu adresi verilebilir. Anahtarı gizli alana gir.")
            try:
                code = subprocess.call([str(UNSLOTH), "setup-gui", *args[1:]], env=helper_environment(),
                                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL)
            except OSError:
                raise ValueError("Unsloth kurulum aracı açılamadı.") from None
            except KeyboardInterrupt:
                code = -signal.SIGINT
            if code == 0:
                print("Unsloth profili kaydedildi.")
                return 0
            if code == 2:
                print("Unsloth kurulumu iptal edildi.", file=sys.stderr)
                return 2
            message = "Unsloth kurulum aracı beklenmedik biçimde kapandı." if code < 0 else "Unsloth kurulumu tamamlanamadı."
            print(message, file=sys.stderr)
            return 1
        saved = unsloth_profile()
        address, model = saved["address"], saved["model"]
        if args == ["durum"]:
            print("Unsloth · %s · %s" % (address, model))
            return 0
        if args == ["kontrol"]:
            return subprocess.call([str(UNSLOTH), "models", address, model], env=helper_environment())
        if selected_model(args, model) != model:
            raise ValueError("Unsloth modeli değişti. Yeni bir sohbet aç veya kurulumu yenile.")
    else:
        address, model = saved_address(), selected_model(args)
    folder = "evren-unsloth" if unsloth else "evren-yerel"
    profile = Path(os.environ.get("YORUNGE_EVREN_HOME", str(Path.home() / "Library/Application Support/Yörünge" / folder)))
    if not model.strip() or model.startswith("-") or len(model) > 180 or not model.isprintable() or not profile.is_absolute():
        raise ValueError("Geçersiz yerel model veya profil.")
    if args and args[0] in ("login", "logout", "quota", "update"):
        raise ValueError("Bu işlem yerel bağlantıda kullanılmaz. Bulut hesabı için evren komutunu kullan.")
    # A version string alone cannot authorize a new binary for private data.
    digest = fingerprint(exe)
    if not recognized(Path.home(), digest):
        raise ValueError("CLI uyumu doğrulanmadı. Ayarlar → Güncellemeler bölümünü aç. İstek gönderilmedi.")
    with (UnslothServer if unsloth else LocalServer)(address, model) as server:
        profile.mkdir(parents=True, exist_ok=True, mode=0o700)
        env = local_env(server, profile)
        thread = threading.Thread(target=server.serve_forever, args=(0.1,), daemon=True)
        thread.start()
        try:
            if sys.stdin.isatty() and not any(arg in args for arg in ("--output-format", "--version", "--help")):
                backend = "Unsloth" if unsloth else "LM Studio"
                print("EVREN CLI · %s  |  %s  →  %s" % (backend, model, address), file=sys.stderr, flush=True)
            stopping = threading.Event()
            def stop(sig, frame):
                stopping.set()
            for sig in (signal.SIGTERM, signal.SIGHUP):
                signal.signal(sig, stop)
            # Interactive Ctrl-C is handled in EVREN's own TUI.
            signal.signal(signal.SIGINT, (lambda *_: None) if sys.stdin.isatty() else stop)
            parent = os.getppid()
            command = [str(exe)]
            if os.environ.get("YORUNGE_DESKTOP_PLAN") == "1":
                if args[:2] != ["--mode", "plan"]:
                    raise ValueError("Masaüstü bağlantısı yalnızca plan modunda çalışır.")
                command = desktop_command(exe, profile, server.server_port)
            if fingerprint(command[-1]) != digest:
                raise ValueError("EVREN CLI değişti. İsteği yeniden başlat.")
            proc = subprocess.Popen(command + args, env=env)
            while proc.poll() is None:
                if stopping.wait(0.1) or os.getppid() != parent:
                    proc.terminate()
                    try:
                        proc.wait(timeout=2)
                    except subprocess.TimeoutExpired:
                        proc.kill()
                        proc.wait()
                    return 130
            return proc.returncode
        finally:
            server.shutdown()
            thread.join(timeout=1)


if __name__ == "__main__":
    try:
        sys.exit(launch(sys.argv[1:]))
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        print("EVREN Yerel · " + str(exc), file=sys.stderr)
        sys.exit(1)
