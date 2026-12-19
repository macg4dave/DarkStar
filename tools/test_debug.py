"""Run against an isolated process, never the user's interactive session."""
from pathlib import Path
import unittest

import debug
import play


class DebugSession(unittest.TestCase):
    def test_comparisons(self):
        self.assertFalse(debug.matches(False, 0))
        self.assertFalse(debug.matches("(1,2,3)", [1,2,3.1], "near", .001))
        self.assertTrue(debug.matches(3.001, 3, "near", .002))
        self.assertTrue(play.regressions({"nodes":14}, {"nodes":15}))
        self.assertFalse(play.regressions({"frame_interval_ms":8}, {"frame_interval_ms":8.4}))
        self.assertEqual(play.generated(4), play.generated(4))
        self.assertNotEqual(play.generated(4)["steps"], play.generated(5)["steps"])

    def test_session(self):
        log = Path(".local/debug_test.log")
        proc, session = debug.launch(log=log)

        def run(*words):
            return debug.call(*words, session=session)

        try:
            self.assertFalse(debug.request(["stop"], [session[0], "x"*64])["ok"])
            self.assertFalse(debug.request([None], session)["ok"])
            self.assertEqual(run("help", "spawn")["system"], "world")
            self.assertIn("inspect", str(run("help", "node")))
            self.assertEqual(run("scene", "lab"), "lab")
            self.assertIn("/root/Lab/Block", str(run("find", "StaticBody3D")))
            self.assertEqual(run("distance", "/root/Lab/Block", "/root/Lab/Other"), 3)
            self.assertEqual(run("ray", "-2,0,0", "2,0,0")["hit"], "/root/Lab/Block")
            self.assertEqual(run("spawn", "box", "subject"), "/root/Lab/subject")
            run("transform", "subject", "position", "0,2,0")
            self.assertIn("subject", str(run("overlap", "0,2,0")))
            self.assertEqual(run("bounds", "subject")["size"], "(1.0, 1.0, 1.0)")
            self.assertTrue(run("inspect", "subject")["visible"])
            self.assertFalse(run("set", "subject", "visible", "false"))
            self.assertFalse(run("inspect", "subject", "visible")["visible"])
            cursor = run("logs")["cursor"]
            for words in [["remove", "/root/Lab/Block"], ["speed", "0"], ["spawn", "box", "subject"],
                          ["scene", "../main"], ["capture"], ["set", "subject", "visible", "1"],
                          ["transform", "subject", "scale", "1,0,1"], ["input", "bogus", "press"]]:
                with self.assertRaises(ValueError):
                    run(*words)
            errors = run("logs", str(cursor), "error", "commands", "2")
            self.assertEqual(len(errors["rows"]), 2)
            self.assertTrue(all(row["seq"] > cursor and row["level"] == "error" for row in errors["rows"]))
            self.assertTrue(run("pause"))
            before = run("inspect", "/root/Lab", "simulation_ticks")["simulation_ticks"]
            run("step")
            after = run("inspect", "/root/Lab", "simulation_ticks")["simulation_ticks"]
            self.assertEqual(after - before, 1)
            self.assertTrue(run("status")["paused"])
            with self.assertRaises(TimeoutError):
                debug.wait_for(session, ["status"], "paused", False, .1)
            run("input", "ui_accept", "press")
            run("reset")
            self.assertFalse(run("input", "ui_accept", "read"))
            self.assertFalse(run("find", "subject"))
            self.assertGreater(run("metrics")["nodes"], 0)
            bad = debug.read_plan("placement")
            bad["steps"][8]["expect"] = False
            for _ in range(2):
                with self.assertRaisesRegex(ValueError, "step 9.*expected.*False.*got True"):
                    debug.scenario("negative", session, bad)
                self.assertFalse(run("input", "ui_accept", "read"))
                self.assertEqual(run("status")["temporary"], [])
            self.assertEqual(run("status")["temporary"], [])
            self.assertTrue(run("status")["scene"].endswith("/main.tscn"))
        finally:
            try:
                run("stop")
                self.assertEqual(proc.wait(timeout=5), 0)
            finally:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait(timeout=5)
        self.assertNotIn("ERROR:", log.read_text(errors="replace"))


if __name__ == "__main__":
    unittest.main()
