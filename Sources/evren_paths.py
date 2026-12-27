"""Resolve an accidental copy of the EVREN workspace name in read paths."""
from pathlib import Path
import stat


def instructions() -> str:
    return ("Çalışma dizinin zaten proje kökü. Kökü list_dir ile listelerken path olarak . kullan. "
            "Kökteki dosyayı doğrudan adıyla oku. Yola project/ ekleme, ancak listede gerçekten "
            "project adlı bir alt klasör varsa o klasör için kullan. ")


def normalize(project: Path, name: str, args: dict) -> dict:
    """Only the disposable snapshot is inspected. Never rewrite a mutation."""
    if name not in ("list_dir", "read_file", "grep", "glob"):
        return args
    raw = args.get("path")
    if not isinstance(raw, str) or not raw or len(raw) > 1024:
        return args
    path = raw.removeprefix("./")
    if path != "project" and not path.startswith("project/"):
        return args
    if not path.isprintable() or any(c in path for c in "\\:*?[]{}"):
        return args
    parts = path.removesuffix("/").split("/")[1:]
    if any(not part or part.startswith((".", "~")) for part in parts):
        return args

    try:
        mode = project.lstat().st_mode
        if not stat.S_ISDIR(mode):
            return args
        # A real entry, even a dangling symlink, makes the prefix ambiguous.
        try:
            (project / "project").lstat()
            return args
        except FileNotFoundError:
            pass
        candidate = project
        for part in parts:
            candidate /= part
            mode = candidate.lstat().st_mode
            if stat.S_ISLNK(mode):
                return args
    except (OSError, ValueError):
        return args

    if stat.S_ISREG(mode) and name in ("read_file", "grep") and not path.endswith("/"):
        return {**args, "path": "/".join(parts)}
    if stat.S_ISDIR(mode) and name in ("list_dir", "glob", "grep"):
        return {**args, "path": "/".join(parts) or "."}
    return args
