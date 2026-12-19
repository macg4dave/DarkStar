"""Run bounded gameplay checks using the existing console client."""
import argparse
import json
import platform
import random
import statistics
import subprocess
import sys
import time
from pathlib import Path

import debug

SCENARIOS = Path("tests/dev/scenarios")
REPORT = debug.LOCAL / "play.json"
FAILURE = debug.LOCAL / "failure.json"
BASELINE = debug.LOCAL / "baseline.json"


def graphical(plan):
    return bool(plan.get("graphics") or any(step["run"][0]=="capture" for step in plan["steps"]))


def generated(seed):
    rng = random.Random(seed)
    plan = debug.read_plan("input")
    plan["seed"] = seed
    steps = plan["steps"]
    for index in range(rng.randint(2, 5)):
        key = f"box{index}"
        point = f"{rng.randint(-4,4)},{index*3+3},{rng.randint(-4,4)}"
        angle = rng.choice([0, 30, 60])
        steps.extend([
            {"run":["overlap", point], "field":"clear", "expect":True},
            {"run":["spawn", "box", key]},
            {"run":["transform", key, "position", point]},
            {"run":["transform", key, "rotation_degrees", f"0,{angle},0"]},
            {"run":["inspect", key, "rotation_degrees"], "field":"rotation_degrees",
             "op":"near", "expect":[0,angle,0], "tolerance":.01},
            {"run":["overlap", point], "field":"blockers", "expect":["/root/Lab/"+key]},
        ])
        if rng.getrandbits(1):
            steps.extend([{"run":["input","ui_accept","release"]}, {"run":["pause"]},
                          {"run":["step"]}, {"run":["pause","false"]},
                          {"run":["inspect","/root/Lab","accepting"], "field":"accepting","expect":False}])
    return plan


def median(rows):
    return {key:round(statistics.median(row[key] for row in rows), 6)
            for key in rows[0] if all(type(row.get(key)) in (int,float) for row in rows)}


def regressions(before, after):
    # Require both relative and absolute changes, except for retained objects.
    floors = {"nodes":0, "resources":2, "objects":20, "bytes":8*1024**2,
              "frame_interval_ms":4, "physics_s":.002, "process_s":.004,
              "load_roundtrip_ms":100}
    failures = {}
    for key, floor in floors.items():
        if key in before and key in after:
            allowed = floor if key in ("nodes","resources","objects") else max(floor, before[key]*.35)
            if after[key]-before[key] > allowed:
                failures[key] = {"expected_max":before[key]+allowed,"actual":after[key]}
    return failures


def save(path, data):
    path.write_text(json.dumps(data, indent=2)+"\n", encoding="utf8")


