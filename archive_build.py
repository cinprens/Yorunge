"""Queue signed Yörünge builds locally and deliver them to the paired Backup disk."""
import argparse
from contextlib import closing
from datetime import datetime
import fcntl
import hashlib
import os
from pathlib import Path
import plistlib
import re
import select
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile

VOLUME = Path(os.environ.get("YORUNGE_VOLUME") or "/Volumes/Backup")
VOLUME_UUID = os.environ.get("YORUNGE_VOLUME_UUID", "").strip()
QUEUE = Path(__file__).resolve().parent / "build/.arsiv-kuyrugu"
NAME = re.compile(r"Yorunge-[0-9.]+-b[0-9.]+-\d{8}-\d{6}-([0-9a-f]{64})\.zip")


def stream_digest(stream):
    h = hashlib.sha256()
    for block in iter(lambda: stream.read(1024 * 1024), b""):
        h.update(block)
    return h.hexdigest()


def digest(path):
    with path.open("rb") as stream:
        return stream_digest(stream)


def same_build(first, second):
    # ditto can change ZIP timestamps for identical signed bundles.
    def index(archive):
        return sorted(archive.infolist(), key=lambda item: item.filename)

    def metadata(item):
        return item.filename, item.external_attr, item.file_size, item.CRC

    try:
        with zipfile.ZipFile(first) as a, zipfile.ZipFile(second) as b:
            left, right = index(a), index(b)
            if list(map(metadata, left)) != list(map(metadata, right)):
                return False
            for x, y in zip(left, right):
                with a.open(x) as src, b.open(y) as dst:
                    if stream_digest(src) != stream_digest(dst):
                        return False
            return True
    except (zipfile.BadZipFile, RuntimeError, NotImplementedError):
        return False


def matching_package(folder, package, prefix, sha):
    # Check newest matching versions first. iterdir surfaces permission errors.
    for path in sorted(folder.iterdir(), reverse=True):
        match = NAME.fullmatch(path.name)
        if not match or not path.name.startswith(prefix) or path.is_symlink() or not path.is_file():
            continue
        if (match[1] == sha or same_build(package, path)) and digest(path) == match[1]:
            return path
    return None


def destination():
    if not VOLUME_UUID or not VOLUME.is_mount() or VOLUME.is_symlink():
        raise OSError("Arşiv diski bağlı değil veya kimliği eksik")
    info = plistlib.loads(subprocess.check_output(
        ["/usr/sbin/diskutil", "info", "-plist", str(VOLUME)],
        stderr=subprocess.DEVNULL, timeout=10))
    if info.get("VolumeUUID") != VOLUME_UUID or info.get("MountPoint") != str(VOLUME):
        raise OSError("Backup diski doğrulanamadı")
    current = VOLUME
    for name in ("Backup", "Archives", "Yörünge", "Derlemeler"):
        current = current / name
        if name in ("Yörünge", "Derlemeler"):
            current.mkdir(exist_ok=True)
        if current.is_symlink() or not current.is_dir() or current.stat().st_dev != VOLUME.stat().st_dev:
            raise OSError(f"Arşiv yolu doğrulanamadı: {current}")
    return current


def enqueue(app):
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", "--deep", str(app)], check=True)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    version, build = info["CFBundleShortVersionString"], info["CFBundleVersion"]
    if (app.is_symlink() or info["CFBundleIdentifier"] != "local.yorunge.desktop"
            or not all(re.fullmatch(r"[0-9]+(?:\.[0-9]+)*", v) for v in (version, build))):
        raise ValueError("Yörünge sürümü doğrulanamadı")
    with tempfile.TemporaryDirectory(dir=QUEUE) as tmp:
        package = Path(tmp) / "build.zip"
        subprocess.run(["/usr/bin/ditto", "-c", "-k", "--sequesterRsrc", "--keepParent",
                        str(app), str(package)], check=True)
        with zipfile.ZipFile(package) as archive:
            if archive.testzip() is not None:
                raise OSError("ZIP denetimi başarısız")
        sha = digest(package)
        prefix = f"Yorunge-{version}-b{build}-"
        if not matching_package(QUEUE, package, prefix, sha):
            stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
            # Both paths are in the same local directory tree. Never replace a queued file.
            os.link(package, QUEUE / f"{prefix}{stamp}-{sha}.zip")


