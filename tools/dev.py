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

mode = sys.argv[1] if len(sys.argv)>1 else "test"
if mode not in ("test","runtime","visual","editor","run","import","profile","fixture"):
    raise SystemExit("Expected test, runtime, visual, editor, run, import, profile or fixture")
if mode in ("runtime","visual","fixture"):
    Path("tests/generated").mkdir(exist_ok=True)
    check("blender", blender, "-b", "--factory-startup", "--python-exit-code", "1",
          "-P", "tools/export.py", "--", "tests/generated/cube.glb", "--fixture")
check("catalogue", sys.executable, "tools/assets.py", "check", marker="Catalogue OK")
if mode == "test":
    check("asset_tests", sys.executable, "tools/test_assets.py", marker="OK")
check("import",engine,"--headless","--import")
if mode in ("run","editor","profile"):
    options = {"editor":["--editor"],"profile":["--print-fps","--profiling"],"run":[]}
    sys.exit(subprocess.call([engine,*options[mode]]))
if mode != "import":
    check("tests",engine,"--headless","--script","tests/run.gd",marker="CHECKS_COMPLETE failures=0")
    check("smoke",engine,"--headless","--quit-after","30")
if mode in ("runtime","visual","fixture"):
    check("fixture",engine,"--headless","tests/probe.tscn","--quit-after","5",marker="IMPORT_OK")
if mode in ("runtime", "visual"):
    options = ["--visual"] if mode == "visual" else []
    check("mcp", sys.executable, "tools/probe.py", *options, marker="MCP_OK")
    if options:
        print("Inspect .local/probe.png")
