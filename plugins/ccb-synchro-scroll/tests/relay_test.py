#!/usr/bin/env python3
"""Script test for relay.sh (AC-1): lines pass both ways, and nothing is left running when any end closes.

Uses tools/fake_lrc.py (stands in for LrC's two LrSocket listeners) and tools/fake_cf.py. No Lightroom or Chromaforge
needed. Run: python3 -I plugins/ccb-synchro-scroll/tests/relay_test.py
"""
import os
import queue
import subprocess
import threading
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
RELAY = os.path.join(ROOT, "ccb-synchro-scroll.lrdevplugin", "relay.sh")
FAKE_LRC = os.path.join(ROOT, "tools", "fake_lrc.py")
FAKE_CF = os.path.join(ROOT, "tools", "fake_cf.py")
SEND, RECV, CF, TOKEN = 19591, 19592, 19581, "t0k"
HELLO_TOKEN = "00112233445566778899aabbccddeeff"
ENV = dict(os.environ, SYNCHRO_TOKEN=HELLO_TOKEN)


def leftovers():
    out = subprocess.run(["pgrep", "-f", f"nc 127.0.0.1 ({SEND}|{RECV}|{CF})|relay.sh {SEND}"], capture_output=True, text=True)
    return out.stdout.split()


def wait_gone(timeout=4.0):
    end = time.time() + timeout
    while time.time() < end:
        if not leftovers():
            return True
        time.sleep(0.1)
    return False


class RelayTest(unittest.TestCase):
    def setUp(self):
        self.procs = []
        self.assertEqual(leftovers(), [], "stray relay from an earlier run")

    def tearDown(self):
        for p in self.procs:
            if p.poll() is None:
                p.kill()
            p.wait()
            p.stdin.close()
            p.stdout.close()
        wait_gone()

    def start(self, *cmd, **kw):
        p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, **kw)
        p.lines = queue.Queue()
        threading.Thread(target=lambda: [p.lines.put(x) for x in p.stdout], daemon=True).start()
        self.procs.append(p)
        return p

    def next_line(self, p, timeout):
        try:
            return p.lines.get(timeout=timeout)
        except queue.Empty:
            return None

    def rig(self, with_cf=True):
        cf = self.start("python3", "-I", FAKE_CF, str(CF), TOKEN) if with_cf else None
        if cf:
            self.assertEqual((self.next_line(cf, 5) or "").strip(), "listening")
        lrc = self.start("python3", "-I", FAKE_LRC, str(SEND), str(RECV))
        time.sleep(0.5)
        relay = self.start("/bin/bash", RELAY, str(SEND), str(RECV), str(CF), env=ENV)
        time.sleep(1.0)
        return cf, lrc, relay

    def ask(self, lrc, line, want_id):
        lrc.stdin.write(line + "\n")
        lrc.stdin.flush()
        end = time.time() + 3
        while time.time() < end:
            got = self.next_line(lrc, 0.2)
            if got and got.startswith("<") and (f'"id":{want_id},' in got or f'"id": {want_id},' in got):
                return got
        self.fail(f"no reply to request {want_id}")

    def test_lines_pass_both_ways(self):
        _, lrc, _ = self.rig()
        r = self.ask(lrc, '{"id":1,"method":"auth","params":{"token":"%s"}}' % TOKEN, 1)
        self.assertIn("authenticated", r)
        r = self.ask(lrc, '{"id":2,"method":"ui.inspect","params":{}}', 2)
        self.assertGreater(len(r), 13000)
        r = self.ask(lrc, '{"id":3,"method":"engine.execute","params":{"command":"library.state","params":{}}}', 3)
        self.assertIn("All Photographs", r)

    def test_hello_with_the_token_is_the_first_line_into_lrc(self):
        _, lrc, _ = self.rig()
        first = None
        end = time.time() + 3
        while time.time() < end and first is None:
            got = self.next_line(lrc, 0.2)
            if got and got.startswith("<"):
                first = got
        self.assertIsNotNone(first, "no line reached LrC's receive socket")
        self.assertIn('"t":"hello"', first.replace(" ", ""))
        self.assertIn(HELLO_TOKEN, first)

    def test_nothing_connects_without_a_token(self):
        lrc = self.start("python3", "-I", FAKE_LRC, str(SEND), str(RECV))
        time.sleep(0.5)
        env = {k: v for k, v in os.environ.items() if k != "SYNCHRO_TOKEN"}
        relay = self.start("/bin/bash", RELAY, str(SEND), str(RECV), str(CF), env=env)
        time.sleep(1.0)
        self.assertEqual(relay.poll(), 2)
        self.assertEqual(leftovers(), [])
        seen = []
        while True:
            line = self.next_line(lrc, 0.2)
            if line is None:
                break
            seen.append(line)
        self.assertFalse([x for x in seen if "connected" in x], seen)

    def test_gone_when_lrc_quits(self):
        _, lrc, relay = self.rig()
        lrc.stdin.write("quit\n")
        lrc.stdin.flush()
        self.assertTrue(wait_gone(), leftovers())
        self.assertIsNotNone(relay.poll())

    def test_gone_when_lrc_is_killed(self):
        _, lrc, _ = self.rig()
        lrc.kill()
        self.assertTrue(wait_gone(), leftovers())

    def test_gone_when_chromaforge_goes_away(self):
        cf, _, relay = self.rig()
        cf.kill()
        self.assertTrue(wait_gone(), leftovers())
        self.assertIsNotNone(relay.poll())

    def test_gone_when_chromaforge_refuses(self):
        _, _, relay = self.rig(with_cf=False)
        self.assertTrue(wait_gone(), leftovers())
        self.assertIsNotNone(relay.poll())

    def test_gone_when_chromaforge_hangs_up_idle(self):
        cf = self.start("python3", "-I", FAKE_CF, str(CF), TOKEN, "--idle-after", "1")
        self.assertEqual((self.next_line(cf, 5) or "").strip(), "listening")
        self.start("python3", "-I", FAKE_LRC, str(SEND), str(RECV))
        time.sleep(0.5)
        self.start("/bin/bash", RELAY, str(SEND), str(RECV), str(CF), env=ENV)
        self.assertTrue(wait_gone(6), leftovers())


if __name__ == "__main__":
    unittest.main()
