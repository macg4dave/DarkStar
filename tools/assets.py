"""Run from repository root. See docs/assets.md for the evidence and review contract."""
import argparse
import hashlib
from itertools import islice
import json
from pathlib import Path
import re
import shutil
import sys
from tempfile import TemporaryDirectory
from urllib.parse import urlsplit
from urllib.request import Request, urlopen

from discover import AGENT, SOURCES, search

CAT = Path("source_assets/catalogue.json")
FORMATS = {".glb", ".png", ".jpg", ".webp", ".exr", ".hdr", ".ogg", ".wav", ".mp3"}
LICENSES = {"CC0-1.0", "CC-BY-4.0", "MIT", "BSD-2-Clause", "BSD-3-Clause"}


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def https(url):
    parts = urlsplit(url)
    require(parts.scheme == "https" and parts.hostname and not parts.username, "expected HTTPS source")
    return url


def download(url, expected):
    require(re.fullmatch("[0-9a-f]{64}", expected), "supply the expected SHA-256")
    cache = Path(".local/downloads")
    cache.mkdir(parents=True, exist_ok=True)
    target = cache / expected
    if not target.exists():
        with TemporaryDirectory(dir=cache) as tmp:
            part = Path(tmp) / "payload"
            with urlopen(Request(https(url), headers={"User-Agent": AGENT}), timeout=60) as response:
                https(response.url)
                with part.open("wb") as output:
                    shutil.copyfileobj(response, output)
            require(digest(part) == expected, "download checksum mismatch")
            part.replace(target)
    require(digest(target) == expected, "bad cached download")
    print(target)


def review(row):
    for field in ("id", "source", "license", "license_url", "author", "attribution",
                  "fit", "changes", "path", "original_sha256"):
        require(isinstance(row.get(field), str) and row[field].strip(), f"missing {field}")
    require(re.fullmatch("[a-z][a-z0-9_]*", row["id"]), "invalid id")
    https(row["source"])
    https(row["license_url"])
    require(row["license"] in LICENSES, "unsupported or unverified license")
    require(row.get("verified") is True, "verify file rights before import")
    if row["license"] != "CC0-1.0":
        require(row["attribution"].strip().lower() not in ("none", "n/a"), "credit required")
    require(isinstance(row.get("tags"), list) and row["tags"] and
            all(isinstance(t, str) and t.strip() for t in row["tags"]), "missing search tags")
    path = Path(row["path"])
    require(re.fullmatch(r"assets/(?:[a-z0-9_]+/)*[a-z0-9_]+\.[a-z0-9]+", row["path"])
            and path.suffix in FORMATS and path.resolve().is_relative_to(Path("assets").resolve()),
            "invalid runtime path or format")
    return path


def validate(rows):
    ids, paths = set(), set()
    for row in rows:
        path = review(row)
        key = row["id"]
        require(key not in ids and path not in paths, "duplicate id or path")
        ids.add(key)
        paths.add(path)
        folder = CAT.parent / "originals" / key
        for file, field in ((path, "sha256"), (folder/"license.txt", "evidence_sha256"),
                            (folder/"original", "original_sha256")):
            require(file.is_file() and file.stat().st_size and digest(file) == row[field],
                    f"missing or changed: {file}")
    for file in Path("assets").rglob("*"):
        if file.is_file() and file.name != ".gitkeep" and file.suffix not in (".import", ".uid", ".md"):
            require(file in paths, f"uncatalogued: {file}")


def add(rows, row, original, evidence, prepared=None):
    validate(rows)
    target = review(row)
    key = row["id"]
    folder = CAT.parent / "originals" / key
    require(not target.exists() and not folder.exists() and all(r["id"] != key for r in rows),
            "already registered or destination exists")
    require(digest(original) == row["original_sha256"], "wrong original")
    require(evidence.read_text(encoding="utf8").strip(), "empty license evidence")
    payload = prepared or original
    require(payload.stat().st_size and original.stat().st_size, "empty asset")
    row.update(sha256=digest(payload), evidence_sha256=digest(evidence))
    folder.mkdir(parents=True)
    created = False
    try:
        shutil.copyfile(original, folder/"original")
        shutil.copyfile(evidence, folder/"license.txt")
        target.parent.mkdir(parents=True, exist_ok=True)
        with target.open("xb") as output:
            created = True
            with payload.open("rb") as stream:
                shutil.copyfileobj(stream, output)
        updated = sorted([*rows, row], key=lambda item: item["id"])
        validate(updated)
        temp = CAT.with_suffix(".tmp")
        temp.write_text(json.dumps(updated, indent=2) + "\n", encoding="utf8")
        temp.replace(CAT)
    except Exception:
        if created:
            target.unlink(missing_ok=True)
        shutil.rmtree(folder)
        raise
    print("Registered", target)


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="action", required=True)
    find = sub.add_parser("search")
    find.add_argument("query")
    find.add_argument("--source", choices=("local", *SOURCES), default="local")
    fetch = sub.add_parser("fetch")
    fetch.add_argument("url")
    fetch.add_argument("sha256")
    register = sub.add_parser("add")
    for arg in ("manifest", "original", "evidence"):
        register.add_argument(arg, type=Path)
    register.add_argument("--prepared", type=Path)
    sub.add_parser("check")
    sub.add_parser("credits")
    args = parser.parse_args()
    rows = json.loads(CAT.read_bytes())
    if args.action == "search":
        for hit in islice(search(args.query, args.source, rows), 10):
            print(*hit, sep=" | ")
    elif args.action == "fetch":
        download(args.url, args.sha256)
    elif args.action == "add":
        add(rows, json.loads(args.manifest.read_bytes()), args.original, args.evidence, args.prepared)
    else:
        validate(rows)
        if args.action == "credits":
            for r in rows:
                print(*(r[k] for k in ("id", "author", "source", "license", "license_url",
                                       "attribution", "changes")), sep=" | ")
        else:
            print(f"Catalogue OK ({len(rows)})")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError) as error:
        sys.exit(f"Asset error: {error}")
