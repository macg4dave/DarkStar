"""Exercise the actual launch guard in an isolated release export."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def check(engine, template):
    windows = sys.platform == "win32"
    platform = "Windows Desktop" if windows else "Linux"
    with tempfile.TemporaryDirectory(dir=".local") as folder:
        root = Path(folder).resolve()
        exe = root / ("guard.exe" if windows else "guard")
        shutil.copy2(template, exe)
        exe.chmod(0o700)
        project = root / "project"
        (project / "tests/dev").mkdir(parents=True)
        shutil.copy("tests/dev/launch.gd", project / "tests/dev")
        shutil.copy("core/main.tscn", project)
        (project / "project.godot").write_text(
            'config_version=5\n[application]\nconfig/name="DebugGate"\n'
            'run/main_scene="res://main.tscn"\nrun/main_loop_type="DevLaunch"\n')
        (project / "export_presets.cfg").write_text(
            f'[preset.0]\nname="Guard"\nplatform="{platform}"\nrunnable=true\n'
            'export_filter="all_resources"\ninclude_filter=""\nexclude_filter=""\nscript_export_mode=1\n[preset.0.options]\n'
            'binary_format/architecture="x86_64"\n')
        subprocess.run([engine, "--headless", "--path", project, "--export-pack",
                        "Guard", "../guard.pck"], check=True, timeout=60)
        result = subprocess.run([exe, "--headless", "--quit-after", "5"], timeout=10,
                                env=dict(os.environ, DARKSTAR_SESSION="a"*64),
                                capture_output=True, text=True)
        if result.returncode != 1 or "DEBUG_DISABLED" not in result.stdout or "DEBUG_PORT" in result.stdout:
            raise RuntimeError((result.returncode, result.stdout[-500:], result.stderr[-500:]))
        print("RELEASE_DISABLED")


if __name__ == "__main__":
    check(*sys.argv[1:])
