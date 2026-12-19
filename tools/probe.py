"""Exercise the isolated runtime fixture over GoPeak stdio."""
import argparse
import base64
import json
import os
from pathlib import Path
import subprocess
import time
import tomllib

parser = argparse.ArgumentParser()
parser.add_argument("--visual", action="store_true")
visual = parser.parse_args().visual
home = Path(os.getenv("LOCALAPPDATA", ".")) / "DarkStarTools"
bun = home / "node_modules/@oven/bun-windows-x64/bin/bun.exe"
cli = home / "node_modules/gopeak/build/cli.js"
if bun.exists() and cli.exists():
    command = [str(bun), str(cli)]
    env = {"GODOT_PATH": os.getenv("GODOT_PATH", str(home / "godot.exe"))}
else:
    config = tomllib.loads((Path.home()/".codex/config.toml").read_text(encoding="utf8"))["mcp_servers"]["darkstar_godot"]
    command = [config["command"], *config["args"]]
    env = config.get("env", {})
p = subprocess.Popen(command, env=os.environ | env | {"GODOT_BRIDGE_PORT":"16505", "GOPEAK_TOOL_PROFILE":"full"},
                     stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)

def rpc(method, **params):
    rpc.i += 1
    msg = dict(jsonrpc="2.0",method=method,params=params)
    if not method.startswith("notifications"):
        msg["id"] = rpc.i
    print(json.dumps(msg),file=p.stdin,flush=True)
    if "id" in msg:
        for line in p.stdout:
            data = json.loads(line)
            if data.get("id")==rpc.i:
                return data["result"]
        raise RuntimeError("MCP disconnected")
rpc.i=0
rpc("initialize",protocolVersion="2025-06-18",capabilities={},clientInfo=dict(name="probe",version="1"))
rpc("notifications/initialized")
def call(name, **args):
    result=rpc("tools/call",name=name,arguments=args)
    print(name)
    if result.get("isError"):
        raise RuntimeError(result)
    return result["content"][-1]

def require(condition, message):
    if not condition:
        raise RuntimeError(message)


root = str(Path.cwd())
try:
    call("run-project", projectPath=root, scene="res://tests/probe.tscn", headless=not visual)
    try:
        time.sleep(4 if visual else 1)
        before = call("inspect-runtime-tree", projectPath=root)["text"]
        require('"/root/Probe"' in before, "Probe was not ready")
        if visual:
            shot = call("capture-screenshot", width=480, height=270, format="png")
            require(shot["type"] == "image", "Expected PNG")
            Path(".local/probe.png").write_bytes(base64.b64decode(shot["data"]))
        for pressed in (True, False):
            call("inject-key", keycode="Space", pressed=pressed)
        time.sleep(.4)
        after = call("inspect-runtime-tree", projectPath=root)["text"]
        require('"/root/InputConfirmed"' in after, "Space did not change the probe")
        metrics = json.loads(call("get-runtime-metrics", projectPath=root)["text"])["data"]
        print({k: metrics[k] for k in ("fps", "frame_time", "object_orphan_node_count")})
        log = call("get-debug-output")["text"]
        require("INPUT_OK" in log and "IMPORT_OK" in log and "ERROR:" not in log, log[:800])
    finally:
        call("stop-project")
finally:
    p.terminate()
    p.wait(timeout=5)
print("MCP_OK")
