#!/usr/bin/env python3
"""latency.py [LOG] [--last-minutes N]: summarises the Synch with Chromaforge timing lines in the SynchroScroll log.

For each direction (lrc>cf: an LrC change reaching Chromaforge; cf>lrc: the other way) and each wake-up kind (poll: the
10 Hz loop noticed; nudge: an LrC observer woke it) it prints how many applies there were and the median, p90 and max of
`lag_ms` (upper bound, change to applied), `cmd_ms` (until the commands returned; what T-001 measured) and `apply_ms` (with
the read-back), then the `perf` lines' tick cost. Standard library only; run with
`python3 -I`.
"""
import os
import re
import statistics
import sys

DEFAULT_LOG = os.path.expanduser("~/Library/Logs/Adobe/Lightroom/LrClassicLogs/SynchroScroll.log")
LINE = re.compile(r"\t(\d+\.\d+) follow (applied-cf|applied-lrc|perf) ?(.*)$")


def parse(lines):
    rows = []
    for line in lines:
        m = LINE.search(line.rstrip("\n"))
        if not m:
            continue
        fields = dict(kv.split("=", 1) for kv in m.group(3).split() if "=" in kv)
        rows.append((float(m.group(1)), m.group(2), fields))
    return rows


def pct(values, p):
    values = sorted(values)
    return values[min(len(values) - 1, int(round(p / 100 * (len(values) - 1))))]


def summarise(rows, last_minutes=None):
    if last_minutes is not None and rows:
        cutoff = max(r[0] for r in rows) - last_minutes * 60
        rows = [r for r in rows if r[0] >= cutoff]
    out = []
    groups = {}
    for _, kind, f in rows:
        if kind.startswith("applied") and "lag_ms" in f:
            groups.setdefault((f.get("dir", "?"), f.get("wake", "?")), []).append(f)
    for (direction, wake), items in sorted(groups.items()):
        lag = [int(i["lag_ms"]) for i in items]
        app = [int(i["apply_ms"]) for i in items]
        cmd = [int(i["cmd_ms"]) for i in items if "cmd_ms" in i]
        # what the user can see: the change is on screen once the commands returned, not after the read-back
        seen = [int(i["lag_ms"]) - (int(i["apply_ms"]) - int(i["cmd_ms"])) for i in items if "cmd_ms" in i]
        cmd_text = (f"visible_ms median {int(statistics.median(seen))} p90 {pct(seen, 90)} | "
                    f"cmd_ms median {int(statistics.median(cmd))} max {max(cmd)}  | ") if cmd else ""
        bad = sum(1 for i in items if i.get("mismatch"))
        out.append(
            f"{direction:8} {wake:6} n={len(items):3}  lag_ms median {int(statistics.median(lag))} p90 {pct(lag, 90)} "
            f"max {max(lag)}  | {cmd_text}apply_ms median {int(statistics.median(app))} max {max(app)}  | mismatches {bad}"
        )
    perf = [f for _, kind, f in rows if kind == "perf"]
    if perf:
        ticks = sum(int(p["ticks"]) for p in perf)
        avg = sum(int(p["read_avg_ms"]) * int(p["ticks"]) for p in perf) / max(ticks, 1)
        out.append(
            f"ticks {ticks}: read avg {avg:.0f} ms, worst {max(int(p['read_max_ms']) for p in perf)} ms; "
            f"woken by poll {sum(int(p['polled']) for p in perf)}, by observer {sum(int(p['nudged']) for p in perf)}"
        )
    return out or ["no Synch with Chromaforge timing lines found"]


def main(argv):
    path, last = DEFAULT_LOG, None
    args = list(argv)
    while args:
        a = args.pop(0)
        if a == "--last-minutes":
            last = float(args.pop(0))
        else:
            path = a
    with open(path, encoding="utf-8", errors="replace") as f:
        print("\n".join(summarise(parse(f), last)))


if __name__ == "__main__":
    main(sys.argv[1:])
