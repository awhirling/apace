#!/usr/bin/env python3
"""Check graph updates against fresh snapshots, including a lost index."""

import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory

from support import LAST as SPARE, LEAF, PLANS, PROBE, ROOT, SESSION, Planner, main, plan, reverse_definitions


def normalize(trace, request):
    # Compare offsets, bindings, reverse sets and admitted counts, excluding work history.
    prefix = f"graph request={request} "
    return [re.sub(r" reused=\S+ check=\S+", "", row[len(prefix):])
            for row in trace.splitlines() if row.startswith(prefix)]


class Graph(Planner):
    def test_shared_leaf(self):
        source = plan("shared")
        header, caller, leaf, probe, spare = source.splitlines(keepends=True)
        base = header + caller + leaf
        moved = reverse_definitions(source)
        tight = plan("b") + probe + spare
        step = "(call step size sent count)"
        guarded = probe.replace(step, f"(if (gt count (sub size sent)) none {step})")
        both = plan("b") + guarded + spare
        rebound = probe.replace(LEAF, SPARE)
        unused = base + rebound.replace(step, "none")
        changed = spare.replace("(body none)", "(body (some 0))")
        stale = rebound.replace("(sent u8)", "(other u8)").replace("(le sent size)", "(le other size)")
        cycle = leaf.replace("(body ", f"(body (use back {PROBE}) ")
        deep = spare.replace("(body none)", f"(body (use again {PROBE}) (call again size sent count))")
        deep = deep.replace("(require true)", "(require (le sent size))")

        edits = [
            source, moved, tight, base + guarded + spare, both, unused + spare, unused,
            base + rebound + spare, base + rebound + changed, base + stale + changed,
            base + probe + spare.replace(SPARE, PROBE), header + caller + cycle + probe + spare,
            base + probe.replace(LEAF, PROBE) + spare, base + probe + deep, base + rebound + changed, plan("base"),
        ]
        self.session(*edits)
        self.replay(3, moved, tight)
        self.assertEqual(self.replies[2], "refuted call_require 0 0 1 1608 1951 5592320\n")
        self.assertEqual(sum(s.startswith("established") for s in self.replies), 10)
        self.assertEqual(sum(s.startswith("invalid declaration") for s in self.replies), 4)
        self.assertTrue(self.replies[9].startswith("invalid expression "))
        self.row(1, LEAF, f"callers={ROOT},{PROBE} ")
        self.row(2, LEAF, f"callers={PROBE},{ROOT} reused=both check=reuse ")
        self.row(4, PROBE, "reused=contract check=check-body ")
        self.row(5, PROBE, "reused=both check=check-helper-dependency ")
        self.row(5, SPARE, "reused=both check=reuse ")
        self.row(6, PROBE, f"binds={SPARE} ")
        self.row(6, SPARE, "callers=- ")
        self.row(8, SPARE, f"callers={PROBE} ")
        self.row(8, LEAF, f"callers={ROOT} ")
        self.row(9, PROBE, "reused=both check=check-helper-dependency ")
        self.row(9, ROOT, "reused=both check=reuse ")
        self.row(14, PROBE, f"callers={SPARE} ")
        self.row(15, PROBE, "reused=contract check=check-body ")
        self.assertIn("request=15 head=14 public=reuse helper=multiple", self.trace.splitlines())
        self.evaluate(moved, "6 3 3", "some 6")

        warm = self.trace
        for request in (2, 5, 9, 16):
            self.session(edits[request - 1])
            fresh = normalize(self.trace, 1)
            self.assertTrue(fresh)
            self.assertEqual(normalize(warm, request), fresh)

    def test_wide_masks(self):
        # Move a caller and an unused binding target from above the low byte into slot one.
        header, caller, leaf, probe, spare = plan("shared").splitlines(keepends=True)
        probes = "".join(spare.replace("8042", f"804{i}") for i in range(2, 8))
        caller = caller.replace("(body ", f"(body (use inspect {PROBE}) ")
        high = header + caller + leaf + probes + probe.rstrip("\n")
        low = header + probe.rstrip("\n") + "\r\n" + caller + leaf + probes + "\n\n"
        tight = plan("b") + probes + probe.rstrip("\n")
        self.session(high, high, low, tight)
        self.row(2, LEAF, f"callers={ROOT},{PROBE} reused=both check=reuse ")
        self.row(3, LEAF, f"callers={PROBE},{ROOT} reused=both check=reuse ")
        self.row(2, ROOT, f"binds={LEAF},{PROBE} ")
        self.row(3, ROOT, f"binds={PROBE},{LEAF} ")
        self.replay(4, low, tight)
        self.assertEqual(self.replies[-1], "refuted call_require 0 0 1 2499 3850 5592320\n")

    def test_rebuild_frozen_head(self):
        with TemporaryDirectory() as directory:
            path = Path(directory) / "head"
            path.write_text(plan("base"))
            env = dict(os.environ, TMPDIR=directory)
            with subprocess.Popen([SESSION, self.tools], env=env, text=True,
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as session:
                def request(file, expected):
                    print(file, file=session.stdin, flush=True)
                    self.assertEqual(session.stdout.readline(), expected + "\n")

                request(path, "established 8421376 8421376")
                path.write_text(plan("ab"))
                index, = path.parent.glob("apace-session.*/index")
                index.write_bytes(b"damaged")
                request(PLANS / "a.apace", "established exact 8421376 8421376")
                index.unlink()
                request(PLANS / "ab.apace", "refuted call_require 0 0 1 1120 954 5592320")
                _, log = session.communicate(timeout=10)
                self.assertEqual(session.returncode, 0, log)
                self.assertEqual(log.count("index=rebuild"), 2)


if __name__ == "__main__":
    main()
