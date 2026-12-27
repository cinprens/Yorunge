"""Validated EVREN Apple Silicon release downloads. Does not execute or install files."""
import hashlib
import http.client
import json
import os
from pathlib import Path
import re
import ssl
import struct
import tarfile
import time
import zlib


_API = "/repos/evrencli/evrencli/releases"
_REPO = "/evrencli/evrencli/releases"
_CDN = "release-assets.githubusercontent.com"
_SUMS = "SHA256SUMS.txt"
_MAX_PACKAGE = 32 * 1024 * 1024
_MAX_TAR = 96 * 1024 * 1024
_INVALID = "EVREN sürüm bilgileri doğrulanamadı."
_BAD_PACKAGE = "EVREN Apple Silicon arşivi geçersiz."
_SEMVER = re.compile(
    r"(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)"
    r"(?:-([A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*))?"
    r"(?:\+[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*)?")


def _require(ok, message=_INVALID):
    if not ok:
        raise ValueError(message)


def _version(value):
    invalid = "Geçersiz EVREN sürüm numarası."
    match = _SEMVER.fullmatch(value) if isinstance(value, str) and len(value) <= 128 else None
    _require(match, invalid)
    major, minor, patch, pre = match.groups()
    parts = []
    for part in pre.split(".") if pre else ():
        if part.isdigit():
            _require(part == "0" or not part.startswith("0"), invalid)
            parts.append((0, int(part)))
        else:
            parts.append((1, part))
    return int(major), int(minor), int(patch), pre is None, parts


def newer(a: str, b: str) -> bool:
    """SemVer precedence excludes build metadata and orders numeric identifiers numerically."""
    return _version(a) > _version(b)


def _cdn_path(location):
    # Only GitHub's signed asset URLs for this specific repository (ID 1504296754).
    prefix = "https://" + _CDN
    denied = "GitHub indirme yönlendirmesi reddedildi."
    _require(isinstance(location, str) and location.startswith(prefix), denied)
    path = location[len(prefix):]
    _require(re.fullmatch(r"/github-production-release-asset/1504296754/[a-f0-9-]{36}\?[!-~]{1,8192}", path)
             and "#" not in path and "\\" not in path, denied)
    return path


def _remaining(deadline):
    seconds = deadline - time.monotonic()
    _require(seconds > 0, "GitHub indirmesi zaman aşımına uğradı.")
    return min(seconds, 10)


def _get(host, path, limit, deadline):
    conn = None
    try:
        context = ssl.create_default_context()
        context.minimum_version = ssl.TLSVersion.TLSv1_2
        conn = http.client.HTTPSConnection(host, timeout=_remaining(deadline), context=context)
        conn.request("GET", path, headers={"User-Agent": "Yorunge-EVREN", "Accept-Encoding": "identity"})
        with conn.getresponse() as response:
            if host == "github.com" and response.status in (302, 307):
                target = _cdn_path(response.getheader("Location"))
                return _get(_CDN, target, limit, deadline)
            _require(response.status == 200, f"GitHub indirmesi başarısız (HTTP {response.status}).")
            invalid = "GitHub geçersiz veya fazla büyük bir yanıt verdi."
            _require(response.getheader("Content-Encoding", "identity").lower() == "identity", invalid)
            length = response.getheader("Content-Length")
            if length is not None:
                _require(re.fullmatch("[0-9]{1,10}", length) and 0 < int(length) <= limit, invalid)
            data = bytearray()
            while True:
                _remaining(deadline)
                part = response.read1(min(65536, limit + 1 - len(data)))
                if not part:
                    break
                data.extend(part)
                _require(len(data) <= limit, invalid)
            _require(data and (length is None or len(data) == int(length)), invalid)
            return data
    except (OSError, http.client.HTTPException):
        raise ValueError("GitHub’a güvenli bağlantı kurulamadı veya indirme kesildi.") from None
    finally:
        if conn is not None:
            conn.close()


def _asset_path(version, name):
    return f"{_REPO}/download/v{version}/{name}"


def _package(version):
    return f"evren-{version}-aarch64-apple-darwin.tar.gz"


def _validate(release):
    _require(isinstance(release, dict))
    _version(release.get("version"))
    for prefix, limit in (("", _MAX_PACKAGE), ("sums_", 65536)):
        size, digest = release.get(prefix + "size"), release.get(prefix + "digest")
        _require(type(size) is int and 0 < size <= limit)
        _require(isinstance(digest, str) and re.fullmatch("[0-9a-f]{64}", digest))


