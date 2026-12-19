"""Bounded, one-request-per-connection DarkStar client. Run from project root."""
import json
import os
from pathlib import Path
import secrets
import shutil
import socket
import statistics
import subprocess
import sys
import time

LOCAL = Path(".local")
SESSION = LOCAL / "debug.json"
LOG = LOCAL / "debug.log"


def request(words, session=None):
    port, token = session or json.loads(SESSION.read_text())
    data = (token + " " + json.dumps(words) + "\n").encode()
    if len(data) > 4096:
        raise ValueError("request exceeds 4096 bytes")
    with socket.create_connection(("127.0.0.1", port), timeout=3) as sock:
        sock.sendall(data)
        with sock.makefile("rb") as stream:
            return json.loads(stream.readline(49153))


def call(*words, session=None):
    result = request(words, session)
    if not result["ok"]:
        raise ValueError(f"{words}: {result['error']}")
    return result["data"]


def launch(graphical=False, log=LOG):
    LOCAL.mkdir(exist_ok=True)
    token = secrets.token_hex(32)
    engine = (os.getenv("GODOT_PATH") or shutil.which("godot_console") or shutil.which("godot")
              or Path(os.getenv("LOCALAPPDATA", ".")) / "DarkStarTools/godot_console.exe")
    args = [engine, "--max-fps", "120", "--script", "tests/dev/launch.gd"]
    if not graphical:
        args.append("--headless")
    with log.open("wb") as output:
        proc = subprocess.Popen(args, stdout=output, stderr=subprocess.STDOUT,
                                env=dict(os.environ, DARKSTAR_SESSION=token),
                                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    try:
        deadline = time.monotonic() + 12
        while proc.poll() is None and time.monotonic() < deadline:
            for line in log.read_text(errors="replace").splitlines():
                if line.startswith("DEBUG_PORT "):
                    session = [int(line.split()[1]), token]
                    call("status", session=session)
                    return proc, session
            time.sleep(.08)
        raise RuntimeError(f"launch failed, see {log}")
    except BaseException:
        proc.kill()
        proc.wait(timeout=4)
        raise


def matches(actual, expected, op="eq", tolerance=0):
    if op == "eq":
        return actual == expected and isinstance(actual, bool) == isinstance(expected, bool)
    if op == "contains":
        return expected in actual
    if op == "near" and isinstance(expected, list):
        values = [float(v) for v in actual.strip("()").split(",")]
        return len(values) == len(expected) and all(abs(a-b) <= tolerance for a,b in zip(values, expected))
    if type(actual) not in (int, float) or type(expected) not in (int, float):
        raise ValueError("expected numeric operands")
    if op == "near":
        return abs(actual-expected) <= tolerance
    if op == "le":
        return actual <= expected
    if op == "ge":
        return actual >= expected
    raise ValueError("unknown comparison " + op)


def wait_for(session, words, field, expected, timeout, op="eq", tolerance=0):
    if timeout > .001:
        spec = call("help", words[0], session=session)
        if not isinstance(spec, dict) or spec["writes"]:
            raise ValueError("wait requires a read-only command")
    if not 0 < timeout <= 30:
        raise ValueError("timeout must be within (0,30]")
    deadline = time.monotonic() + timeout
    while True:
        data = call(*words, session=session)
        actual = data
        for key in field.split(".") if field else []:
            actual = actual[int(key)] if isinstance(actual, list) else actual[key]
        if matches(actual, expected, op, tolerance):
            return data
        if time.monotonic() >= deadline:
            raise TimeoutError(f"{words} {field}: expected {op} {expected!r} tolerance {tolerance}, got {repr(actual)[:480]}")
        time.sleep(.08)


def read_plan(name):
    if not name.isascii() or not name.isidentifier():
        raise ValueError("expected scenario identifier")
    path = Path("tests/dev/scenarios") / (name + ".json")
    return json.loads(path.read_text())


def scenario(name, session=None, plan=None):
    plan = read_plan(name) if plan is None else plan
    budget = plan.get("timeout", 20)
    if type(plan.get("seed")) is not int or not 0 <= plan["seed"] <= 999999999:
        raise ValueError("expected integer seed 0..999999999")
    if not 0 < budget <= 120 or not plan["steps"]:
        raise ValueError("expected steps and timeout within (0,120]")
    deadline = time.monotonic() + budget
    if len(plan["steps"]) > 128:
        raise ValueError("too many steps")
    original = call("status", session=session)
    if original["display"] == "headless" and (plan.get("graphics") or any(
            step["run"][0] == "capture" for step in plan["steps"])):
        raise ValueError("graphical session required")
    if original["temporary"] or original["held"]:
        raise ValueError("reset session before scenario")
    try:
        call("seed", str(plan["seed"]), session=session)
        started = time.monotonic()
        call("scene", plan["scene"], session=session)
        wait_for(session, ["status"], "scene", ".tscn", 3, "contains")
        load_ms = (time.monotonic()-started)*1000
        schemas = {}
        for i, step in enumerate(plan["steps"], 1):
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError(f"{name} step {i} exceeded {budget}s")
            words = step["run"]
            if "expect" in step and "timeout" not in step:
                if words[0] not in schemas:
                    schemas[words[0]] = call("help", words[0], session=session)
                spec = schemas[words[0]]
                if not isinstance(spec,dict) or (spec["writes"] and words[0] != "input"):
                    raise ValueError(f"step {i} assertions require a query")
                if words[0]=="input" and words[-1]!="read":
                    raise ValueError(f"step {i} assert input using read")
            if set(step) - {"run", "field", "expect", "timeout", "op", "tolerance"} or (
                    len(step)>1 and "expect" not in step):
                raise ValueError(f"invalid step {i}")
            if not isinstance(words,list) or not words or not all(isinstance(w,str) for w in words):
                raise ValueError(f"invalid command at step {i}")
            if words[0] == "stop":
                raise ValueError("scenario cannot stop session")
            try:
                if "expect" in step:
                    wait_for(session, words, step.get("field", ""), step["expect"], min(remaining, step.get("timeout", .001)),
                             step.get("op", "eq"), step.get("tolerance", 0))
                else:
                    call(*words, session=session)
            except (ValueError, KeyError, IndexError, TypeError, TimeoutError) as error:
                raise ValueError(f"{name} step {i}: {error}") from error
        live = call("metrics", session=session)
        if time.monotonic() > deadline:
            raise TimeoutError(f"{name} exceeded {budget}s")
        return {"live":live,"load_roundtrip_ms": round(load_ms, 2), "scenario": name, "passed": len(plan["steps"]), "seed": plan["seed"]}
    finally:
        call("reset", session=session)
        call("scene", "main", session=session)


def sample(seconds):
    if not .1 <= seconds <= 30:
        raise ValueError("sample duration 0.1..30 seconds")
    start = time.monotonic()
    rows = []
    while time.monotonic() - start < seconds:
        rows.append(call("metrics"))
        time.sleep(.1)
    return {"samples": len(rows), "seconds": time.monotonic()-start,
            "mean": {key: statistics.mean(row[key] for row in rows) for key in rows[0]
                     if all(isinstance(row.get(key), (float, int)) for row in rows)}}


def main(command="help", *args):
    if command == "start":
        if SESSION.exists():
            try:
                call("status")
            except (OSError, ValueError):
                pass
            else:
                raise ValueError("session already running")
        proc, session = launch(args == ("--window",))
        SESSION.unlink(missing_ok=True)
        try:
            with open(SESSION, "x", opener=lambda p, f: os.open(p, f, 0o600)) as out:
                json.dump(session, out)
        except BaseException:
            call("stop", session=session)
            raise
        return {"pid": proc.pid, "port": session[0]}
    if command == "scenario":
        return scenario(*args)
    if command == "sample":
        return sample(float(args[0]))
    if command == "wait":
        field, value, seconds, *words = args
        return wait_for(None, words, field, json.loads(value), float(seconds))
    data = call(command, *args)
    if command == "stop":
        SESSION.unlink(missing_ok=True)
    return data


if __name__ == "__main__":
    try:
        print(json.dumps({"ok": True, "data": main(*sys.argv[1:])}))
    except (OSError, RuntimeError, ValueError, KeyError, IndexError, TypeError) as error:
        print(json.dumps({"ok": False, "error": str(error)}))
        sys.exit(1)