def run(args, report):
    mode = args.mode
    replay = json.loads(FAILURE.read_text()) if mode=="replay" else None
    names = sorted(p.stem for p in SCENARIOS.glob("*.json"))
    if mode=="list":
        report["suites"] = sorted(p.stem[5:] for p in Path("tests").glob("test_*.gd"))
        report["scenarios"] = {name:{"scene":debug.read_plan(name)["scene"],
                                     "graphics":graphical(debug.read_plan(name))} for name in names}
        return
    if args.name and mode!="run":
        raise ValueError("only run accepts a scenario name")
    if mode=="run":
        if args.name and graphical(debug.read_plan(args.name)) and not args.window:
            raise ValueError("graphical scenario requires --window")
        names = [args.name] if args.name else [n for n in names if graphical(debug.read_plan(n))==args.window]
    elif mode=="replay":
        names = [replay["scenario"]]
    elif mode=="random":
        names = ["random"] * args.count
    elif mode=="soak":
        names = ["spatial"] * args.count
    else:
        names = ["spatial"] * 7
    if not names or not 1 <= len(names) <= 5000 or not 0 <= args.seed <= 999990000:
        raise ValueError("expected 1..5000 scenarios and valid seed")
    log = debug.LOCAL / "play.log"
    proc, session = debug.launch(args.window, log)

    def call(*words):
        return debug.call(*words, session=session)

    rows = []
    try:
        status = call("status")
        report["environment"] = [status["engine"], status["display"], platform.node(), platform.machine()]
        report["revision"] = subprocess.run(["git","rev-parse","--short","HEAD"], capture_output=True,
                                            text=True, timeout=5).stdout.strip()
        start = time.monotonic()
        for i, name in enumerate(names):
            report.pop("plan",None)
            report.update(scenario=name, completed=i)
            plan = replay["plan"] if replay else generated(args.seed+i) if mode=="random" else debug.read_plan(name)
            report["seed"] = plan["seed"]
            report["plan"] = plan
            if time.monotonic()-start > args.seconds:
                raise TimeoutError("run exceeded time budget")
            plan = dict(plan, timeout=min(plan.get("timeout",20), args.seconds-(time.monotonic()-start)))
            result = debug.scenario(name, session, plan)
            current = call("status")
            if current["held"] or current["temporary"] or current["paused"] or current["speed"]!=1 or not current["scene"].endswith("/main.tscn"):
                raise AssertionError(f"expected clean Main, got {current}")
            errors = call("logs","0","error","*","3")["rows"]
            if errors:
                raise AssertionError(str(errors)[:800])
            metrics = call("metrics") if mode=="soak" else result["live"]
            metrics["load_roundtrip_ms"] = result["load_roundtrip_ms"]
            rows.append(metrics)
            report["completed"] = i+1
            report["assertions"] = report.get("assertions",0)+sum("expect" in s for s in plan["steps"])
            if (i+1)%25==0:
                save(debug.LOCAL/"progress.json", {"completed":i+1,"total":len(names),"metrics":metrics})
        report["metrics"] = median(rows[2:] or rows)
        report["seconds"] = round(time.monotonic()-start,2)

        if mode=="perf":
            base = json.loads(BASELINE.read_text())
            if base["environment"] != report["environment"]:
                raise ValueError("baseline requires same host, display and engine")
            report["regressions"] = regressions(base["metrics"], report["metrics"])
        if mode=="soak":
            if len(rows)<12:
                raise ValueError("soak requires at least 12 cycles")
            report["regressions"] = regressions(median(rows[2:7]), median(rows[-5:]))
        if report.get("regressions"):
            raise AssertionError(str(report["regressions"]))
    except Exception:
        try:
            report["diagnostics"] = [call("logs","0",level,"*","3")["rows"] for level in ("error","warning")]
        except (OSError,ValueError):
            pass
        raise
    finally:
        try:
            if proc.poll() is None:
                call("stop")
                proc.wait(timeout=5)
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait(timeout=5)
    if proc.returncode or "ERROR:" in log.read_text(errors="replace"):
        raise RuntimeError(f"runtime failure, see {log}")
    report.pop("plan",None)
    if mode=="baseline":
        save(BASELINE, {"environment":report["environment"],"metrics":report["metrics"],"revision":report["revision"]})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode",choices=["list","run","random","soak","baseline","perf","replay"])
    parser.add_argument("name",nargs="?")
    parser.add_argument("--seed",type=int,default=42)
    parser.add_argument("--count",type=int,default=20)
    parser.add_argument("--seconds",type=int,default=300)
    parser.add_argument("--window",action="store_true")
    args = parser.parse_args()
    debug.LOCAL.mkdir(exist_ok=True)
    report = {"mode":args.mode,"command":sys.argv}
    try:
        run(args,report)
        report["ok"] = True
    except Exception as exc:
        report.update(ok=False,error=str(exc)[:1000])
        if "plan" in report and args.mode!="replay":
            save(FAILURE,report)
    if args.mode!="list":
        save(REPORT,report)
    print(json.dumps({k:v for k,v in report.items() if k not in ("plan","diagnostics")}))
    return 0 if report["ok"] else 1


if __name__=="__main__":
    sys.exit(main())