def deliver(package, target, sha):
    if package.is_symlink() or not package.is_file() or digest(package) != sha:
        raise OSError(f"Yerel paket doğrulanamadı: {package.name}")
    prefix = package.name.rsplit("-", 3)[0] + "-"
    final = matching_package(target, package, prefix, sha)
    if final:
        sha = NAME.fullmatch(final.name)[1]
    else:
        final = target / package.name
        if final.exists() or final.is_symlink():
            raise OSError(f"Arşivde aynı isimde farklı bir dosya var: {final}")
        with tempfile.TemporaryDirectory(dir=target, prefix=".aktarim-") as tmp:
            partial = Path(tmp) / "build.zip.part"
            with partial.open("xb") as out, package.open("rb") as src:
                shutil.copyfileobj(src, out, 1024 * 1024)
                out.flush()
                os.fsync(out.fileno())
            if digest(partial) != sha:
                raise OSError("Backup kopyası doğrulanamadı")
            subprocess.run(["/bin/mv", "-n", str(partial), str(final)], check=True)
            if partial.exists():
                raise OSError(f"Arşivde isim çakışması: {final}")
    if final.is_symlink() or digest(final) != sha:
        raise OSError(f"Son dosya doğrulanamadı: {final}")
    package.unlink()
    print(f"Backup ✓ {final}", file=sys.stderr)


def run(app=None):
    if not app and not QUEUE.exists():
        return True
    if QUEUE.parent.is_symlink() or QUEUE.is_symlink():
        raise OSError("Yerel arşiv kuyruğu bir bağlantı olamaz")
    QUEUE.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (QUEUE / ".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if app:
            enqueue(app)
        pending = [p for p in sorted(QUEUE.iterdir()) if NAME.fullmatch(p.name)]
        if not pending:
            return True
        try:
            folder = destination()
        except (OSError, subprocess.SubprocessError, plistlib.InvalidFileException) as exc:
            print(f"Backup bekleniyor ({exc}). {len(pending)} paket yerel kuyrukta.", file=sys.stderr)
            return False
        success = True
        for package in pending:
            try:
                deliver(package, folder, NAME.fullmatch(package.name)[1])
            except (OSError, subprocess.SubprocessError) as exc:
                print(f"Paket kuyrukta kaldı. {exc}", file=sys.stderr)
                success = False
        return success


def wait_for_volume(seconds=12 * 3600):
    """One temporary listener per pending queue. Never mount disks or open network shares."""
    if not QUEUE.is_dir() or QUEUE.is_symlink() or QUEUE.parent.is_symlink():
        return
    with (QUEUE / ".wait").open("a") as lock, closing(select.kqueue()) as events:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        fd = os.open(VOLUME.parent, os.O_RDONLY)
        try:
            change = select.kevent(fd, filter=select.KQ_FILTER_VNODE,
                                   flags=select.KQ_EV_ADD | select.KQ_EV_CLEAR,
                                   fflags=select.KQ_NOTE_WRITE)
            events.control([change], 0)
            deadline = time.monotonic() + seconds
            while time.monotonic() < deadline and any(QUEUE.glob("Yorunge-*.zip")):
                if VOLUME.is_mount():
                    run()
                    return
                # Mount directories can appear just before the volume is ready.
                if events.control(None, 1, max(0, min(30, deadline - time.monotonic()))):
                    time.sleep(1)
        finally:
            os.close(fd)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", nargs="?", type=Path, help="İmzalı uygulama. Boşsa sadece kuyruğu aktarır.")
    parser.add_argument("--wait", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()
    if not VOLUME_UUID or not os.environ.get("YORUNGE_VOLUME") or not VOLUME.is_absolute():
        parser.error("YORUNGE_VOLUME için mutlak yol ve YORUNGE_VOLUME_UUID için disk kimliği belirtin.")
    if args.wait:
        wait_for_volume()
    elif not run(args.app):
        # A build succeeds when safely queued. Explicit sync reports any backlog.
        if not args.app:
            sys.exit(1)
        if not VOLUME.is_mount():
            subprocess.Popen([sys.executable, "-I", "-B", str(Path(__file__).resolve()), "--wait"],
                             stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)
