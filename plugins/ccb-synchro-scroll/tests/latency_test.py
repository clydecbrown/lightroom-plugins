#!/usr/bin/env python3
"""Test for tools/latency.py with synthetic log lines. Run: python3 -I plugins/ccb-synchro-scroll/tests/latency_test.py"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "tools"))
import latency  # noqa: E402


def line(ts, ev, **f):
    body = " ".join(f"{k}={v}" for k, v in sorted(f.items()))
    return f"2026-12-13 09:00:00.0000000-08:00, INFO\t{ts:.4f} follow {ev} {body}\n"


LOG = [
    line(100, "applied-cf", dir="lrc>cf", wake="nudge", lag_ms=50, apply_ms=40, total_ms=45, read_ms=5, mismatch=""),
    line(101, "applied-cf", dir="lrc>cf", wake="nudge", lag_ms=70, apply_ms=60, total_ms=65, read_ms=5, mismatch=""),
    line(102, "applied-cf", dir="lrc>cf", wake="poll", lag_ms=200, apply_ms=50, total_ms=55, read_ms=5, mismatch="source"),
    line(103, "applied-lrc", dir="cf>lrc", wake="poll", lag_ms=480, apply_ms=300, total_ms=310, read_ms=10, mismatch="",
         cmd_ms=40),
    line(110, "perf", ticks=100, read_avg_ms=8, read_max_ms=30, polled=90, nudged=10),
    "2026-12-13 09:00:00.0000000-08:00, INFO\t111.0000 follow status text=Following\n",
    "garbage line\n",
]


class LatencyTest(unittest.TestCase):
    def test_groups_by_direction_and_wake(self):
        out = "\n".join(latency.summarise(latency.parse(LOG)))
        self.assertIn("lrc>cf   nudge  n=  2  lag_ms median 60 p90 70 max 70", out)
        self.assertIn("lrc>cf   poll   n=  1", out)
        self.assertIn("mismatches 1", out)
        self.assertIn("cf>lrc   poll   n=  1", out)
        self.assertIn("cmd_ms median 40 max 40", out)
        self.assertIn("visible_ms median 220", out)  # lag 480 - (apply 300 - cmd 40)
        self.assertIn("ticks 100: read avg 8 ms, worst 30 ms; woken by poll 90, by observer 10", out)

    def test_last_minutes_window(self):
        rows = latency.parse(LOG)
        only_perf = "\n".join(latency.summarise(rows, 0.1))  # newest line is at 110: the last 6 s hold no apply
        self.assertNotIn("lrc>cf", only_perf)
        self.assertIn("ticks 100", only_perf)
        recent = "\n".join(latency.summarise(rows, 0.15))  # the last 9 s: from 101 on
        self.assertIn("lrc>cf   nudge  n=  1", recent)

    def test_empty(self):
        self.assertEqual(latency.summarise(latency.parse(["nothing\n"])), ["no Synch with Chromaforge timing lines found"])


if __name__ == "__main__":
    unittest.main()
