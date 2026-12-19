"""Run from the repository root with Python 3.11+."""
import os
from pathlib import Path
import shutil
import subprocess
import sys

home = Path(os.getenv("LOCALAPPDATA", ".")) / "DarkStarTools"
engine = os.getenv("GODOT_PATH") or shutil.which("godot_console") or shutil.which("godot") or home/"godot_console.exe"
blender = shutil.which("blender") or home/"blender-5.3.1-windows-x64/blender.exe"
Path(".local").mkdir(exist_ok=True)

def check(label, *args, marker=""):
    result = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            encoding="utf8", errors="replace", timeout=180)
    text = result.stdout
    Path(f".local/{label}.log").write_text(text, encoding="utf8")
    if result.returncode or "ERROR:" in text or marker not in text:
        lines = text.splitlines()
        errors = [line for line in lines if "ERROR:" in line or "Error:" in line]
        for line in (errors or lines[-10:])[:10]:
            print(line[:300])
        print(f"Full output in .local/{label}.log")
        raise SystemExit(f"{label} failed ({result.returncode})")
    print(label, "OK", flush=True)

MODES = ("docs", "fast", "unit", "content", "layout", "import", "test", "vm", "sync", "fixture",
         "runtime", "visual", "run", "editor", "profile", "demo")
mode = sys.argv[1] if len(sys.argv)>1 else "test"
if mode not in MODES:
    raise SystemExit(f"Expected {', '.join(MODES)}. See docs/verification.md")
manifest = "tools/layout/Cargo.toml"
if mode in ("docs", "fast", "test"):
    check("docs_tests", sys.executable, "tools/test_docs.py", marker="OK")
    check("docs", sys.executable, "tools/check_docs.py", marker="DOCS_OK")
    if mode == "docs":
        sys.exit(0)
if mode in ("fast", "unit"):
    names = ["commands", "content"] if mode == "fast" else sys.argv[2:]
    if not names:
        raise SystemExit("Expected suite name")
    check("unit", engine, "--headless", "--script", "tests/run.gd", "--", *names,
          marker="CHECKS_COMPLETE failures=0")
    sys.exit(0)
def check_service():
    check("vm_unit", "cargo", "test", "--locked", "--manifest-path", "tools/vm/Cargo.toml", marker="test result: ok")

if mode == "vm":
    if os.name != "nt":
        raise SystemExit("Virtual computers need a Windows host")
    images = Path(".local/vm")
    missing = [name for name in ("kernel", "initrd", "base.qcow2", "images.sha256") if not (images/name).exists()]
    if missing:
        raise SystemExit(f"Missing {', '.join(missing)} in {images}. See docs/computers.md")
    check_service()
    check("vm_build", "cargo", "build", "--release", "--locked", "--manifest-path", "tools/vm/Cargo.toml", marker="Finished")
    # Disposable overlays keep the developer's own disks and saves unchanged.
    home = Path(".local/vm_test").resolve()
    if home.exists():
        shutil.rmtree(home)
    home.mkdir()
    for name in ("kernel", "initrd", "base.qcow2", "images.sha256"):
        os.link(images/name, home/name)
    os.environ["DARKVM_HOME"] = str(home)
    check("vm", engine, "--headless", "--path", ".", "res://tests/vm/office.tscn", "--", "--vm-test", marker="VM_READY")
    shutil.rmtree(home)
    sys.exit(0)
if mode == "content":
    check("content", engine, "--headless", "--script", "tools/content.gd", "--quit-after", "1",
          "--", *sys.argv[2:], marker="CONTENT_OK ")
    for line in Path(".local/content.log").read_text(encoding="utf8").splitlines():
        if line.startswith(("{", "CONTENT_OK ")):
            print(line)
    sys.exit(0)
if mode == "layout":
    sys.exit(subprocess.call(["cargo", "run", "--locked", "-q", "--manifest-path", manifest, "--", *sys.argv[2:]]))
if mode in ("runtime","visual","fixture"):
    Path("tests/generated").mkdir(exist_ok=True)
    check("blender", blender, "-b", "--factory-startup", "--python-exit-code", "1",
          "-P", "tools/export.py", "--", "tests/generated/cube.glb", "--fixture")
check("catalogue", sys.executable, "tools/assets.py", "check", marker="Catalogue OK")
if mode == "test":
    if os.name == "nt":
        check_service()
    check("asset_tests", sys.executable, "tools/test_assets.py", marker="OK")
    check("placement", "cargo", "test", "--locked", "--manifest-path", manifest, marker="test result: ok")
    check("layout", "cargo", "run", "--locked", "-q", "--manifest-path", manifest,
          "--", "check", "source_assets/suite.json", marker="files in prefabs/demo")
check("import",engine,"--headless","--import")
if mode in ("sync", "test"):
    import json
    check("measure", engine, "--headless", "--script", "tools/measure.gd", "--quit-after", "1", marker="MEASURED")
    catalogue = Path("source_assets/catalogue.json")
    measured = Path(".local/measured.json").read_bytes()
    if mode == "sync":
        catalogue.write_bytes(measured)
        sys.exit(0)
    if json.loads(measured) != json.loads(catalogue.read_bytes()):
        raise SystemExit("Asset measurements changed. Review .local/measured.json then run python tools/dev.py sync")
if mode == "demo":
    sys.exit(subprocess.call([engine, "prefabs/demo/environments/suite.tscn"]))
if mode in ("run","editor","profile"):
    options = {"editor":["--editor"],"profile":["--print-fps","--profiling"],"run":[]}
    sys.exit(subprocess.call([engine,*options[mode]]))
if mode != "import":
    check("tests",engine,"--headless","--script","tests/run.gd",marker="CHECKS_COMPLETE failures=0")
    if mode == "test":
        if os.getenv("GODOT_RELEASE_TEMPLATE"):
            check("release_guard", sys.executable, "tools/check_debug_release.py", engine,
                  os.environ["GODOT_RELEASE_TEMPLATE"], marker="RELEASE_DISABLED")
        check("debug_checks", sys.executable, "tools/test_debug.py", marker="OK")
        check("scenarios", sys.executable, "tools/play.py", "run", marker='"ok": true')
    check("smoke",engine,"--headless","--quit-after","30")
if mode in ("runtime","visual","fixture"):
    check("fixture",engine,"--headless","tests/probe.tscn","--quit-after","5",marker="IMPORT_OK")
if mode in ("runtime", "visual"):
    options = ["--visual"] if mode == "visual" else []
    check("mcp", sys.executable, "tools/probe.py", *options, marker="MCP_OK")
    if options:
        print("Inspect .local/probe.png")