def latest() -> dict:
    """Check just GitHub metadata. Pass the returned dict directly to unpack()."""
    data = _get("api.github.com", _API + "/latest", 1024 * 1024, time.monotonic() + 12)
    try:
        info = json.loads(data.decode("utf-8"))
    except (ValueError, RecursionError):
        raise ValueError(_INVALID) from None
    _require(isinstance(info, dict) and info.get("draft") is False and info.get("prerelease") is False)
    tag, assets = info.get("tag_name"), info.get("assets")
    _require(isinstance(tag, str) and tag.startswith("v") and isinstance(assets, list))
    version = tag[1:]
    _version(version)
    _require(info.get("html_url") == f"https://github.com{_REPO}/tag/{tag}")
    result = {"version": version}
    for prefix, name in (("", _package(version)), ("sums_", _SUMS)):
        found = [item for item in assets if isinstance(item, dict) and item.get("name") == name]
        _require(len(found) == 1, "Bu sürümde Apple Silicon paketi veya doğrulama listesi eksik ya da yinelenmiş.")
        item = found[0]
        digest = item.get("digest")
        _require(item.get("state") == "uploaded" and isinstance(digest, str) and digest.startswith("sha256:"))
        _require(item.get("browser_download_url") == "https://github.com" + _asset_path(version, name))
        result[prefix + "digest"] = digest[7:]
        result[prefix + "size"] = item.get("size")
    _validate(result)
    return result


def _download(release, name, prefix, deadline):
    size = release[prefix + "size"]
    data = _get("github.com", _asset_path(release["version"], name), size, deadline)
    _require(len(data) == size and hashlib.sha256(data).hexdigest() == release[prefix + "digest"],
             "İndirilen dosya GitHub SHA-256 değeriyle eşleşmedi.")
    return data


def _binary(archive, root):
    # Bound expansion before inspecting any tar headers. Do not use extract(),
    # follow links, interpret PAX/GNU overrides, or run the bundled installer.
    stream = zlib.decompressobj(16 + zlib.MAX_WBITS)
    try:
        raw = stream.decompress(archive, _MAX_TAR + 1)
    except zlib.error:
        raise ValueError(_BAD_PACKAGE) from None
    _require(stream.eof and not stream.unused_data and len(raw) <= _MAX_TAR and len(raw) % 512 == 0, _BAD_PACKAGE)
    pos, seen, binary = 0, set(), None
    while pos + 1024 <= len(raw):
        block = raw[pos:pos + 512]
        if not any(block):
            _require(raw.count(b"\0", pos) == len(raw) - pos, _BAD_PACKAGE)
            break
        try:
            item = tarfile.TarInfo.frombuf(block, "ascii", "strict")
        except (tarfile.TarError, ValueError, OverflowError):
            raise ValueError(_BAD_PACKAGE) from None
        _require(block[257:265] == tarfile.POSIX_MAGIC and not any(block[157:257]) and
                 b"\0" not in block[:100].rstrip(b"\0") and b"\0" not in block[345:500].rstrip(b"\0") and
                 item.name not in seen and len(seen) < 128 and not item.mode & 0o7000, _BAD_PACKAGE)
        seen.add(item.name)
        pos += 512
        if item.type == tarfile.DIRTYPE:
            _require(item.name == root and item.size == 0, _BAD_PACKAGE)
            continue
        _require(item.type in (tarfile.REGTYPE, tarfile.AREGTYPE) and
                 re.fullmatch(re.escape(root) + r"/[A-Za-z0-9_][A-Za-z0-9_+.-]{0,99}", item.name)
                 and 0 <= item.size <= len(raw) - pos, _BAD_PACKAGE)
        if item.name == root + "/evren":
            binary = memoryview(raw)[pos:pos + item.size]
        pos += (item.size + 511) // 512 * 512
    else:
        raise ValueError(_BAD_PACKAGE)
    # Little-endian Mach-O 64, CPU_TYPE_ARM64, MH_EXECUTE.
    _require(binary is not None and len(binary) >= 32 and
             struct.unpack_from("<II4xI", binary) == (0xFEEDFACF, 0x0100000C, 2), _BAD_PACKAGE)
    return binary


def _write_new(destination, binary):
    try:
        parent = os.open(destination.parent, os.O_DIRECTORY | os.O_NOFOLLOW | os.O_RDONLY)
        try:
            fd = os.open(destination.name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                         0o600, dir_fd=parent)
            try:
                with os.fdopen(fd, "wb") as output:
                    output.write(binary)
                    output.flush()
                    os.fchmod(fd, 0o755)
                    os.fsync(fd)
            except OSError:
                os.unlink(destination.name, dir_fd=parent)
                raise
        finally:
            os.close(parent)
    except (OSError, ValueError):
        raise ValueError("EVREN için yeni geçici dosya oluşturulamadı.") from None


def unpack(release: dict, destination: Path) -> None:
    """Validate both GitHub digests and the published checksum before creating one new file."""
    _validate(release)
    _require(isinstance(destination, Path) and destination.name not in ("", ".", ".."), "Geçersiz hedef dosya.")
    deadline = time.monotonic() + 60
    package = _package(release["version"])
    sums = _download(release, _SUMS, "sums_", deadline)
    checks = {}
    for line in sums.splitlines():
        row = re.fullmatch(rb"([0-9a-f]{64}) [ *]([a-zA-Z0-9_+.-]{1,255})", line)
        _require(row and row[2] not in checks, "EVREN doğrulama listesi geçersiz.")
        checks[row[2]] = row[1]
    _require(checks.get(package.encode("ascii")) == release["digest"].encode("ascii"),
             "EVREN paketinin SHA-256 değeri doğrulama listesiyle eşleşmedi.")
    archive = _download(release, package, "", deadline)
    binary = _binary(archive, package.removesuffix(".tar.gz"))
    _write_new(destination, binary)
