"""Atomic per-user EVREN CLI updates. Never run the archive's installer."""
import fcntl
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile
from contextlib import contextmanager

sys.path.insert(0, str(Path(__file__).resolve().parent))
from evren_compat import PROTOCOL, directory, fingerprint, recognized
import evren_release
from evren_probe import probe


def check_path(path, folder=False):
    info = path.lstat()
    kind = stat.S_ISDIR if folder else stat.S_ISREG
    if (not kind(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o022 or
            (not folder and (info.st_nlink != 1 or not info.st_mode & 0o100))):
        raise ValueError("CLI yolu beklenen kullanıcı dosyası değil. Kurulum değiştirilmedi.")


def verify_signature(path):
    # Check Mach-O integrity. The release digests are checked separately.
    result = subprocess.run(["/usr/bin/codesign", "--verify", "--strict", str(path)],
                            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                            stderr=subprocess.DEVNULL, timeout=10)
    if result.returncode:
        raise ValueError("macOS çalıştırılabilir dosyanın bütünlüğünü doğrulayamadı.")


def private_copy(source, target, digest):
    with open(source, "rb") as src, open(target, "xb") as dst:
        shutil.copyfileobj(src, dst)
        dst.flush()
        os.fchmod(dst.fileno(), 0o755)
        os.fsync(dst.fileno())
    if fingerprint(target) != digest:
        raise ValueError("Kopyalama sırasında CLI dosyası değişti. Tekrar denetle.")


class Updater:
    def __init__(self, home):
        self.home = home
        self.exe = home / ".local/bin/evren"
        self.store = directory(home)

    def identify(self):
        if not self.exe.exists():
            return "", ""
        check_path(self.exe)
        digest = fingerprint(self.exe)
        return digest, recognized(self.home, digest) or ""

    def previous(self, digest, version):
        if not digest or not version:
            return None
        backup = self.store / ("previous-" + digest)
        try:
            check_path(backup)
            old = fingerprint(backup)
            name = recognized(self.home, old)
            if name and evren_release.newer(version, name):
                return backup, old, name
        except (OSError, ValueError):
            pass
        return None

    def status(self, release=None):
        digest, version = self.identify()
        backup = self.previous(digest, version)
        info = dict(ok=True, present=bool(digest), current=version,
                    previous=backup[2] if backup else "", fingerprint=digest)
        if release:
            info.update(latest=release["version"], digest=release["digest"],
                        available=bool(version and evren_release.newer(release["version"], version)))
        return info

    @contextmanager
    def transaction(self):
        for folder in [self.home / ".local", self.exe.parent]:
            check_path(folder, folder=True)
        self.store.mkdir(parents=True, exist_ok=True, mode=0o700)
        check_path(self.store, folder=True)
        # No executable or chat is ever stopped. Other updater processes fail fast.
        fd = os.open(self.store, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        try:
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                raise ValueError("Başka bir güncelleme çalışıyor.") from None
            with tempfile.TemporaryDirectory(dir=self.exe.parent, prefix=".yorunge-") as tmp:
                yield Path(tmp)
        finally:
            os.close(fd)

    def certify(self, digest, version):
        with tempfile.TemporaryDirectory(dir=self.store) as tmp:
            receipt = Path(tmp) / "verified.json"
            with open(receipt, "x") as f:
                json.dump(dict(sha256=digest, version=version, protocol=PROTOCOL), f)
                f.flush()
                os.fsync(f.fileno())
            os.replace(receipt, self.store / (digest + ".json"))
        if recognized(self.home, digest) != version:
            raise ValueError("Uyumluluk kaydı doğrulanamadı.")

    def commit(self, temp, candidate, version, original, rolling_back):
        check_path(candidate)
        digest = fingerprint(candidate)
        verify_signature(candidate)
        # The first probe takes place BEFORE any changes to the working CLI.
        probe(candidate, version)
        if fingerprint(candidate) != digest or self.identify() != original:
            raise ValueError("Test sırasında kurulum değişti. Sürümleri yeniden denetle.")
        old_hash, old_version = original
        old = temp / "original"
        private_copy(self.exe, old, old_hash)
        if not rolling_back:
            # A backup is indexed by the new binary's hash so an interrupted
            # transaction cannot associate an unrelated previous version.
            with tempfile.TemporaryDirectory(dir=self.store) as staging:
                backup = Path(staging) / "previous"
                private_copy(old, backup, old_hash)
                os.replace(backup, self.store / ("previous-" + digest))
        if self.identify() != original:
            raise ValueError("CLI başka bir işlemde değişti. Kurulum durduruldu.")
        os.replace(candidate, self.exe)
        try:
            if self.identify()[0] != digest:
                raise ValueError("Kurulan dosya doğrulanamadı.")
            probe(self.exe, version)
            if self.identify()[0] != digest:
                raise ValueError("Son denetim sırasında CLI değişti.")
            self.certify(digest, version)
        except Exception:
            # Do not overwrite an independent upgrade while recovering.
            if not self.exe.is_symlink() and (not self.exe.exists() or fingerprint(self.exe) == digest):
                os.replace(old, self.exe)
                if self.identify() == (old_hash, old_version):
                    raise ValueError("Son uyumluluk testi geçmedi. Önceki sürüme otomatik dönüldü.") from None
            raise ValueError("CLI dışarıdan değişti. Sürümleri yeniden denetle.") from None

    def perform(self, args):
        if args == ["status"]:
            return self.status()
        if args == ["check"]:
            return self.status(evren_release.latest())
        if not args or len(args) != {"install": 4, "verify": 2, "restore": 3}.get(args[0]):
            raise ValueError("Bilinmeyen güncelleme işlemi.")
        with self.transaction() as temp:
            original = self.identify()
            current, version = original
            if not current or len(args) < 2 or args[1] != current:
                raise ValueError("Kurulu CLI değişti veya bulunamadı. Sürümleri yeniden denetle.")
            release = None
            candidate = temp / "evren"
            if args[0] == "verify":
                if not version:
                    # A manually installed build is eligible only if byte-identical
                    # to the independently downloaded current release.
                    release = evren_release.latest()
                    evren_release.unpack(release, candidate)
                    if fingerprint(candidate) != current:
                        raise ValueError("Kurulu CLI, yayımlanan son paketle eşleşmiyor. Dosyan değiştirilmedi.")
                    version = release["version"]
                verify_signature(self.exe)
                probe(self.exe, version)
                if self.identify() != original:
                    raise ValueError("Test sırasında kurulum değişti. Yeniden denetle.")
                self.certify(current, version)
            elif not version:
                raise ValueError("Önce kurulu CLI’nin uyumunu doğrula.")
            elif args[0] == "restore":
                saved = self.previous(current, version)
                if not saved or args[2:] != [saved[2]]:
                    raise ValueError("Önceki sürüm doğrulanamadı. Kurulu CLI korunuyor.")
                private_copy(saved[0], candidate, saved[1])
                self.commit(temp, candidate, saved[2], original, True)
            else:
                release = evren_release.latest()
                if args[2:] != [release["version"], release["digest"]] or not evren_release.newer(release["version"], version):
                    raise ValueError("Sürüm bilgileri değişti. Yeniden denetle.")
                evren_release.unpack(release, candidate)
                self.commit(temp, candidate, release["version"], original, False)
            return self.status(release)


if __name__ == "__main__":
    os.umask(0o077)
    try:
        response = Updater(Path.home()).perform(sys.argv[1:])
    except ValueError as error:
        response = dict(ok=False, error=str(error)[:250])
    except Exception:
        response = dict(ok=False, error="İşlem tamamlanamadı. Ağ bağlantısını ve CLI klasörünün izinlerini kontrol et.")
    print(json.dumps(response))
