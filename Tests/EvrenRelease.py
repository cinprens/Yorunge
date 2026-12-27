"""Offline release fixtures. No installed CLI, Internet, or user profile needed."""
import gzip
import hashlib
import io
import json
from pathlib import Path
import stat
import struct
import sys
import tarfile
import tempfile
import time
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Sources"))
import evren_release as release


VERSION = "0.2.0-alpha.9.3"
ROOT = f"evren-{VERSION}-aarch64-apple-darwin"
PACKAGE = ROOT + ".tar.gz"
SUMS = "SHA256SUMS.txt"
EXE = ROOT + "/evren"
MACHO = struct.pack("<8I", 0xFEEDFACF, 0x0100000C, 0, 2, 0, 0, 0, 0) + b"fixture"
BASE = f"https://github.com/evrencli/evrencli/releases/download/v{VERSION}/"
CDN = ("https://release-assets.githubusercontent.com/github-production-release-asset/"
       "1504296754/11111111-2222-3333-4444-555555555555?sig=test")


def digest(data):
    return hashlib.sha256(data).hexdigest()


def archive(*entries):
    data = io.BytesIO()
    with tarfile.open(fileobj=data, mode="w:gz", format=tarfile.USTAR_FORMAT) as tar:
        for name, payload, kind in [(ROOT, b"", tarfile.DIRTYPE), *entries]:
            member = tarfile.TarInfo(name)
            member.size, member.type = len(payload), kind
            if kind in (tarfile.SYMTYPE, tarfile.LNKTYPE):
                member.linkname = "../other"
            tar.addfile(member, io.BytesIO(payload))
    return data.getvalue()


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.dest = Path(scratch.name) / "evren"
        self.package = archive((EXE, MACHO, tarfile.REGTYPE), (ROOT + "/install.sh", b"ignored", tarfile.REGTYPE))
        self.sums = f"{digest(self.package)}  {PACKAGE}\n".encode()
        self.info = {
            "tag_name": "v" + VERSION, "draft": False, "prerelease": False,
            "html_url": "https://github.com/evrencli/evrencli/releases/tag/v" + VERSION,
            "assets": [{"name": name, "browser_download_url": BASE + name, "size": len(data),
                        "digest": "sha256:" + digest(data), "state": "uploaded"}
                       for name, data in [(PACKAGE, self.package), (SUMS, self.sums)]]
        }
        self.requests = []
        connection = patch.object(release.http.client, "HTTPSConnection", side_effect=self.connect)
        connection.start()
        self.addCleanup(connection.stop)

    def connect(self, host, timeout, context):
        self.assertTrue(context.check_hostname and context.verify_mode == release.ssl.CERT_REQUIRED)
        self.assertGreaterEqual(context.minimum_version, release.ssl.TLSVersion.TLSv1_2)
        self.assertTrue(0 < timeout <= 10)
        self.host = host
        return self

    def request(self, method, path, headers):
        self.assertEqual(method, "GET")
        self.requests.append(path)
        self.status, self.headers = 200, {}
        url = "https://" + self.host + path
        if url == "https://api.github.com/repos/evrencli/evrencli/releases/latest":
            data = json.dumps(self.info).encode()
        elif url == BASE + SUMS:
            data = self.sums
        elif url == BASE + PACKAGE:
            self.status, self.headers, data = 302, {"Location": CDN}, b""
        elif url == CDN:
            data = self.package
        else:
            self.fail("Unknown URL")
        self.read1 = io.BytesIO(data).read1
        self.getheader = self.headers.get

    def getresponse(self):
        return self

    def __enter__(self):
        return self

    def __exit__(self, *_):
        pass

    def close(self):
        pass

    def test_semver(self):
        sequence = ["0.1.9", "0.2.0-alpha", "0.2.0-alpha.2", "0.2.0-alpha.9.3",
                    "0.2.0-alpha.10", "0.2.0-alpha.test", "0.2.0-beta", "0.2.0", "0.10.0", "1.0.0"]
        for left, right in zip(sequence, sequence[1:]):
            self.assertTrue(release.newer(right, left))
            self.assertFalse(release.newer(left, right))
        self.assertFalse(release.newer("1.0.0+abc", "1.0.0+123"))
        for bad in ["v1.0.0", "1", "1.2.03", "1.2.3-alpha.01", "1.2.3-a..b", "1.2.3+", "1.2.3/evil", None]:
            self.assertRaises(ValueError, release.newer, bad, "1.0.0")

    def test_release(self):
        info = release.latest()
        self.assertEqual(len(self.requests), 1)
        self.assertEqual((info["version"], info["digest"]), (VERSION, digest(self.package)))
        self.assertIsNone(release.unpack(info, self.dest))
        self.assertEqual(self.dest.read_bytes(), MACHO)
        self.assertEqual(stat.S_IMODE(self.dest.stat().st_mode), 0o755)
        self.assertEqual(list(self.dest.parent.iterdir()), [self.dest])
        self.assertRaises(ValueError, release.unpack, info, self.dest)
        target = self.dest.with_name("link")
        target.symlink_to(self.dest)
        self.assertRaises(ValueError, release.unpack, info, target)
        self.assertEqual(self.dest.read_bytes(), MACHO)

    def test_release_validation(self):
        for change in [{"draft": True}, {"prerelease": True}, {"tag_name": "v1.2.3/../x"},
                       {"html_url": "https://github.com/another"}, {"assets": self.info["assets"] * 2}]:
            with patch.dict(self.info, change):
                self.assertRaises(ValueError, release.latest)
        for change in [{"size": True}, {"size": 100_000_000}, {"digest": "sha256:abc"},
                       {"browser_download_url": "https://attacker.invalid/" + PACKAGE}]:
            with patch.dict(self.info["assets"][0], change):
                self.assertRaises(ValueError, release.latest)
        fake = dict(release.latest(), version="../bad")
        self.assertRaises(ValueError, release.unpack, fake, self.dest)

    def test_checksum_validation(self):
        info = release.latest()
        self.assertRaises(ValueError, release.unpack, dict(info, sums_digest="0" * 64), self.dest)
        self.assertRaises(ValueError, release.unpack, dict(info, digest="0" * 64), self.dest)
        self.package = b"!" + self.package[1:]
        self.assertRaises(ValueError, release.unpack, info, self.dest)
        self.sums *= 2
        info.update(sums_digest=digest(self.sums), sums_size=len(self.sums))
        self.assertRaises(ValueError, release.unpack, info, self.dest)
        self.assertFalse(self.dest.exists())

    def test_archive_checks(self):
        valid = (EXE, MACHO, tarfile.REGTYPE)
        for entry in [valid, ("../evren", MACHO, tarfile.REGTYPE), ("/evren", MACHO, tarfile.REGTYPE),
                      (ROOT + "/../evren", MACHO, tarfile.REGTYPE), (ROOT + "/link", b"", tarfile.SYMTYPE),
                      (ROOT + "/hard", b"", tarfile.LNKTYPE), (ROOT + "/pipe", b"", tarfile.FIFOTYPE)]:
            self.assertRaises(ValueError, release._binary, archive(valid, entry), ROOT)
        for data in [self.package[:-3], self.package * 2, gzip.compress(b"malformed"), archive(),
                     archive((EXE + "\0hidden", MACHO, tarfile.REGTYPE)),
                     archive((EXE, b"#!/bin/sh\n" * 12, tarfile.REGTYPE)), archive((EXE, b"", tarfile.SYMTYPE))]:
            self.assertRaises(ValueError, release._binary, data, ROOT)
        with patch.object(release, "_MAX_TAR", 1024):
            self.assertRaises(ValueError, release._binary, self.package, ROOT)

    def test_transport_limits(self):
        for bad in [None, "http:" + CDN[6:], CDN.replace(".com/", ".com.bad/"),
                    CDN.replace(".com/", ".com@evil/"), CDN.replace("1504296754", "99"), CDN + "\nHeader:x"]:
            self.assertRaises(ValueError, release._cdn_path, bad)
        for limit, deadline in [(20, time.monotonic() + 5), (10000, time.monotonic() - 1)]:
            self.assertRaises(ValueError, release._get, "api.github.com",
                              "/repos/evrencli/evrencli/releases/latest", limit, deadline)


if __name__ == "__main__":
    unittest.main()
