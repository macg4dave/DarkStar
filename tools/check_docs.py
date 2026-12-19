"""Check that agent instructions and project notes agree with the repository."""
from pathlib import Path
import posixpath
import re
import subprocess
from urllib.parse import unquote

ROOT_WORDS = 550
LOCAL_WORDS = 150
PATHS = re.compile(r"(?<![\w/.-])((?:core|docs|gameplay|prefabs|resources|source_assets|tests|tools|ui)/[\w./-]+)")

def anchors(text):
    return {re.sub(r"[^\w\- ]", "", line.lower()).strip().replace(" ", "-")
            for line in re.findall(r"^#+ (.+)$", text, re.M)}

def problems(notes, files):
    """notes maps Markdown paths to text. files holds every repository path."""
    found = []
    known = set(files)
    for name in files:
        known.update(str(parent) for parent in Path(name).parents)
    known = {name.replace("\\", "/") for name in known}
    linked = set()
    for name, text in notes.items():
        folder, base = posixpath.split(name)
        for link in re.findall(r"\]\(([^)\s]+)\)", text):
            if re.match(r"\w+:", link):
                continue
            path, _, anchor = unquote(link).partition("#")
            target = posixpath.normpath(posixpath.join(folder, path)) if path else name
            if name == "docs/index.md":
                linked.add(target)
            if target not in known:
                found.append(f"{name}: missing link {link}")
            elif anchor and target in notes and anchor not in anchors(notes[target]):
                found.append(f"{name}: missing heading {link}")
        for path in set(PATHS.findall(re.sub(r"\]\([^)\s]+\)", "]", text))):
            path = path.rstrip("./")
            # An all-capitals part such as GROUP or NAME.blend is a placeholder.
            if path not in known and not re.search(r"(^|/)[A-Z]+(\.|/|$)", path):
                found.append(f"{name}: missing path {path}")
        if base == "AGENTS.md":
            if "@AGENTS.md" not in notes.get(posixpath.join(folder, "CLAUDE.md"), "").split():
                found.append(f"{name}: needs a CLAUDE.md beside it that imports @AGENTS.md")
            limit = LOCAL_WORDS if folder else ROOT_WORDS
            if len(text.split()) > limit:
                found.append(f"{name}: over {limit} words, move detail to a note")
        if base == "CLAUDE.md" and posixpath.join(folder, "AGENTS.md") not in notes:
            found.append(f"{name}: needs an AGENTS.md beside it")
        if name.startswith(".agents/skills/") and base == "SKILL.md":
            if name not in notes.get(name.replace(".agents/", ".claude/", 1), ""):
                found.append(f"{name}: needs a .claude/skills entry that points to it")
        if folder == "docs" and base != "index.md" and not re.search(r"\bopen work\b|\| Status \|", text, re.I):
            found.append(f"{name}: state its status and open work")
    for name in notes:
        if posixpath.dirname(name) == "docs" and name != "docs/index.md" and name not in linked:
            found.append(f"{name}: add it to docs/index.md")
    return sorted(found)

def main():
    listing = subprocess.run(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                             check=True, capture_output=True, encoding="utf8").stdout
    files = {name for name in listing.split("\0") if name and Path(name).exists()}
    notes = {name: Path(name).read_text(encoding="utf8") for name in files if name.endswith(".md")}
    found = problems(notes, files)
    for line in found:
        print("ERROR:", line)
    if found:
        raise SystemExit(1)
    print("DOCS_OK", len(notes))

if __name__ == "__main__":
    main()
